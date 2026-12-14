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
    /// Amber that stays readable as text in light and dark mode. Used only for "running low".
    static let caution = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.96, green: 0.71, blue: 0.27, alpha: 1) : UIColor(red: 0.54, green: 0.33, blue: 0.0, alpha: 1) })
    /// Red that stays readable as text in light and dark mode. Used only for "out of stock" and removals.
    static let alarm = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1.0, green: 0.45, blue: 0.42, alpha: 1) : UIColor(red: 0.71, green: 0.14, blue: 0.09, alpha: 1) })
    /// Green that stays readable as text in light and dark mode. Used only for stock coming in.
    static let gain = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.30, green: 0.80, blue: 0.52, alpha: 1) : UIColor(red: 0.08, green: 0.50, blue: 0.24, alpha: 1) })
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
        case .ok: return .secondary
        case .nearLow, .low: return .caution
        case .out: return .alarm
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
    /// Icons are neutral: colour is kept for status, not decoration.
    var color: Color? { nil }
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
    var color: Color? { nil }
    /// One line saying what the workflow is for.
    var summary: String {
        switch self {
        case .pickList: return "Collect items for an order or event"
        case .restockList: return "Refill a location from storage"
        case .stockCount: return "Count what is on the shelf"
        case .stockIn: return "Receive a delivery"
        case .stockOut: return "Record items used or sold"
        case .move: return "Move items between locations"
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
    var color: Color? { nil }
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

/// The screen's main action as a full-width button at the bottom, within thumb reach.
struct BottomActionBar: View {
    var title: String
    var symbol: String
    var isEnabled = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!isEnabled)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

extension View {
    /// Pins the main action above the tab bar instead of a small button in the top corner.
    func bottomAction(_ title: String, systemImage: String = "plus", isVisible: Bool = true, isEnabled: Bool = true,
                      action: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isVisible { BottomActionBar(title: title, symbol: systemImage, isEnabled: isEnabled, action: action) }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = .brandBlue
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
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
