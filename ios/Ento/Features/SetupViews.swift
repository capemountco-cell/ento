import SwiftUI
import EntoCore

// MARK: - Tags

struct TagDraft: Identifiable {
    var tag: Tag
    var isNew: Bool
    var id: String { tag.id }
}

struct TagsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: TagDraft?

    var body: some View {
        let tags = store.data.all(Tag.self).sorted { $0.name.lowercased() < $1.name.lowercased() }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Tags", subtitle: "Flexible labels for organising and filtering")
                    .padding(.bottom, 8)
                if tags.isEmpty {
                    EmptyState(symbol: "tag", title: "No Tags Yet", message: "Add labels like Coffee, Spirits or Perishable.",
                               actionTitle: store.can.canEdit ? "New Tag" : nil) { editing = TagDraft(tag: Tag(name: ""), isNew: true) }
                }
                ForEach(tags) { tag in
                    Button { if store.can.canEdit { editing = TagDraft(tag: tag, isNew: false) } } label: {
                        HStack(spacing: 12) {
                            Circle().fill(Color(hex: tag.colorHex)).frame(width: 14, height: 14)
                            Text(tag.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                            Spacer()
                            Text("\(store.data.all(Item.self).filter { $0.tagIDs.contains(tag.id) }.count)")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 24)
                        .card()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.can.canEdit {
                    Button { editing = TagDraft(tag: Tag(name: ""), isNew: true) } label: { Image(systemName: "plus") }.accessibilityLabel("New tag")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { TagEditor(draft: $0).tint(.brandBlue) }
    }
}

struct TagEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: TagDraft

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Tag name", text: $draft.tag.name) }
                Section("Colour") { ColorChoiceRow(selection: $draft.tag.colorHex) }
                if !draft.isNew {
                    Section {
                        Button("Delete Tag", role: .destructive) {
                            store.update { $0.remove(Tag.self, id: draft.tag.id) }
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(draft.isNew ? "New Tag" : "Edit Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var tag = draft.tag
                        tag.name = tag.name.trimmingCharacters(in: .whitespaces)
                        store.update { $0.save(tag) }
                        dismiss()
                    }
                    .disabled(draft.tag.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Custom fields

struct FieldDraft: Identifiable {
    var field: CustomField
    var isNew: Bool
    var id: String { field.id }
}

struct CustomFieldsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: FieldDraft?

    var body: some View {
        let fields = store.data.all(CustomField.self).sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "Custom Fields", subtitle: "System Wide")
                    .padding(.bottom, 12)
                Text("Define specific data points like serial number or condition to track what matters for each item. Fields for a single item are added when editing that item.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.bottom, 14)
                if !store.can.canConfigure {
                    Text("Only owners and admins can change system-wide fields.")
                        .font(.footnote).foregroundStyle(Color.warning).padding(.bottom, 10)
                }
                VStack(spacing: 0) {
                    builtIn("Brand", .text); builtIn("Price", .amount); builtIn("Cost", .amount)
                    builtIn("SKU", .barcode); builtIn("UPC / GTIN", .barcode); builtIn("Serial #", .barcode); builtIn("Description", .notes)
                    ForEach(fields) { field in
                        Button { if store.can.canConfigure { editing = FieldDraft(field: field, isNew: false) } } label: {
                            row(field.name, field.type, custom: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.can.canConfigure {
                    Button {
                        editing = FieldDraft(field: CustomField(name: "", type: .text, sortIndex: fields.count), isNew: true)
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New custom field")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { FieldEditor(draft: $0).tint(.brandBlue) }
    }

    private func builtIn(_ name: String, _ type: FieldType) -> some View { row(name, type, custom: false) }

    private func row(_ name: String, _ type: FieldType, custom: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                IconTile(symbol: type.symbol, color: type.color, size: 26)
                Text(name).font(.body.weight(.medium)).foregroundStyle(.primary)
                Spacer()
                Text(type.title)
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.fieldFill, in: Capsule())
                Image(systemName: custom ? "ellipsis" : "lock.fill").font(.footnote).foregroundStyle(.tertiary).frame(width: 20)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            Divider().padding(.leading, 40)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(type.title)\(custom ? "" : ", built in")")
    }
}

struct FieldEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: FieldDraft
    @State private var newOption = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Field name", text: $draft.field.name)
                    Picker("Type", selection: $draft.field.type) {
                        ForEach(FieldType.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }
                if draft.field.type == .list {
                    Section("Choices") {
                        ForEach(draft.field.options, id: \.self) { Text($0) }
                            .onDelete { draft.field.options.remove(atOffsets: $0) }
                            .onMove { draft.field.options.move(fromOffsets: $0, toOffset: $1) }
                        HStack {
                            TextField("Add a choice", text: $newOption)
                            Button("Add") {
                                let option = newOption.trimmingCharacters(in: .whitespaces)
                                if !draft.field.options.contains(option) { draft.field.options.append(option) }
                                newOption = ""
                            }
                            .disabled(newOption.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
                if !draft.isNew {
                    Section {
                        Button("Delete Field", role: .destructive) {
                            store.update { $0.remove(CustomField.self, id: draft.field.id) }
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    } footer: { Text("Values already entered on items are kept but hidden.") }
                }
            }
            .navigationTitle(draft.isNew ? "New Field" : "Edit Field")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var field = draft.field
                        field.name = field.name.trimmingCharacters(in: .whitespaces)
                        let me = store.me
                        store.update {
                            $0.save(field)
                            $0.log("\(draft.isNew ? "Added" : "Edited") custom field “\(field.name)”", by: me)
                        }
                        dismiss()
                    }
                    .disabled(draft.field.name.trimmingCharacters(in: .whitespaces).isEmpty
                              || (draft.field.type == .list && draft.field.options.isEmpty))
                }
            }
        }
    }
}

// MARK: - Team

struct TeamView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: Member?
    @State private var busy = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Members", subtitle: store.profile.teamName)
                    .padding(.bottom, 8)

                if !store.isConnected {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(store.profile.syncEnabled ? "Waiting to connect" : "This inventory is only on this device")
                            .font(.headline)
                        Text(store.profile.syncEnabled
                             ? "Ento will create your shared inventory as soon as it reaches the internet. Then you can invite teammates with a code."
                             : "Turn on sync to back it up and invite teammates.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button(store.profile.syncEnabled ? "Try Now" : "Turn On Sync") {
                            if store.profile.syncEnabled { Task { await store.sync() } } else { store.enableSync() }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    .card(padding: 16)
                } else if store.can.canManageTeam && !store.profile.teamCode.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Invite Code").font(.footnote).foregroundStyle(.secondary)
                        HStack {
                            Text(store.profile.teamCode)
                                .font(.system(size: 30, weight: .bold, design: .monospaced))
                                .kerning(4)
                                .textSelection(.enabled)
                            Spacer()
                            ShareLink(item: "Join “\(store.profile.teamName)” on Ento with code \(store.profile.teamCode).") {
                                Image(systemName: "square.and.arrow.up").font(.title3).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Share invite code")
                        }
                        Text("New people join as Members. Change their role below.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Generate New Code") {
                            busy = true
                            Task { await store.regenerateJoinCode(); busy = false }
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .disabled(busy)
                    }
                    .card(padding: 16)
                }

                if store.isConnected { LinkDeviceCard() }

                ForEach(store.activeMembers) { member in
                    Button { if member.id != store.me.id && store.can.canManageTeam { selected = member } } label: {
                        HStack(spacing: 14) {
                            Text(initials(member.name))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color(hex: Palette.choices[abs(member.id.hashValue) % Palette.choices.count]), in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(member.name + (member.id == store.me.id ? " (You)" : "")).font(.body.weight(.medium)).foregroundStyle(.primary)
                                Text(member.role.title).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if member.id != store.me.id && store.can.canManageTeam {
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 54)
                }

                NavigationLink(value: Route.activity) {
                    HStack {
                        Label("Activity Log", systemImage: "list.bullet.rectangle").font(.body.weight(.medium)).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .card()
                }
                .buttonStyle(.plain)
                .padding(.top, 10)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Roles").font(.headline)
                    roleLine("Owner", "Full control, including owners and admins.")
                    roleLine("Admin", "Manages members, custom fields, templates and settings.")
                    roleLine("Member", "Adds and edits items and records stock movement.")
                    roleLine("Viewer", "Read-only access.")
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .refreshable { await store.sync() }
        .sheet(item: $selected) { MemberSheet(member: $0).tint(.brandBlue) }
    }

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2).compactMap(\.first)
        return parts.isEmpty ? "?" : String(parts).uppercased()
    }

    private func roleLine(_ role: String, _ text: String) -> some View {
        (Text(role + "  ").fontWeight(.semibold) + Text(text).foregroundStyle(.secondary)).font(.footnote)
    }
}

struct MemberSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var member: Member
    @State private var busy = false
    @State private var confirmRemove = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name", value: member.name)
                    LabeledContent("Joined", value: member.joinedAt.formatted(date: .abbreviated, time: .omitted))
                }
                Section("Role") {
                    ForEach(Role.allCases, id: \.self) { role in
                        Button {
                            busy = true
                            Task { await store.setRole(role, for: member); busy = false; dismiss() }
                        } label: {
                            HStack {
                                Text(role.title).foregroundStyle(.primary)
                                Spacer()
                                if role == member.role { Image(systemName: "checkmark").fontWeight(.semibold) }
                            }
                        }
                        .disabled(busy || role == member.role || !store.can.canChangeRole(of: member.role, to: role))
                    }
                }
                if store.can.canRemove(member.role) {
                    Section {
                        Button("Remove from Inventory", role: .destructive) { confirmRemove = true }
                            .frame(maxWidth: .infinity)
                            .disabled(busy)
                    }
                }
            }
            .navigationTitle(member.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Remove \(member.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    busy = true
                    Task { await store.remove(member); busy = false; dismiss() }
                }
            } message: { Text("They lose access on their next sync. Their past actions stay in the log.") }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Every logged action, newest first, optionally for one person.
struct ActivityView: View {
    @Environment(AppStore.self) private var store
    @State private var userID: String?

    var body: some View {
        let entries = store.data.all(ActivityEntry.self).filter { userID == nil || $0.userID == userID }.sorted { $0.date > $1.date }
        let people = Dictionary(store.data.all(ActivityEntry.self).map { ($0.userID, $0.userName) }, uniquingKeysWith: { first, _ in first })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "Activity", subtitle: userID.flatMap { people[$0] } ?? "Everyone’s actions")
                    .padding(.bottom, 12)
                if entries.isEmpty {
                    EmptyState(symbol: "list.bullet.rectangle", title: "No Activity Yet", message: "Edits, workflow completions and team changes are logged here. Stock movement is under Transactions.")
                }
                ForEach(entries.prefix(400)) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.action).font(.body)
                        Text("\(entry.userName) · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                    Divider()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Person", selection: $userID) {
                        Text("Everyone").tag(String?.none)
                        ForEach(people.sorted { $0.value < $1.value }, id: \.key) { Text($0.value).tag(String?.some($0.key)) }
                    }
                } label: { Image(systemName: userID == nil ? "person.2" : "person.fill") }
                .accessibilityLabel("Filter by person")
            }
        }
        .tint(.primary)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var name = ""
    @State private var inventoryName = ""
    @State private var company = ""
    @State private var confirmLeave = false
    @State private var confirmReset = false
    @State private var confirmSample = false

    private let currencies = ["USD", "EUR", "GBP", "CAD", "AUD", "JPY", "CHF", "MXN", "INR", "BRL", "ZAR", "NGN", "SEK", "NZD"]

    var body: some View {
        Form {
            Section("You") {
                LabeledContent("Name") {
                    TextField("Your name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { saveName() }
                }
                LabeledContent("Role", value: store.role.title)
            }
            Section {
                LabeledContent("Name") {
                    TextField("Inventory name", text: $inventoryName)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { saveInventoryName() }
                        .disabled(!store.can.canConfigure)
                }
                LabeledContent("Company") {
                    TextField("Shown on reports", text: $company)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { saveCompany() }
                        .disabled(!store.can.canConfigure)
                }
                Picker("Currency", selection: Binding(get: { store.currency }, set: { code in
                    var settings = store.data.settings
                    settings.currencyCode = code
                    store.update { $0.saveSettings(settings) }
                })) {
                    ForEach(currencies, id: \.self) { Text($0).tag($0) }
                }
                .disabled(!store.can.canConfigure)
            } header: { Text("Inventory") }
            Section {
                LabeledContent("Status", value: store.statusLine)
                if store.profile.syncEnabled {
                    Button("Sync Now") { Task { await store.sync() } }
                } else {
                    Button("Turn On Sync") { store.enableSync() }
                }
            } header: { Text("Sync") } footer: {
                Text("Changes are saved on this device first and sync when you’re online. Photos are stored in the cloud so teammates see them too.")
            }
            Section("Notifications") {
                Button("Allow Alert & Reminder Notifications") { Notifier.shared.requestPermission() }
                Button("Open System Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Section {
                if store.can.canEdit {
                    Button("Add Sample Inventory") { confirmSample = true }
                }
                if store.isConnected {
                    Button("Leave Shared Inventory", role: .destructive) { confirmLeave = true }
                }
                Button("Erase This Device’s Copy", role: .destructive) { confirmReset = true }
            } header: { Text("Data") }
            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            name = store.profile.name; inventoryName = store.profile.teamName; company = store.data.settings.companyName
        }
        .onDisappear { saveName(); saveInventoryName(); saveCompany() }
        .confirmationDialog("Add the sample coffee and bar inventory?", isPresented: $confirmSample, titleVisibility: .visible) {
            Button("Add Sample Items") {
                let sample = SampleData.make(actor: store.me)
                store.update { $0.merge(sample.pendingRecords(limit: 100_000)); $0.markAllDirty() }
            }
        } message: { Text("Adds 14 example items with folders, lists, tags and history alongside what you have.") }
        .confirmationDialog("Leave this shared inventory?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { Task { _ = await store.leaveInventory() } }
        } message: { Text("Your copy stays on this device but stops syncing.") }
        .confirmationDialog("Erase everything on this device?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Erase", role: .destructive) { store.resetDevice() }
        } message: { Text(store.isConnected ? "The shared inventory stays in the cloud; rejoin with its code." : "This inventory isn’t synced, so it will be lost for good.") }
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != store.profile.name else { return }
        store.profile.name = trimmed
        store.profile.nameChanged = true
        store.saveNow()
        store.scheduleSync(after: 0.2)
    }

    private func saveInventoryName() {
        let trimmed = inventoryName.trimmingCharacters(in: .whitespaces)
        guard store.can.canConfigure, !trimmed.isEmpty, trimmed != store.profile.teamName else { return }
        Task { await store.renameInventory(trimmed) }
    }

    private func saveCompany() {
        guard store.can.canConfigure, company != store.data.settings.companyName else { return }
        var settings = store.data.settings
        settings.companyName = company
        store.update { $0.saveSettings(settings) }
    }
}
