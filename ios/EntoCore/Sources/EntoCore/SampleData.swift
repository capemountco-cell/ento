import Foundation

/// Optional starter inventories so a new user can explore every feature
/// before entering their own stock: one for a café and one for a bar.
public enum SampleData {
    public enum Kind: String, CaseIterable, Sendable {
        case cafe, bar

        public var title: String { self == .cafe ? "Café" : "Bar" }
        public var inventoryName: String { self == .cafe ? "Test Café" : "Test Bar" }
        public var summary: String {
            switch self {
            case .cafe: return "Beans, milk, syrups, tea, pastries and cups"
            case .bar: return "Spirits, wine, beer, mixers and garnishes"
            }
        }
    }

    public static func make(_ kind: Kind, actor: Actor, now: Date = Date()) -> InventoryData {
        var b = Builder(actor: actor, now: now)
        switch kind {
        case .cafe: cafe(&b)
        case .bar: bar(&b)
        }
        b.d.settings = TeamSettings(currencyCode: "USD", companyName: "", updatedAt: Date(timeIntervalSince1970: 0))
        return b.d
    }

    // MARK: Café

    private static func cafe(_ b: inout Builder) {
        let backRoom = b.folder("Back Room", 0)
        let dry = b.folder("Dry Storage", in: backRoom, 0)
        let shelfA = b.folder("Shelf A - Coffee", in: dry, 0)
        let shelfB = b.folder("Shelf B - Tea & Syrups", in: dry, 1)
        let paper = b.folder("Paper Goods", in: dry, 2)
        let fridge = b.folder("Walk-in Fridge", in: backRoom, 1)
        let counter = b.folder("Espresso Bar", color: "2B5CF6", 1)
        let pastry = b.folder("Pastry Case", color: "F59E0B", 2)
        let retail = b.folder("Retail Shelf", color: "22B573", 3)

        let coffee = b.tag("Coffee", "3B82F6")
        let tea = b.tag("Tea", "22B573")
        let dairy = b.tag("Dairy & Alt Milk", "22B8A7")
        let bakery = b.tag("Bakery", "F59E0B")
        let perishable = b.tag("Perishable", "EF4444")
        let retailTag = b.tag("Retail", "6A28F0")
        let packaging = b.tag("Packaging", "64748B")

        let lot = b.field("Batch / Lot Number", .barcode, [], 0)
        let roast = b.field("Roast Date", .text, [], 1)
        let category = b.field("Category", .list, ["Whole Bean", "Tea", "Dairy", "Syrup", "Bakery", "Packaging"], 2)
        let origin = b.field("Origin / Region", .text, [], 3)
        let supplier = b.field("Supplier", .list, ["Counter Culture", "Restaurant Depot", "Local Dairy", "House Made"], 4)
        _ = b.field("Replacement Cost", .amount, [], 5)
        _ = b.field("Storage Notes", .notes, [], 6)

        let espresso = b.item("Espresso Beans - House Blend, 5 lb", brand: "Counter Culture", type: "Coffee", price: 68, cost: 49.5,
                              sku: "CF-ESP-HB5", upc: "036000291452", tags: [coffee, perishable], min: 6,
                              stock: [(counter, 4), (shelfA, 14)],
                              values: [category.id: "Whole Bean", origin.id: "Colombia / Ethiopia blend", roast.id: "Roasted weekly",
                                       supplier.id: "Counter Culture"],
                              notes: "Store sealed, away from heat. Use within three weeks of roast date.")
        let decaf = b.item("Decaf Espresso Beans - 5 lb", brand: "Counter Culture", type: "Coffee", price: 72, cost: 52,
                           sku: "CF-DEC-05", tags: [coffee, perishable], min: 3, stock: [(counter, 2), (shelfA, 4)],
                           values: [category.id: "Whole Bean", supplier.id: "Counter Culture"])
        let guji = b.item("Single-Origin Beans - Ethiopia Guji, 12 oz", brand: "Counter Culture", type: "Retail Coffee", price: 21,
                          cost: 12.75, sku: "CF-SO-ETH12", upc: "4006381333931", tags: [coffee, retailTag, perishable], min: 10,
                          stock: [(shelfA, 18), (retail, 6)],
                          values: [lot.id: "LOT-24081", category.id: "Whole Bean", origin.id: "Guji, Ethiopia"])
        let coldBrew = b.item("Cold Brew Concentrate - 1 gal", brand: "House Made", type: "Coffee", price: 24, cost: 6.5,
                              sku: "CF-CB-1G", tags: [coffee, perishable], min: 4, stock: [(fridge, 5)],
                              values: [supplier.id: "House Made"])
        let milk = b.item("Whole Milk - 1 gal", brand: "Clover", type: "Dairy & Alt Milk", price: 5.49, cost: 3.6,
                          sku: "DA-WHL-1G", upc: "012345678905", tags: [dairy, perishable], min: 8, stock: [(fridge, 10), (counter, 2)],
                          values: [category.id: "Dairy", supplier.id: "Local Dairy"])
        let oat = b.item("Oat Milk - Barista Edition, 32 oz", brand: "Oatly", type: "Dairy & Alt Milk", price: 4.99, cost: 3.1,
                         sku: "DA-OAT-32", tags: [dairy], min: 12, stock: [(shelfB, 6), (counter, 2)],
                         values: [category.id: "Dairy", supplier.id: "Restaurant Depot"])
        let vanilla = b.item("Vanilla Syrup - 750 ml", brand: "Monin", type: "Syrups & Sauces", price: 11.5, cost: 7.25,
                             sku: "SY-VAN-750", tags: [coffee], min: 4, stock: [(shelfB, 7), (counter, 2)],
                             values: [category.id: "Syrup"])
        let caramel = b.item("Caramel Sauce - 64 oz", brand: "Ghirardelli", type: "Syrups & Sauces", price: 19, cost: 13.4,
                             sku: "SY-CAR-64", tags: [coffee], min: 2, stock: [(shelfB, 3), (counter, 1)],
                             values: [category.id: "Syrup"])
        let matcha = b.item("Matcha Powder - Ceremonial, 100 g", brand: "Ippodo", type: "Tea", price: 32, cost: 22,
                            sku: "TE-MAT-100", tags: [tea], min: 3, stock: [(shelfB, 0)],
                            values: [category.id: "Tea", origin.id: "Uji, Japan"],
                            notes: "Supplier back-ordered until next month.", flagged: true)
        let chai = b.item("Chai Concentrate - 32 oz", brand: "Oregon Chai", type: "Tea", price: 6.75, cost: 4.2,
                          sku: "TE-CHA-32", tags: [tea], min: 6, stock: [(shelfB, 9), (counter, 2)], values: [category.id: "Tea"])
        _ = b.item("English Breakfast Tea - 100 Sachets", brand: "Rishi", type: "Tea", price: 28, cost: 18.5,
                   sku: "TE-ENG-100", tags: [tea, retailTag], min: 2, stock: [(shelfB, 4)],
                   values: [category.id: "Tea", origin.id: "Assam, India"])
        let croissant = b.item("Butter Croissants - Frozen, Case of 24", brand: "Bridor", type: "Bakery", price: 36, cost: 24,
                               sku: "BK-CRO-24", tags: [bakery, perishable], min: 2, stock: [(fridge, 3), (pastry, 1)],
                               values: [lot.id: "LOT-23977", category.id: "Bakery"])
        let hotCups = b.item("Hot Cups - 12 oz, Sleeve of 50", brand: "Solo", type: "Packaging", price: 7.25, cost: 4.1,
                             sku: "PK-HOT-12", tags: [packaging], min: 12, stock: [(paper, 30), (counter, 10)],
                             values: [category.id: "Packaging"])
        let coldCups = b.item("Cold Cups & Lids - 16 oz, Sleeve of 50", brand: "Fabri-Kal", type: "Packaging", price: 9.5, cost: 5.8,
                              sku: "PK-CLD-16", tags: [packaging], min: 10, stock: [(paper, 22), (counter, 6)],
                              values: [category.id: "Packaging"])

        let (sofia, daniel, marcus) = b.crew
        b.out(hotCups, 6, from: paper, "Weekend service", marcus, daysAgo: 21)
        b.receive(guji, 12, to: shelfA, "PO 5521 received", daniel, daysAgo: 16)
        b.out(guji, 9, from: shelfA, "Retail bags sold", marcus, daysAgo: 11)
        b.adjust(milk, to: 8, in: fridge, "Two gallons past date, discarded", sofia, daysAgo: 8)
        b.count(oat, 6, in: shelfB, "Monthly count", sofia, daysAgo: 6)
        b.out(hotCups, 4, from: paper, "Morning rush", marcus, daysAgo: 4)
        b.receive(coldBrew, 3, to: fridge, "Batch brewed", daniel, daysAgo: 2)
        b.move(espresso, 4, from: shelfA, to: counter, "Restock the espresso bar", sofia, daysAgo: 1)

        let drinks = b.list("Espresso Drinks", color: "22B8A7", [espresso, decaf, milk, oat], 0)
        _ = b.list("Flavoured Lattes", in: drinks, color: "EF4444", [vanilla, caramel, chai], 0)
        _ = b.list("Iced & Cold Brew", in: drinks, color: "3B82F6", [coldBrew, coldCups, oat], 1)
        _ = b.list("Morning Open Checklist", color: "F59E0B", [espresso, milk, croissant, hotCups], 1)
        _ = b.list("Weekly Supplier Order", color: "A855F7", [oat, matcha, hotCups, coldCups, guji], 2)

        b.alert(guji, .lowStock, Recipients(includeSelf: true, owners: true))
        b.alert(matcha, .outOfStock, Recipients(includeSelf: true, admins: true))
        b.alert(oat, .atOrBelowMin, Recipients(), threshold: 12)
        b.remind(croissant, "Croissant case: bake or discard", .expiration, inDays: 5)
        b.remind(matcha, "Follow up on matcha back-order", .followUp, inDays: 2)
        b.remind(coldBrew, "Brew a new batch of cold brew", .restock, inDays: -1)

        b.workflow(.pickList, "Espresso bar morning setup", from: shelfA,
                   [(guji, 3), (espresso, 2), (decaf, 1)], hoursAgo: 1)
        b.workflow(.restockList, "Weekly counter restock", to: counter, [(vanilla, 2), (chai, 2), (oat, 4)], hoursAgo: 2)
        b.workflow(.stockCount, "Walk-in fridge count", to: fridge, [(milk, nil), (coldBrew, nil), (croissant, nil)], hoursAgo: 3)
    }

