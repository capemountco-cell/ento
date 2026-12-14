import Foundation

/// The whole inventory as plain values. All business rules live here so they
/// can be unit-tested without UI, storage or network.
public struct InventoryData: Codable, Sendable {
    public var items: [String: Item] = [:]
    public var folders: [String: Folder] = [:]
    public var lists: [String: ItemList] = [:]
    public var tags: [String: Tag] = [:]
    public var fields: [String: CustomField] = [:]
    public var transactions: [String: StockTransaction] = [:]
    public var workflows: [String: Workflow] = [:]
    public var alerts: [String: QuantityAlert] = [:]
    public var reminders: [String: Reminder] = [:]
    public var activity: [String: ActivityEntry] = [:]
    public var templates: [String: LabelTemplate] = [:]
    public var settings = TeamSettings()

    /// Records changed locally and not yet pushed, as "kind:id".
    public var dirty: Set<String> = []
    /// Highest server sequence number already pulled.
    public var cursor: Int = 0

    /// itemID → folder key ("" is root level) → quantity. Derived from the ledger.
    public private(set) var stock: [String: [String: Double]] = [:]

    enum CodingKeys: String, CodingKey {
        case items, folders, lists, tags, fields, transactions, workflows, alerts, reminders, activity, templates
        case settings, dirty, cursor
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([String: Item].self, forKey: .items) ?? [:]
        folders = try c.decodeIfPresent([String: Folder].self, forKey: .folders) ?? [:]
        lists = try c.decodeIfPresent([String: ItemList].self, forKey: .lists) ?? [:]
        tags = try c.decodeIfPresent([String: Tag].self, forKey: .tags) ?? [:]
        fields = try c.decodeIfPresent([String: CustomField].self, forKey: .fields) ?? [:]
        transactions = try c.decodeIfPresent([String: StockTransaction].self, forKey: .transactions) ?? [:]
        workflows = try c.decodeIfPresent([String: Workflow].self, forKey: .workflows) ?? [:]
        alerts = try c.decodeIfPresent([String: QuantityAlert].self, forKey: .alerts) ?? [:]
        reminders = try c.decodeIfPresent([String: Reminder].self, forKey: .reminders) ?? [:]
        activity = try c.decodeIfPresent([String: ActivityEntry].self, forKey: .activity) ?? [:]
        templates = try c.decodeIfPresent([String: LabelTemplate].self, forKey: .templates) ?? [:]
        settings = try c.decodeIfPresent(TeamSettings.self, forKey: .settings) ?? TeamSettings()
        dirty = try c.decodeIfPresent(Set<String>.self, forKey: .dirty) ?? []
        cursor = try c.decodeIfPresent(Int.self, forKey: .cursor) ?? 0
        rebuildStock()
    }

    // MARK: Generic record access

    public func all<T: Syncable>(_ type: T.Type) -> [T] {
        self[keyPath: T.table].values.filter { !$0.deleted }
    }

    public func get<T: Syncable>(_ type: T.Type, _ id: String?) -> T? {
        guard let id, let v = self[keyPath: T.table][id], !v.deleted else { return nil }
        return v
    }

    public mutating func save<T: Syncable>(_ value: T, now: Date = Date()) {
        var v = value
        v.updatedAt = now
        self[keyPath: T.table][v.id] = v
        dirty.insert("\(T.kind):\(v.id)")
    }

    public mutating func remove<T: Syncable>(_ type: T.Type, id: String, now: Date = Date()) {
        guard var v = self[keyPath: T.table][id] else { return }
        v.deleted = true
        v.updatedAt = now
        self[keyPath: T.table][id] = v
        dirty.insert("\(T.kind):\(id)")
    }

    public mutating func saveSettings(_ s: TeamSettings, now: Date = Date()) {
        settings = s
        settings.updatedAt = now
        dirty.insert("settings:settings")
    }

    public mutating func log(_ action: String, by actor: Actor, now: Date = Date()) {
        save(ActivityEntry(date: now, userID: actor.id, userName: actor.name, action: action), now: now)
    }

