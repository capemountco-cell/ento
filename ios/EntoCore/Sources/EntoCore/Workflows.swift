import Foundation

public extension InventoryData {
    /// Processes one line of a workflow, writing the matching ledger entry.
    /// For stock counts `quantity` is the counted amount; otherwise the amount moved.
    /// Passing 0 for a non-count line marks it skipped without touching stock.
    mutating func process(workflowID: String, lineID: String, quantity: Double, actor: Actor,
                          now: Date = Date()) throws {
        guard var wf = get(Workflow.self, workflowID), let index = wf.lines.firstIndex(where: { $0.id == lineID })
        else { return }
        var line = wf.lines[index]
        guard !line.isDone else { return }
        guard quantity >= 0, quantity.isFinite else { throw StockError.invalidQuantity }
        var txn: StockTransaction?
        let reason = wf.name
        switch wf.kind {
        case .pickList, .stockOut:
            if quantity > 0 {
                txn = try stockOut(itemID: line.itemID, quantity: quantity, from: wf.fromFolderID, reason: reason,
                                   actor: actor, workflowID: wf.id, now: now)
            }
        case .restockList, .stockIn:
            if quantity > 0 {
                txn = try stockIn(itemID: line.itemID, quantity: quantity, to: wf.toFolderID, reason: reason,
                                  actor: actor, workflowID: wf.id, now: now)
            }
        case .move:
            if quantity > 0 {
                txn = try move(itemID: line.itemID, quantity: quantity, from: wf.fromFolderID, to: wf.toFolderID,
                               reason: reason, actor: actor, workflowID: wf.id, now: now)
            }
        case .stockCount:
            txn = try count(itemID: line.itemID, counted: quantity, in: wf.toFolderID, reason: reason, actor: actor,
                            workflowID: wf.id, now: now)
        }
        line.processed = quantity
        line.transactionID = txn?.id
        wf.lines[index] = line
        if wf.lines.allSatisfy(\.isDone) {
            wf.completedAt = now
            log("Completed \(wf.kind.singular.lowercased()) “\(wf.name)”", by: actor, now: now)
        }
        save(wf, now: now)
    }

    /// Closes a workflow early; unprocessed lines are left as they are.
    mutating func complete(workflowID: String, actor: Actor, now: Date = Date()) {
        guard var wf = get(Workflow.self, workflowID), !wf.isCompleted else { return }
        wf.completedAt = now
        save(wf, now: now)
        log("Completed \(wf.kind.singular.lowercased()) “\(wf.name)”", by: actor, now: now)
    }

    /// A copy of a finished workflow, ready to run again.
    mutating func repeatWorkflow(_ id: String, actor: Actor, now: Date = Date()) -> Workflow? {
        guard let wf = get(Workflow.self, id) else { return nil }
        let copy = Workflow(kind: wf.kind, name: wf.name, note: wf.note, fromFolderID: wf.fromFolderID,
                            toFolderID: wf.toFolderID,
                            lines: wf.lines.map { WorkflowLine(itemID: $0.itemID, quantity: $0.quantity) },
                            createdBy: actor.id, createdAt: now)
        save(copy, now: now)
        return copy
    }

    func workflows(of kind: WorkflowKind, open: Bool? = nil) -> [Workflow] {
        all(Workflow.self)
            .filter { $0.kind == kind && (open == nil || $0.isCompleted != open) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    struct ReorderSuggestion: Identifiable, Hashable, Sendable {
        public var item: Item
        public var quantity: Double
        public var minLevel: Double
        /// Amount that brings the item back to twice its minimum level.
        public var suggested: Double
        public var id: String { item.id }
    }

    /// Items at or below their minimum level, with a suggested order quantity.
    func reorderSuggestions() -> [ReorderSuggestion] {
        all(Item.self).compactMap { item -> ReorderSuggestion? in
            guard let min = item.minLevel, min > 0 else { return nil }
            let q = quantity(of: item.id)
            guard q <= min else { return nil }
            return ReorderSuggestion(item: item, quantity: q, minLevel: min, suggested: Swift.max(min * 2 - q, 1))
        }
        .sorted { $0.item.name.lowercased() < $1.item.name.lowercased() }
    }
}
