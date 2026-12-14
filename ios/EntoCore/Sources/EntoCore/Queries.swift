import Foundation

public enum StockLevel: String, Codable, Sendable {
    case ok, nearLow, low, out
    public var title: String {
        switch self { case .ok: return "In Stock"; case .nearLow: return "Near Low Stock"; case .low: return "Low Stock"; case .out: return "Out of Stock" }
    }
}

public enum DateFilter: String, Codable, CaseIterable, Sendable {
    case any, today, last7Days, last30Days, custom
    public var title: String {
        switch self {
        case .any: return "Any Date"; case .today: return "Today"; case .last7Days: return "Last 7 Days"
        case .last30Days: return "Last 30 Days"; case .custom: return "Custom Range"
        }
    }
}

public struct ItemFilter: Codable, Hashable, Sendable {
    public var lowStock = false
    public var outOfStock = false
    public var reminders = false
    public var flagged = false
    public var withNotes = false
    public var withoutTags = false
    public var types: Set<String> = []
    public var tagIDs: Set<String> = []
    public var listIDs: Set<String> = []
    /// Matches on the date the item was last updated.
    public var date: DateFilter = .any
    public var from: Date?
    public var to: Date?
    public init() {}

    public var activeCount: Int {
        [lowStock, outOfStock, reminders, flagged, withNotes, withoutTags].filter { $0 }.count
            + (types.isEmpty ? 0 : 1) + (tagIDs.isEmpty ? 0 : 1) + (listIDs.isEmpty ? 0 : 1) + (date == .any ? 0 : 1)
    }
    public var isEmpty: Bool { activeCount == 0 }
}

public enum ItemSortKey: String, Codable, CaseIterable, Sendable {
    case name, quantity, price, value, updated, created
    public var title: String {
        switch self {
        case .name: return "Name"; case .quantity: return "Quantity"; case .price: return "Price"
        case .value: return "Stock Value"; case .updated: return "Last Updated"; case .created: return "Date Added"
        }
    }
}

public struct ItemSort: Codable, Hashable, Sendable {
    public var key: ItemSortKey
    public var ascending: Bool
    public init(key: ItemSortKey = .name, ascending: Bool = true) { self.key = key; self.ascending = ascending }
}

public extension InventoryData {
    /// How close to its minimum level an item may get before it counts as "near low".
    static let nearLowMargin = 1.25

    func stockLevel(of item: Item) -> StockLevel {
        let q = quantity(of: item.id)
        if q <= 0 { return .out }
        guard let min = item.minLevel, min > 0 else { return .ok }
        if q <= min { return .low }
        if q <= (min * Self.nearLowMargin).rounded(.up) { return .nearLow }
        return .ok
    }

    func value(of item: Item) -> Double { quantity(of: item.id) * (item.price ?? item.cost ?? 0) }

    func matches(_ item: Item, search: String) -> Bool {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        var haystack = [item.name, item.code, item.sku, item.upc, item.serial, item.brand, item.type, item.details, item.notes]
        haystack += item.tagIDs.compactMap { get(Tag.self, $0)?.name }
        haystack += item.fieldValues.values
        haystack += item.itemFields.map(\.value)
        return haystack.contains { $0.lowercased().contains(needle) }
    }

