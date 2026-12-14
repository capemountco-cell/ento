import SwiftUI
import EntoCore

struct StockActionRequest: Identifiable {
    var item: Item
    var type: TransactionType
    var folderID: String?? = nil
    var id: String { item.id + type.rawValue }
}

/// Records one stock movement for an item.
struct StockActionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var request: StockActionRequest

    @State private var quantity: Double?
    @State private var from: String?
    @State private var to: String?
    @State private var reason = ""
    @State private var note = ""
    @State private var loaded = false
    @FocusState private var quantityFocused: Bool

    private var item: Item { request.item }
    private var type: TransactionType { request.type }

    private var reasons: [String] {
        switch type {
        case .stockIn: return ["Purchase received", "Customer return", "Production", "Transfer in"]
        case .stockOut: return ["Sale", "Used on job", "Damaged", "Expired", "Transfer out"]
        case .move: return ["Restock", "Reorganise", "Staging"]
        case .adjustment: return ["Correction", "Damaged", "Lost", "Found"]
        case .stockCount: return ["Cycle count", "Monthly count", "Year-end count"]
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ItemThumbnail(item: item, size: 48, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.medium))
                            Text("\(Fmt.units(store.data.quantity(of: item.id), unit: item.unit)) in total").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    switch type {
                    case .stockIn:
                        LocationPicker(title: "To", selection: $to, itemID: item.id)
                    case .stockOut:
                        LocationPicker(title: "From", selection: $from, itemID: item.id)
                    case .move:
                        LocationPicker(title: "From", selection: $from, itemID: item.id)
                        LocationPicker(title: "To", selection: $to, itemID: item.id)
                    case .adjustment, .stockCount:
                        LocationPicker(title: "Location", selection: $to, itemID: item.id)
                    }
                    LabeledContent(quantityLabel) {
                        NumberField(title: "0", value: $quantity)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.weight(.semibold))
                            .focused($quantityFocused)
                    }
                } footer: {
                    Text(footer)
                }
                Section("Reason") {
                    TextField("Reason", text: $reason)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(reasons, id: \.self) { suggestion in
                                Button(suggestion) { reason = suggestion }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }
                    TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...4)
                }
            }
            .navigationTitle(type.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(quantity == nil) }
            }
            .onAppear(perform: load)
            .onChange(of: to) { _, _ in presetCurrent() }
        }
    }

    private var quantityLabel: String {
        switch type {
        case .adjustment: return "New Quantity"
        case .stockCount: return "Counted"
        default: return "Quantity"
        }
    }

    private var footer: String {
        switch type {
        case .stockIn: return "Now at this location: \(Fmt.number(store.data.quantity(of: item.id, in: to)))"
        case .stockOut, .move: return "Available at source: \(Fmt.number(store.data.quantity(of: item.id, in: from)))"
        case .adjustment, .stockCount:
            let current = store.data.quantity(of: item.id, in: to)
            guard let quantity else { return "On record: \(Fmt.number(current))" }
            return "On record: \(Fmt.number(current)) · difference \(Fmt.signed(quantity - current))"
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let locations = store.data.locations(of: item)
        let preferred: String? = {
            if let chosen = request.folderID { return chosen }
            return locations.max { $0.quantity < $1.quantity }?.folderID
        }()
        from = preferred
        to = type == .move ? nil : preferred
        if type == .move, to == from { to = locations.first { $0.folderID != from }?.folderID ?? (from == nil ? store.data.folderTree().first?.id : nil) }
        presetCurrent()
        quantityFocused = true
    }

    private func presetCurrent() {
        if type == .adjustment { quantity = store.data.quantity(of: item.id, in: to) }
    }

    private func save() {
        guard let quantity else { return }
        let me = store.me
        let ok = store.attempt { data in
            switch type {
            case .stockIn: try data.stockIn(itemID: item.id, quantity: quantity, to: to, reason: reason, note: note, actor: me)
            case .stockOut: try data.stockOut(itemID: item.id, quantity: quantity, from: from, reason: reason, note: note, actor: me)
            case .move: try data.move(itemID: item.id, quantity: quantity, from: from, to: to, reason: reason, note: note, actor: me)
            case .adjustment: _ = try data.adjust(itemID: item.id, to: quantity, in: to, reason: reason, note: note, actor: me)
            case .stockCount: try data.count(itemID: item.id, counted: quantity, in: to, reason: reason, note: note, actor: me)
            }
        }
        if ok { dismiss() }
    }
}
