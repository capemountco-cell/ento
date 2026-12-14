import SwiftUI
import EntoCore

struct AlertsView: View {
    @Environment(AppStore.self) private var store
    @State private var editingReminder: ReminderDraft?
    @State private var alertItem: Item?
    @State private var showItemPicker = false

    var body: some View {
        let triggered = store.triggeredAlerts
        let due = store.dueReminders
        let rules = store.data.all(QuantityAlert.self).sorted { (store.data.items[$0.itemID]?.name ?? "") < (store.data.items[$1.itemID]?.name ?? "") }
        let upcoming = store.data.all(Reminder.self).filter { !$0.done }.sorted { $0.dueDate < $1.dueDate }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Alerts", subtitle: triggered.isEmpty && due.isEmpty ? "Nothing needs attention" : "\(triggered.count + due.count) need attention")
                    .padding(.bottom, 8)

                if !triggered.isEmpty || !due.isEmpty {
                    SectionLabel(text: "Needs Attention")
                    ForEach(triggered) { alert in
                        NavigationLink(value: Route.item(alert.item.id)) {
                            AttentionRow(symbol: "bell.fill", color: alert.alert.condition == .outOfStock ? .negative : .warning,
                                         title: alert.message, subtitle: alert.alert.condition.title)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(due) { ReminderRow(reminder: $0) { editingReminder = ReminderDraft(reminder: $0) } }
                }

                HStack {
                    SectionLabel(text: "Quantity Alerts")
                    if store.can.canEdit {
                        Button { showItemPicker = true } label: { Image(systemName: "plus.circle.fill").font(.title3).frame(width: 44, height: 44) }
                            .accessibilityLabel("New quantity alert")
                    }
                }
                .padding(.top, 10)
                if rules.isEmpty {
                    Text("Get notified when an item runs low. Add one here or from any item.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    if let item = store.data.get(Item.self, rule.itemID) {
                        Button { alertItem = item } label: {
                            HStack(spacing: 12) {
                                ItemThumbnail(item: item, size: 44, cornerRadius: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                    Text("\(rule.condition.title)\(rule.condition == .atOrBelowMin ? " \(Fmt.number(rule.threshold ?? item.minLevel ?? 0))" : "") · to \(rule.recipients.summary)")
                                        .font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                Spacer()
                                if store.data.isTriggered(rule) { Image(systemName: "bell.badge.fill").foregroundStyle(Color.negative) }
                            }
                            .card(padding: 12)
                        }
                        .buttonStyle(.plain)
                        .disabled(!store.can.canEdit)
                    }
                }

                HStack {
                    SectionLabel(text: "Reminders")
                    if store.can.canEdit {
                        Button { editingReminder = ReminderDraft(reminder: nil) } label: { Image(systemName: "plus.circle.fill").font(.title3).frame(width: 44, height: 44) }
                            .accessibilityLabel("New reminder")
                    }
                }
                .padding(.top, 10)
                if upcoming.isEmpty {
                    Text("Date reminders for restocks, expirations and follow-ups.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(upcoming) { ReminderRow(reminder: $0) { editingReminder = ReminderDraft(reminder: $0) } }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .sheet(item: $editingReminder) { ReminderEditor(reminder: $0.reminder, itemID: nil).tint(.brandBlue) }
        .sheet(item: $alertItem) { QuantityAlertSheet(item: $0).tint(.brandBlue) }
        .sheet(isPresented: $showItemPicker) {
            SingleItemPicker { item in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { alertItem = item }
            }
            .tint(.brandBlue)
        }
    }
}

struct ReminderDraft: Identifiable {
    var reminder: Reminder?
    var id: String { reminder?.id ?? "new" }
}

struct ReminderRow: View {
    @Environment(AppStore.self) private var store
    var reminder: Reminder
    var onEdit: ((Reminder) -> Void)?

    var body: some View {
        let overdue = reminder.dueDate <= Date() && !reminder.done
        HStack(spacing: 12) {
            Button {
                var copy = reminder; copy.done.toggle()
                store.update { $0.save(copy) }
            } label: {
                Image(systemName: reminder.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(reminder.done ? Color.positive : Color(uiColor: .tertiaryLabel))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!store.can.canEdit)
            .accessibilityLabel(reminder.done ? "Mark not done" : "Mark done")
            VStack(alignment: .leading, spacing: 2) {
                Text(reminder.title).font(.body.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Text([reminder.kind.title, store.data.items[reminder.itemID ?? ""]?.name].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                Text(reminder.dueDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote.weight(.medium)).foregroundStyle(overdue ? Color.negative : Color.brandBlue)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 8)
        .contentShape(Rectangle())
        .onTapGesture { if store.can.canEdit { onEdit?(reminder) } }
    }
}

/// Chips for choosing who receives an alert or reminder.
struct RecipientsEditor: View {
    @Environment(AppStore.self) private var store
    @Binding var recipients: Recipients

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 8) {
                chip("Self", on: recipients.includeSelf) { recipients.includeSelf.toggle() }
                chip("Owners", on: recipients.owners) { recipients.owners.toggle() }
                chip("Admins", on: recipients.admins) { recipients.admins.toggle() }
                chip("Members", on: recipients.members) { recipients.members.toggle() }
                chip("Viewers", on: recipients.role == .viewer) { recipients.role = recipients.role == .viewer ? nil : .viewer }
            }
            HStack { line; Text("OR").font(.caption.weight(.semibold)).foregroundStyle(.secondary); line }
            Menu {
                ForEach(store.activeMembers) { member in
                    Button {
                        if let i = recipients.memberIDs.firstIndex(of: member.id) { recipients.memberIDs.remove(at: i) }
                        else { recipients.memberIDs.append(member.id) }
                    } label: {
                        if recipients.memberIDs.contains(member.id) { Label(member.name, systemImage: "checkmark") } else { Text(member.name) }
                    }
                }
            } label: {
                HStack {
                    Text(recipients.memberIDs.isEmpty ? "Select people manually"
                         : recipients.memberIDs.map(store.memberName).joined(separator: ", "))
                        .foregroundStyle(.primary).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
        }
    }

    private var line: some View { Rectangle().fill(Color(uiColor: .separator)).frame(height: 1) }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(on ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(on ? Color(hex: "3F4A5A") : Color.fieldFill, in: Capsule())
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "Set Quantity Alert" for one item.
struct QuantityAlertSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var item: Item

    @State private var condition = AlertCondition.atOrBelowMin
    @State private var threshold: Double?
    @State private var minLevel: Double?
    @State private var recipients = Recipients()
    @State private var existing: QuantityAlert?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Condition", selection: $condition) {
                        ForEach(AlertCondition.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if condition == .atOrBelowMin {
                        LabeledNumberField(label: "Min level", value: $threshold)
                    } else if condition != .outOfStock {
                        LabeledNumberField(label: "Item min level", placeholder: "Required", value: $minLevel)
                    }
                } header: { Text("Alert Me When Quantity Is") } footer: {
                    Text(explanation)
                }
                Section("Send Alert To") {
                    RecipientsEditor(recipients: $recipients)
                }
                if existing != nil {
                    Section {
                        Button("Remove Alert", role: .destructive) {
                            if let existing { store.update { $0.remove(QuantityAlert.self, id: existing.id) } }
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Set Quantity Alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!valid) }
            }
            .onAppear(perform: load)
        }
    }

    private var valid: Bool {
        switch condition {
        case .atOrBelowMin: return threshold != nil
        case .lowStock, .nearLowStock: return (minLevel ?? 0) > 0
        case .outOfStock: return true
        }
    }

    private var explanation: String {
        switch condition {
        case .lowStock: return "Fires when the quantity is at or below the item’s min level."
        case .nearLowStock: return "Fires a little early: within 25% above the item’s min level."
        case .outOfStock: return "Fires when nothing is left."
        case .atOrBelowMin: return "Fires at or below the level you enter here. Currently \(Fmt.units(store.data.quantity(of: item.id), unit: item.unit))."
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        minLevel = item.minLevel
        threshold = item.minLevel
        if let alert = store.data.all(QuantityAlert.self).first(where: { $0.itemID == item.id }) {
            existing = alert
            condition = alert.condition
            threshold = alert.threshold ?? item.minLevel
            recipients = alert.recipients
        }
    }

    private func save() {
        var alert = existing ?? QuantityAlert(itemID: item.id, condition: condition, createdBy: store.me.id)
        alert.condition = condition
        alert.threshold = condition == .atOrBelowMin ? threshold : nil
        alert.recipients = recipients
        let me = store.me
        store.update { data in
            data.save(alert)
            if condition != .atOrBelowMin, condition != .outOfStock, var copy = data.get(Item.self, item.id), copy.minLevel != minLevel {
                copy.minLevel = minLevel
                data.save(copy)
            }
            data.log("Set a \(condition.title.lowercased()) alert on “\(item.name)”", by: me)
        }
        Notifier.shared.requestPermission()
        dismiss()
    }
}

struct ReminderEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var reminder: Reminder?
    var itemID: String?

    @State private var title = ""
    @State private var kind = ReminderKind.restock
    @State private var due = Date().addingTimeInterval(86400)
    @State private var note = ""
    @State private var linkedItem: String?
    @State private var recipients = Recipients()
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(ReminderKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    DatePicker("Due", selection: $due)
                    Picker("Item", selection: $linkedItem) {
                        Text("None").tag(String?.none)
                        ForEach(store.data.items()) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .pickerStyle(.navigationLink)
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                }
                Section("Remind") { RecipientsEditor(recipients: $recipients) }
                if let reminder {
                    Section {
                        Button("Delete Reminder", role: .destructive) {
                            store.update { $0.remove(Reminder.self, id: reminder.id) }
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(reminder == nil ? "New Reminder" : "Edit Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                linkedItem = itemID
                if let reminder {
                    title = reminder.title; kind = reminder.kind; due = reminder.dueDate; note = reminder.note
                    linkedItem = reminder.itemID; recipients = reminder.recipients
                }
            }
        }
    }

    private func save() {
        var value = reminder ?? Reminder(title: "", kind: kind, dueDate: due, createdBy: store.me.id)
        value.title = title.trimmingCharacters(in: .whitespaces)
        value.kind = kind; value.dueDate = due; value.note = note; value.itemID = linkedItem; value.recipients = recipients
        store.update { $0.save(value) }
        Notifier.shared.requestPermission()
        dismiss()
    }
}

/// Pick exactly one item.
struct SingleItemPicker: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onPick: (Item) -> Void
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(store.data.items(search: search)) { item in
                Button {
                    dismiss()
                    onPick(item)
                } label: {
                    HStack(spacing: 12) {
                        ItemThumbnail(item: item, size: 44, cornerRadius: 9)
                        Text(item.name).foregroundStyle(.primary)
                    }
                }
            }
            .searchable(text: $search, prompt: "Search items")
            .navigationTitle("Choose Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
