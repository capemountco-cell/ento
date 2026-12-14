import SwiftUI
import EntoCore

struct ItemDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var itemID: String

    @State private var showEditor = false
    @State private var stockAction: StockActionRequest?
    @State private var showAlert = false
    @State private var showReminder = false
    @State private var showLabel = false
    @State private var showListPicker = false
    @State private var confirmDelete = false

    var body: some View {
        if let item = store.data.get(Item.self, itemID) {
            content(item)
        } else {
            EmptyState(symbol: "shippingbox", title: "Item Not Found", message: "This item was deleted.")
                .screen()
        }
    }

    private func content(_ item: Item) -> some View {
        let quantity = store.data.quantity(of: item.id)
        let level = store.data.stockLevel(of: item)
        let alerts = store.data.all(QuantityAlert.self).filter { $0.itemID == item.id }
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PhotoHero(item: item)

                VStack(alignment: .leading, spacing: 10) {
                    Text(item.name)
                        .font(.system(size: 26, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    let tags = item.tagIDs.compactMap { store.data.get(Tag.self, $0) }
                    if !tags.isEmpty {
                        FlowLayout(spacing: 8) { ForEach(tags) { TagChip(name: $0.name) } }
                    }
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Quantity").font(.footnote).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(Fmt.number(quantity)).font(.system(size: 28, weight: .bold)).monospacedDigit()
                            Text(item.unit).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text(level.title).font(.footnote.weight(.medium)).foregroundStyle(level.color)
                    }
                    .card()
                    Button { showAlert = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Min Level").font(.footnote).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.minLevel.map(Fmt.number) ?? "—").font(.system(size: 28, weight: .bold)).monospacedDigit()
                                Spacer()
                                Image(systemName: alerts.isEmpty ? "bell" : "bell.badge.fill")
                                    .foregroundStyle(alerts.isEmpty ? Color.secondary : Color.negative)
                            }
                            Text(alerts.isEmpty ? "Set alert" : "\(alerts.count) alert\(alerts.count == 1 ? "" : "s")")
                                .font(.footnote.weight(.medium)).foregroundStyle(Color.brandBlue)
                        }
                        .foregroundStyle(.primary)
                        .card()
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.can.canEdit)
                }

                if store.can.canEdit {
                    HStack(spacing: 8) {
                        ForEach(TransactionType.allCases, id: \.self) { type in
                            Button { stockAction = StockActionRequest(item: item, type: type) } label: {
                                VStack(spacing: 6) {
                                    IconTile(symbol: type.symbol, color: type.color, size: 34)
                                    Text(type == .adjustment ? "Adjust" : (type == .stockCount ? "Count" : type.title))
                                        .font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 12) {
                    NavigationLink(value: Route.history(item.id)) { QuickActionLabel(title: "History", symbol: "clock.arrow.circlepath") }
                    Button { showLabel = true } label: { QuickActionLabel(title: "Label", symbol: "qrcode") }
                    Button { showReminder = true } label: { QuickActionLabel(title: "Remind", symbol: "calendar.badge.plus") }
                        .disabled(!store.can.canEdit)
                }
                .buttonStyle(.plain)

                let locations = store.data.locations(of: item)
                if !locations.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(locations.count) location\(locations.count == 1 ? "" : "s")").font(.headline)
                        ForEach(locations) { location in
                            NavigationLink(value: Route.folder(location.folderID)) {
                                FolderTabCard(name: location.name, path: store.data.path(ofFolder: location.folderID),
                                              quantity: location.quantity,
                                              color: Color(hex: store.data.get(Folder.self, location.folderID)?.colorHex ?? "EF4444"))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(store.data.cardDetails(of: item).enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.label).foregroundStyle(.secondary)
                            Spacer(minLength: 16)
                            Text(row.value).multilineTextAlignment(.trailing).textSelection(.enabled)
                        }
                        .font(.subheadline)
                        .padding(.vertical, 11)
                        Divider()
                    }
                    HStack {
                        Text("Updated").foregroundStyle(.secondary)
                        Spacer()
                        Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    }
                    .font(.subheadline)
                    .padding(.vertical, 11)
                }

                if !item.details.isEmpty { textBlock("Description", item.details) }
                if !item.notes.isEmpty { textBlock("Notes", item.notes) }

                let lists = store.data.all(ItemList.self).filter { $0.itemIDs.contains(item.id) }
                if !lists.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Lists").font(.headline)
                        FlowLayout(spacing: 8) {
                            ForEach(lists) { list in
                                NavigationLink(value: Route.list(list.id)) {
                                    Label(list.name, systemImage: "list.bullet")
                                        .font(.subheadline)
                                        .foregroundStyle(Color(hex: list.colorHex))
                                        .padding(.horizontal, 10).frame(minHeight: 36)
                                        .background(Color(hex: list.colorHex).opacity(0.12), in: Capsule())
                                }
                            }
                        }
                    }
                }

                let reminders = store.data.all(Reminder.self).filter { $0.itemID == item.id && !$0.done }.sorted { $0.dueDate < $1.dueDate }
                if !reminders.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Reminders").font(.headline)
                        ForEach(reminders) { ReminderRow(reminder: $0) }
                    }
                }

                let recent = Array(store.data.transactionLog(itemID: item.id).prefix(4))
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Recent Transactions").font(.headline)
                            Spacer()
                            NavigationLink(value: Route.transactions(item.id)) { Text("See All").font(.subheadline.weight(.medium)).frame(minHeight: 44) }
                        }
                        ForEach(recent) { TransactionRow(txn: $0, showsLine: $0.id != recent.last?.id, showsItem: false) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .screen()
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if store.can.canEdit {
                    Button {
                        var copy = item; copy.flagged.toggle()
                        store.update { $0.save(copy) }
                    } label: {
                        Image(systemName: item.flagged ? "flag.fill" : "flag").foregroundStyle(item.flagged ? Color.warning : Color.primary)
                    }
                    .accessibilityLabel(item.flagged ? "Remove flag" : "Flag item")
                    Menu {
                        Button { showEditor = true } label: { Label("Edit", systemImage: "pencil") }
                        Button { showListPicker = true } label: { Label("Add to List", systemImage: "text.badge.plus") }
                        Button { showLabel = true } label: { Label("Print Label", systemImage: "printer") }
                        Button {
                            var copy = item
                            copy.id = IDGen.uuid(); copy.code = IDGen.itemCode(); copy.name += " Copy"; copy.photoIDs = []
                            store.update { _ = $0.addItem(copy, actor: store.me) }
                            store.banner = "Duplicated as “\(copy.name)”"
                        } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More actions")
                } else {
                    Button { showLabel = true } label: { Image(systemName: "qrcode") }.accessibilityLabel("Label")
                }
            }
        }
        .tint(.primary)
        .sheet(isPresented: $showEditor) { ItemEditor(item: item, prefilledCode: "") { _ in }.tint(.brandBlue) }
        .sheet(item: $stockAction) { StockActionSheet(request: $0).tint(.brandBlue) }
        .sheet(isPresented: $showAlert) { QuantityAlertSheet(item: item).tint(.brandBlue) }
        .sheet(isPresented: $showReminder) { ReminderEditor(reminder: nil, itemID: item.id).tint(.brandBlue) }
        .sheet(isPresented: $showLabel) { PrintLabelSheet(items: [item]).tint(.brandBlue) }
        .sheet(isPresented: $showListPicker) { ListChoiceSheet(itemID: item.id).tint(.brandBlue) }
        .confirmationDialog("Delete “\(item.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Item", role: .destructive) {
                store.update { $0.deleteItem(item.id, actor: store.me) }
                dismiss()
            }
        } message: { Text("Its transaction history is kept. This can’t be undone.") }
    }

    private func textBlock(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(text).font(.body).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Large rounded photo at the top of the item, swipeable when there are several.
struct PhotoHero: View {
    @Environment(AppStore.self) private var store
    var item: Item

    var body: some View {
        let _ = store.photoRevision
        Group {
            if item.photoIDs.isEmpty {
                ZStack {
                    LinearGradient(colors: [Color(hex: "4FB3E8"), Color(hex: "3C9FE0")], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "shippingbox.fill").font(.system(size: 72)).foregroundStyle(.white.opacity(0.9))
                }
            } else {
                TabView {
                    ForEach(item.photoIDs, id: \.self) { id in
                        ZStack {
                            Color(uiColor: .secondarySystemBackground)
                            if let image = PhotoStore.shared.image(id, thumbnail: false) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                ProgressView()
                            }
                        }
                        .clipped()
                        .task { store.fetchPhotoIfNeeded(id) }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: item.photoIDs.count > 1 ? .always : .never))
            }
        }
        .frame(height: 280)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous))
        .accessibilityLabel(item.photoIDs.isEmpty ? "No photo" : "Item photos")
    }
}