    // MARK: Stock ledger

    public mutating func rebuildStock() {
        var s: [String: [String: Double]] = [:]
        for t in transactions.values where !t.deleted {
            for d in t.deltas { s[t.itemID, default: [:]][d.folder, default: 0] += d.delta }
        }
        stock = s
    }

    /// Appends a transaction to the ledger. Transactions are never edited.
    public mutating func post(_ t: StockTransaction, now: Date = Date()) {
        guard transactions[t.id] == nil else { return }
        save(t, now: now)
        for d in t.deltas { stock[t.itemID, default: [:]][d.folder, default: 0] += d.delta }
    }

    public func quantity(of itemID: String) -> Double {
        (stock[itemID] ?? [:]).values.reduce(0, +)
    }

    public func quantity(of itemID: String, in folderID: String?) -> Double {
        stock[itemID]?[folderID ?? ""] ?? 0
    }

    public struct Location: Identifiable, Hashable, Sendable {
        public var folderID: String?
        public var name: String
        public var quantity: Double
        public var id: String { folderID ?? "" }
    }

    /// Every place an item sits: folders it was added to, plus anywhere holding stock.
    public func locations(of item: Item) -> [Location] {
        var keys = Set(item.folderIDs.filter { folders[$0]?.deleted == false })
        for (k, q) in stock[item.id] ?? [:] where q != 0 {
            if k.isEmpty || folders[k]?.deleted == false { keys.insert(k) } else { keys.insert("") }
        }
        var result: [Location] = []
        for k in keys {
            if k.isEmpty {
                // Root level also absorbs stock left in folders that were since deleted.
                let orphaned = (stock[item.id] ?? [:]).filter { !$0.key.isEmpty && folders[$0.key]?.deleted != false }
                let q = quantity(of: item.id, in: nil) + orphaned.values.reduce(0, +)
                result.append(Location(folderID: nil, name: "Root Level", quantity: q))
            } else {
                result.append(Location(folderID: k, name: folders[k]?.name ?? "Folder", quantity: quantity(of: item.id, in: k)))
            }
        }
        return result.sorted { ($0.folderID == nil ? "" : $0.name) < ($1.folderID == nil ? "" : $1.name) }
    }

    // MARK: Recording movement

    public enum StockError: Error, Equatable, Sendable {
        case invalidQuantity
        case insufficientStock(available: Double)
        case sameLocation
        case unknownItem
    }

    @discardableResult
    public mutating func stockIn(itemID: String, quantity: Double, to folderID: String?, reason: String = "",
                                 note: String = "", actor: Actor, workflowID: String? = nil,
                                 now: Date = Date()) throws -> StockTransaction {
        guard items[itemID] != nil else { throw StockError.unknownItem }
        guard quantity > 0, quantity.isFinite else { throw StockError.invalidQuantity }
        let t = StockTransaction(type: .stockIn, itemID: itemID, quantity: quantity, toFolderID: folderID, date: now,
                                 userID: actor.id, userName: actor.name, reason: reason, note: note,
                                 workflowID: workflowID)
        post(t, now: now)
        return t
    }

    @discardableResult
    public mutating func stockOut(itemID: String, quantity: Double, from folderID: String?, reason: String = "",
                                  note: String = "", actor: Actor, workflowID: String? = nil,
                                  now: Date = Date()) throws -> StockTransaction {
        guard items[itemID] != nil else { throw StockError.unknownItem }
        guard quantity > 0, quantity.isFinite else { throw StockError.invalidQuantity }
        let available = self.quantity(of: itemID, in: folderID)
        guard quantity <= available else { throw StockError.insufficientStock(available: available) }
        let t = StockTransaction(type: .stockOut, itemID: itemID, quantity: quantity, fromFolderID: folderID,
                                 date: now, userID: actor.id, userName: actor.name, reason: reason, note: note,
                                 workflowID: workflowID)
        post(t, now: now)
        return t
    }

