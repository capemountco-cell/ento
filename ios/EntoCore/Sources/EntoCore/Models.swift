import Foundation

// MARK: - Sync protocol

/// Anything stored in the shared inventory. Records are soft-deleted so that
/// deletions travel through sync like any other change.
public protocol Syncable: Codable, Identifiable, Hashable {
    var id: String { get }
    var updatedAt: Date { get set }
    var deleted: Bool { get set }
    static var kind: String { get }
    static var table: WritableKeyPath<InventoryData, [String: Self]> { get }
}

public enum IDGen {
    public static func uuid() -> String { UUID().uuidString.lowercased() }
    /// Human-facing internal item ID, e.g. `ITM-0BDB1061`.
    public static func itemCode() -> String {
        let hex = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        return "ITM-" + String(hex.prefix(8)).uppercased()
    }
    public static func joinCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }
}

// MARK: - People

public enum Role: String, Codable, CaseIterable, Sendable {
    case owner, admin, member, viewer
    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    public var rank: Int {
        switch self { case .owner: return 3; case .admin: return 2; case .member: return 1; case .viewer: return 0 }
    }
}

public struct Member: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var role: Role
    public var joinedAt: Date
    public var removed: Bool
    public init(id: String, name: String, role: Role, joinedAt: Date = Date(), removed: Bool = false) {
        self.id = id; self.name = name; self.role = role; self.joinedAt = joinedAt; self.removed = removed
    }
}

/// Who is performing a change. Stamped onto transactions and the activity log.
public struct Actor: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct Permissions: Sendable {
    public let role: Role
    public init(role: Role) { self.role = role }
    /// Create and edit items, folders, lists, tags; record stock movement.
    public var canEdit: Bool { role != .viewer }
    /// System-wide custom fields, label templates and settings.
    public var canConfigure: Bool { role == .owner || role == .admin }
    /// Invite, remove and change the role of other members.
    public var canManageTeam: Bool { role == .owner || role == .admin }

    /// Admins manage members and viewers; only an owner can grant or change owner/admin.
    public func canChangeRole(of target: Role, to newRole: Role) -> Bool {
        switch role {
        case .owner: return true
        case .admin: return target.rank < Role.admin.rank && newRole.rank < Role.admin.rank
        default: return false
        }
    }
    public func canRemove(_ target: Role) -> Bool {
        switch role {
        case .owner: return true
        case .admin: return target.rank < Role.admin.rank
        default: return false
        }
    }
    /// Record kinds this role may write to the shared inventory.
    public func canWrite(kind: String) -> Bool {
        switch role {
        case .viewer: return false
        case .member: return !["field", "template", "settings"].contains(kind)
        case .admin, .owner: return true
        }
    }
}

// MARK: - Custom fields

public enum FieldType: String, Codable, CaseIterable, Sendable {
    case text, number, amount, barcode, list, notes
    public var title: String {
        switch self {
        case .text: return "Text"; case .number: return "Number"; case .amount: return "Amount"
        case .barcode: return "Barcode"; case .list: return "List"; case .notes: return "Notes"
        }
    }
}

public struct CustomField: Syncable, Sendable {
    public static let kind = "field"
    public static var table: WritableKeyPath<InventoryData, [String: CustomField]> { \.fields }
    public var id: String
    public var name: String
    public var type: FieldType
    public var options: [String]
    public var sortIndex: Int
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), name: String, type: FieldType, options: [String] = [], sortIndex: Int = 0,
                updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.name = name; self.type = type; self.options = options; self.sortIndex = sortIndex
        self.updatedAt = updatedAt; self.deleted = deleted
    }
}

/// A typed field that exists on one item only.
public struct ItemField: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var type: FieldType
    public var options: [String]
    public var value: String
    public init(id: String = IDGen.uuid(), name: String, type: FieldType, options: [String] = [], value: String = "") {
        self.id = id; self.name = name; self.type = type; self.options = options; self.value = value
    }
}

// MARK: - Items, folders, lists, tags

