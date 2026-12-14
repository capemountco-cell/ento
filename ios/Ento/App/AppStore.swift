import SwiftUI
import Observation
import EntoCore

struct Profile: Codable {
    var deviceID = IDGen.uuid()
    var secret = IDGen.uuid() + IDGen.uuid()
    var name = ""
    var onboarded = false
    /// False when the user chose to keep this inventory on the device only.
    var syncEnabled = true
    var teamID: String?
    var teamName = "My Inventory"
    var teamCode = ""
    var memberID: String?
    var role: Role = .owner
    var pendingUploads: [String] = []
    var notifiedAlerts: [String] = []
    var lastSync: Date?
    /// True while a name typed on this device has not reached the server yet.
    var nameChanged: Bool?
}

/// A request from this (new) device to be linked to an inventory, shown as a QR code.
struct PairingOffer: Equatable {
    var id: String
    var token: String
    var expires: Date
    var deviceName: String

    var payload: String {
        var parts = URLComponents()
        parts.scheme = "ento"
        parts.host = "link"
        parts.queryItems = [URLQueryItem(name: "p", value: id), URLQueryItem(name: "t", value: token),
                            URLQueryItem(name: "n", value: deviceName)]
        return parts.string ?? ""
    }

    /// Reads a scanned code; nil when it is not an Ento link code.
    static func parse(_ scanned: String) -> (id: String, token: String, deviceName: String)? {
        guard let parts = URLComponents(string: scanned.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "ento", parts.host == "link" else { return nil }
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        guard let id = value("p"), let token = value("t"), !id.isEmpty, !token.isEmpty else { return nil }
        return (id, token, value("n") ?? "New device")
    }
}

enum SyncStatus: Equatable {
    case idle, syncing, offline
    case failed(String)
}

/// App-wide state: the inventory, who is using it, and its sync with the team.
/// Everything is written to disk first; the network is only ever a mirror.
@MainActor
@Observable
final class AppStore {
    var data = InventoryData()
    var profile = Profile()
    var members: [Member] = []
    var syncStatus: SyncStatus = .idle
    /// Bumped when a photo file arrives so thumbnails reload.
    var photoRevision = 0
    /// A short message shown as a banner, e.g. after a failed stock change.
    var banner: String?

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    /// Set by the root view; live updates pause while the app is in the background.
    @ObservationIgnored var isForeground = true
    @ObservationIgnored private var downloading: Set<String> = []

    nonisolated static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Ento", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private static var dataURL: URL { supportDirectory.appendingPathComponent("inventory.json") }
    private static var profileURL: URL { supportDirectory.appendingPathComponent("profile.json") }
    private static var membersURL: URL { supportDirectory.appendingPathComponent("members.json") }

    init() {
        let decoder = JSONCoding.decoder()
        if let raw = try? Data(contentsOf: Self.profileURL), let p = try? decoder.decode(Profile.self, from: raw) {
            profile = p
        }
        if let raw = try? Data(contentsOf: Self.dataURL), let d = try? decoder.decode(InventoryData.self, from: raw) {
            data = d
        }
        if let raw = try? Data(contentsOf: Self.membersURL), let m = try? decoder.decode([Member].self, from: raw) {
            members = m
        }
    }

    // MARK: Identity

    var me: Actor { Actor(id: profile.memberID ?? profile.deviceID, name: profile.name.isEmpty ? "Me" : profile.name) }
    var role: Role { profile.teamID == nil ? .owner : profile.role }
    var can: Permissions { Permissions(role: role) }
    var currency: String { data.settings.currencyCode }
    var isConnected: Bool { profile.teamID != nil }

    /// Everyone in the inventory; just this device until it is connected.
    var activeMembers: [Member] {
        let list = members.filter { !$0.removed }
        return list.isEmpty ? [Member(id: me.id, name: me.name, role: role)] : list
    }

    func memberName(_ id: String) -> String {
        members.first { $0.id == id }?.name ?? (id == me.id ? me.name : "Former member")
    }