    @discardableResult
    public mutating func move(itemID: String, quantity: Double, from: String?, to: String?, reason: String = "",
                              note: String = "", actor: Actor, workflowID: String? = nil,
                              now: Date = Date()) throws -> StockTransaction {
        guard items[itemID] != nil else { throw StockError.unknownItem }
        guard quantity > 0, quantity.isFinite else { throw StockError.invalidQuantity }
        guard from != to else { throw StockError.sameLocation }
        let available = self.quantity(of: itemID, in: from)
        guard quantity <= available else { throw StockError.insufficientStock(available: available) }
        let t = StockTransaction(type: .move, itemID: itemID, quantity: quantity, fromFolderID: from, toFolderID: to,
                                 date: now, userID: actor.id, userName: actor.name, reason: reason, note: note,
                                 workflowID: workflowID)
        post(t, now: now)
        return t
    }

    /// Sets the quantity at a location to `newQuantity`, recording the difference.
    @discardableResult
    public mutating func adjust(itemID: String, to newQuantity: Double, in folderID: String?, reason: String = "",
                                note: String = "", actor: Actor, now: Date = Date()) throws -> StockTransaction? {
        guard items[itemID] != nil else { throw StockError.unknownItem }
        guard newQuantity >= 0, newQuantity.isFinite else { throw StockError.invalidQuantity }
        let delta = newQuantity - quantity(of: itemID, in: folderID)
        guard delta != 0 else { return nil }
        let t = StockTransaction(type: .adjustment, itemID: itemID, quantity: delta, toFolderID: folderID, date: now,
                                 userID: actor.id, userName: actor.name, reason: reason, note: note)
        post(t, now: now)
        return t
    }

    /// Records a physical count. A transaction is written even when the count
    /// matches, so the count itself is on the record.
    @discardableResult
    public mutating func count(itemID: String, counted: Double, in folderID: String?, reason: String = "",
                               note: String = "", actor: Actor, workflowID: String? = nil,
                               now: Date = Date()) throws -> StockTransaction {
        guard items[itemID] != nil else { throw StockError.unknownItem }
        guard counted >= 0, counted.isFinite else { throw StockError.invalidQuantity }
        let delta = counted - quantity(of: itemID, in: folderID)
        let t = StockTransaction(type: .stockCount, itemID: itemID, quantity: delta, toFolderID: folderID,
                                 counted: counted, date: now, userID: actor.id, userName: actor.name, reason: reason,
                                 note: note, workflowID: workflowID)
        post(t, now: now)
        return t
    }

    // MARK: Items

    /// Creates an item and, when given, its opening stock as a Stock In transaction.
    @discardableResult
    public mutating func addItem(_ item: Item, initialQuantity: Double = 0, in folderID: String? = nil, actor: Actor,
                                 now: Date = Date()) -> Item {
        var item = item
        item.createdAt = now
        if let folderID, !item.folderIDs.contains(folderID) { item.folderIDs.append(folderID) }
        save(item, now: now)
        log("Added item “\(item.name)”", by: actor, now: now)
        if initialQuantity > 0 {
            _ = try? stockIn(itemID: item.id, quantity: initialQuantity, to: folderID, reason: "Opening stock",
                             actor: actor, now: now)
        }
        return item
    }

    public mutating func deleteItem(_ id: String, actor: Actor, now: Date = Date()) {
        guard let item = items[id] else { return }
        remove(Item.self, id: id, now: now)
        for var list in all(ItemList.self) where list.itemIDs.contains(id) {
            list.itemIDs.removeAll { $0 == id }
            save(list, now: now)
        }
        for a in all(QuantityAlert.self) where a.itemID == id { remove(QuantityAlert.self, id: a.id, now: now) }
        for r in all(Reminder.self) where r.itemID == id { remove(Reminder.self, id: r.id, now: now) }
        log("Deleted item “\(item.name)”", by: actor, now: now)
    }