public struct Item: Syncable, Sendable {
    public static let kind = "item"
    public static var table: WritableKeyPath<InventoryData, [String: Item]> { \.items }
    public var id: String
    /// Unique internal ID shown on labels.
    public var code: String
    public var name: String
    public var details: String
    public var brand: String
    public var type: String
    public var price: Double?
    public var cost: Double?
    public var sku: String
    public var upc: String
    public var serial: String
    public var unit: String
    public var photoIDs: [String]
    public var tagIDs: [String]
    /// Folders the item sits in, even with zero stock there.
    public var folderIDs: [String]
    public var minLevel: Double?
    public var flagged: Bool
    public var notes: String
    /// Values for system-wide custom fields, keyed by field id.
    public var fieldValues: [String: String]
    public var itemFields: [ItemField]
    public var createdAt: Date
    public var updatedAt: Date
    public var deleted: Bool

    public init(id: String = IDGen.uuid(), code: String = IDGen.itemCode(), name: String, details: String = "",
                brand: String = "", type: String = "", price: Double? = nil, cost: Double? = nil, sku: String = "",
                upc: String = "", serial: String = "", unit: String = "units", photoIDs: [String] = [],
                tagIDs: [String] = [], folderIDs: [String] = [], minLevel: Double? = nil, flagged: Bool = false,
                notes: String = "", fieldValues: [String: String] = [:], itemFields: [ItemField] = [],
                createdAt: Date = Date(), updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.code = code; self.name = name; self.details = details; self.brand = brand; self.type = type
        self.price = price; self.cost = cost; self.sku = sku; self.upc = upc; self.serial = serial; self.unit = unit
        self.photoIDs = photoIDs; self.tagIDs = tagIDs; self.folderIDs = folderIDs; self.minLevel = minLevel
        self.flagged = flagged; self.notes = notes; self.fieldValues = fieldValues; self.itemFields = itemFields
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

public struct Folder: Syncable, Sendable {
    public static let kind = "folder"
    public static var table: WritableKeyPath<InventoryData, [String: Folder]> { \.folders }
    public var id: String
    public var name: String
    public var parentID: String?
    public var colorHex: String
    public var notes: String
    public var sortIndex: Int
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), name: String, parentID: String? = nil, colorHex: String = "3B82F6",
                notes: String = "", sortIndex: Int = 0, updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.name = name; self.parentID = parentID; self.colorHex = colorHex; self.notes = notes
        self.sortIndex = sortIndex; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

public struct ItemList: Syncable, Sendable {
    public static let kind = "list"
    public static var table: WritableKeyPath<InventoryData, [String: ItemList]> { \.lists }
    public var id: String
    public var name: String
    public var parentID: String?
    public var colorHex: String
    public var itemIDs: [String]
    public var sortIndex: Int
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), name: String, parentID: String? = nil, colorHex: String = "22B8A7",
                itemIDs: [String] = [], sortIndex: Int = 0, updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.name = name; self.parentID = parentID; self.colorHex = colorHex; self.itemIDs = itemIDs
        self.sortIndex = sortIndex; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

public struct Tag: Syncable, Sendable {
    public static let kind = "tag"
    public static var table: WritableKeyPath<InventoryData, [String: Tag]> { \.tags }
    public var id: String
    public var name: String
    public var colorHex: String
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), name: String, colorHex: String = "8E8E93", updatedAt: Date = Date(),
                deleted: Bool = false) {
        self.id = id; self.name = name; self.colorHex = colorHex; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

// MARK: - Stock movement

public enum TransactionType: String, Codable, CaseIterable, Sendable {
    case stockIn, stockOut, move, adjustment, stockCount
    public var title: String {
        switch self {
        case .stockIn: return "Stock In"; case .stockOut: return "Stock Out"; case .move: return "Move"
        case .adjustment: return "Adjustment"; case .stockCount: return "Stock Count"
        }
    }
}

/// One immutable entry in the stock ledger. Quantities on hand are always the
/// sum of these, so two devices recording movement offline never overwrite
/// each other.
public struct StockTransaction: Syncable, Sendable {
    public static let kind = "txn"
    public static var table: WritableKeyPath<InventoryData, [String: StockTransaction]> { \.transactions }
    public var id: String
    public var type: TransactionType
    public var itemID: String
    /// Stock In / Stock Out / Move: positive amount moved.
    /// Adjustment / Stock Count: signed change applied at `toFolderID`.
    public var quantity: Double
    public var fromFolderID: String?
    public var toFolderID: String?
    /// Stock Count only: the quantity that was physically counted.
    public var counted: Double?
    public var date: Date
    public var userID: String
    public var userName: String
    public var reason: String
    public var note: String
    public var workflowID: String?
    public var updatedAt: Date
    public var deleted: Bool

    public init(id: String = IDGen.uuid(), type: TransactionType, itemID: String, quantity: Double,
                fromFolderID: String? = nil, toFolderID: String? = nil, counted: Double? = nil, date: Date = Date(),
                userID: String, userName: String, reason: String = "", note: String = "", workflowID: String? = nil,
                updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.type = type; self.itemID = itemID; self.quantity = quantity
        self.fromFolderID = fromFolderID; self.toFolderID = toFolderID; self.counted = counted; self.date = date
        self.userID = userID; self.userName = userName; self.reason = reason; self.note = note
        self.workflowID = workflowID; self.updatedAt = updatedAt; self.deleted = deleted
    }

    /// Per-location changes. The empty key is the root level (no folder).
    public var deltas: [(folder: String, delta: Double)] {
        switch type {
        case .stockIn: return [(toFolderID ?? "", quantity)]
        case .stockOut: return [(fromFolderID ?? "", -quantity)]
        case .move: return [(fromFolderID ?? "", -quantity), (toFolderID ?? "", quantity)]
        case .adjustment, .stockCount: return [(toFolderID ?? "", quantity)]
        }
    }
    /// Net change to the item's total quantity.
    public var netChange: Double { deltas.reduce(0) { $0 + $1.delta } }
}

// MARK: - Workflows

public enum WorkflowKind: String, Codable, CaseIterable, Sendable {
    case pickList, restockList, stockCount, stockIn, stockOut, move
    public var title: String {
        switch self {
        case .pickList: return "Pick Lists"; case .restockList: return "Restock Lists"
        case .stockCount: return "Stock Counts"; case .stockIn: return "Stock In"
        case .stockOut: return "Stock Out"; case .move: return "Move"
        }
    }
    public var singular: String {
        switch self {
        case .pickList: return "Pick List"; case .restockList: return "Restock List"
        case .stockCount: return "Stock Count"; case .stockIn: return "Stock In"
        case .stockOut: return "Stock Out"; case .move: return "Move"
        }
    }
    public var transactionType: TransactionType {
        switch self {
        case .pickList, .stockOut: return .stockOut
        case .restockList, .stockIn: return .stockIn
        case .stockCount: return .stockCount
        case .move: return .move
        }
    }
    public var needsSource: Bool { self == .pickList || self == .stockOut || self == .move }
    public var needsDestination: Bool { self == .restockList || self == .stockIn || self == .move || self == .stockCount }
}

public struct WorkflowLine: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var itemID: String
    /// Planned quantity (ignored for stock counts, where the count is entered).
    public var quantity: Double
    /// Quantity actually processed, or counted for a stock count.
    public var processed: Double?
    public var transactionID: String?
    public init(id: String = IDGen.uuid(), itemID: String, quantity: Double = 1, processed: Double? = nil,
                transactionID: String? = nil) {
        self.id = id; self.itemID = itemID; self.quantity = quantity; self.processed = processed
        self.transactionID = transactionID
    }
    public var isDone: Bool { processed != nil }
}

public struct Workflow: Syncable, Sendable {
    public static let kind = "workflow"
    public static var table: WritableKeyPath<InventoryData, [String: Workflow]> { \.workflows }
    public var id: String
    public var kind: WorkflowKind
    public var name: String
    public var note: String
    public var fromFolderID: String?
    public var toFolderID: String?
    public var lines: [WorkflowLine]
    public var completedAt: Date?
    public var createdBy: String
    public var createdAt: Date
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), kind: WorkflowKind, name: String, note: String = "",
                fromFolderID: String? = nil, toFolderID: String? = nil, lines: [WorkflowLine] = [],
                completedAt: Date? = nil, createdBy: String = "", createdAt: Date = Date(), updatedAt: Date = Date(),
                deleted: Bool = false) {
        self.id = id; self.kind = kind; self.name = name; self.note = note; self.fromFolderID = fromFolderID
        self.toFolderID = toFolderID; self.lines = lines; self.completedAt = completedAt; self.createdBy = createdBy
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deleted = deleted
    }
    public var isCompleted: Bool { completedAt != nil }
    public var doneCount: Int { lines.filter(\.isDone).count }
    public var progress: Double { lines.isEmpty ? 0 : Double(doneCount) / Double(lines.count) }
}

