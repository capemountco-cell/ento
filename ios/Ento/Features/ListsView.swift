import SwiftUI
import EntoCore

struct ListsView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: ListDraft?

    var body: some View {
        let rows = store.data.listTree()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Lists", subtitle: store.statusLine)
                    .padding(.bottom, 6)
                Text("All").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(rows) { row in
                    NavigationLink(value: Route.list(row.id)) {
                        FolderRowCard(name: row.value.name, color: Color(hex: row.value.colorHex),
                                      count: store.data.items(inList: row.id, recursive: true).count, symbol: "list.bullet")
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, CGFloat(min(row.depth, 6)) * 26)
                    .contextMenu {
                        if store.can.canEdit {
                            Button { editing = ListDraft(list: row.value) } label: { Label("Edit", systemImage: "pencil") }
                            Button { editing = ListDraft(parentID: row.id) } label: { Label("New Sub-list", systemImage: "text.badge.plus") }
                        }
                    }
                }
                if rows.isEmpty {
                    EmptyState(symbol: "list.bullet", title: "No Lists Yet",
                               message: "Group items for a purpose, like a job kit or a truck loadout.",
                               actionTitle: store.can.canEdit ? "New List" : nil) { editing = ListDraft(parentID: nil) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .refreshable { await store.sync() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if store.can.canEdit {
                    Button { editing = ListDraft(parentID: nil) } label: { Image(systemName: "plus") }.accessibilityLabel("New list")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { ListEditor(draft: $0).tint(.brandBlue) }
    }
}

struct ListDraft: Identifiable {
    var list: ItemList
    var isNew: Bool
    var id: String { list.id }
    init(list: ItemList) { self.list = list; isNew = false }
    init(parentID: String?) { list = ItemList(name: "", parentID: parentID); isNew = true }
}

struct ListEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: ListDraft

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("List name", text: $draft.list.name)
                    Picker("Inside", selection: $draft.list.parentID) {
                        Text("Top Level").tag(String?.none)
                        let blocked = draft.isNew ? [] : store.data.descendants(ofList: draft.list.id)
                        ForEach(store.data.listTree().filter { !blocked.contains($0.id) }) { row in
                            Text(String(repeating: "    ", count: row.depth) + row.value.name).tag(String?.some(row.id))
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
                Section("Colour") { ColorChoiceRow(selection: $draft.list.colorHex) }
            }
            .navigationTitle(draft.isNew ? "New List" : "Edit List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var list = draft.list
                        list.name = list.name.trimmingCharacters(in: .whitespaces)
                        if draft.isNew { list.sortIndex = store.data.children(ofList: list.parentID).count }
                        let me = store.me
                        store.update {
                            $0.save(list)
                            $0.log("\(draft.isNew ? "Created" : "Edited") list “\(list.name)”", by: me)
                        }
                        dismiss()
                    }
                    .disabled(draft.list.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ListDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    var listID: String

    @State private var editing: ListDraft?
    @State private var showPicker = false
    @State private var showLabels = false
    @State private var confirmDelete = false

    var body: some View {
        if let list = store.data.get(ItemList.self, listID) {
            content(list)
        } else {
            EmptyState(symbol: "list.bullet", title: "List Not Found", message: "This list was deleted.").screen()
        }
    }

    private func content(_ list: ItemList) -> some View {
        let summary = store.data.summary(ofList: list.id)
        let sublists = store.data.children(ofList: list.id)
        let items = store.data.sorted(store.data.items(inList: list.id), by: ItemSort())
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: list.name, subtitle: "\(summary.itemCount) items · \(Fmt.number(summary.units)) units · \(Fmt.money(summary.value, currency: store.currency))")
                    .padding(.bottom, 16)
                if !sublists.isEmpty {
                    SectionLabel(text: "Sub-lists").padding(.bottom, 8)
                    ForEach(sublists) { sub in
                        NavigationLink(value: Route.list(sub.id)) {
                            FolderRowCard(name: sub.name, color: Color(hex: sub.colorHex),
                                          count: store.data.items(inList: sub.id, recursive: true).count, symbol: "list.bullet")
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                    }
                    Spacer().frame(height: 10)
                }
                SectionLabel(text: "Items").padding(.bottom, 4)
                if items.isEmpty {
                    EmptyState(symbol: "text.badge.plus", title: "No Items in This List", message: "Add items to plan, pick or restock them together.",
                               actionTitle: store.can.canEdit ? "Add Items" : nil) { showPicker = true }
                }
                ForEach(items) { item in
                    NavigationLink(value: Route.item(item.id)) { ItemRow(item: item) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if store.can.canEdit {
                                Button(role: .destructive) {
                                    var copy = list
                                    copy.itemIDs.removeAll { $0 == item.id }
                                    store.update { $0.save(copy) }
                                } label: { Label("Remove from List", systemImage: "minus.circle") }
                            }
                        }
                    Divider().padding(.leading, 74)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if store.can.canEdit {
                    Button { showPicker = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add items")
                }
                Menu {
                    if store.can.canEdit {
                        Button { startWorkflow(.pickList, list: list) } label: { Label("Create Pick List", systemImage: "checklist") }
                        Button { startWorkflow(.restockList, list: list) } label: { Label("Create Restock List", systemImage: "basket") }
                        Button { startWorkflow(.stockCount, list: list) } label: { Label("Create Stock Count", systemImage: "checkmark.square") }
                        Button { editing = ListDraft(parentID: list.id) } label: { Label("New Sub-list", systemImage: "text.badge.plus") }
                        Button { editing = ListDraft(list: list) } label: { Label("Edit List", systemImage: "pencil") }
                    }
                    Button { showLabels = true } label: { Label("Print Labels", systemImage: "printer") }.disabled(items.isEmpty)
                    if store.can.canEdit {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete List", systemImage: "trash") }
                    }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More actions")
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { ListEditor(draft: $0).tint(.brandBlue) }
        .sheet(isPresented: $showPicker) {
            ItemPickerSheet(title: "Add to List", excluded: Set(list.itemIDs)) { ids in
                var copy = list
                copy.itemIDs.append(contentsOf: ids)
                store.update { $0.save(copy) }
            }
            .tint(.brandBlue)
        }
        .sheet(isPresented: $showLabels) { PrintLabelSheet(items: items).tint(.brandBlue) }
        .confirmationDialog("Delete this list and its sub-lists?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete List", role: .destructive) {
                store.update { $0.deleteList(list.id, actor: store.me) }
                dismiss()
            }
        } message: { Text("The items themselves are not deleted.") }
    }

    private func startWorkflow(_ kind: WorkflowKind, list: ItemList) {
        let items = store.data.items(inList: list.id, recursive: true)
        guard !items.isEmpty else { store.banner = "Add items to the list first."; return }
        let workflow = Workflow(kind: kind, name: list.name, lines: items.map { WorkflowLine(itemID: $0.id, quantity: 1) },
                                createdBy: store.me.id)
        store.update { $0.save(workflow) }
        navigator.push(.workflow(workflow.id))
    }
}