    public func item(withCode code: String) -> Item? {
        let needle = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        // Cameras report UPC-A as EAN-13 with a leading zero; treat both spellings as one code.
        var needles: Set<String> = [needle]
        if needle.allSatisfy(\.isNumber) {
            if needle.count == 13, needle.hasPrefix("0") { needles.insert(String(needle.dropFirst())) }
            if needle.count == 12 { needles.insert("0" + needle) }
        }
        return all(Item.self).first { item in
            [item.code, item.upc, item.sku, item.serial].contains { needles.contains($0.lowercased()) }
                || item.itemFields.contains { $0.type == .barcode && needles.contains($0.value.lowercased()) }
                || fields.values.contains { f in
                    f.type == .barcode && !f.deleted && item.fieldValues[f.id].map { needles.contains($0.lowercased()) } == true
                }
        }
    }

    /// When an inventory that was started offline is connected, the server issues
    /// the member id; records created under the temporary id are re-attributed.
    public mutating func reassignCreator(from oldID: String, to newID: String, now: Date = Date()) {
        guard oldID != newID else { return }
        for var a in all(QuantityAlert.self) where a.createdBy == oldID { a.createdBy = newID; save(a, now: now) }
        for var r in all(Reminder.self) where r.createdBy == oldID { r.createdBy = newID; save(r, now: now) }
        for var w in all(Workflow.self) where w.createdBy == oldID { w.createdBy = newID; save(w, now: now) }
        for var t in transactions.values where t.userID == oldID {
            t.userID = newID
            transactions[t.id] = t
            dirty.insert("\(StockTransaction.kind):\(t.id)")
        }
        for var e in activity.values where e.userID == oldID {
            e.userID = newID
            activity[e.id] = e
            dirty.insert("\(ActivityEntry.kind):\(e.id)")
        }
    }

    // MARK: Folder and list trees

    public func children(ofFolder parentID: String?) -> [Folder] {
        all(Folder.self).filter { $0.parentID == parentID || (parentID == nil && $0.parentID != nil && get(Folder.self, $0.parentID) == nil) }
            .sorted { ($0.sortIndex, $0.name.lowercased()) < ($1.sortIndex, $1.name.lowercased()) }
    }

    public func children(ofList parentID: String?) -> [ItemList] {
        all(ItemList.self).filter { $0.parentID == parentID || (parentID == nil && $0.parentID != nil && get(ItemList.self, $0.parentID) == nil) }
            .sorted { ($0.sortIndex, $0.name.lowercased()) < ($1.sortIndex, $1.name.lowercased()) }
    }

    public struct TreeRow<T: Hashable & Sendable>: Identifiable, Hashable, Sendable {
        public var value: T
        public var depth: Int
        public var id: String
    }

    /// Folders flattened depth-first for an indented outline.
    public func folderTree() -> [TreeRow<Folder>] {
        var rows: [TreeRow<Folder>] = []
        func walk(_ parent: String?, _ depth: Int) {
            guard depth < 32 else { return }
            for f in children(ofFolder: parent) {
                rows.append(TreeRow(value: f, depth: depth, id: f.id))
                walk(f.id, depth + 1)
            }
        }
        walk(nil, 0)
        return rows
    }

    public func listTree() -> [TreeRow<ItemList>] {
        var rows: [TreeRow<ItemList>] = []
        func walk(_ parent: String?, _ depth: Int) {
            guard depth < 32 else { return }
            for l in children(ofList: parent) {
                rows.append(TreeRow(value: l, depth: depth, id: l.id))
                walk(l.id, depth + 1)
            }
        }
        walk(nil, 0)
        return rows
    }

    /// The folder and everything nested inside it.
    public func descendants(ofFolder id: String) -> Set<String> {
        var result: Set<String> = [id]
        var queue = [id]
        while let next = queue.popLast() {
            for f in all(Folder.self) where f.parentID == next && !result.contains(f.id) {
                result.insert(f.id); queue.append(f.id)
            }
        }
        return result
    }

    public func descendants(ofList id: String) -> Set<String> {
        var result: Set<String> = [id]
        var queue = [id]
        while let next = queue.popLast() {
            for l in all(ItemList.self) where l.parentID == next && !result.contains(l.id) {
                result.insert(l.id); queue.append(l.id)
            }
        }
        return result
    }