// MARK: - Alerts and reminders

public struct Recipients: Codable, Hashable, Sendable {
    public var includeSelf: Bool
    public var owners: Bool
    public var admins: Bool
    public var members: Bool
    /// Everyone holding this role.
    public var role: Role?
    public var memberIDs: [String]
    public init(includeSelf: Bool = true, owners: Bool = false, admins: Bool = false, members: Bool = false,
                role: Role? = nil, memberIDs: [String] = []) {
        self.includeSelf = includeSelf; self.owners = owners; self.admins = admins; self.members = members
        self.role = role; self.memberIDs = memberIDs
    }
    public func includes(memberID: String, role memberRole: Role, creatorID: String) -> Bool {
        if includeSelf && memberID == creatorID { return true }
        if owners && memberRole == .owner { return true }
        if admins && memberRole == .admin { return true }
        if members && memberRole == .member { return true }
        if let role, role == memberRole { return true }
        return memberIDs.contains(memberID)
    }
    public var summary: String {
        var parts: [String] = []
        if includeSelf { parts.append("Self") }
        if owners { parts.append("Owners") }
        if admins { parts.append("Admins") }
        if members { parts.append("Members") }
        if let role { parts.append("\(role.title)s") }
        if !memberIDs.isEmpty { parts.append("\(memberIDs.count) selected") }
        return parts.isEmpty ? "Nobody" : parts.joined(separator: ", ")
    }
}

