import SwiftUI
import EntoCore

struct FoldersView: View {
    @Environment(AppStore.self) private var store
    @State private var editing: FolderDraft?
    @State private var outline = true

    var body: some View {
        let rows = outline ? store.data.folderTree() : store.data.folderTree().filter { $0.depth == 0 }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScreenHeader(title: "Folders", subtitle: store.statusLine)
                    .padding(.bottom, 6)
                HStack {
                    Text("All").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Layout", selection: $outline) {
                        Image(systemName: "list.bullet.indent").tag(true).accessibilityLabel("Outline")
                        Image(systemName: "list.bullet").tag(false).accessibilityLabel("Top level only")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 96)
                }
                NavigationLink(value: Route.folder(nil)) {
                    FolderRowCard(name: "Root Level", color: Color(hex: "EF4444"), count: store.data.items(inFolder: nil).count)
                }
                .buttonStyle(.plain)
                ForEach(rows) { row in
                    NavigationLink(value: Route.folder(row.id)) {
                        FolderRowCard(name: row.value.name, color: Color(hex: row.value.colorHex),
                                      count: store.data.summary(ofFolder: row.id).itemCount)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, CGFloat(min(row.depth, 6)) * 26)
                    .contextMenu {
                        if store.can.canEdit {
                            Button { editing = FolderDraft(folder: row.value) } label: { Label("Edit", systemImage: "pencil") }
                            Button { editing = FolderDraft(parentID: row.id) } label: { Label("New Subfolder", systemImage: "folder.badge.plus") }
                        }
                    }
                }
                if rows.isEmpty {
                    EmptyState(symbol: "folder", title: "No Folders Yet",
                               message: "Build your own structure, like Back of House › Dry Storage › Shelf C1.",
                               actionTitle: store.can.canEdit ? "New Folder" : nil) { editing = FolderDraft(parentID: nil) }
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
                    Button { editing = FolderDraft(parentID: nil) } label: { Image(systemName: "plus") }.accessibilityLabel("New folder")
                }
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { FolderEditor(draft: $0).tint(.brandBlue) }
    }
}

struct FolderRowCard: View {
    var name: String
    var color: Color
    var count: Int
    var symbol = "folder"
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color).frame(width: 28)
            Text(name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
            Spacer()
            Text("\(count)").font(.body).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(minHeight: 26)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(count) items")
    }
}

struct FolderDraft: Identifiable {
    var folder: Folder
    var isNew: Bool
    var id: String { folder.id }
    init(folder: Folder) { self.folder = folder; isNew = false }
    init(parentID: String?) { folder = Folder(name: "", parentID: parentID); isNew = true }
}