    // MARK: Bar

    private static func bar(_ b: inout Builder) {
        let liquorRoom = b.folder("Liquor Room", 0)
        let spiritsRack = b.folder("Spirits Rack", in: liquorRoom, 0)
        let shelfS1 = b.folder("Shelf S1 - Clear Spirits", in: spiritsRack, 0)
        let shelfS2 = b.folder("Shelf S2 - Brown Spirits", in: spiritsRack, 1)
        let liqueurShelf = b.folder("Liqueurs & Vermouth", in: liquorRoom, 1)
        let wineRack = b.folder("Wine Rack", in: liquorRoom, 2)
        let cooler = b.folder("Keg Cooler", color: "22B8A7", 1)
        let dry = b.folder("Dry Storage", color: "64748B", 2)
        let backBar = b.folder("Back Bar", color: "2B5CF6", 3)
        let well = b.folder("Speed Rail", color: "22B573", 4)

        let spirits = b.tag("Spirits", "6A28F0")
        let liqueurs = b.tag("Liqueurs", "A855F7")
        let wine = b.tag("Wine", "EF4444")
        let beer = b.tag("Beer", "F59E0B")
        let mixers = b.tag("Mixers", "22B573")
        let garnish = b.tag("Garnish", "22B8A7")
        let perishable = b.tag("Perishable", "64748B")

        let abv = b.field("ABV (%)", .number, [], 0)
        let size = b.field("Bottle Size (ml)", .number, [], 1)
        let category = b.field("Category", .list, ["Vodka", "Gin", "Tequila", "Whiskey", "Rum", "Liqueur", "Vermouth", "Wine", "Beer",
                                                   "Mixer", "Garnish"], 2)
        let origin = b.field("Origin / Region", .text, [], 3)
        let lot = b.field("Batch / Lot Number", .barcode, [], 4)
        _ = b.field("Open Bottle on Bar", .list, ["Yes", "No"], 5)
        _ = b.field("Cost per Ounce", .amount, [], 6)
        _ = b.field("Storage Notes", .notes, [], 7)

        let vodka = b.item("Vodka - Tito's Handmade, 1 L", brand: "Tito's", type: "Spirits", price: 32, cost: 24.5,
                           sku: "SP-VOD-TT1", upc: "036000291452", tags: [spirits], min: 4,
                           stock: [(shelfS1, 10), (well, 2), (backBar, 1)],
                           values: [abv.id: "40", size.id: "1000", category.id: "Vodka", origin.id: "Texas, USA"],
                           notes: "Well vodka. Keep two on the speed rail at all times.")
        let gin = b.item("Gin - Tanqueray London Dry, 1 L", brand: "Tanqueray", type: "Spirits", price: 34, cost: 26,
                         sku: "SP-GIN-TQ1", tags: [spirits], min: 3, stock: [(shelfS1, 6), (well, 1)],
                         values: [abv.id: "47.3", size.id: "1000", category.id: "Gin", origin.id: "Scotland"])
        let tequila = b.item("Tequila Blanco - Espolòn, 750 ml", brand: "Espolòn", type: "Spirits", price: 29, cost: 21,
                             sku: "SP-TEQ-ES7", tags: [spirits], min: 6, stock: [(shelfS1, 12), (well, 2)],
                             values: [abv.id: "40", size.id: "750", category.id: "Tequila", origin.id: "Jalisco, Mexico"])
        let bourbon = b.item("Bourbon - Buffalo Trace, 750 ml", brand: "Buffalo Trace", type: "Spirits", price: 31, cost: 23.5,
                             sku: "SP-BRB-BT7", upc: "4006381333931", tags: [spirits], min: 6, stock: [(shelfS2, 4), (backBar, 1)],
                             values: [abv.id: "45", size.id: "750", category.id: "Whiskey", origin.id: "Kentucky, USA"])
        let rum = b.item("White Rum - Plantation 3 Stars, 1 L", brand: "Plantation", type: "Spirits", price: 27, cost: 19.5,
                         sku: "SP-RUM-P31", tags: [spirits], min: 3, stock: [(shelfS1, 5), (well, 1)],
                         values: [abv.id: "41.2", size.id: "1000", category.id: "Rum", origin.id: "Caribbean blend"])
        let coffeeLiqueur = b.item("Coffee Liqueur - Cold Brew, 750 ml", brand: "Mr Black", type: "Liqueurs", price: 39, cost: 27,
                                   sku: "LQ-COF-MB7", tags: [liqueurs], min: 3, stock: [(liqueurShelf, 0)],
                                   values: [abv.id: "25", size.id: "750", category.id: "Liqueur", origin.id: "Australia"],
                                   notes: "Supplier back-ordered until next month.", flagged: true)
        let cointreau = b.item("Orange Liqueur - Cointreau, 750 ml", brand: "Cointreau", type: "Liqueurs", price: 38, cost: 28.5,
                               sku: "LQ-ORG-CO7", tags: [liqueurs], min: 2, stock: [(liqueurShelf, 4), (backBar, 1)],
                               values: [abv.id: "40", size.id: "750", category.id: "Liqueur", origin.id: "Angers, France"])
        let vermouth = b.item("Sweet Vermouth - Carpano Antica, 1 L", brand: "Carpano", type: "Vermouth", price: 38.5, cost: 29,
                              sku: "VM-SWT-CA1", tags: [wine, perishable], min: 2, stock: [(liqueurShelf, 5), (backBar, 1)],
                              values: [lot.id: "LOT-23977", abv.id: "16.5", size.id: "1000", category.id: "Vermouth",
                                       origin.id: "Piedmont, Italy"])
        let prosecco = b.item("Prosecco - Brut, 750 ml", brand: "La Marca", type: "Wine", price: 17, cost: 11.5,
                              sku: "WN-PRO-750", tags: [wine], min: 6, stock: [(wineRack, 9), (cooler, 3)],
                              values: [abv.id: "11", size.id: "750", category.id: "Wine", origin.id: "Veneto, Italy"])
        let cabernet = b.item("Cabernet Sauvignon - House Red, 750 ml", brand: "Josh Cellars", type: "Wine", price: 15, cost: 10.25,
                              sku: "WN-CAB-750", tags: [wine], min: 6, stock: [(wineRack, 14)],
                              values: [abv.id: "13.5", size.id: "750", category.id: "Wine", origin.id: "California, USA"])
        let keg = b.item("IPA Keg - Half Barrel", brand: "Lagunitas", type: "Beer", price: 215, cost: 168,
                         sku: "BR-IPA-HB", tags: [beer, perishable], min: 1, stock: [(cooler, 2)],
                         values: [lot.id: "LOT-24081", abv.id: "6.2", category.id: "Beer", origin.id: "California, USA"])
        let tonic = b.item("Tonic Water - 200 ml Bottle", brand: "Fever-Tree", type: "Mixers", price: 1.75, cost: 1.05,
                           sku: "MX-TON-200", upc: "012345678905", tags: [mixers], min: 24, stock: [(dry, 36), (backBar, 12)],
                           values: [size.id: "200", category.id: "Mixer"])
        let bitters = b.item("Aromatic Bitters - 200 ml", brand: "Angostura", type: "Mixers", price: 13.25, cost: 8.9,
                             sku: "MX-BIT-200", tags: [mixers], min: 2, stock: [(dry, 4), (backBar, 1)],
                             values: [abv.id: "44.7", size.id: "200", category.id: "Mixer"])
        let limes = b.item("Limes - 10 lb Case", brand: "Produce", type: "Garnish", price: 18, cost: 12,
                           sku: "GA-LIM-10", tags: [garnish, perishable], min: 2, stock: [(cooler, 3)],
                           values: [category.id: "Garnish"])

        let (sofia, daniel, marcus) = b.crew
        b.out(tonic, 12, from: dry, "Friday service", marcus, daysAgo: 21)
        b.receive(bourbon, 6, to: shelfS2, "PO 7714 received", daniel, daysAgo: 16)
        b.out(bourbon, 8, from: shelfS2, "Old Fashioned special", marcus, daysAgo: 11)
        b.adjust(prosecco, to: 8, in: wineRack, "Corked bottle written off", sofia, daysAgo: 8)
        b.count(tequila, 12, in: shelfS1, "Monthly liquor count", sofia, daysAgo: 6)
        b.out(limes, 1, from: cooler, "Weekend garnish prep", marcus, daysAgo: 4)
        b.receive(keg, 1, to: cooler, "Keg delivery", daniel, daysAgo: 2)
        b.move(vodka, 2, from: shelfS1, to: well, "Restock the speed rail", sofia, daysAgo: 1)

        let cocktails = b.list("Cocktail Menu", color: "3B82F6", [vodka, gin, tequila, bourbon, rum], 0)
        _ = b.list("Espresso Martini", in: cocktails, color: "F59E0B", [vodka, coffeeLiqueur], 0)
        _ = b.list("Margarita", in: cocktails, color: "22B573", [tequila, cointreau, limes], 1)
        _ = b.list("Manhattan & Old Fashioned", in: cocktails, color: "EF4444", [bourbon, vermouth, bitters], 2)
        _ = b.list("Spritz & Highballs", in: cocktails, color: "22B8A7", [prosecco, gin, tonic, limes], 3)
        _ = b.list("Wine & Beer", color: "A855F7", [prosecco, cabernet, keg], 1)
        _ = b.list("Weekend Event Loadout", color: "64748B", [vodka, tequila, tonic, limes, prosecco], 2)

        b.alert(bourbon, .lowStock, Recipients(includeSelf: true, owners: true))
        b.alert(coffeeLiqueur, .outOfStock, Recipients(includeSelf: true, admins: true))
        b.alert(tonic, .atOrBelowMin, Recipients(), threshold: 24)
        b.remind(vermouth, "Opened vermouth: use or discard", .expiration, inDays: 20)
        b.remind(coffeeLiqueur, "Follow up on coffee liqueur back-order", .followUp, inDays: 2)
        b.remind(keg, "Order next IPA keg", .restock, inDays: -1)

        b.workflow(.pickList, "Friday night bar setup", from: shelfS1, [(vodka, 2), (gin, 1), (tequila, 2)], hoursAgo: 1)
        b.workflow(.restockList, "Weekly back bar restock", to: backBar, [(tonic, 12), (bitters, 1), (cointreau, 1)], hoursAgo: 2)
        b.workflow(.stockCount, "Liquor room count", to: liquorRoom, [(vodka, nil), (bourbon, nil), (coffeeLiqueur, nil)],
                   hoursAgo: 3)
    }
}

