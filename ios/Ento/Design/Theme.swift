import SwiftUI
import EntoCore

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&value)
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    static let brandBlue = Color(hex: "2B5CF6")
    static let brandPurple = Color(hex: "6A28F0")
    static let positive = Color(hex: "22B573")
    static let negative = Color(hex: "E5484D")
    static let warning = Color(hex: "F5A524")
    /// Hairline around cards, as in the reference designs.
    static let cardStroke = Color(uiColor: .separator).opacity(0.45)
    static let cardFill = Color(uiColor: .secondarySystemBackground).opacity(0.45)
    static let fieldFill = Color(uiColor: .tertiarySystemFill)
}

enum Palette {
    /// Colours offered for folders, lists and tags.
    static let choices = ["3B82F6", "2B5CF6", "6A28F0", "A855F7", "EF4444", "F59E0B", "22B573", "22B8A7", "8E8E93"]
}

enum Radius {
    static let card: CGFloat = 14
    static let thumb: CGFloat = 12
    static let hero: CGFloat = 22
    static let chip: CGFloat = 8
}

extension StockLevel {
    var color: Color {
        switch self {
        case .ok: return .positive
        case .nearLow: return .warning
        case .low: return Color(hex: "F97316")
        case .out: return .negative
        }
    }
}

extension TransactionType {
    var symbol: String {
        switch self {
        case .stockIn: return "plus"
        case .stockOut: return "minus"
        case .move: return "arrow.left.arrow.right"
        case .adjustment: return "slider.horizontal.3"
        case .stockCount: return "checkmark"
        }
    }
    var color: Color {
        switch self {
        case .stockIn: return .positive
        case .stockOut: return Color(uiColor: .systemGray)
        case .move: return Color(hex: "22B8D6")
        case .adjustment: return .warning
        case .stockCount: return .brandBlue
        }
    }
}

extension WorkflowKind {
    var symbol: String {
        switch self {
        case .pickList: return "checklist"
        case .restockList: return "basket.fill"
        case .stockCount: return "checkmark"
        case .stockIn: return "plus"
        case .stockOut: return "minus"
        case .move: return "arrow.left.arrow.right"
        }
    }
    var color: Color {
        switch self {
        case .pickList: return Color(hex: "5B5BF0")
        case .restockList: return Color(hex: "F5B301")
        case .stockCount: return .brandBlue
        case .stockIn: return .positive
        case .stockOut: return Color(uiColor: .systemGray)
        case .move: return Color(hex: "22B8D6")
        }
    }
}

extension FieldType {
    var symbol: String {
        switch self {
        case .text: return "textformat"
        case .number: return "number"
        case .amount: return "dollarsign"
        case .barcode: return "barcode.viewfinder"
        case .list: return "list.bullet"
        case .notes: return "note.text"
        }
    }
    var color: Color {
        switch self {
        case .text: return .brandBlue
        case .number: return Color(hex: "22B8A7")
        case .amount: return .positive
        case .barcode: return Color(uiColor: .label)
        case .list: return Color(hex: "C026D3")
        case .notes: return .warning
        }
    }
}

// MARK: - Modifiers

struct CardModifier: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardFill, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.cardStroke, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View { modifier(CardModifier(padding: padding)) }

    /// Standard page: white background, comfortable side margins, hidden nav title.
    func screen() -> some View {
        self.background(Color(uiColor: .systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = .brandBlue
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(color.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35),
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.fieldFill.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}
