import Foundation

/// An optional starter inventory (a painting contractor's stockroom) so a new
/// user can explore every feature before entering their own stock.
public enum SampleData {
    public static func make(actor: Actor, now: Date = Date()) -> InventoryData {
        var d = InventoryData()
        let day = 86400.0
        let start = now.addingTimeInterval(-45 * day)

        func folder(_ name: String, _ parent: Folder? = nil, color: String = "3B82F6", _ index: Int = 0) -> Folder {
            let f = Folder(name: name, parentID: parent?.id, colorHex: color, sortIndex: index)
            d.save(f, now: start)
            return f
        }
        let warehouse = folder("Warehouse", nil, 0)
        let zoneA = folder("Zone A", warehouse, 0)
        let area1 = folder("Area 1", zoneA, 0)
        let binA1 = folder("Bin A1", area1, 0)
        let binA2 = folder("Bin A2", area1, 1)
        let area2 = folder("Area 2", zoneA, 1)
        let zoneB = folder("Zone B", warehouse, 1)
        let workshop = folder("Workshop", nil, color: "2B5CF6", 1)
        let vanA = folder("Van A", nil, color: "22B573", 2)

        func tag(_ name: String, _ color: String) -> Tag {
            let t = Tag(name: name, colorHex: color); d.save(t, now: start); return t
        }
        let waterBased = tag("Water-Based", "3B82F6")
        let interior = tag("Interior", "6A28F0")
        let exterior = tag("Exterior", "F59E0B")
        let trim = tag("Trim", "22B573")
        let safety = tag("Safety", "EF4444")

        func field(_ name: String, _ type: FieldType, _ options: [String] = [], _ index: Int) -> CustomField {
            let f = CustomField(name: name, type: type, options: options, sortIndex: index)
            d.save(f, now: start); return f
        }
        let batch = field("Batch / Lot Number", .barcode, [], 0)
        let coverage = field("Coverage (sq ft)", .number, [], 1)
        let dryTime = field("Dry Time (hrs)", .number, [], 2)
        let finish = field("Finish", .list, ["Flat", "Eggshell", "Satin", "Semi-Gloss", "Gloss"], 3)
        let paintColor = field("Paint Color", .text, [], 4)
        _ = field("Primer Required", .list, ["Yes", "No"], 5)
        _ = field("Replacement Cost", .amount, [], 6)
        _ = field("Handling Notes", .notes, [], 7)

        struct Seed {
            var name: String, brand: String, type: String, price: Double, cost: Double, sku: String, upc: String
            var tags: [Tag], min: Double?, stock: [(Folder?, Double)], values: [String: String]
        }
        let seeds: [Seed] = [
            Seed(name: "2.5 in Angled Sash Brush", brand: "Purdy", type: "Brushes", price: 18.99, cost: 9.4,
                 sku: "BR-ANG-25", upc: "036000291452", tags: [waterBased, interior, trim], min: 6,
                 stock: [(workshop, 14), (vanA, 6), (binA1, 24)], values: [:]),
            Seed(name: "Bucket - Mixing", brand: "Leaktite", type: "Supplies", price: 6.49, cost: 2.8,
                 sku: "SP-BKT-05", upc: "012345678905", tags: [interior, exterior], min: 4,
                 stock: [(binA2, 5), (vanA, 3)], values: [:]),
            Seed(name: "Canvas Drop Cloth - 12 x 15 ft", brand: "Trimaco", type: "Protection", price: 34.0, cost: 17.5,
                 sku: "PR-CDC-1215", upc: "", tags: [interior], min: 4, stock: [(area2, 7), (vanA, 3)], values: [:]),
            Seed(name: "Caulk Gun - Paintable White", brand: "DAP", type: "Tools", price: 12.75, cost: 6.1,
                 sku: "TL-CLK-01", upc: "", tags: [trim], min: 5, stock: [(workshop, 8), (binA1, 4)], values: [:]),
            Seed(name: "Extension Pole - 6 ft", brand: "Wooster", type: "Tools", price: 29.5, cost: 15.0,
                 sku: "TL-EXT-06", upc: "", tags: [interior, exterior], min: 3, stock: [(zoneB, 10), (vanA, 4)], values: [:]),
            Seed(name: "Floor Protection Paper - 24 in", brand: "Trimaco", type: "Protection", price: 21.0, cost: 11.25,
                 sku: "PR-FPP-24", upc: "", tags: [interior], min: 6, stock: [(area2, 5)], values: [:]),
            Seed(name: "Interior Wall Paint - Bright White", brand: "Benjamin Moore", type: "Paint", price: 46.99,
                 cost: 28.0, sku: "PT-INT-BW1", upc: "4006381333931", tags: [waterBased, interior], min: 10,
                 stock: [(binA1, 18), (workshop, 6)],
                 values: [batch.id: "LOT-24081", coverage.id: "400", dryTime.id: "2", finish.id: "Eggshell",
                          paintColor.id: "Bright White OC-65"]),
            Seed(name: "Exterior Paint - Slate Gray", brand: "Sherwin-Williams", type: "Paint", price: 58.5,
                 cost: 36.2, sku: "PT-EXT-SG5", upc: "", tags: [exterior], min: 8, stock: [(binA2, 6)],
                 values: [batch.id: "LOT-23977", coverage.id: "350", dryTime.id: "4", finish.id: "Satin",
                          paintColor.id: "Slate Gray SW-7067"]),
            Seed(name: "Roller Cover - 9 in, 3/8 in Nap", brand: "Wooster", type: "Rollers", price: 7.25, cost: 3.1,
                 sku: "RL-CVR-938", upc: "", tags: [waterBased, interior], min: 12, stock: [(binA1, 30), (vanA, 10)], values: [:]),
            Seed(name: "Roller Frame - 9 in", brand: "Wooster", type: "Rollers", price: 9.99, cost: 4.75,
                 sku: "RL-FRM-09", upc: "", tags: [interior, exterior], min: 4, stock: [(workshop, 9)], values: [:]),
            Seed(name: "Painter's Tape - 1.5 in", brand: "ScotchBlue", type: "Supplies", price: 8.49, cost: 4.2,
                 sku: "SP-TPE-15", upc: "", tags: [trim, interior], min: 20, stock: [(binA2, 36), (vanA, 12)], values: [:]),
            Seed(name: "Respirator - Half Mask", brand: "3M", type: "Safety", price: 39.0, cost: 22.0,
                 sku: "SF-RSP-HM", upc: "", tags: [safety], min: 3, stock: [(zoneB, 0)], values: [:]),
            Seed(name: "Safety Glasses - Clear", brand: "3M", type: "Safety", price: 6.0, cost: 2.4,
                 sku: "SF-GLS-CL", upc: "", tags: [safety], min: 6, stock: [(zoneB, 14)], values: [:]),
            Seed(name: "Sanding Sponge - Medium Grit", brand: "3M", type: "Supplies", price: 4.25, cost: 1.9,
                 sku: "SP-SND-MD", upc: "", tags: [], min: 10, stock: [(area2, 22)], values: [:]),
        ]

        var created: [Item] = []
        for (i, s) in seeds.enumerated() {
            let when = start.addingTimeInterval(Double(i) * 600)
            var item = Item(name: s.name, brand: s.brand, type: s.type, price: s.price, cost: s.cost, sku: s.sku,
                            upc: s.upc, tagIDs: s.tags.map(\.id), folderIDs: s.stock.compactMap { $0.0?.id },
                            minLevel: s.min, fieldValues: s.values, createdAt: when)
            if i == 0 { item.notes = "Clean with warm soapy water. Hang to dry." }
            if i == 11 { item.flagged = true; item.notes = "Supplier back-ordered until next month." }
            d.save(item, now: when)
            for (f, q) in s.stock where q > 0 {
                _ = try? d.stockIn(itemID: item.id, quantity: q, to: f?.id, reason: "Opening stock", actor: actor, now: when)
            }
            created.append(item)
        }

        let brush = created[0], wallPaint = created[6], cover = created[8], tape = created[10], bucket = created[1]
        let crew = [Actor(id: "sample-sofia", name: "Sofia Martinez"), Actor(id: "sample-daniel", name: "Daniel Kim"),
                    Actor(id: "sample-marcus", name: "Marcus Johnson")]
        _ = try? d.stockOut(itemID: cover.id, quantity: 6, from: binA1.id, reason: "Job #1042", actor: crew[2], now: now.addingTimeInterval(-21 * day))
        _ = try? d.stockIn(itemID: wallPaint.id, quantity: 12, to: binA1.id, reason: "PO 5521 received", actor: crew[1], now: now.addingTimeInterval(-16 * day))
        _ = try? d.stockOut(itemID: wallPaint.id, quantity: 9, from: binA1.id, reason: "Job #1047", actor: crew[2], now: now.addingTimeInterval(-11 * day))
        _ = try? d.adjust(itemID: tape.id, to: 30, in: binA2.id, reason: "Damaged rolls written off", actor: crew[0], now: now.addingTimeInterval(-8 * day))
        _ = try? d.count(itemID: bucket.id, counted: 5, in: binA2.id, reason: "Monthly count", actor: crew[0], now: now.addingTimeInterval(-6 * day))
        _ = try? d.stockOut(itemID: cover.id, quantity: 4, from: binA1.id, reason: "Job #1051", actor: crew[2], now: now.addingTimeInterval(-4 * day))
        _ = try? d.stockIn(itemID: wallPaint.id, quantity: 2, to: binA1.id, reason: "PO 5560 received", actor: crew[1], now: now.addingTimeInterval(-2 * day))
        _ = try? d.move(itemID: brush.id, quantity: 4, from: binA1.id, to: workshop.id, reason: "Restock workshop", actor: crew[0], now: now.addingTimeInterval(-1 * day))

        func list(_ name: String, _ parent: ItemList? = nil, color: String, items: [Item], _ index: Int) -> ItemList {
            let l = ItemList(name: name, parentID: parent?.id, colorHex: color, itemIDs: items.map(\.id), sortIndex: index)
            d.save(l, now: start); return l
        }
        let repaint = list("Interior Repaint", color: "22B8A7", items: [wallPaint, cover, created[9]], 0)
        _ = list("Trim & Detail Kit", repaint, color: "22B8A7", items: [brush, created[3], tape], 0)
        _ = list("Wall Prep & Touch-Ups", repaint, color: "EF4444", items: [created[13], created[2], created[5]], 1)
        let ext = list("Exterior Projects", color: "3B82F6", items: [created[7]], 1)
        _ = list("Sprayer & Ladder Gear", ext, color: "F59E0B", items: [created[4]], 0)
        _ = list("Protection & Safety", ext, color: "22B573", items: [created[11], created[12]], 1)
        _ = list("Truck Loadout", color: "A855F7", items: [bucket, cover, tape, brush], 2)

        d.save(QuantityAlert(itemID: wallPaint.id, condition: .lowStock, recipients: Recipients(includeSelf: true, owners: true),
                             createdBy: actor.id), now: start)
        d.save(QuantityAlert(itemID: created[11].id, condition: .outOfStock, recipients: Recipients(includeSelf: true, admins: true),
                             createdBy: actor.id), now: start)
        d.save(QuantityAlert(itemID: created[5].id, condition: .atOrBelowMin, threshold: 6, recipients: Recipients(),
                             createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[7].id, title: "Exterior paint lot expires", kind: .expiration,
                        dueDate: now.addingTimeInterval(20 * day), createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[11].id, title: "Follow up on respirator back-order", kind: .followUp,
                        dueDate: now.addingTimeInterval(2 * day), createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[5].id, title: "Reorder floor protection paper", kind: .restock,
                        dueDate: now.addingTimeInterval(-1 * day), createdBy: actor.id), now: start)

        d.save(Workflow(kind: .pickList, name: "Job #1058 – Hallway repaint", fromFolderID: binA1.id,
                        lines: [WorkflowLine(itemID: wallPaint.id, quantity: 3), WorkflowLine(itemID: cover.id, quantity: 4),
                                WorkflowLine(itemID: brush.id, quantity: 2)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-3600)), now: now.addingTimeInterval(-3600))
        d.save(Workflow(kind: .restockList, name: "Weekly van restock", toFolderID: vanA.id,
                        lines: [WorkflowLine(itemID: tape.id, quantity: 6), WorkflowLine(itemID: bucket.id, quantity: 2)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-7200)), now: now.addingTimeInterval(-7200))
        d.save(Workflow(kind: .stockCount, name: "Zone B cycle count", toFolderID: zoneB.id,
                        lines: [WorkflowLine(itemID: created[4].id), WorkflowLine(itemID: created[11].id),
                                WorkflowLine(itemID: created[12].id)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-10800)), now: now.addingTimeInterval(-10800))
        d.settings = TeamSettings(currencyCode: "USD", companyName: "", updatedAt: Date(timeIntervalSince1970: 0))
        return d
    }
}