    func matches(_ item: Item, filter: ItemFilter, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        let level = stockLevel(of: item)
        // Low stock and out of stock combine as "either" so both can be reviewed together.
        if filter.lowStock || filter.outOfStock {
            let low = filter.lowStock && (level == .low || level == .nearLow)
            let out = filter.outOfStock && level == .out
            if !(low || out) { return false }
        }
        if filter.flagged && !item.flagged { return false }
        if filter.withNotes && item.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if filter.withoutTags && item.tagIDs.contains(where: { get(Tag.self, $0) != nil }) { return false }
        if filter.reminders && !all(Reminder.self).contains(where: { $0.itemID == item.id && !$0.done }) { return false }
        if !filter.types.isEmpty && !filter.types.contains(item.type) { return false }
        if !filter.tagIDs.isEmpty && filter.tagIDs.isDisjoint(with: item.tagIDs) { return false }
        if !filter.listIDs.isEmpty {
            let inAny = filter.listIDs.contains { id in
                descendants(ofList: id).contains { get(ItemList.self, $0)?.itemIDs.contains(item.id) == true }
            }
            if !inAny { return false }
        }
        switch filter.date {
        case .any: break
        case .today: if !calendar.isDate(item.updatedAt, inSameDayAs: now) { return false }
        case .last7Days: if item.updatedAt < now.addingTimeInterval(-7 * 86400) { return false }
        case .last30Days: if item.updatedAt < now.addingTimeInterval(-30 * 86400) { return false }
        case .custom:
            if let from = filter.from, item.updatedAt < calendar.startOfDay(for: from) { return false }
            if let to = filter.to, let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to)),
               item.updatedAt >= end { return false }
        }
        return true
    }

    func sorted(_ items: [Item], by sort: ItemSort) -> [Item] {
        let result = items.sorted { a, b in
            switch sort.key {
            case .name: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .quantity:
                let qa = quantity(of: a.id), qb = quantity(of: b.id)
                return qa == qb ? a.name.lowercased() < b.name.lowercased() : qa < qb
            case .price:
                let pa = a.price ?? 0, pb = b.price ?? 0
                return pa == pb ? a.name.lowercased() < b.name.lowercased() : pa < pb
            case .value:
                let va = value(of: a), vb = value(of: b)
                return va == vb ? a.name.lowercased() < b.name.lowercased() : va < vb
            case .updated: return a.updatedAt < b.updatedAt
            case .created: return a.createdAt < b.createdAt
            }
        }
        return sort.ascending ? result : result.reversed()
    }

    func items(search: String = "", filter: ItemFilter = ItemFilter(), sort: ItemSort = ItemSort(),
               now: Date = Date()) -> [Item] {
        sorted(all(Item.self).filter { matches($0, search: search) && matches($0, filter: filter, now: now) }, by: sort)
    }

    /// Distinct item types in use, alphabetical.
    var itemTypes: [String] {
        Array(Set(all(Item.self).map(\.type).filter { !$0.isEmpty })).sorted()
    }

    // MARK: Dashboard

    struct Totals: Hashable, Sendable {
        public var items = 0
        public var units = 0.0
        public var value = 0.0
        public var lowStock = 0
        public var outOfStock = 0
    }

    func totals() -> Totals {
        var t = Totals()
        for item in all(Item.self) {
            t.items += 1
            t.units += quantity(of: item.id)
            t.value += value(of: item)
            switch stockLevel(of: item) {
            case .low, .nearLow: t.lowStock += 1
            case .out: t.outOfStock += 1
            case .ok: break
            }
        }
        return t
    }

    // MARK: Transactions and history

    /// Newest first.
    func transactionLog(itemID: String? = nil, type: TransactionType? = nil) -> [StockTransaction] {
        all(StockTransaction.self)
            .filter { (itemID == nil || $0.itemID == itemID) && (type == nil || $0.type == type) }
            .sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    struct HistoryPoint: Identifiable, Hashable, Sendable {
        public var date: Date
        public var quantity: Double
        public var id: Date { date }
        public init(date: Date, quantity: Double) { self.date = date; self.quantity = quantity }
    }

    struct ItemHistory: Sendable {
        public var start = 0.0
        public var increase = 0.0
        public var decrease = 0.0
        public var end = 0.0
        public var change: Double { end - start }
        public var points: [HistoryPoint] = []
        /// Oldest first, limited to the requested period.
        public var transactions: [StockTransaction] = []
    }

    /// Start/end quantities, total increase and decrease, and the running
    /// quantity over time for one item. Moves between folders net to zero.
    func history(of itemID: String, from: Date? = nil, to: Date? = nil) -> ItemHistory {
        let ordered = all(StockTransaction.self).filter { $0.itemID == itemID }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        var h = ItemHistory()
        var running = 0.0
        var started = false
        for t in ordered {
            if let to, t.date > to { break }
            let net = t.netChange
            if let from, t.date < from { running += net; continue }
            if !started {
                h.start = running
                started = true
                let origin = from ?? t.date
                if running != 0 || from != nil { h.points.append(HistoryPoint(date: origin, quantity: running)) }
            }
            running += net
            if net > 0 { h.increase += net } else { h.decrease += -net }
            h.transactions.append(t)
            if let last = h.points.last, last.date == t.date { h.points[h.points.count - 1].quantity = running }
            else { h.points.append(HistoryPoint(date: t.date, quantity: running)) }
        }
        if !started { h.start = running }
        h.end = running
        return h
    }

    // MARK: Alerts and reminders

    struct TriggeredAlert: Identifiable, Hashable, Sendable {
        public var alert: QuantityAlert
        public var item: Item
        public var quantity: Double
        public var id: String { alert.id }
        public var message: String {
            switch alert.condition {
            case .outOfStock: return "\(item.name) is out of stock"
            case .lowStock: return "\(item.name) is low: \(Fmt.units(quantity, unit: item.unit)) left"
            case .nearLowStock: return "\(item.name) is nearly low: \(Fmt.units(quantity, unit: item.unit)) left"
            case .atOrBelowMin:
                return "\(item.name) is at \(Fmt.units(quantity, unit: item.unit)) (min \(Fmt.number(alert.threshold ?? item.minLevel ?? 0)))"
            }
        }
    }

    func isTriggered(_ alert: QuantityAlert) -> Bool {
        guard let item = get(Item.self, alert.itemID) else { return false }
        let q = quantity(of: item.id)
        switch alert.condition {
        case .outOfStock: return q <= 0
        case .lowStock:
            guard let min = item.minLevel, min > 0 else { return false }
            return q <= min
        case .nearLowStock:
            guard let min = item.minLevel, min > 0 else { return false }
            return q <= (min * Self.nearLowMargin).rounded(.up)
        case .atOrBelowMin:
            guard let min = alert.threshold ?? item.minLevel else { return false }
            return q <= min
        }
    }

    /// Alerts currently firing that are addressed to this member.
    func triggeredAlerts(for memberID: String, role: Role) -> [TriggeredAlert] {
        all(QuantityAlert.self).compactMap { alert -> TriggeredAlert? in
            guard alert.recipients.includes(memberID: memberID, role: role, creatorID: alert.createdBy),
                  isTriggered(alert), let item = get(Item.self, alert.itemID) else { return nil }
            return TriggeredAlert(alert: alert, item: item, quantity: quantity(of: item.id))
        }
        .sorted { $0.item.name.lowercased() < $1.item.name.lowercased() }
    }

    /// Open reminders addressed to this member, soonest first.
    func reminders(for memberID: String, role: Role, includeDone: Bool = false) -> [Reminder] {
        all(Reminder.self)
            .filter { (includeDone || !$0.done) && $0.recipients.includes(memberID: memberID, role: role, creatorID: $0.createdBy) }
            .sorted { $0.dueDate < $1.dueDate }
    }

    func dueReminders(for memberID: String, role: Role, now: Date = Date()) -> [Reminder] {
        reminders(for: memberID, role: role).filter { $0.dueDate <= now }
    }
}
