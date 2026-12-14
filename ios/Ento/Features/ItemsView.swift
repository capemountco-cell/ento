import SwiftUI
import EntoCore

struct ItemsView: View {
    @Environment(AppStore.self) private var store
    @Environment(Navigator.self) private var navigator
    var preset: ItemPreset?

    @State private var search = ""
    @State private var filter = ItemFilter()
    @State private var sort = ItemSort()
    @State private var appliedPreset = false
    @State private var showFilters = false
    @State private var showScanner = false
    @State private var showNewItem = false
    @State private var newItemCode = ""
    @State private var stockAction: StockActionRequest?
    @State private var deleting: Item?

    var body: some View {
        let items = store.data.items(search: search, filter: filter, sort: sort)
        let units = items.reduce(0) { $0 + store.data.quantity(of: $1.id) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "Items", subtitle: store.statusLine)
                    .padding(.bottom, 14)
                SearchField(text: $search) { showScanner = true }
                    .padding(.bottom, 10)
                sortFilterBar
                    .padding(.bottom, 14)
                HStack {
                    (Text("\(items.count) ").fontWeight(.semibold) + Text(items.count == 1 ? "Item" : "Items").foregroundStyle(.secondary))
                    Spacer()
                    (Text("\(Fmt.number(units)) ").fontWeight(.semibold) + Text("Units").foregroundStyle(.secondary))
                }
                .font(.body)
                .padding(.bottom, 8)

                if items.isEmpty {
                    if store.data.all(Item.self).isEmpty {
                        EmptyState(symbol: "shippingbox", title: "No Items Yet",
                                   message: "Add your first item or scan a barcode to get started.",
                                   actionTitle: store.can.canEdit ? "Add Item" : nil) { newItemCode = ""; showNewItem = true }
                    } else {
                        EmptyState(symbol: "magnifyingglass", title: "No Matches",
                                   message: "Try a different search or clear the filters.",
                                   actionTitle: "Clear Filters") { search = ""; filter = ItemFilter() }
                    }
                }
                ForEach(items) { item in
                    NavigationLink(value: Route.item(item.id)) { ItemRow(item: item) }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: item) }
                    Divider().padding(.leading, 74)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await store.sync() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showFilters = true } label: {
                    Image(systemName: filter.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityLabel("Filters")
                if store.can.canEdit {
                    Button { newItemCode = ""; showNewItem = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add item")
                }
            }
        }
        .tint(.primary)
        .onAppear {
            guard !appliedPreset, let preset else { return }
            appliedPreset = true
            switch preset {
            case .lowStock: filter.lowStock = true; filter.outOfStock = true
            case .outOfStock: filter.outOfStock = true
            case .flagged: filter.flagged = true
            }
        }
        .sheet(isPresented: $showFilters) { FiltersSheet(filter: $filter).tint(.brandBlue) }
        .sheet(isPresented: $showNewItem) {
            ItemEditor(item: nil, prefilledCode: newItemCode) { navigator.push(.item($0.id)) }.tint(.brandBlue)
        }
        .sheet(item: $stockAction) { StockActionSheet(request: $0).tint(.brandBlue) }
        .fullScreenCover(isPresented: $showScanner) {
            ScanFlow { result in
                switch result {
                case .found(let item): navigator.push(.item(item.id))
                case .create(let code): newItemCode = code; showNewItem = true
                }
            }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Item", role: .destructive) {
                if let item = deleting { store.update { $0.deleteItem(item.id, actor: store.me) } }
            }
        } message: {
            Text("Its transaction history is kept. This can’t be undone.")
        }
    }

    private var sortFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Sort by", selection: $sort.key) {
                        ForEach(ItemSortKey.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Order", selection: $sort.ascending) {
                        Label("Ascending", systemImage: "arrow.up").tag(true)
                        Label("Descending", systemImage: "arrow.down").tag(false)
                    }
                } label: {
                    chip(sort.key.title, symbol: sort.ascending ? "arrow.up" : "arrow.down", active: false)
                }
                Button { filter.lowStock.toggle() } label: { chip("Low Stock", symbol: nil, active: filter.lowStock) }
                Button { filter.outOfStock.toggle() } label: { chip("Out of Stock", symbol: nil, active: filter.outOfStock) }
                Button { filter.flagged.toggle() } label: { chip("Flagged", symbol: nil, active: filter.flagged) }
                Button { showFilters = true } label: {
                    chip(filter.isEmpty ? "More Filters" : "Filters · \(filter.activeCount)", symbol: "slider.horizontal.3", active: false)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func chip(_ title: String, symbol: String?, active: Bool) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)) }
            Text(title).font(.subheadline.weight(.medium))
        }
        .foregroundStyle(active ? Color.white : Color.primary)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(active ? Color.brandBlue : Color.fieldFill, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func menu(for item: Item) -> some View {
        if store.can.canEdit {
            Button { stockAction = StockActionRequest(item: item, type: .stockIn) } label: { Label("Stock In", systemImage: "plus") }
            Button { stockAction = StockActionRequest(item: item, type: .stockOut) } label: { Label("Stock Out", systemImage: "minus") }
            Button {
                var copy = item; copy.flagged.toggle()
                store.update { $0.save(copy) }
            } label: { Label(item.flagged ? "Remove Flag" : "Flag", systemImage: "flag") }
            Button(role: .destructive) { deleting = item } label: { Label("Delete", systemImage: "trash") }
        }
    }
}