struct FolderEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: FolderDraft

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Folder name", text: $draft.folder.name)
                    LocationPicker(title: "Inside", selection: $draft.folder.parentID,
                                   excluding: draft.isNew ? [] : store.data.descendants(ofFolder: draft.folder.id))
                }
                Section("Colour") { ColorChoiceRow(selection: $draft.folder.colorHex) }
                Section("Notes") { TextField("Notes", text: $draft.folder.notes, axis: .vertical).lineLimit(1...5) }
            }
            .navigationTitle(draft.isNew ? "New Folder" : "Edit Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var folder = draft.folder
                        folder.name = folder.name.trimmingCharacters(in: .whitespaces)
                        if draft.isNew { folder.sortIndex = store.data.children(ofFolder: folder.parentID).count }
                        let me = store.me
                        store.update {
                            $0.save(folder)
                            $0.log("\(draft.isNew ? "Created" : "Edited") folder “\(folder.name)”", by: me)
                        }
                        dismiss()
                    }
                    .disabled(draft.folder.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct FolderDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    @Environment(\.dismiss) private var dismiss
    var folderID: String?

    @State private var editing: FolderDraft?
    @State private var showNewItem = false
    @State private var showPicker = false
    @State private var showLabels = false
    @State private var confirmDelete = false
    @State private var stockAction: StockActionRequest?
    @State private var sort = ItemSort()

    var body: some View {
        let folder = store.data.get(Folder.self, folderID)
        let summary = store.data.summary(ofFolder: folderID)
        let subfolders = folderID == nil ? [] : store.data.children(ofFolder: folderID)
        let items = store.data.sorted(store.data.items(inFolder: folderID), by: sort)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: folder?.name ?? "Root Level",
                             subtitle: folderID == nil ? "Items not placed in a folder" : store.data.path(ofFolder: folderID))
                    .padding(.bottom, 14)
                HStack(spacing: 10) {
                    summaryTile("Items", "\(summary.itemCount)")
                    summaryTile("Units", Fmt.number(summary.units))
                    summaryTile("Value", Fmt.money(summary.value, currency: store.currency))
                }
                .padding(.bottom, 16)
                if let notes = folder?.notes, !notes.isEmpty {
                    Text(notes).font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 14)
                }
                if !subfolders.isEmpty {
                    SectionLabel(text: "Folders").padding(.bottom, 8)
                    ForEach(subfolders) { sub in
                        NavigationLink(value: Route.folder(sub.id)) {
                            FolderRowCard(name: sub.name, color: Color(hex: sub.colorHex), count: store.data.summary(ofFolder: sub.id).itemCount)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 8)
                    }
                    Spacer().frame(height: 10)
                }
                HStack {
                    SectionLabel(text: "Items Here")
                    Menu {
                        Picker("Sort by", selection: $sort.key) {
                            ForEach(ItemSortKey.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Toggle("Ascending", isOn: $sort.ascending)
                    } label: {
                        Label(sort.key.title, systemImage: "arrow.up.arrow.down").font(.subheadline).frame(minHeight: 44)
                    }
                }
                if items.isEmpty {
                    Text(subfolders.isEmpty ? "Nothing here yet." : "No items directly in this folder.")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
                }
                ForEach(items) { item in
                    NavigationLink(value: Route.item(item.id)) { ItemRow(item: item, folderID: .some(folderID)) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if store.can.canEdit {
                                Button { stockAction = StockActionRequest(item: item, type: .stockIn, folderID: .some(folderID)) } label: { Label("Stock In Here", systemImage: "plus") }
                                Button { stockAction = StockActionRequest(item: item, type: .stockOut, folderID: .some(folderID)) } label: { Label("Stock Out", systemImage: "minus") }
                                Button { stockAction = StockActionRequest(item: item, type: .move, folderID: .some(folderID)) } label: { Label("Move", systemImage: "arrow.left.arrow.right") }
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
                    Menu {
                        Button { showNewItem = true } label: { Label("New Item Here", systemImage: "shippingbox") }
                        if folderID != nil {
                            Button { showPicker = true } label: { Label("Add Existing Items", systemImage: "plus.square.on.square") }
                            Button { editing = FolderDraft(parentID: folderID) } label: { Label("New Subfolder", systemImage: "folder.badge.plus") }
                        }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add")
                }
                Menu {
                    Button { showLabels = true } label: { Label("Print Labels", systemImage: "printer") }
                        .disabled(items.isEmpty)
                    if let folder, store.can.canEdit {
                        Button { editing = FolderDraft(folder: folder) } label: { Label("Edit Folder", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Folder", systemImage: "trash") }
                    }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("More actions")
            }
        }
        .tint(.primary)
        .sheet(item: $editing) { FolderEditor(draft: $0).tint(.brandBlue) }
        .sheet(isPresented: $showNewItem) {
            ItemEditor(item: nil, prefilledCode: "", folderID: folderID) { _ in }.tint(.brandBlue)
        }
        .sheet(isPresented: $showPicker) {
            ItemPickerSheet(title: "Add to Folder", excluded: Set(items.map(\.id))) { ids in
                guard let folderID else { return }
                store.update { data in
                    for id in ids {
                        guard var item = data.get(Item.self, id), !item.folderIDs.contains(folderID) else { continue }
                        item.folderIDs.append(folderID)
                        data.save(item)
                    }
                }
            }
            .tint(.brandBlue)
        }
        .sheet(isPresented: $showLabels) { PrintLabelSheet(items: items).tint(.brandBlue) }
        .sheet(item: $stockAction) { StockActionSheet(request: $0).tint(.brandBlue) }
        .confirmationDialog("Delete this folder and its subfolders?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Folder", role: .destructive) {
                if let folderID { store.update { $0.deleteFolder(folderID, actor: store.me) } }
                dismiss()
            }
        } message: { Text("Items are kept. Any stock inside moves to Root Level.") }
    }

    private func summaryTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .card(padding: 12)
    }
}
