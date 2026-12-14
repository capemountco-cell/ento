import Foundation

/// An optional starter inventory (a coffee shop and cocktail bar) so a new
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
        let backOfHouse = folder("Back of House", nil, 0)
        let dryStorage = folder("Dry Storage", backOfHouse, 0)
        let coffeeShelving = folder("Coffee Shelving", dryStorage, 0)
        let shelfC1 = folder("Shelf C1", coffeeShelving, 0)
        let shelfC2 = folder("Shelf C2", coffeeShelving, 1)
        let mixers = folder("Syrups & Mixers", dryStorage, 1)
        let liquorRoom = folder("Liquor Room", backOfHouse, 1)
        let coffeeBar = folder("Coffee Bar", nil, color: "2B5CF6", 1)
        let backBar = folder("Back Bar", nil, color: "22B573", 2)

        func tag(_ name: String, _ color: String) -> Tag {
            let t = Tag(name: name, colorHex: color); d.save(t, now: start); return t
        }
        let coffee = tag("Coffee", "3B82F6")
        let spirits = tag("Spirits", "6A28F0")
        let wine = tag("Beer & Wine", "F59E0B")
        let mixer = tag("Mixers", "22B573")
        let perishable = tag("Perishable", "EF4444")

        func field(_ name: String, _ type: FieldType, _ options: [String] = [], _ index: Int) -> CustomField {
            let f = CustomField(name: name, type: type, options: options, sortIndex: index)
            d.save(f, now: start); return f
        }
        let batch = field("Batch / Lot Number", .barcode, [], 0)
        let abv = field("ABV (%)", .number, [], 1)
        let size = field("Bottle Size (ml)", .number, [], 2)
        let category = field("Category", .list, ["Whole Bean", "Spirit", "Liqueur", "Vermouth", "Wine", "Beer", "Mixer", "Dairy"], 3)
        let origin = field("Origin / Region", .text, [], 4)
        _ = field("Open Bottle on Bar", .list, ["Yes", "No"], 5)
        _ = field("Replacement Cost", .amount, [], 6)
        _ = field("Storage Notes", .notes, [], 7)

        struct Seed {
            var name: String, brand: String, type: String, price: Double, cost: Double, sku: String, upc: String
            var tags: [Tag], min: Double?, stock: [(Folder?, Double)], values: [String: String]
        }
        let seeds: [Seed] = [
            Seed(name: "Espresso Beans - House Blend, 5 lb", brand: "Counter Culture", type: "Coffee", price: 68.0, cost: 49.5,
                 sku: "CF-ESP-HB5", upc: "036000291452", tags: [coffee, perishable], min: 6,
                 stock: [(coffeeBar, 4), (backBar, 2), (shelfC1, 12)],
                 values: [category.id: "Whole Bean", origin.id: "Colombia / Ethiopia blend"]),
            Seed(name: "Oat Milk - Barista Edition, 32 oz", brand: "Oatly", type: "Dairy & Alt Milk", price: 4.99, cost: 3.1,
                 sku: "DA-OAT-32", upc: "012345678905", tags: [coffee], min: 6,
                 stock: [(shelfC2, 5), (backBar, 3)], values: [category.id: "Dairy"]),
            Seed(name: "Vanilla Syrup - 750 ml", brand: "Monin", type: "Syrups", price: 11.5, cost: 7.25,
                 sku: "SY-VAN-750", upc: "", tags: [coffee, mixer], min: 4, stock: [(mixers, 7), (backBar, 3)],
                 values: [size.id: "750", category.id: "Mixer"]),
            Seed(name: "Decaf Espresso Beans - 5 lb", brand: "Counter Culture", type: "Coffee", price: 72.0, cost: 52.0,
                 sku: "CF-DEC-05", upc: "", tags: [coffee, perishable], min: 3, stock: [(coffeeBar, 2), (shelfC1, 4)],
                 values: [category.id: "Whole Bean"]),
            Seed(name: "Vodka - Tito's Handmade, 1 L", brand: "Tito's", type: "Spirits", price: 32.0, cost: 24.5,
                 sku: "SP-VOD-TT1", upc: "", tags: [spirits], min: 3, stock: [(liquorRoom, 10), (backBar, 4)],
                 values: [abv.id: "40", size.id: "1000", category.id: "Spirit", origin.id: "Texas, USA"]),
            Seed(name: "Simple Syrup - 1 L", brand: "House Made", type: "Syrups", price: 6.0, cost: 1.8,
                 sku: "SY-SIM-1L", upc: "", tags: [mixer, perishable], min: 6, stock: [(mixers, 5)],
                 values: [size.id: "1000", category.id: "Mixer"]),
            Seed(name: "Single-Origin Beans - Ethiopia Guji, 12 oz", brand: "Counter Culture", type: "Coffee", price: 21.0,
                 cost: 12.75, sku: "CF-SO-ETH12", upc: "4006381333931", tags: [coffee, perishable], min: 10,
                 stock: [(shelfC1, 18), (coffeeBar, 6)],
                 values: [batch.id: "LOT-24081", category.id: "Whole Bean", origin.id: "Guji, Ethiopia"]),
            Seed(name: "Sweet Vermouth - Carpano Antica, 1 L", brand: "Carpano", type: "Vermouth & Wine", price: 38.5,
                 cost: 29.0, sku: "WN-VER-CA1", upc: "", tags: [wine, perishable], min: 2, stock: [(liquorRoom, 6)],
                 values: [batch.id: "LOT-23977", abv.id: "16.5", size.id: "1000", category.id: "Vermouth",
                          origin.id: "Piedmont, Italy"]),
            Seed(name: "Hot Cups - 12 oz, Sleeve of 50", brand: "Solo", type: "Service Supplies", price: 7.25, cost: 4.1,
                 sku: "SS-CUP-12", upc: "", tags: [coffee], min: 12, stock: [(shelfC1, 30), (coffeeBar, 10)], values: [:]),
            Seed(name: "Prosecco - Brut, 750 ml", brand: "La Marca", type: "Vermouth & Wine", price: 17.0, cost: 11.5,
                 sku: "WN-PRO-750", upc: "", tags: [wine], min: 4, stock: [(liquorRoom, 9)],
                 values: [abv.id: "11", size.id: "750", category.id: "Wine", origin.id: "Veneto, Italy"]),
            Seed(name: "Tonic Water - 200 ml Bottle", brand: "Fever-Tree", type: "Mixers", price: 1.75, cost: 1.05,
                 sku: "MX-TON-200", upc: "", tags: [mixer], min: 20, stock: [(shelfC2, 36), (backBar, 12)],
                 values: [size.id: "200", category.id: "Mixer"]),
            Seed(name: "Coffee Liqueur - Cold Brew, 750 ml", brand: "Mr Black", type: "Liqueurs", price: 39.0, cost: 27.0,
                 sku: "LQ-COF-MB7", upc: "", tags: [spirits, coffee], min: 3, stock: [(liquorRoom, 0)],
                 values: [abv.id: "25", size.id: "750", category.id: "Liqueur", origin.id: "Australia"]),
            Seed(name: "Tequila Blanco - Espolòn, 750 ml", brand: "Espolòn", type: "Spirits", price: 29.0, cost: 21.0,
                 sku: "SP-TEQ-ES7", upc: "", tags: [spirits], min: 6, stock: [(liquorRoom, 14)],
                 values: [abv.id: "40", size.id: "750", category.id: "Spirit", origin.id: "Jalisco, Mexico"]),
            Seed(name: "Aromatic Bitters - 200 ml", brand: "Angostura", type: "Mixers", price: 13.25, cost: 8.9,
                 sku: "MX-BIT-200", upc: "", tags: [mixer], min: 3, stock: [(mixers, 8)],
                 values: [abv.id: "44.7", size.id: "200", category.id: "Mixer"]),
        ]

        var created: [Item] = []
        for (i, s) in seeds.enumerated() {
            let when = start.addingTimeInterval(Double(i) * 600)
            var item = Item(name: s.name, brand: s.brand, type: s.type, price: s.price, cost: s.cost, sku: s.sku,
                            upc: s.upc, tagIDs: s.tags.map(\.id), folderIDs: s.stock.compactMap { $0.0?.id },
                            minLevel: s.min, fieldValues: s.values, createdAt: when)
            if i == 0 { item.notes = "Store sealed, away from heat. Use within three weeks of roast date." }
            if i == 11 { item.flagged = true; item.notes = "Supplier back-ordered until next month." }
            d.save(item, now: when)
            for (f, q) in s.stock where q > 0 {
                _ = try? d.stockIn(itemID: item.id, quantity: q, to: f?.id, reason: "Opening stock", actor: actor, now: when)
            }
            created.append(item)
        }

        let espresso = created[0], guji = created[6], cups = created[8], tonic = created[10], oatMilk = created[1]
        let crew = [Actor(id: "sample-sofia", name: "Sofia Martinez"), Actor(id: "sample-daniel", name: "Daniel Kim"),
                    Actor(id: "sample-marcus", name: "Marcus Johnson")]
        _ = try? d.stockOut(itemID: cups.id, quantity: 6, from: shelfC1.id, reason: "Weekend service", actor: crew[2], now: now.addingTimeInterval(-21 * day))
        _ = try? d.stockIn(itemID: guji.id, quantity: 12, to: shelfC1.id, reason: "PO 5521 received", actor: crew[1], now: now.addingTimeInterval(-16 * day))
        _ = try? d.stockOut(itemID: guji.id, quantity: 9, from: shelfC1.id, reason: "Retail bags sold", actor: crew[2], now: now.addingTimeInterval(-11 * day))
        _ = try? d.adjust(itemID: tonic.id, to: 30, in: shelfC2.id, reason: "Broken bottles written off", actor: crew[0], now: now.addingTimeInterval(-8 * day))
        _ = try? d.count(itemID: oatMilk.id, counted: 5, in: shelfC2.id, reason: "Monthly count", actor: crew[0], now: now.addingTimeInterval(-6 * day))
        _ = try? d.stockOut(itemID: cups.id, quantity: 4, from: shelfC1.id, reason: "Morning rush", actor: crew[2], now: now.addingTimeInterval(-4 * day))
        _ = try? d.stockIn(itemID: guji.id, quantity: 2, to: shelfC1.id, reason: "PO 5560 received", actor: crew[1], now: now.addingTimeInterval(-2 * day))
        _ = try? d.move(itemID: espresso.id, quantity: 4, from: shelfC1.id, to: coffeeBar.id, reason: "Restock the coffee bar", actor: crew[0], now: now.addingTimeInterval(-1 * day))

        func list(_ name: String, _ parent: ItemList? = nil, color: String, items: [Item], _ index: Int) -> ItemList {
            let l = ItemList(name: name, parentID: parent?.id, colorHex: color, itemIDs: items.map(\.id), sortIndex: index)
            d.save(l, now: start); return l
        }
        let coffeeProgram = list("Coffee Program", color: "22B8A7", items: [guji, cups, oatMilk], 0)
        _ = list("Espresso Station", coffeeProgram, color: "22B8A7", items: [espresso, created[3], oatMilk], 0)
        _ = list("Syrups & Add-Ins", coffeeProgram, color: "EF4444", items: [created[2], created[5]], 1)
        let ext = list("Cocktail Program", color: "3B82F6", items: [created[7]], 1)
        _ = list("Espresso Martini", ext, color: "F59E0B", items: [created[4], created[11], espresso], 0)
        _ = list("Spritz & Highballs", ext, color: "22B573", items: [created[9], tonic, created[13]], 1)
        _ = list("Weekend Event Loadout", color: "A855F7", items: [created[12], created[4], tonic, cups], 2)

        d.save(QuantityAlert(itemID: guji.id, condition: .lowStock, recipients: Recipients(includeSelf: true, owners: true),
                             createdBy: actor.id), now: start)
        d.save(QuantityAlert(itemID: created[11].id, condition: .outOfStock, recipients: Recipients(includeSelf: true, admins: true),
                             createdBy: actor.id), now: start)
        d.save(QuantityAlert(itemID: created[5].id, condition: .atOrBelowMin, threshold: 6, recipients: Recipients(),
                             createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[7].id, title: "Opened vermouth: use or discard", kind: .expiration,
                        dueDate: now.addingTimeInterval(20 * day), createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[11].id, title: "Follow up on coffee liqueur back-order", kind: .followUp,
                        dueDate: now.addingTimeInterval(2 * day), createdBy: actor.id), now: start)
        d.save(Reminder(itemID: created[5].id, title: "Make a new batch of simple syrup", kind: .restock,
                        dueDate: now.addingTimeInterval(-1 * day), createdBy: actor.id), now: start)

        d.save(Workflow(kind: .pickList, name: "Coffee bar morning setup", fromFolderID: shelfC1.id,
                        lines: [WorkflowLine(itemID: guji.id, quantity: 3), WorkflowLine(itemID: cups.id, quantity: 4),
                                WorkflowLine(itemID: espresso.id, quantity: 2)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-3600)), now: now.addingTimeInterval(-3600))
        d.save(Workflow(kind: .restockList, name: "Weekly back bar restock", toFolderID: backBar.id,
                        lines: [WorkflowLine(itemID: tonic.id, quantity: 6), WorkflowLine(itemID: oatMilk.id, quantity: 2)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-7200)), now: now.addingTimeInterval(-7200))
        d.save(Workflow(kind: .stockCount, name: "Liquor room count", toFolderID: liquorRoom.id,
                        lines: [WorkflowLine(itemID: created[4].id), WorkflowLine(itemID: created[11].id),
                                WorkflowLine(itemID: created[12].id)],
                        createdBy: actor.id, createdAt: now.addingTimeInterval(-10800)), now: now.addingTimeInterval(-10800))
        d.settings = TeamSettings(currencyCode: "USD", companyName: "", updatedAt: Date(timeIntervalSince1970: 0))
        return d
    }
}