// MARK: - Filters

struct FiltersSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: ItemFilter

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    toggle("Low Stock", symbol: "circle.bottomhalf.filled", color: .warning, isOn: $filter.lowStock)
                    toggle("Out of Stock", symbol: "exclamationmark.circle.fill", color: .negative, isOn: $filter.outOfStock)
                    toggle("Reminders", symbol: "bell.fill", color: .brandBlue, isOn: $filter.reminders)
                }
                Section {
                    toggle("Today", symbol: "clock", color: .secondary, isOn: Binding(
                        get: { filter.date == .today }, set: { filter.date = $0 ? .today : .any }))
                    toggle("Flagged", symbol: "flag", color: .secondary, isOn: $filter.flagged)
                    toggle("With Notes", symbol: "note.text", color: .secondary, isOn: $filter.withNotes)
                    toggle("Without Tags", symbol: "tag.slash", color: .secondary, isOn: $filter.withoutTags)
                }
                Section("By Date Updated") {
                    Picker("Date", selection: $filter.date) {
                        ForEach(DateFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if filter.date == .custom {
                        DatePicker("From", selection: Binding(get: { filter.from ?? Date().addingTimeInterval(-7 * 86400) }, set: { filter.from = $0 }),
                                   displayedComponents: .date)
                        DatePicker("To", selection: Binding(get: { filter.to ?? Date() }, set: { filter.to = $0 }), displayedComponents: .date)
                    }
                }
                let types = store.data.itemTypes
                if !types.isEmpty {
                    Section("By Type") {
                        ForEach(types, id: \.self) { type in
                            check(type, selected: filter.types.contains(type)) { filter.types.formSymmetricDifference([type]) }
                        }
                    }
                }
                let tags = store.data.all(Tag.self).sorted { $0.name.lowercased() < $1.name.lowercased() }
                if !tags.isEmpty {
                    Section("By Tag") {
                        ForEach(tags) { tag in
                            check(tag.name, selected: filter.tagIDs.contains(tag.id)) { filter.tagIDs.formSymmetricDifference([tag.id]) }
                        }
                    }
                }
                let lists = store.data.listTree()
                if !lists.isEmpty {
                    Section("Lists") {
                        ForEach(lists) { row in
                            check(String(repeating: "    ", count: row.depth) + row.value.name, selected: filter.listIDs.contains(row.id)) {
                                filter.listIDs.formSymmetricDifference([row.id])
                            }
                        }
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") { filter = ItemFilter() }.disabled(filter.isEmpty)
                }
            }
        }
    }

    private func toggle(_ title: String, symbol: String, color: Color, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
        }
    }

    private func check(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Pickers

/// Multi-select item picker with search and scan.
struct ItemPickerSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var title = "Add Items"
    var excluded: Set<String> = []
    var onDone: ([String]) -> Void

    @State private var search = ""
    @State private var selected: [String] = []
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            let items = store.data.items(search: search).filter { !excluded.contains($0.id) }
            List {
                Section {
                    SearchField(text: $search) { showScanner = true }
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        .listRowBackground(Color.clear)
                }
                Section {
                    if items.isEmpty {
                        Text("No items to add.").foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        Button {
                            if let i = selected.firstIndex(of: item.id) { selected.remove(at: i) } else { selected.append(item.id) }
                        } label: {
                            HStack(spacing: 12) {
                                ItemThumbnail(item: item, size: 44, cornerRadius: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).foregroundStyle(.primary)
                                    Text(Fmt.units(store.data.quantity(of: item.id), unit: item.unit)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selected.contains(item.id) ? Color.brandBlue : Color(uiColor: .tertiaryLabel))
                            }
                        }
                        .accessibilityAddTraits(selected.contains(item.id) ? .isSelected : [])
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Add" : "Add \(selected.count)") { onDone(selected); dismiss() }
                        .disabled(selected.isEmpty)
                }
            }
            .fullScreenCover(isPresented: $showScanner) {
                ScanFlow(allowCreate: false) { result in
                    if case .found(let item) = result, !excluded.contains(item.id), !selected.contains(item.id) {
                        selected.append(item.id)
                    }
                }
            }
        }
    }
}

/// Folder choice for forms. `nil` is the root level.
struct LocationPicker: View {
    @Environment(AppStore.self) private var store
    var title: String
    @Binding var selection: String?
    var excluding: Set<String> = []
    /// Shows the quantity of this item at each location.
    var itemID: String?

    var body: some View {
        Picker(title, selection: $selection) {
            Text(label("Root Level", folderID: nil)).tag(String?.none)
            ForEach(store.data.folderTree().filter { !excluding.contains($0.id) }) { row in
                Text(String(repeating: "    ", count: row.depth) + label(row.value.name, folderID: row.id)).tag(String?.some(row.id))
            }
        }
        .pickerStyle(.navigationLink)
    }

    private func label(_ name: String, folderID: String?) -> String {
        guard let itemID else { return name }
        let quantity = store.data.quantity(of: itemID, in: folderID)
        return quantity == 0 ? name : "\(name)  ·  \(Fmt.number(quantity))"
    }
}
