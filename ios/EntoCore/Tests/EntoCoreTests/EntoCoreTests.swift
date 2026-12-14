import XCTest
@testable import EntoCore

final class EntoCoreTests: XCTestCase {
    let me = Actor(id: "u1", name: "Ada")
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func makeInventory() -> (InventoryData, Item, Folder, Folder) {
        var d = InventoryData()
        let a = Folder(name: "Warehouse"), b = Folder(name: "Bin A1", parentID: a.id)
        d.save(a, now: t0); d.save(b, now: t0)
        let item = d.addItem(Item(name: "Sash Brush", price: 10, cost: 4, sku: "BR-1", upc: "036000291452", minLevel: 5),
                             initialQuantity: 20, in: a.id, actor: me, now: t0)
        return (d, item, a, b)
    }

    // MARK: Ledger

    func testOpeningStockIsATransaction() {
        let (d, item, a, _) = makeInventory()
        XCTAssertEqual(d.quantity(of: item.id), 20)
        XCTAssertEqual(d.quantity(of: item.id, in: a.id), 20)
        let log = d.transactionLog(itemID: item.id)
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log[0].type, .stockIn)
        XCTAssertEqual(log[0].userName, "Ada")
        XCTAssertEqual(log[0].reason, "Opening stock")
    }

    func testStockOutCannotExceedAvailable() throws {
        var (d, item, a, _) = makeInventory()
        XCTAssertThrowsError(try d.stockOut(itemID: item.id, quantity: 21, from: a.id, actor: me)) { error in
            XCTAssertEqual(error as? InventoryData.StockError, .insufficientStock(available: 20))
        }
        XCTAssertThrowsError(try d.stockOut(itemID: item.id, quantity: 0, from: a.id, actor: me))
        try d.stockOut(itemID: item.id, quantity: 8, from: a.id, reason: "Job", actor: me)
        XCTAssertEqual(d.quantity(of: item.id), 12)
    }

    func testMoveKeepsTotalAndUpdatesLocations() throws {
        var (d, item, a, b) = makeInventory()
        try d.move(itemID: item.id, quantity: 7, from: a.id, to: b.id, actor: me)
        XCTAssertEqual(d.quantity(of: item.id), 20)
        XCTAssertEqual(d.quantity(of: item.id, in: a.id), 13)
        XCTAssertEqual(d.quantity(of: item.id, in: b.id), 7)
        XCTAssertEqual(Set(d.locations(of: item).map(\.name)), ["Warehouse", "Bin A1"])
        XCTAssertThrowsError(try d.move(itemID: item.id, quantity: 1, from: a.id, to: a.id, actor: me))
        XCTAssertThrowsError(try d.move(itemID: item.id, quantity: 99, from: a.id, to: b.id, actor: me))
    }

    func testAdjustmentAndCountRecordDifference() throws {
        var (d, item, a, _) = makeInventory()
        let adj = try d.adjust(itemID: item.id, to: 17, in: a.id, reason: "Damaged", actor: me)
        XCTAssertEqual(adj?.quantity, -3)
        XCTAssertNil(try d.adjust(itemID: item.id, to: 17, in: a.id, actor: me))
        let count = try d.count(itemID: item.id, counted: 19, in: a.id, actor: me)
        XCTAssertEqual(count.quantity, 2)
        XCTAssertEqual(count.counted, 19)
        XCTAssertEqual(d.quantity(of: item.id), 19)
        let same = try d.count(itemID: item.id, counted: 19, in: a.id, actor: me)
        XCTAssertEqual(same.quantity, 0, "a matching count is still recorded")
        XCTAssertEqual(d.transactionLog(itemID: item.id).count, 4)
    }

    func testStockSurvivesEncodeDecode() throws {
        var (d, item, a, b) = makeInventory()
        try d.move(itemID: item.id, quantity: 5, from: a.id, to: b.id, actor: me)
        let decoded = try JSONCoding.decoder().decode(InventoryData.self, from: JSONCoding.encoder().encode(d))
        XCTAssertEqual(decoded.quantity(of: item.id, in: b.id), 5)
        XCTAssertEqual(decoded.quantity(of: item.id), 20)
        XCTAssertEqual(decoded.dirty, d.dirty)
    }

    // MARK: History

    func testHistoryTotalsAndSeries() throws {
        var (d, item, a, b) = makeInventory()
        try d.stockOut(itemID: item.id, quantity: 6, from: a.id, actor: me, now: t0.addingTimeInterval(100))
        try d.move(itemID: item.id, quantity: 4, from: a.id, to: b.id, actor: me, now: t0.addingTimeInterval(200))
        try d.stockIn(itemID: item.id, quantity: 10, to: b.id, actor: me, now: t0.addingTimeInterval(300))
        let h = d.history(of: item.id)
        XCTAssertEqual(h.start, 0)
        XCTAssertEqual(h.increase, 30)
        XCTAssertEqual(h.decrease, 6)
        XCTAssertEqual(h.end, 24)
        XCTAssertEqual(h.change, 24)
        XCTAssertEqual(h.transactions.count, 4)
        XCTAssertEqual(h.points.map(\.quantity), [20, 14, 14, 24])

        let windowed = d.history(of: item.id, from: t0.addingTimeInterval(50))
        XCTAssertEqual(windowed.start, 20)
        XCTAssertEqual(windowed.increase, 10)
        XCTAssertEqual(windowed.decrease, 6)
        XCTAssertEqual(windowed.end, 24)
        XCTAssertEqual(windowed.points.first?.quantity, 20)
    }

    // MARK: Folders and lists

    func testFolderTreeSummaryAndPath() throws {
        var (d, item, a, b) = makeInventory()
        try d.move(itemID: item.id, quantity: 5, from: a.id, to: b.id, actor: me)
        let other = d.addItem(Item(name: "Tape", price: 2), initialQuantity: 3, in: b.id, actor: me)
        let tree = d.folderTree()
        XCTAssertEqual(tree.map(\.value.name), ["Warehouse", "Bin A1"])
        XCTAssertEqual(tree.map(\.depth), [0, 1])
        XCTAssertEqual(d.path(ofFolder: b.id), "Warehouse › Bin A1")
        let deep = d.summary(ofFolder: a.id)
        XCTAssertEqual(deep.itemCount, 2)
        XCTAssertEqual(deep.units, 23)
        XCTAssertEqual(deep.value, 206)
        let shallow = d.summary(ofFolder: b.id, recursive: false)
        XCTAssertEqual(shallow.units, 8)
        XCTAssertFalse(d.canMove(folder: a.id, under: b.id))
        XCTAssertTrue(d.canMove(folder: b.id, under: nil))
        XCTAssertEqual(d.items(inFolder: b.id).count, 2)
        _ = other
    }

    func testDeletingFolderReturnsStockToRoot() throws {
        var (d, item, a, b) = makeInventory()
        try d.move(itemID: item.id, quantity: 5, from: a.id, to: b.id, actor: me)
        d.deleteFolder(a.id, actor: me)
        XCTAssertTrue(d.folderTree().isEmpty)
        XCTAssertEqual(d.quantity(of: item.id), 20)
        XCTAssertEqual(d.quantity(of: item.id, in: nil), 20)
        XCTAssertEqual(d.locations(of: d.get(Item.self, item.id)!).map(\.name), ["Root Level"])
    }

    func testNestedLists() {
        var (d, item, _, _) = makeInventory()
        let parent = ItemList(name: "Interior Repaint")
        let child = ItemList(name: "Trim Kit", parentID: parent.id, itemIDs: [item.id])
        d.save(parent); d.save(child)
        XCTAssertEqual(d.listTree().map(\.depth), [0, 1])
        XCTAssertEqual(d.items(inList: parent.id).count, 0)
        XCTAssertEqual(d.items(inList: parent.id, recursive: true).count, 1)
        XCTAssertEqual(d.summary(ofList: parent.id).units, 20)
        d.deleteItem(item.id, actor: me)
        XCTAssertEqual(d.get(ItemList.self, child.id)?.itemIDs, [])
        d.deleteList(parent.id, actor: me)
        XCTAssertTrue(d.listTree().isEmpty)
    }

    // MARK: Search, filter, sort

    func testSearchByNameBarcodeTagAndAttribute() {
        var (d, item, _, _) = makeInventory()
        let tag = Tag(name: "Water-Based"); d.save(tag)
        let field = CustomField(name: "Finish", type: .list, options: ["Satin"]); d.save(field)
        var edited = item
        edited.tagIDs = [tag.id]; edited.fieldValues = [field.id: "Satin"]
        d.save(edited)
        for query in ["sash", "036000291452", "br-1", "water", "satin", item.code.lowercased()] {
            XCTAssertEqual(d.items(search: query).count, 1, query)
        }
        XCTAssertTrue(d.items(search: "ladder").isEmpty)
        XCTAssertEqual(d.item(withCode: "036000291452")?.id, item.id)
        XCTAssertEqual(d.item(withCode: item.code)?.id, item.id)
        XCTAssertNil(d.item(withCode: "nope"))
        XCTAssertEqual(d.item(withCode: "0036000291452")?.id, item.id, "EAN-13 spelling of a UPC-A")
    }

    func testReassignCreatorAfterConnecting() {
        var (d, item, _, _) = makeInventory()
        d.save(QuantityAlert(itemID: item.id, condition: .outOfStock, createdBy: "u1"))
        d.dirty = []
        d.reassignCreator(from: "u1", to: "server-id")
        XCTAssertEqual(d.all(QuantityAlert.self).first?.createdBy, "server-id")
        XCTAssertEqual(d.transactionLog().first?.userID, "server-id")
        XCTAssertEqual(d.quantity(of: item.id), 20)
        XCTAssertFalse(d.dirty.isEmpty)
    }

    func testStockLevelsAndFilters() throws {
        var (d, item, a, _) = makeInventory()
        XCTAssertEqual(d.stockLevel(of: item), .ok)
        try d.stockOut(itemID: item.id, quantity: 13, from: a.id, actor: me)   // 7 left, min 5 → near low
        XCTAssertEqual(d.stockLevel(of: item), .nearLow)
        try d.stockOut(itemID: item.id, quantity: 2, from: a.id, actor: me)    // 5 → low
        XCTAssertEqual(d.stockLevel(of: item), .low)
        let empty = d.addItem(Item(name: "Empty", notes: "check"), actor: me)
        XCTAssertEqual(d.stockLevel(of: empty), .out)

        var f = ItemFilter(); f.lowStock = true
        XCTAssertEqual(d.items(filter: f).map(\.name), ["Sash Brush"])
        f = ItemFilter(); f.outOfStock = true
        XCTAssertEqual(d.items(filter: f).map(\.name), ["Empty"])
        f.lowStock = true
        XCTAssertEqual(d.items(filter: f).count, 2)
        f = ItemFilter(); f.withNotes = true
        XCTAssertEqual(d.items(filter: f).map(\.name), ["Empty"])
        f = ItemFilter(); f.withoutTags = true
        XCTAssertEqual(d.items(filter: f).count, 2)
        XCTAssertEqual(f.activeCount, 1)

        let totals = d.totals()
        XCTAssertEqual(totals.items, 2)
        XCTAssertEqual(totals.units, 5)
        XCTAssertEqual(totals.value, 50)
        XCTAssertEqual(totals.lowStock, 1)
        XCTAssertEqual(totals.outOfStock, 1)
    }

    func testFilterByTypeFlagReminderAndDate() {
        var d = InventoryData()
        let old = t0.addingTimeInterval(-40 * 86400)
        let paint = d.addItem(Item(name: "Paint", type: "Paint", flagged: true), actor: me, now: old)
        let tool = d.addItem(Item(name: "Pole", type: "Tools"), actor: me, now: t0)
        d.save(Reminder(itemID: tool.id, title: "Reorder", kind: .restock, dueDate: t0, createdBy: me.id), now: t0)
        XCTAssertEqual(d.itemTypes, ["Paint", "Tools"])
        var f = ItemFilter(); f.types = ["Paint"]
        XCTAssertEqual(d.items(filter: f, now: t0).map(\.id), [paint.id])
        f = ItemFilter(); f.flagged = true
        XCTAssertEqual(d.items(filter: f, now: t0).map(\.id), [paint.id])
        f = ItemFilter(); f.reminders = true
        XCTAssertEqual(d.items(filter: f, now: t0).map(\.id), [tool.id])
        f = ItemFilter(); f.date = .last7Days
        XCTAssertEqual(d.items(filter: f, now: t0).map(\.id), [tool.id])
        f.date = .custom; f.from = old.addingTimeInterval(-86400); f.to = old.addingTimeInterval(86400)
        XCTAssertEqual(d.items(filter: f, now: t0).map(\.id), [paint.id])
    }

    func testSorting() {
        var d = InventoryData()
        d.addItem(Item(name: "banana", price: 3), initialQuantity: 1, actor: me, now: t0)
        d.addItem(Item(name: "Apple", price: 9), initialQuantity: 5, actor: me, now: t0.addingTimeInterval(1))
        d.addItem(Item(name: "cherry", price: 1), initialQuantity: 3, actor: me, now: t0.addingTimeInterval(2))
        XCTAssertEqual(d.items().map(\.name), ["Apple", "banana", "cherry"])
        XCTAssertEqual(d.items(sort: ItemSort(key: .quantity, ascending: false)).map(\.name), ["Apple", "cherry", "banana"])
        XCTAssertEqual(d.items(sort: ItemSort(key: .price)).map(\.name), ["cherry", "banana", "Apple"])
        XCTAssertEqual(d.items(sort: ItemSort(key: .value, ascending: false)).first?.name, "Apple")
        XCTAssertEqual(d.items(sort: ItemSort(key: .created, ascending: false)).first?.name, "cherry")
    }

    // MARK: Alerts and reminders

    func testAlertConditionsAndRecipients() throws {
        var (d, item, a, _) = makeInventory()
        let low = QuantityAlert(itemID: item.id, condition: .lowStock, recipients: Recipients(includeSelf: true), createdBy: "u1")
        let near = QuantityAlert(itemID: item.id, condition: .nearLowStock, recipients: Recipients(includeSelf: false, admins: true), createdBy: "u1")
        let out = QuantityAlert(itemID: item.id, condition: .outOfStock, recipients: Recipients(includeSelf: false, memberIDs: ["u9"]), createdBy: "u1")
        let minAlert = QuantityAlert(itemID: item.id, condition: .atOrBelowMin, threshold: 15, recipients: Recipients(includeSelf: false, role: .viewer), createdBy: "u1")
        [low, near, out, minAlert].forEach { d.save($0) }
        XCTAssertTrue(d.triggeredAlerts(for: "u1", role: .owner).isEmpty)

        try d.stockOut(itemID: item.id, quantity: 6, from: a.id, actor: me)   // 14
        XCTAssertEqual(d.triggeredAlerts(for: "v", role: .viewer).map(\.alert.id), [minAlert.id])
        try d.stockOut(itemID: item.id, quantity: 7, from: a.id, actor: me)   // 7 → near low (min 5)
        XCTAssertEqual(d.triggeredAlerts(for: "x", role: .admin).map(\.alert.id), [near.id])
        XCTAssertTrue(d.triggeredAlerts(for: "u1", role: .owner).isEmpty)
        try d.stockOut(itemID: item.id, quantity: 3, from: a.id, actor: me)   // 4 → low
        XCTAssertEqual(d.triggeredAlerts(for: "u1", role: .owner).map(\.alert.id), [low.id])
        XCTAssertTrue(d.triggeredAlerts(for: "u9", role: .member).isEmpty)
        try d.stockOut(itemID: item.id, quantity: 4, from: a.id, actor: me)   // 0
        XCTAssertEqual(d.triggeredAlerts(for: "u9", role: .member).map(\.alert.id), [out.id])
        XCTAssertTrue(d.triggeredAlerts(for: "u9", role: .member)[0].message.contains("out of stock"))
    }

    func testRemindersDueForRecipient() {
        var d = InventoryData()
        d.save(Reminder(title: "Past", kind: .restock, dueDate: t0.addingTimeInterval(-10), createdBy: "u1"))
        d.save(Reminder(title: "Future", kind: .expiration, dueDate: t0.addingTimeInterval(1000), createdBy: "u1"))
        d.save(Reminder(title: "Team", kind: .followUp, dueDate: t0.addingTimeInterval(-5),
                        recipients: Recipients(includeSelf: false, members: true), createdBy: "u1"))
        d.save(Reminder(title: "Done", kind: .followUp, dueDate: t0.addingTimeInterval(-5), done: true, createdBy: "u1"))
        XCTAssertEqual(d.dueReminders(for: "u1", role: .owner, now: t0).map(\.title), ["Past"])
        XCTAssertEqual(d.reminders(for: "u1", role: .owner).map(\.title), ["Past", "Future"])
        XCTAssertEqual(d.dueReminders(for: "u2", role: .member, now: t0).map(\.title), ["Team"])
    }

    // MARK: Workflows

    func testPickListProcessesLinesAndCompletes() throws {
        var (d, item, a, _) = makeInventory()
        let other = d.addItem(Item(name: "Tape"), initialQuantity: 2, in: a.id, actor: me)
        let wf = Workflow(kind: .pickList, name: "Job 7", fromFolderID: a.id,
                          lines: [WorkflowLine(itemID: item.id, quantity: 4), WorkflowLine(itemID: other.id, quantity: 5)])
        d.save(wf)
        try d.process(workflowID: wf.id, lineID: wf.lines[0].id, quantity: 4, actor: me)
        XCTAssertEqual(d.quantity(of: item.id), 16)
        XCTAssertFalse(d.get(Workflow.self, wf.id)!.isCompleted)
        XCTAssertThrowsError(try d.process(workflowID: wf.id, lineID: wf.lines[1].id, quantity: 5, actor: me))
        XCTAssertNil(d.get(Workflow.self, wf.id)!.lines[1].processed, "a failed line stays open")
        try d.process(workflowID: wf.id, lineID: wf.lines[1].id, quantity: 2, actor: me)
        let done = d.get(Workflow.self, wf.id)!
        XCTAssertTrue(done.isCompleted)
        XCTAssertEqual(done.progress, 1)
        XCTAssertEqual(d.transactionLog().filter { $0.workflowID == wf.id }.count, 2)
        // Processing again is a no-op.
        try d.process(workflowID: wf.id, lineID: wf.lines[0].id, quantity: 4, actor: me)
        XCTAssertEqual(d.quantity(of: item.id), 16)
        let again = d.repeatWorkflow(wf.id, actor: me)!
        XCTAssertFalse(again.isCompleted)
        XCTAssertEqual(again.lines.map(\.quantity), [4, 5])
        XCTAssertEqual(d.workflows(of: .pickList, open: true).map(\.id), [again.id])
    }

    func testStockCountRestockAndMoveWorkflows() throws {
        var (d, item, a, b) = makeInventory()
        let count = Workflow(kind: .stockCount, name: "Cycle", toFolderID: a.id, lines: [WorkflowLine(itemID: item.id)])
        d.save(count)
        try d.process(workflowID: count.id, lineID: count.lines[0].id, quantity: 18, actor: me)
        XCTAssertEqual(d.quantity(of: item.id, in: a.id), 18)
        XCTAssertEqual(d.transactionLog(itemID: item.id).first?.type, .stockCount)

        let restock = Workflow(kind: .restockList, name: "Van", toFolderID: b.id, lines: [WorkflowLine(itemID: item.id, quantity: 6)])
        d.save(restock)
        try d.process(workflowID: restock.id, lineID: restock.lines[0].id, quantity: 6, actor: me)
        XCTAssertEqual(d.quantity(of: item.id, in: b.id), 6)

        let move = Workflow(kind: .move, name: "Shift", fromFolderID: a.id, toFolderID: b.id,
                            lines: [WorkflowLine(itemID: item.id, quantity: 8), WorkflowLine(itemID: item.id, quantity: 1)])
        d.save(move)
        try d.process(workflowID: move.id, lineID: move.lines[0].id, quantity: 8, actor: me)
        try d.process(workflowID: move.id, lineID: move.lines[1].id, quantity: 0, actor: me)   // skipped
        XCTAssertEqual(d.quantity(of: item.id, in: a.id), 10)
        XCTAssertEqual(d.quantity(of: item.id, in: b.id), 14)
        XCTAssertTrue(d.get(Workflow.self, move.id)!.isCompleted)
        XCTAssertNil(d.get(Workflow.self, move.id)!.lines[1].transactionID)
    }

    func testReorderSuggestions() throws {
        var (d, item, a, _) = makeInventory()
        XCTAssertTrue(d.reorderSuggestions().isEmpty)
        try d.stockOut(itemID: item.id, quantity: 17, from: a.id, actor: me)
        let s = d.reorderSuggestions()
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].suggested, 7)
    }

    // MARK: Reports

    func testReportsAndCSV() throws {
        var (d, item, a, b) = makeInventory()
        try d.move(itemID: item.id, quantity: 4, from: a.id, to: b.id, actor: me)
        d.addItem(Item(name: "Tape, \"Blue\"", price: 2.5), initialQuantity: 2, actor: me)

        let price = d.report(.priceList)
        XCTAssertEqual(price.columns, ["Item", "ID", "SKU", "Brand", "Price"])
        XCTAssertEqual(price.rows.count, 2)
        XCTAssertTrue(price.csv.contains("\"Tape, \"\"Blue\"\"\""))
        XCTAssertTrue(price.csv.contains("$10.00"))

        let stock = d.report(.stockList)
        XCTAssertEqual(stock.rows.count, 3)
        XCTAssertEqual(stock.footer?[4], "22")
        XCTAssertTrue(stock.rows.contains { $0[3] == "Warehouse › Bin A1" && $0[4] == "4" })

        let value = d.report(.stockValue)
        XCTAssertEqual(value.footer?[5], "$80.00")
        XCTAssertEqual(value.footer?[6], "$205.00")

        XCTAssertTrue(d.report(.reorder).rows.isEmpty)
        try d.stockOut(itemID: item.id, quantity: 15, from: a.id, actor: me)
        let reorder = d.report(.reorder)
        XCTAssertEqual(reorder.rows.count, 1)
        XCTAssertEqual(reorder.rows[0][5], "5")

        let cards = d.report(.itemCards)
        XCTAssertEqual(cards.rows.count, 2)
        XCTAssertEqual(cards.csv.components(separatedBy: "\r\n").count, 4)
        XCTAssertEqual(CSV.escape("plain"), "plain")
        XCTAssertEqual(CSV.escape("a\nb"), "\"a\nb\"")
    }

    // MARK: Barcodes and labels

    func testGTINValidation() {
        XCTAssertTrue(Barcodes.isValidGTIN("036000291452"))     // UPC-A
        XCTAssertTrue(Barcodes.isValidGTIN("4006381333931"))    // EAN-13
        XCTAssertTrue(Barcodes.isValidGTIN("73513537"))         // EAN-8
        XCTAssertFalse(Barcodes.isValidGTIN("036000291453"))
        XCTAssertFalse(Barcodes.isValidGTIN("12345"))
        XCTAssertFalse(Barcodes.isValidGTIN("03600029145X"))
    }

    func testLabelPayloadAndLayout() {
        var item = Item(name: "Thing", sku: "SKU-1", upc: "036000291452")
        XCTAssertEqual(Barcodes.labelPayload(for: item, type: .qr), item.code)
        XCTAssertEqual(Barcodes.labelPayload(for: item, type: .code128), "036000291452")
        item.upc = ""; item.sku = "Größe"
        XCTAssertEqual(Barcodes.labelPayload(for: item, type: .code128), item.code)
        XCTAssertTrue(item.code.hasPrefix("ITM-"))
        XCTAssertEqual(item.code.count, 12)

        let fourByTwo = LabelTemplate.builtIns[0]
        XCTAssertEqual(fourByTwo.widthPoints, 288, accuracy: 0.01)
        XCTAssertEqual(fourByTwo.sizeText, "4 × 2 in")
        XCTAssertEqual(LabelTemplate.builtIns[1].sizeText, "60 × 35 mm")
        let sheet = LabelLayout.sheet(labelWidth: 288, labelHeight: 144, pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(sheet.columns, 2)
        XCTAssertEqual(sheet.rows, 5)
        XCTAssertEqual(sheet.perPage, 10)
        XCTAssertEqual(sheet.marginX, 15, accuracy: 0.01)
        XCTAssertEqual(LabelLayout.pageCount(labels: 21, perPage: 10), 3)
        XCTAssertEqual(LabelLayout.pageCount(labels: 0, perPage: 10), 0)
        let huge = LabelLayout.sheet(labelWidth: 900, labelHeight: 900, pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(huge.perPage, 1)
    }

    // MARK: Permissions

    func testRolePermissions() {
        let owner = Permissions(role: .owner), admin = Permissions(role: .admin)
        let member = Permissions(role: .member), viewer = Permissions(role: .viewer)
        XCTAssertTrue(member.canEdit); XCTAssertFalse(viewer.canEdit)
        XCTAssertTrue(admin.canConfigure); XCTAssertFalse(member.canConfigure)
        XCTAssertTrue(admin.canManageTeam); XCTAssertFalse(member.canManageTeam)
        XCTAssertTrue(owner.canChangeRole(of: .admin, to: .owner))
        XCTAssertTrue(admin.canChangeRole(of: .member, to: .viewer))
        XCTAssertFalse(admin.canChangeRole(of: .member, to: .admin))
        XCTAssertFalse(admin.canChangeRole(of: .owner, to: .member))
        XCTAssertFalse(member.canChangeRole(of: .viewer, to: .member))
        XCTAssertTrue(admin.canRemove(.member)); XCTAssertFalse(admin.canRemove(.admin)); XCTAssertFalse(viewer.canRemove(.viewer))
        XCTAssertFalse(viewer.canWrite(kind: "item"))
        XCTAssertTrue(member.canWrite(kind: "txn")); XCTAssertFalse(member.canWrite(kind: "field"))
        XCTAssertTrue(admin.canWrite(kind: "settings"))
    }

    // MARK: Sync

    func testPushPullRoundTripBetweenDevices() throws {
        var (a, item, folder, _) = makeInventory()
        var b = InventoryData()
        let pushed = a.pendingRecords()
        XCTAssertEqual(pushed.count, a.dirty.count)
        a.markPushed(pushed)
        XCTAssertTrue(a.dirty.isEmpty)

        XCTAssertEqual(b.merge(pushed), pushed.count)
        XCTAssertTrue(b.dirty.isEmpty)
        XCTAssertEqual(b.quantity(of: item.id), 20)
        XCTAssertEqual(b.get(Item.self, item.id)?.name, "Sash Brush")
        XCTAssertEqual(b.merge(pushed), 0, "merging twice changes nothing")

        // Both devices record movement while offline; the ledger converges.
        try a.stockOut(itemID: item.id, quantity: 3, from: folder.id, actor: me, now: t0.addingTimeInterval(10))
        try b.stockIn(itemID: item.id, quantity: 5, to: folder.id, actor: Actor(id: "u2", name: "Bo"), now: t0.addingTimeInterval(11))
        let fromA = a.pendingRecords(), fromB = b.pendingRecords()
        a.merge(fromB); b.merge(fromA)
        XCTAssertEqual(a.quantity(of: item.id), 22)
        XCTAssertEqual(b.quantity(of: item.id), 22)
    }

    func testLastWriterWinsAndDeletesPropagate() {
        var (a, item, _, _) = makeInventory()
        var b = InventoryData()
        let initial = a.pendingRecords(); a.markPushed(initial); b.merge(initial)

        var older = item; older.name = "Old name"
        a.save(older, now: t0.addingTimeInterval(100))
        var newer = item; newer.name = "New name"
        b.save(newer, now: t0.addingTimeInterval(200))

        let fromA = a.pendingRecords(), fromB = b.pendingRecords()
        XCTAssertEqual(b.merge(fromA), 0, "an older remote edit does not replace a newer local one")
        XCTAssertEqual(b.get(Item.self, item.id)?.name, "New name")
        XCTAssertEqual(b.dirty.count, 1)
        a.merge(fromB)
        XCTAssertEqual(a.get(Item.self, item.id)?.name, "New name")
        XCTAssertTrue(a.dirty.isEmpty)

        b.markPushed(fromB)
        b.deleteItem(item.id, actor: me, now: t0.addingTimeInterval(300))
        a.merge(b.pendingRecords())
        XCTAssertNil(a.get(Item.self, item.id))
        XCTAssertTrue(a.items().isEmpty)
    }

    func testEditDuringPushStaysDirty() {
        var (d, item, _, _) = makeInventory()
        let pushing = d.pendingRecords()
        var edited = item; edited.name = "Changed mid-flight"
        d.save(edited, now: t0.addingTimeInterval(50))
        d.markPushed(pushing)
        XCTAssertEqual(d.dirty, ["item:\(item.id)"])
    }

    func testSettingsSyncAndMarkAllDirty() {
        var a = InventoryData(), b = InventoryData()
        a.saveSettings(TeamSettings(currencyCode: "EUR", companyName: "Acme"), now: t0)
        b.merge(a.pendingRecords())
        XCTAssertEqual(b.settings.currencyCode, "EUR")
        XCTAssertEqual(b.settings.companyName, "Acme")
        let (c, _, _, _) = makeInventory()
        var fresh = c; fresh.dirty = []
        fresh.markAllDirty()
        XCTAssertEqual(fresh.dirty, c.dirty)
    }

    // MARK: Formatting and sample data

    func testFormatting() {
        XCTAssertEqual(Fmt.number(1497), "1,497")
        XCTAssertEqual(Fmt.number(2.5), "2.5")
        XCTAssertEqual(Fmt.units(1), "1 unit")
        XCTAssertEqual(Fmt.units(8), "8 units")
        XCTAssertEqual(Fmt.money(209.93), "$209.93")
        XCTAssertEqual(Fmt.signed(3), "+ 3")
        XCTAssertEqual(Fmt.signed(-2), "− 2")
    }

    func testSampleInventoriesAreConsistent() {
        for kind in SampleData.Kind.allCases {
            let d = SampleData.make(kind, actor: me, now: t0)
            let items = d.all(Item.self)
            XCTAssertEqual(items.count, 14, kind.rawValue)
            XCTAssertEqual(d.folderTree().map(\.depth).max(), kind == .cafe ? 2 : 2, kind.rawValue)
            XCTAssertGreaterThanOrEqual(d.listTree().filter { $0.depth == 1 }.count, 2, kind.rawValue)
            XCTAssertEqual(Set(items.map(\.code)).count, 14, "internal IDs are unique")
            XCTAssertEqual(Set(items.map(\.sku)).count, 14, "SKUs are unique")
            XCTAssertEqual(d.all(StockTransaction.self).filter { $0.type != .stockIn || $0.reason != "Opening stock" }.count, 8,
                           "every example movement was valid: \(kind.rawValue)")
            for item in items {
                XCTAssertGreaterThanOrEqual(d.quantity(of: item.id), 0, item.name)
                let h = d.history(of: item.id)
                XCTAssertEqual(h.end, d.quantity(of: item.id), accuracy: 0.0001)
                XCTAssertEqual(h.start + h.increase - h.decrease, h.end, accuracy: 0.0001)
            }
            let totals = d.totals()
            XCTAssertGreaterThan(totals.value, 0)
            XCTAssertGreaterThan(totals.lowStock, 0)
            XCTAssertEqual(totals.outOfStock, 1)
            XCTAssertFalse(d.triggeredAlerts(for: me.id, role: .owner).isEmpty)
            XCTAssertEqual(d.dueReminders(for: me.id, role: .owner, now: t0).count, 1)
            XCTAssertEqual(d.all(Workflow.self).count, 3)
            XCTAssertEqual(d.pendingRecords(limit: 10_000).count, d.dirty.count)
        }
    }

    func testCafeAndBarSamplesDoNotShareStock() {
        let cafe = Set(SampleData.make(.cafe, actor: me, now: t0).all(Item.self).map(\.name))
        let bar = Set(SampleData.make(.bar, actor: me, now: t0).all(Item.self).map(\.name))
        XCTAssertTrue(cafe.isDisjoint(with: bar))
        XCTAssertTrue(cafe.contains { $0.contains("Espresso Beans") })
        XCTAssertTrue(bar.contains { $0.contains("Bourbon") })
    }
}
