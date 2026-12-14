import Foundation

public enum JSONCoding {
    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}

/// One record on the wire. The server stores `payload` opaquely and orders
/// records by a sequence number; conflicts resolve to the latest `updatedAt`.
public struct SyncRecord: Codable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public var payload: String
    /// Milliseconds since 1970.
    public var updatedAt: Int64
    public var deleted: Bool
    public init(kind: String, id: String, payload: String, updatedAt: Int64, deleted: Bool) {
        self.kind = kind; self.id = id; self.payload = payload; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

extension Date {
    var millis: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}

public extension InventoryData {
    private func record<T: Syncable>(_ type: T.Type, id: String) -> SyncRecord? {
        guard let v = self[keyPath: T.table][id], let data = try? JSONCoding.encoder().encode(v),
              let payload = String(data: data, encoding: .utf8) else { return nil }
        return SyncRecord(kind: T.kind, id: id, payload: payload, updatedAt: v.updatedAt.millis, deleted: v.deleted)
    }

    private func record(forKey key: String) -> SyncRecord? {
        guard let split = key.firstIndex(of: ":") else { return nil }
        let kind = String(key[..<split]), id = String(key[key.index(after: split)...])
        switch kind {
        case Item.kind: return record(Item.self, id: id)
        case Folder.kind: return record(Folder.self, id: id)
        case ItemList.kind: return record(ItemList.self, id: id)
        case Tag.kind: return record(Tag.self, id: id)
        case CustomField.kind: return record(CustomField.self, id: id)
        case StockTransaction.kind: return record(StockTransaction.self, id: id)
        case Workflow.kind: return record(Workflow.self, id: id)
        case QuantityAlert.kind: return record(QuantityAlert.self, id: id)
        case Reminder.kind: return record(Reminder.self, id: id)
        case ActivityEntry.kind: return record(ActivityEntry.self, id: id)
        case LabelTemplate.kind: return record(LabelTemplate.self, id: id)
        case "settings":
            guard let data = try? JSONCoding.encoder().encode(settings), let payload = String(data: data, encoding: .utf8)
            else { return nil }
            return SyncRecord(kind: "settings", id: "settings", payload: payload, updatedAt: settings.updatedAt.millis,
                              deleted: false)
        default: return nil
        }
    }

    /// Local changes waiting to be pushed, oldest first.
    func pendingRecords(limit: Int = 400) -> [SyncRecord] {
        Array(dirty.compactMap(record(forKey:)).sorted { ($0.updatedAt, $0.id) < ($1.updatedAt, $1.id) }.prefix(limit))
    }

    /// Clears the dirty flag for records the server accepted, unless they changed again meanwhile.
    mutating func markPushed(_ records: [SyncRecord]) {
        for r in records {
            let key = "\(r.kind):\(r.id)"
            if let current = record(forKey: key), current.updatedAt != r.updatedAt { continue }
            dirty.remove(key)
        }
    }

    private mutating func mergeOne<T: Syncable>(_ type: T.Type, _ r: SyncRecord) -> Bool {
        guard let data = r.payload.data(using: .utf8), var remote = try? JSONCoding.decoder().decode(T.self, from: data)
        else { return false }
        if let local = self[keyPath: T.table][r.id] {
            let localMillis = local.updatedAt.millis
            if localMillis > r.updatedAt { return false }
            if localMillis == r.updatedAt && local.deleted == r.deleted {
                dirty.remove("\(T.kind):\(r.id)")
                return false
            }
        }
        remote.deleted = r.deleted
        self[keyPath: T.table][r.id] = remote
        dirty.remove("\(T.kind):\(r.id)")
        return true
    }

    /// Applies records pulled from the server. Last writer wins per record;
    /// the stock ledger is append-only so quantities always converge.
    /// Returns how many records changed local state.
    @discardableResult
    mutating func merge(_ remote: [SyncRecord]) -> Int {
        var applied = 0
        var ledgerChanged = false
        for r in remote {
            var changed = false
            switch r.kind {
            case Item.kind: changed = mergeOne(Item.self, r)
            case Folder.kind: changed = mergeOne(Folder.self, r)
            case ItemList.kind: changed = mergeOne(ItemList.self, r)
            case Tag.kind: changed = mergeOne(Tag.self, r)
            case CustomField.kind: changed = mergeOne(CustomField.self, r)
            case StockTransaction.kind:
                changed = mergeOne(StockTransaction.self, r)
                ledgerChanged = ledgerChanged || changed
            case Workflow.kind: changed = mergeOne(Workflow.self, r)
            case QuantityAlert.kind: changed = mergeOne(QuantityAlert.self, r)
            case Reminder.kind: changed = mergeOne(Reminder.self, r)
            case ActivityEntry.kind: changed = mergeOne(ActivityEntry.self, r)
            case LabelTemplate.kind: changed = mergeOne(LabelTemplate.self, r)
            case "settings":
                if let data = r.payload.data(using: .utf8),
                   let s = try? JSONCoding.decoder().decode(TeamSettings.self, from: data),
                   r.updatedAt >= settings.updatedAt.millis, s != settings {
                    settings = s
                    dirty.remove("settings:settings")
                    changed = true
                }
            default: break
            }
            if changed { applied += 1 }
        }
        if ledgerChanged { rebuildStock() }
        return applied
    }

    /// Marks everything as needing upload, e.g. when an offline inventory is first connected.
    mutating func markAllDirty() {
        func mark<T: Syncable>(_ type: T.Type) {
            for id in self[keyPath: T.table].keys { dirty.insert("\(T.kind):\(id)") }
        }
        mark(Item.self); mark(Folder.self); mark(ItemList.self); mark(Tag.self); mark(CustomField.self)
        mark(StockTransaction.self); mark(Workflow.self); mark(QuantityAlert.self); mark(Reminder.self)
        mark(ActivityEntry.self); mark(LabelTemplate.self)
        if settings.updatedAt.timeIntervalSince1970 > 0 { dirty.insert("settings:settings") }
    }

    var labelTemplates: [LabelTemplate] {
        LabelTemplate.builtIns + all(LabelTemplate.self).sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}