    var statusLine: String {
        if !profile.syncEnabled { return "Stored on This Device" }
        switch syncStatus {
        case .syncing: return "Syncing…"
        case .offline: return data.dirty.isEmpty ? "Offline" : "Offline · \(data.dirty.count) changes waiting"
        case .failed(let message): return message
        case .idle:
            guard isConnected else { return "Not Connected" }
            if !data.dirty.isEmpty { return "\(data.dirty.count) changes waiting to sync" }
            guard let last = profile.lastSync else { return "Not synced yet" }
            let seconds = Date().timeIntervalSince(last)
            if seconds < 90 { return "Updated Just Now" }
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            return "Updated \(formatter.localizedString(for: last, relativeTo: Date()))"
        }
    }

    var triggeredAlerts: [InventoryData.TriggeredAlert] { data.triggeredAlerts(for: me.id, role: role) }
    var dueReminders: [Reminder] { data.dueReminders(for: me.id, role: role) }
    var attentionCount: Int { triggeredAlerts.count + dueReminders.count }

    // MARK: Mutation

    /// Applies a change to the inventory, then saves and schedules a sync.
    func update(_ body: (inout InventoryData) -> Void) {
        body(&data)
        changed()
    }

    /// Applies a change that can fail (e.g. taking out more than is in stock).
    /// Returns false and shows the reason when it does.
    @discardableResult
    func attempt(_ body: (inout InventoryData) throws -> Void) -> Bool {
        do {
            try body(&data)
            changed()
            return true
        } catch let error as InventoryData.StockError {
            switch error {
            case .invalidQuantity: banner = "Enter a quantity greater than zero."
            case .insufficientStock(let available): banner = "Only \(Fmt.number(available)) available at that location."
            case .sameLocation: banner = "Choose two different locations."
            case .unknownItem: banner = "That item no longer exists."
            }
            return false
        } catch {
            banner = error.localizedDescription
            return false
        }
    }

    private func changed() {
        scheduleSave()
        refreshNotifications()
        scheduleSync(after: 0.6)
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let encoder = JSONCoding.encoder()
        if let raw = try? encoder.encode(data) { try? raw.write(to: Self.dataURL, options: .atomic) }
        if let raw = try? encoder.encode(profile) { try? raw.write(to: Self.profileURL, options: .atomic) }
        if let raw = try? encoder.encode(members) { try? raw.write(to: Self.membersURL, options: .atomic) }
    }

    func refreshNotifications() {
        let notified = Notifier.shared.announce(triggeredAlerts, alreadyNotified: Set(profile.notifiedAlerts))
        if notified != Set(profile.notifiedAlerts) { profile.notifiedAlerts = Array(notified) }
        let snapshot = data
        Notifier.shared.schedule(data.reminders(for: me.id, role: role)) { id in snapshot.get(Item.self, id)?.name }
    }

    // MARK: Onboarding

    func startNewInventory(name: String, inventoryName: String, sample: SampleData.Kind?, sync: Bool) {
        profile.name = name
        profile.teamName = inventoryName.isEmpty ? "My Inventory" : inventoryName
        profile.syncEnabled = sync
        profile.onboarded = true
        data = sample.map { SampleData.make($0, actor: me) } ?? InventoryData()
        saveNow()
        Notifier.shared.requestPermission()
        refreshNotifications()
        scheduleSync(after: 0.2)
    }

    func joinInventory(name: String, code: String) async throws {
        let response: API.TeamResponse = try await API.call([
            "action": "join_team", "deviceId": profile.deviceID, "secret": profile.secret, "name": name,
            "code": code.uppercased(),
        ])
        profile.name = name
        profile.syncEnabled = true
        profile.onboarded = true
        data = InventoryData()
        apply(team: response.team, me: response.me, members: response.members)
        saveNow()
        Notifier.shared.requestPermission()
        await sync()
    }

    private func apply(team: API.TeamInfo, me info: API.Me, members list: [API.MemberDTO]) {
        let previousID = me.id
        profile.teamID = team.id
        profile.teamName = team.name
        profile.teamCode = team.code
        profile.memberID = info.id
        profile.role = Role(rawValue: info.role) ?? .viewer
        members = list.map(\.member)
        if profile.nameChanged != true, !info.name.isEmpty { profile.name = info.name }
        if previousID != info.id { data.reassignCreator(from: previousID, to: info.id) }
    }

    // MARK: Sync