/// Small helpers so each starter inventory reads like a stock sheet.
private struct Builder {
    var d = InventoryData()
    let actor: Actor
    let now: Date
    let start: Date
    private let day = 86400.0
    private var itemCount = 0

    /// Example staff, so history and activity show more than one person.
    let crew = (Actor(id: "sample-sofia", name: "Sofia Martinez"), Actor(id: "sample-daniel", name: "Daniel Kim"),
                Actor(id: "sample-marcus", name: "Marcus Johnson"))

    init(actor: Actor, now: Date) {
        self.actor = actor
        self.now = now
        start = now.addingTimeInterval(-45 * 86400.0)
    }

    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * day) }

    mutating func folder(_ name: String, in parent: Folder? = nil, color: String = "3B82F6", _ index: Int) -> Folder {
        let f = Folder(name: name, parentID: parent?.id, colorHex: color, sortIndex: index)
        d.save(f, now: start)
        return f
    }

    mutating func tag(_ name: String, _ color: String) -> Tag {
        let t = Tag(name: name, colorHex: color)
        d.save(t, now: start)
        return t
    }

    mutating func field(_ name: String, _ type: FieldType, _ options: [String] = [], _ index: Int = 0) -> CustomField {
        let f = CustomField(name: name, type: type, options: options, sortIndex: index)
        d.save(f, now: start)
        return f
    }

    mutating func item(_ name: String, brand: String, type: String, price: Double, cost: Double, sku: String, upc: String = "",
                       tags: [Tag], min: Double?, stock: [(Folder, Double)], values: [String: String] = [:],
                       notes: String = "", flagged: Bool = false) -> Item {
        let when = start.addingTimeInterval(Double(itemCount) * 600)
        itemCount += 1
        var item = Item(name: name, brand: brand, type: type, price: price, cost: cost, sku: sku, upc: upc,
                        tagIDs: tags.map(\.id), folderIDs: stock.map(\.0.id), minLevel: min, fieldValues: values,
                        createdAt: when)
        item.notes = notes
        item.flagged = flagged
        d.save(item, now: when)
        for (folder, quantity) in stock where quantity > 0 {
            _ = try? d.stockIn(itemID: item.id, quantity: quantity, to: folder.id, reason: "Opening stock", actor: actor, now: when)
        }
        return item
    }

    mutating func receive(_ item: Item, _ quantity: Double, to folder: Folder, _ reason: String, _ who: Actor, daysAgo: Double) {
        _ = try? d.stockIn(itemID: item.id, quantity: quantity, to: folder.id, reason: reason, actor: who, now: ago(daysAgo))
    }

    mutating func out(_ item: Item, _ quantity: Double, from folder: Folder, _ reason: String, _ who: Actor, daysAgo: Double) {
        _ = try? d.stockOut(itemID: item.id, quantity: quantity, from: folder.id, reason: reason, actor: who, now: ago(daysAgo))
    }

    mutating func move(_ item: Item, _ quantity: Double, from: Folder, to: Folder, _ reason: String, _ who: Actor, daysAgo: Double) {
        _ = try? d.move(itemID: item.id, quantity: quantity, from: from.id, to: to.id, reason: reason, actor: who, now: ago(daysAgo))
    }

    mutating func adjust(_ item: Item, to quantity: Double, in folder: Folder, _ reason: String, _ who: Actor, daysAgo: Double) {
        _ = try? d.adjust(itemID: item.id, to: quantity, in: folder.id, reason: reason, actor: who, now: ago(daysAgo))
    }

    mutating func count(_ item: Item, _ counted: Double, in folder: Folder, _ reason: String, _ who: Actor, daysAgo: Double) {
        _ = try? d.count(itemID: item.id, counted: counted, in: folder.id, reason: reason, actor: who, now: ago(daysAgo))
    }

    mutating func list(_ name: String, in parent: ItemList? = nil, color: String, _ items: [Item], _ index: Int) -> ItemList {
        let l = ItemList(name: name, parentID: parent?.id, colorHex: color, itemIDs: items.map(\.id), sortIndex: index)
        d.save(l, now: start)
        return l
    }

    mutating func alert(_ item: Item, _ condition: AlertCondition, _ recipients: Recipients, threshold: Double? = nil) {
        d.save(QuantityAlert(itemID: item.id, condition: condition, threshold: threshold, recipients: recipients,
                             createdBy: actor.id), now: start)
    }

    mutating func remind(_ item: Item, _ title: String, _ kind: ReminderKind, inDays: Double) {
        d.save(Reminder(itemID: item.id, title: title, kind: kind, dueDate: now.addingTimeInterval(inDays * day),
                        createdBy: actor.id), now: start)
    }

    mutating func workflow(_ kind: WorkflowKind, _ name: String, from: Folder? = nil, to: Folder? = nil,
                           _ lines: [(Item, Double?)], hoursAgo: Double) {
        let when = now.addingTimeInterval(-hoursAgo * 3600)
        let rows = lines.map { line in
            line.1.map { WorkflowLine(itemID: line.0.id, quantity: $0) } ?? WorkflowLine(itemID: line.0.id)
        }
        d.save(Workflow(kind: kind, name: name, fromFolderID: from?.id, toFolderID: to?.id, lines: rows,
                        createdBy: actor.id, createdAt: when), now: when)
    }
}
