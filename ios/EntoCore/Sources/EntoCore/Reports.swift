import Foundation

public enum ReportKind: String, CaseIterable, Identifiable, Sendable {
    case priceList, stockList, stockValue, reorder, itemCards
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .priceList: return "Price List"; case .stockList: return "Stock List"
        case .stockValue: return "Stock Value"; case .reorder: return "Stock Reorder"; case .itemCards: return "Cards"
        }
    }
    public var summary: String {
        switch self {
        case .priceList: return "Every item with SKU, brand and price."
        case .stockList: return "Quantity on hand per item and location."
        case .stockValue: return "Cost and retail value of stock on hand."
        case .reorder: return "Items at or below their minimum level."
        case .itemCards: return "One card per item with photo and details."
        }
    }
}

public struct ReportTable: Sendable {
    public var title: String
    public var subtitle: String
    public var columns: [String]
    public var rows: [[String]]
    public var footer: [String]?
    /// Column indexes that hold numbers and should be right-aligned.
    public var numeric: Set<Int>
    /// Relative column widths.
    public var weights: [Double]

    public var csv: String {
        var lines = [columns.map(CSV.escape).joined(separator: ",")]
        lines += rows.map { $0.map(CSV.escape).joined(separator: ",") }
        if let footer { lines.append(footer.map(CSV.escape).joined(separator: ",")) }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

public enum CSV {
    public static func escape(_ field: String) -> String {
        if field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}

public extension InventoryData {
    func report(_ kind: ReportKind, filter: ItemFilter = ItemFilter(), now: Date = Date()) -> ReportTable {
        let cur = settings.currencyCode
        let items = self.items(filter: filter, now: now)
        let df = DateFormatter()
        df.dateStyle = .medium
        df.locale = Locale(identifier: "en_US")
        let subtitle = [settings.companyName, df.string(from: now)].filter { !$0.isEmpty }.joined(separator: " · ")
        func money(_ v: Double?) -> String { v.map { Fmt.money($0, currency: cur) } ?? "" }

        switch kind {
        case .priceList:
            return ReportTable(
                title: kind.title, subtitle: subtitle,
                columns: ["Item", "ID", "SKU", "Brand", "Price"],
                rows: items.map { [$0.name, $0.code, $0.sku, $0.brand, money($0.price)] },
                footer: nil, numeric: [4], weights: [3.2, 1.5, 1.4, 1.4, 1.1])
        case .stockList:
            var rows: [[String]] = []
            for item in items {
                let locs = locations(of: item)
                if locs.isEmpty {
                    rows.append([item.name, item.code, item.sku, "—", Fmt.number(0), item.unit])
                }
                for loc in locs {
                    rows.append([item.name, item.code, item.sku, path(ofFolder: loc.folderID), Fmt.number(loc.quantity), item.unit])
                }
            }
            let total = items.reduce(0) { $0 + quantity(of: $1.id) }
            return ReportTable(
                title: kind.title, subtitle: subtitle,
                columns: ["Item", "ID", "SKU", "Location", "Quantity", "Unit"],
                rows: rows, footer: ["Total", "", "", "", Fmt.number(total), ""],
                numeric: [4], weights: [2.8, 1.5, 1.3, 2.4, 1, 0.8])
        case .stockValue:
            var totalCost = 0.0, totalRetail = 0.0, totalQty = 0.0
            let rows = items.map { item -> [String] in
                let q = quantity(of: item.id)
                let costValue = q * (item.cost ?? 0), retail = q * (item.price ?? 0)
                totalCost += costValue; totalRetail += retail; totalQty += q
                return [item.name, item.code, Fmt.number(q), money(item.cost), money(item.price), money(costValue), money(retail)]
            }
            return ReportTable(
                title: kind.title, subtitle: subtitle,
                columns: ["Item", "ID", "Quantity", "Cost", "Price", "Cost Value", "Retail Value"],
                rows: rows, footer: ["Total", "", Fmt.number(totalQty), "", "", money(totalCost), money(totalRetail)],
                numeric: [2, 3, 4, 5, 6], weights: [2.8, 1.4, 0.9, 1, 1, 1.2, 1.2])
        case .reorder:
            let allowed = Set(items.map(\.id))
            let rows = reorderSuggestions().filter { allowed.contains($0.item.id) }.map { s -> [String] in
                let cost = s.item.cost ?? s.item.price
                return [s.item.name, s.item.code, s.item.sku, Fmt.number(s.quantity), Fmt.number(s.minLevel),
                        Fmt.number(s.suggested), money(cost.map { $0 * s.suggested })]
            }
            return ReportTable(
                title: kind.title, subtitle: subtitle,
                columns: ["Item", "ID", "SKU", "On Hand", "Min Level", "Reorder Qty", "Est. Cost"],
                rows: rows, footer: nil, numeric: [3, 4, 5, 6], weights: [2.8, 1.4, 1.3, 0.9, 0.9, 1, 1.1])
        case .itemCards:
            let defs = all(CustomField.self).sorted { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }
            let rows = items.map { item -> [String] in
                [item.name, item.code, item.sku, item.upc, item.serial, item.brand, item.type, money(item.price),
                 money(item.cost), Fmt.number(quantity(of: item.id)), item.unit,
                 item.minLevel.map(Fmt.number) ?? "",
                 item.tagIDs.compactMap { get(Tag.self, $0)?.name }.joined(separator: "; "),
                 locations(of: item).map { "\(path(ofFolder: $0.folderID)): \(Fmt.number($0.quantity))" }.joined(separator: "; "),
                 item.details, item.notes]
                + defs.map { item.fieldValues[$0.id] ?? "" }
            }
            return ReportTable(
                title: "Item Cards", subtitle: subtitle,
                columns: ["Item", "ID", "SKU", "UPC", "Serial", "Brand", "Type", "Price", "Cost", "Quantity", "Unit",
                          "Min Level", "Tags", "Locations", "Description", "Notes"] + defs.map(\.name),
                rows: rows, footer: nil, numeric: [7, 8, 9, 11], weights: [])
        }
    }

    /// Label/value pairs printed on an item card and shown on the detail screen.
    func cardDetails(of item: Item) -> [(label: String, value: String)] {
        let cur = settings.currencyCode
        var out: [(String, String)] = [("ID", item.code)]
        if !item.brand.isEmpty { out.append(("Brand", item.brand)) }
        if !item.type.isEmpty { out.append(("Type", item.type)) }
        if let p = item.price { out.append(("Price", Fmt.money(p, currency: cur))) }
        if let c = item.cost { out.append(("Cost", Fmt.money(c, currency: cur))) }
        if !item.sku.isEmpty { out.append(("SKU", item.sku)) }
        if !item.upc.isEmpty { out.append(("UPC / GTIN", item.upc)) }
        if !item.serial.isEmpty { out.append(("Serial #", item.serial)) }
        for def in all(CustomField.self).sorted(by: { ($0.sortIndex, $0.name) < ($1.sortIndex, $1.name) }) {
            if let v = item.fieldValues[def.id], !v.isEmpty { out.append((def.name, formatted(v, as: def.type))) }
        }
        for f in item.itemFields where !f.value.isEmpty { out.append((f.name, formatted(f.value, as: f.type))) }
        return out
    }

    func formatted(_ value: String, as type: FieldType) -> String {
        switch type {
        case .amount: return Double(value).map { Fmt.money($0, currency: settings.currencyCode) } ?? value
        case .number: return Double(value).map(Fmt.number) ?? value
        default: return value
        }
    }
}

public enum Barcodes {
    /// Validates the check digit of a UPC-A, EAN-8, EAN-13 or GTIN-14 code.
    public static func isValidGTIN(_ code: String) -> Bool {
        let digits = code.compactMap(\.wholeNumberValue)
        guard digits.count == code.count, [8, 12, 13, 14].contains(digits.count) else { return false }
        let body = digits.dropLast().reversed()
        var sum = 0
        for (i, d) in body.enumerated() { sum += d * (i % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10 == digits.last!
    }

    /// Code 128 can only carry printable ASCII.
    public static func canEncodeCode128(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value < 127 }
    }

    /// The value encoded on a label: the item's own barcode when it has one, else its internal ID.
    public static func labelPayload(for item: Item, type: CodeType) -> String {
        switch type {
        case .qr: return item.code
        case .code128:
            for candidate in [item.upc, item.sku] where canEncodeCode128(candidate) { return candidate }
            return item.code
        }
    }
}

public enum LabelLayout {
    public struct Sheet: Equatable, Sendable {
        public var columns: Int
        public var rows: Int
        public var marginX: Double
        public var marginY: Double
        public var gapX: Double
        public var gapY: Double
        public var perPage: Int { columns * rows }
    }

    /// How many labels of the given size fit on a page, centred, with a small gutter.
    public static func sheet(labelWidth: Double, labelHeight: Double, pageWidth: Double, pageHeight: Double,
                             minMargin: Double = 9, gap: Double = 6) -> Sheet {
        let cols = max(1, Int((pageWidth - 2 * minMargin + gap) / (labelWidth + gap)))
        let rows = max(1, Int((pageHeight - 2 * minMargin + gap) / (labelHeight + gap)))
        let usedW = Double(cols) * labelWidth + Double(cols - 1) * gap
        let usedH = Double(rows) * labelHeight + Double(rows - 1) * gap
        return Sheet(columns: cols, rows: rows, marginX: max(0, (pageWidth - usedW) / 2),
                     marginY: max(0, (pageHeight - usedH) / 2), gapX: gap, gapY: gap)
    }

    public static func pageCount(labels: Int, perPage: Int) -> Int {
        guard labels > 0, perPage > 0 else { return 0 }
        return (labels + perPage - 1) / perPage
    }
}