    /// "Warehouse › Zone A › Bin A1"
    public func path(ofFolder id: String?) -> String {
        guard let id, var f = get(Folder.self, id) else { return "Root Level" }
        var names = [f.name]
        var guardCount = 0
        while let p = get(Folder.self, f.parentID), guardCount < 32 {
            names.insert(p.name, at: 0); f = p; guardCount += 1
        }
        return names.joined(separator: " › ")
    }

    /// Moving a folder under itself or its own descendants would detach the subtree.
    public func canMove(folder id: String, under newParent: String?) -> Bool {
        guard let newParent else { return true }
        return !descendants(ofFolder: id).contains(newParent)
    }

    public func canMove(list id: String, under newParent: String?) -> Bool {
        guard let newParent else { return true }
        return !descendants(ofList: id).contains(newParent)
    }

    public struct Summary: Hashable, Sendable {
        public var itemCount = 0
        public var units = 0.0
        public var value = 0.0
    }

    /// Items directly in a folder (members or holding stock there).
    public func items(inFolder folderID: String?) -> [Item] {
        all(Item.self).filter { item in
            if let folderID {
                return item.folderIDs.contains(folderID) || quantity(of: item.id, in: folderID) != 0
            }
            let hasFolder = item.folderIDs.contains { get(Folder.self, $0) != nil }
            return quantity(of: item.id, in: nil) != 0 || !hasFolder
        }
    }

    public func summary(ofFolder folderID: String?, recursive: Bool = true) -> Summary {
        var s = Summary()
        let ids: Set<String?> = folderID.map { id in Set((recursive ? descendants(ofFolder: id) : [id]).map(Optional.some)) } ?? [nil]
        var seen = Set<String>()
        for id in ids {
            for item in items(inFolder: id) {
                let q = quantity(of: item.id, in: id)
                s.units += q
                s.value += q * (item.price ?? item.cost ?? 0)
                if seen.insert(item.id).inserted { s.itemCount += 1 }
            }
        }
        return s
    }

    public func items(inList listID: String, recursive: Bool = false) -> [Item] {
        let ids = recursive ? descendants(ofList: listID) : [listID]
        var seen = Set<String>()
        var result: [Item] = []
        for id in ids.sorted() {
            for itemID in get(ItemList.self, id)?.itemIDs ?? [] where seen.insert(itemID).inserted {
                if let item = get(Item.self, itemID) { result.append(item) }
            }
        }
        return result
    }

    public func summary(ofList listID: String) -> Summary {
        var s = Summary()
        for item in items(inList: listID, recursive: true) {
            let q = quantity(of: item.id)
            s.itemCount += 1; s.units += q; s.value += q * (item.price ?? item.cost ?? 0)
        }
        return s
    }

    public mutating func deleteFolder(_ id: String, actor: Actor, now: Date = Date()) {
        guard let folder = folders[id] else { return }
        let ids = descendants(ofFolder: id)
        // Stock inside deleted folders falls back to the root level so nothing is lost.
        for item in all(Item.self) {
            for fid in ids {
                let q = quantity(of: item.id, in: fid)
                if q > 0 {
                    _ = try? move(itemID: item.id, quantity: q, from: fid, to: nil, reason: "Folder deleted",
                                  actor: actor, now: now)
                }
            }
            if item.folderIDs.contains(where: ids.contains) {
                var copy = item
                copy.folderIDs.removeAll(where: ids.contains)
                save(copy, now: now)
            }
        }
        for fid in ids { remove(Folder.self, id: fid, now: now) }
        log("Deleted folder “\(folder.name)”", by: actor, now: now)
    }

    public mutating func deleteList(_ id: String, actor: Actor, now: Date = Date()) {
        guard let list = lists[id] else { return }
        for lid in descendants(ofList: id) { remove(ItemList.self, id: lid, now: now) }
        log("Deleted list “\(list.name)”", by: actor, now: now)
    }
}
