import SwiftUI
import Charts
import EntoCore

/// One entry in the transaction timeline.
struct TransactionRow: View {
    @Environment(AppStore.self) private var store
    var txn: StockTransaction
    var showsLine = true
    var showsItem = true

    var body: some View {
        let net = txn.netChange
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Circle().fill(Color(uiColor: .systemGray4)).frame(width: 9, height: 9).padding(.top, 7)
                if showsLine { Rectangle().fill(Color(uiColor: .systemGray5)).frame(width: 1.5).frame(maxHeight: .infinity) }
            }
            .frame(width: 9)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(txn.type.title).font(.body.weight(.semibold))
                    Spacer()
                    Group {
                        switch txn.type {
                        case .move: Text("⇄ \(Fmt.number(txn.quantity))").foregroundStyle(.secondary)
                        case .stockCount where net == 0: Text("= \(Fmt.number(txn.counted ?? 0))").foregroundStyle(.secondary)
                        default: Text(Fmt.signed(net)).foregroundStyle(net >= 0 ? Color.gain : Color.alarm)
                        }
                    }
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                }
                Text(txn.date.timelineText).font(.subheadline).foregroundStyle(.secondary)
                if showsItem {
                    Text(store.data.items[txn.itemID]?.name ?? "Deleted item").font(.body)
                }
                HStack(spacing: 4) {
                    MemberName(id: txn.userID, name: txn.userName)
                    Text("· \(place)").foregroundStyle(.secondary).lineLimit(2)
                }
                .font(.subheadline)
                if !txn.reason.isEmpty || !txn.note.isEmpty {
                    Text([txn.reason, txn.note].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.tertiary)
                }
                Divider().padding(.top, 8)
            }
            .padding(.bottom, 8)
        }
        .accessibilityElement(children: .combine)
    }

    private var place: String {
        switch txn.type {
        case .move: return "\(store.data.path(ofFolder: txn.fromFolderID)) → \(store.data.path(ofFolder: txn.toFolderID))"
        case .stockOut: return store.data.path(ofFolder: txn.fromFolderID)
        default: return store.data.path(ofFolder: txn.toFolderID)
        }
    }
}

struct TransactionsView: View {
    @Environment(AppStore.self) private var store
    var itemID: String?
    @State private var type: TransactionType?

    var body: some View {
        let log = store.data.transactionLog(itemID: itemID, type: type)
        let groups = Dictionary(grouping: log) { Calendar.current.dateComponents([.year, .month], from: $0.date) }
        let keys = groups.keys.sorted { ($0.year ?? 0, $0.month ?? 0) > ($1.year ?? 0, $1.month ?? 0) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ScreenHeader(title: "Transactions", subtitle: itemID.flatMap { store.data.items[$0]?.name } ?? "\(log.count) recorded")
                    .padding(.bottom, 12)
                if log.isEmpty {
                    EmptyState(symbol: "clock.arrow.circlepath", title: "No Transactions",
                               message: "Stock In, Stock Out, Move, Adjustment and Stock Count entries appear here.")
                }
                ForEach(keys, id: \.self) { key in
                    let rows = groups[key] ?? []
                    Text(monthTitle(key))
                        .font(.headline)
                        .foregroundStyle(Color.brandBlue)
                        .padding(.top, 10)
                        .padding(.bottom, 14)
                    ForEach(rows) { txn in
                        TransactionRow(txn: txn, showsLine: txn.id != rows.last?.id, showsItem: itemID == nil)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Type", selection: $type) {
                        Text("All Types").tag(TransactionType?.none)
                        ForEach(TransactionType.allCases, id: \.self) { Text($0.title).tag(TransactionType?.some($0)) }
                    }
                } label: {
                    Image(systemName: type == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityLabel("Filter by type")
            }
        }
        .tint(.primary)
    }

    private func monthTitle(_ parts: DateComponents) -> String {
        guard let date = Calendar.current.date(from: parts) else { return "" }
        return date.formatted(.dateTime.month(.wide).year())
    }
}

/// Per-item timeline: start, increase, decrease, end, and quantity over time.
struct ItemHistoryView: View {
    @Environment(AppStore.self) private var store
    var itemID: String

    enum Period: String, CaseIterable { case week = "7D", month = "30D", quarter = "90D", all = "All"
        var start: Date? {
            switch self {
            case .week: return Date().addingTimeInterval(-7 * 86400)
            case .month: return Date().addingTimeInterval(-30 * 86400)
            case .quarter: return Date().addingTimeInterval(-90 * 86400)
            case .all: return nil
            }
        }
    }
    @State private var range = Period.all

    var body: some View {
        let item = store.data.items[itemID]
        let unit = item?.unit ?? "units"
        let history = store.data.history(of: itemID, from: range.start)
        // Extend the line to "now" so the latest level is visible.
        let points = history.points + (history.points.isEmpty ? [] : [InventoryData.HistoryPoint(date: Date(), quantity: history.end)])
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "History", subtitle: item?.name)
                Picker("Range", selection: $range) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if points.count < 2 {
                    Text("No stock movement in this period.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .card()
                } else {
                    Chart(points) { point in
                        AreaMark(x: .value("Date", point.date), y: .value("Quantity", point.quantity))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(LinearGradient(colors: [Color.brandBlue.opacity(0.25), Color.brandBlue.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Date", point.date), y: .value("Quantity", point.quantity))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(Color.brandBlue)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .chartYAxis { AxisMarks(position: .leading) }
                    .frame(height: 220)
                    .accessibilityLabel("Quantity over time, from \(Fmt.number(history.start)) to \(Fmt.number(history.end))")
                }

                VStack(spacing: 0) {
                    stat("Total QTY change:", Fmt.signed(history.change) + " " + unit, bold: true)
                    stat("Start QTY", Fmt.units(history.start, unit: unit), indent: true)
                    stat("QTY increase", "+ " + Fmt.units(history.increase, unit: unit), indent: true)
                    stat("QTY decrease", "− " + Fmt.units(history.decrease, unit: unit), indent: true)
                    stat("End QTY", Fmt.units(history.end, unit: unit), indent: true)
                    stat("Total transactions:", "\(history.transactions.count)", bold: true)
                }
                .card()

                if !history.transactions.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Timeline").font(.headline).padding(.bottom, 8)
                        let rows = Array(history.transactions.reversed())
                        ForEach(rows) { TransactionRow(txn: $0, showsLine: $0.id != rows.last?.id, showsItem: false) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .screen()
    }

    private func stat(_ label: String, _ value: String, bold: Bool = false, indent: Bool = false) -> some View {
        HStack {
            Text(label).padding(.leading, indent ? 14 : 0)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.subheadline.weight(bold ? .semibold : .regular))
        .padding(.vertical, 8)
    }
}