public enum AlertCondition: String, Codable, CaseIterable, Sendable {
    case lowStock, nearLowStock, outOfStock, atOrBelowMin
    public var title: String {
        switch self {
        case .lowStock: return "Low stock"; case .nearLowStock: return "Near low stock"
        case .outOfStock: return "Out of stock"; case .atOrBelowMin: return "At or below min level"
        }
    }
}

public struct QuantityAlert: Syncable, Sendable {
    public static let kind = "alert"
    public static var table: WritableKeyPath<InventoryData, [String: QuantityAlert]> { \.alerts }
    public var id: String
    public var itemID: String
    public var condition: AlertCondition
    /// Used by `.atOrBelowMin`.
    public var threshold: Double?
    public var recipients: Recipients
    public var createdBy: String
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), itemID: String, condition: AlertCondition, threshold: Double? = nil,
                recipients: Recipients = Recipients(), createdBy: String, updatedAt: Date = Date(),
                deleted: Bool = false) {
        self.id = id; self.itemID = itemID; self.condition = condition; self.threshold = threshold
        self.recipients = recipients; self.createdBy = createdBy; self.updatedAt = updatedAt; self.deleted = deleted
    }
}

public enum ReminderKind: String, Codable, CaseIterable, Sendable {
    case restock, expiration, followUp
    public var title: String {
        switch self { case .restock: return "Restock"; case .expiration: return "Expiration"; case .followUp: return "Follow-up" }
    }
}

public struct Reminder: Syncable, Sendable {
    public static let kind = "reminder"
    public static var table: WritableKeyPath<InventoryData, [String: Reminder]> { \.reminders }
    public var id: String
    public var itemID: String?
    public var title: String
    public var kind: ReminderKind
    public var dueDate: Date
    public var note: String
    public var done: Bool
    public var recipients: Recipients
    public var createdBy: String
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), itemID: String? = nil, title: String, kind: ReminderKind, dueDate: Date,
                note: String = "", done: Bool = false, recipients: Recipients = Recipients(), createdBy: String,
                updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.itemID = itemID; self.title = title; self.kind = kind; self.dueDate = dueDate
        self.note = note; self.done = done; self.recipients = recipients; self.createdBy = createdBy
        self.updatedAt = updatedAt; self.deleted = deleted
    }
}

// MARK: - Activity log, labels, settings

public struct ActivityEntry: Syncable, Sendable {
    public static let kind = "activity"
    public static var table: WritableKeyPath<InventoryData, [String: ActivityEntry]> { \.activity }
    public var id: String
    public var date: Date
    public var userID: String
    public var userName: String
    public var action: String
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), date: Date = Date(), userID: String, userName: String, action: String,
                updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.date = date; self.userID = userID; self.userName = userName; self.action = action
        self.updatedAt = updatedAt; self.deleted = deleted
    }
}