/// Card shaped like a file-folder tab, used for an item's locations.
struct FolderTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let tabHeight: CGFloat = 12, radius: CGFloat = 14
        let tabWidth = min(rect.width * 0.42, 150)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        p.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: rect.origin)
        p.addLine(to: CGPoint(x: rect.minX + tabWidth - 8, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + tabWidth + 2, y: rect.minY + 5), control: CGPoint(x: rect.minX + tabWidth - 2, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + tabWidth + 12, y: rect.minY + tabHeight))
        p.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY + tabHeight))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + tabHeight + radius), control: CGPoint(x: rect.maxX, y: rect.minY + tabHeight))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct FolderTabCard: View {
    var name: String
    var path: String
    var quantity: Double
    var color: Color
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if path != name { Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Text(Fmt.number(quantity)).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 14)
        .frame(minHeight: 60)
        .background(Color.cardFill, in: FolderTabShape())
        .overlay(FolderTabShape().stroke(Color.cardStroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(path), \(Fmt.number(quantity))")
    }
}

/// Adds or removes one item from lists.
struct ListChoiceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var itemID: String

    var body: some View {
        NavigationStack {
            List {
                let rows = store.data.listTree()
                if rows.isEmpty { Text("Create a list first from the Lists tab.").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    let included = row.value.itemIDs.contains(itemID)
                    Button {
                        var list = row.value
                        if included { list.itemIDs.removeAll { $0 == itemID } } else { list.itemIDs.append(itemID) }
                        store.update { $0.save(list) }
                    } label: {
                        HStack {
                            Image(systemName: "list.bullet").foregroundStyle(Color(hex: row.value.colorHex))
                            Text(row.value.name).foregroundStyle(.primary)
                            Spacer()
                            if included { Image(systemName: "checkmark").fontWeight(.semibold) }
                        }
                        .padding(.leading, CGFloat(row.depth) * 20)
                    }
                }
            }
            .navigationTitle("Add to List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