    func scheduleSync(after seconds: Double) {
        guard profile.onboarded, profile.syncEnabled else { return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    private var credentials: [String: Any] {
        ["teamId": profile.teamID ?? "", "deviceId": profile.deviceID, "secret": profile.secret]
    }

    /// Pushes local changes and pulls everyone else's. Safe to call any time;
    /// failures leave local data untouched and are retried later.
    func sync() async {
        guard profile.onboarded, profile.syncEnabled, !isSyncing else { return }
        isSyncing = true
        syncStatus = .syncing
        defer { isSyncing = false }
        do {
            if profile.teamID == nil {
                // First connection of an inventory that was started offline.
                let response: API.TeamResponse = try await API.call([
                    "action": "create_team", "deviceId": profile.deviceID, "secret": profile.secret,
                    "name": me.name, "teamName": profile.teamName,
                ])
                apply(team: response.team, me: response.me, members: response.members)
                data.markAllDirty()
                saveNow()
            }
            var rounds = 0
            while rounds < 40 {
                rounds += 1
                let pending = data.pendingRecords()
                var body = credentials
                body["action"] = "sync"
                body["cursor"] = data.cursor
                let sentName = profile.nameChanged == true ? profile.name : nil
                if let sentName { body["name"] = sentName }
                body["push"] = pending.map { r -> [String: Any] in
                    ["kind": r.kind, "id": r.id, "payload": r.payload, "updatedAt": r.updatedAt, "deleted": r.deleted]
                }
                let response: API.SyncResponse = try await API.call(body)
                if sentName != nil, sentName == profile.name { profile.nameChanged = nil }
                data.markPushed(pending)
                data.merge(response.records)
                data.cursor = max(data.cursor, response.cursor)
                apply(team: response.team, me: response.me, members: response.members)
                if !response.hasMore && data.pendingRecords(limit: 1).isEmpty { break }
                if pending.isEmpty && response.records.isEmpty { break }
            }
            profile.lastSync = Date()
            syncStatus = .idle
            saveNow()
            refreshNotifications()
            await uploadPendingPhotos()
        } catch let failure as API.Failure {
            if failure.code == "removed" || failure.code == "unauthorized" {
                // Keep the local copy but stop syncing with the team.
                profile.teamID = nil
                profile.memberID = nil
                profile.teamCode = ""
                profile.syncEnabled = false
                profile.role = .owner
                members = []
                syncStatus = .idle
                banner = failure.code == "removed"
                    ? "You were removed from this inventory. Your copy stays on this device."
                    : "This device is no longer recognised by the shared inventory."
                saveNow()
            } else {
                syncStatus = .failed("Sync failed · \(failure.message)")
            }
        } catch {
            syncStatus = .offline
        }
    }

    /// Keeps a request open with the server and syncs the moment another device
    /// writes, so changes appear within a second or two. Runs for the app's lifetime.
    func runLiveUpdates() async {
        while !Task.isCancelled {
            guard isForeground, isConnected, profile.syncEnabled else {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            var body = credentials
            body["action"] = "wait"
            body["cursor"] = data.cursor
            do {
                let before = data.cursor
                let response: API.WaitResponse = try await API.call(body, timeout: 45)
                if response.changed {
                    await sync()
                    // If the pull did not get through, back off instead of asking again at once.
                    if data.cursor == before { try? await Task.sleep(nanoseconds: 3_000_000_000) }
                }
            } catch {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    // MARK: Linking devices

    static var deviceLabel: String {
        #if targetEnvironment(macCatalyst)
        return "Mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// On a new device: asks the server for a link code to show as a QR.
    func startPairing() async throws -> PairingOffer {
        let label = Self.deviceLabel
        let response: API.PairStart = try await API.call([
            "action": "pair_start", "deviceId": profile.deviceID, "secret": profile.secret, "deviceName": label,
        ])
        return PairingOffer(id: response.pairingId, token: response.token,
                            expires: Date().addingTimeInterval(response.expiresIn), deviceName: label)
    }

    enum PairingState { case pending, expired, linked }

    /// On a new device: checks whether the code was scanned. When it was, this
    /// device opens the same inventory as the same person.
    func checkPairing(_ offer: PairingOffer) async throws -> PairingState {
        let response: API.PairStatus = try await API.call([
            "action": "pair_status", "pairingId": offer.id, "deviceId": profile.deviceID, "secret": profile.secret,
        ])
        guard response.status == "linked", let team = response.team, let info = response.me else {
            return response.status == "pending" ? .pending : .expired
        }
        profile.name = info.name
        profile.nameChanged = nil
        profile.syncEnabled = true
        profile.onboarded = true
        data = InventoryData()
        apply(team: team, me: info, members: response.members ?? [])
        saveNow()
        Notifier.shared.requestPermission()
        await sync()
        return .linked
    }

    /// On a signed-in device: links the device whose code was scanned. It signs
    /// in as the same person with the same role. Returns that device's name.
    func approvePairing(id: String, token: String) async throws -> String {
        var body = credentials
        body["action"] = "pair_approve"
        body["pairingId"] = id
        body["token"] = token
        let response: API.PairApproved = try await API.call(body)
        return response.deviceName
    }

    // MARK: Photos

    func addPhoto(_ image: UIImage) -> String? {
        guard let id = PhotoStore.shared.save(image) else { return nil }
        profile.pendingUploads.append(id)
        scheduleSave()
        return id
    }

    private func uploadPendingPhotos() async {
        guard isConnected else { return }
        for id in profile.pendingUploads {
            guard let jpeg = PhotoStore.shared.data(for: id) else {
                profile.pendingUploads.removeAll { $0 == id }
                continue
            }
            do {
                var body = credentials
                body["action"] = "photo_upload"
                body["photoId"] = id
                let target: API.URLResponseBody = try await API.call(body)
                guard let url = URL(string: target.url) else { continue }
                try await API.upload(jpeg, to: url)
                profile.pendingUploads.removeAll { $0 == id }
            } catch {
                break
            }
        }
        saveNow()
    }

    /// Fetches a teammate's photo the first time it is needed on this device.
    func fetchPhotoIfNeeded(_ id: String) {
        guard isConnected, !PhotoStore.shared.exists(id), !downloading.contains(id) else { return }
        downloading.insert(id)
        Task {
            defer { downloading.remove(id) }
            var body = credentials
            body["action"] = "photo_download"
            body["photoId"] = id
            guard let source: API.URLResponseBody = try? await API.call(body), let url = URL(string: source.url),
                  let jpeg = try? await API.download(url) else { return }
            PhotoStore.shared.store(jpeg, id: id)
            photoRevision += 1
        }
    }

    // MARK: Team

    private func teamCall(_ extra: [String: Any]) async -> Bool {
        var body = credentials
        for (k, v) in extra { body[k] = v }
        do {
            let response: API.TeamResponse = try await API.call(body)
            apply(team: response.team, me: response.me, members: response.members)
            saveNow()
            return true
        } catch {
            banner = error.localizedDescription
            return false
        }
    }

    func setRole(_ role: Role, for member: Member) async {
        if await teamCall(["action": "set_role", "memberId": member.id, "role": role.rawValue]) {
            update { $0.log("Changed \(member.name)’s role to \(role.title)", by: me) }
        }
    }

    func remove(_ member: Member) async {
        if await teamCall(["action": "remove_member", "memberId": member.id]) {
            update { $0.log("Removed \(member.name) from the inventory", by: me) }
        }
    }

    func renameInventory(_ name: String) async {
        profile.teamName = name
        if isConnected { _ = await teamCall(["action": "update_team", "teamName": name]) } else { saveNow() }
    }

    func regenerateJoinCode() async {
        _ = await teamCall(["action": "update_team", "newCode": true])
    }

    /// Leaves the shared inventory; the local copy stays on the device, unsynced.
    func leaveInventory() async -> Bool {
        var body = credentials
        body["action"] = "leave"
        do {
            let _: API.LeftResponse = try await API.call(body)
            profile.teamID = nil
            profile.memberID = nil
            profile.teamCode = ""
            profile.syncEnabled = false
            profile.role = .owner
            members = []
            data.cursor = 0
            saveNow()
            return true
        } catch {
            banner = error.localizedDescription
            return false
        }
    }

    func enableSync() {
        profile.syncEnabled = true
        saveNow()
        scheduleSync(after: 0.1)
    }

    /// Erases this device's copy and returns to the welcome screen.
    func resetDevice() {
        data = InventoryData()
        members = []
        let fresh = Profile()
        profile = fresh
        syncStatus = .idle
        saveNow()
    }
}