public enum CodeType: String, Codable, CaseIterable, Sendable {
    case qr, code128
    public var title: String { self == .qr ? "QR Code" : "Barcode" }
}

public enum PaperSize: String, Codable, CaseIterable, Sendable {
    /// One label per page, for thermal and roll printers.
    case label
    case usLetter, a4
    public var title: String {
        switch self { case .label: return "Label Roll"; case .usLetter: return "US Letter"; case .a4: return "A4" }
    }
    /// Page size in points; nil means the page is the label itself.
    public var pointSize: (width: Double, height: Double)? {
        switch self {
        case .label: return nil
        case .usLetter: return (612, 792)
        case .a4: return (595.28, 841.89)
        }
    }
}

public struct LabelTemplate: Syncable, Sendable {
    public static let kind = "template"
    public static var table: WritableKeyPath<InventoryData, [String: LabelTemplate]> { \.templates }
    public var id: String
    public var name: String
    public var widthMM: Double
    public var heightMM: Double
    public var codeType: CodeType
    public var showName: Bool
    public var showID: Bool
    public var showPrice: Bool
    public var builtIn: Bool
    public var updatedAt: Date
    public var deleted: Bool
    public init(id: String = IDGen.uuid(), name: String, widthMM: Double, heightMM: Double, codeType: CodeType = .qr,
                showName: Bool = true, showID: Bool = true, showPrice: Bool = true, builtIn: Bool = false,
                updatedAt: Date = Date(), deleted: Bool = false) {
        self.id = id; self.name = name; self.widthMM = widthMM; self.heightMM = heightMM; self.codeType = codeType
        self.showName = showName; self.showID = showID; self.showPrice = showPrice; self.builtIn = builtIn
        self.updatedAt = updatedAt; self.deleted = deleted
    }
    public static let pointsPerMM = 72.0 / 25.4
    public var widthPoints: Double { widthMM * Self.pointsPerMM }
    public var heightPoints: Double { heightMM * Self.pointsPerMM }
    public var sizeText: String {
        let inW = widthMM / 25.4, inH = heightMM / 25.4
        func isRound(_ v: Double) -> Bool { abs(v * 4 - (v * 4).rounded()) < 0.02 }
        if isRound(inW) && isRound(inH) { return "\(Fmt.number(inW)) × \(Fmt.number(inH)) in" }
        return "\(Fmt.number(widthMM)) × \(Fmt.number(heightMM)) mm"
    }

    public static let builtIns: [LabelTemplate] = [
        LabelTemplate(id: "builtin-4x2", name: "Shipping 4 × 2 in", widthMM: 101.6, heightMM: 50.8, builtIn: true),
        LabelTemplate(id: "builtin-60x35", name: "Thermal 60 × 35 mm", widthMM: 60, heightMM: 35, builtIn: true),
        LabelTemplate(id: "builtin-2x1", name: "Small 2 × 1 in", widthMM: 50.8, heightMM: 25.4, builtIn: true),
        LabelTemplate(id: "builtin-avery5160", name: "Address 2⅝ × 1 in", widthMM: 66.7, heightMM: 25.4,
                      codeType: .code128, builtIn: true),
        LabelTemplate(id: "builtin-50x30", name: "Thermal 50 × 30 mm", widthMM: 50, heightMM: 30,
                      codeType: .code128, builtIn: true),
    ]
}

public struct TeamSettings: Codable, Hashable, Sendable {
    public var currencyCode: String
    public var companyName: String
    public var updatedAt: Date
    public init(currencyCode: String = "USD", companyName: String = "", updatedAt: Date = Date(timeIntervalSince1970: 0)) {
        self.currencyCode = currencyCode; self.companyName = companyName; self.updatedAt = updatedAt
    }
}

// MARK: - Formatting

public enum Fmt {
    /// 12 → "12", 2.5 → "2.5", 1497 → "1,497".
    public static func number(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
    public static func money(_ v: Double, currency: String = "USD") -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currency
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.2f", v)
    }
    public static func units(_ v: Double, unit: String = "units") -> String {
        let singular = unit.hasSuffix("s") ? String(unit.dropLast()) : unit
        return "\(number(v)) \(v == 1 ? singular : unit)"
    }
    public static func signed(_ v: Double) -> String {
        v > 0 ? "+ \(number(v))" : (v < 0 ? "− \(number(-v))" : "0")
    }
}
