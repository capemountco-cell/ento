import SwiftUI
import EntoCore

/// Large bold page title with a small status line, as in the reference screens.
struct ScreenHeader: View {
    var title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Item photo, or a tinted placeholder derived from the item's name.
struct ItemThumbnail: View {
    @Environment(AppStore.self) private var store
    var item: Item
    var size: CGFloat = 60
    var cornerRadius: CGFloat = Radius.thumb

    private static let tints = ["4FB3E8", "5ED6A0", "6A28F0", "F5C542", "F58E6B", "2B5CF6", "22B8A7", "C084FC"]

    var body: some View {
        let _ = store.photoRevision
        Group {
            if let id = item.photoIDs.first, let image = PhotoStore.shared.image(id, thumbnail: true) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                let tint = Color(hex: Self.tints[abs(stableHash(item.id)) % Self.tints.count])
                ZStack {
                    LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: size * 0.38))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: item.photoIDs.first) {
            if let id = item.photoIDs.first { store.fetchPhotoIfNeeded(id) }
        }
        .accessibilityHidden(true)
    }

    private func stableHash(_ text: String) -> Int {
        text.unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) }
    }
}

struct QuantityBadge: View {
    var quantity: Double
    var level: StockLevel
    var body: some View {
        Text(Fmt.number(quantity))
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(level == .ok ? Color.primary : Color.white)
            .padding(.horizontal, 10)
            .frame(minWidth: 36, minHeight: 28)
            .background(level == .ok ? Color.fieldFill : level.color, in: Capsule())
            .accessibilityLabel("\(Fmt.number(quantity)) in stock, \(level.title)")
    }
}

struct TagChip: View {
    var name: String
    var body: some View {
        Text(name)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).strokeBorder(Color(uiColor: .systemGray3), lineWidth: 1))
    }
}

/// A row for an item: large thumbnail, name, folder count and units.
struct ItemRow: View {
    @Environment(AppStore.self) private var store
    var item: Item
    var folderID: String?? = nil

    var body: some View {
        let total = store.data.quantity(of: item.id)
        let shown: Double = {
            if let folderID { return store.data.quantity(of: item.id, in: folderID) }
            return total
        }()
        HStack(spacing: 14) {
            ItemThumbnail(item: item)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 8) {
                    Label("\(store.data.locations(of: item).count)", systemImage: "folder")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.tertiary)
                    Rectangle().fill(Color(uiColor: .separator)).frame(width: 1, height: 14)
                    (Text(Fmt.number(shown)).foregroundStyle(.primary) + Text(" \(shown == 1 && item.unit.hasSuffix("s") ? String(item.unit.dropLast()) : item.unit)").foregroundStyle(.secondary))
                    if item.flagged {
                        Image(systemName: "flag.fill").font(.caption).foregroundStyle(Color.warning)
                    }
                }
                .font(.subheadline)
            }
            Spacer(minLength: 8)
            let level = store.data.stockLevel(of: item)
            if level != .ok {
                QuantityBadge(quantity: total, level: level)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 72)
        .contentShape(Rectangle())
    }
}

struct IconTile: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct CountPill: View {
    var count: Int
    var body: some View {
        Text("\(count)")
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.brandBlue)
            .padding(.horizontal, 8)
            .frame(minWidth: 26, minHeight: 24)
            .background(Color.brandBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// Search field with an optional scan button.
struct SearchField: View {
    @Binding var text: String
    var prompt = "Search by name, barcode, or attribute"
    var onScan: (() -> Void)?
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
            if let onScan {
                Button(action: onScan) { Image(systemName: "barcode.viewfinder").font(.title3) }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("Scan a barcode")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, onScan == nil ? 12 : 2)
        .frame(minHeight: 46)
        .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct EmptyState: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(.brandBlue)
                    .controlSize(.large)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity)
    }
}

/// A flow layout that wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct ColorChoiceRow: View {
    @Binding var selection: String
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Palette.choices, id: \.self) { hex in
                Button { selection = hex } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Color.primary, lineWidth: selection == hex ? 2.5 : 0).padding(-4))
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour \(hex)")
                .accessibilityAddTraits(selection == hex ? .isSelected : [])
            }
        }
    }
}

/// Text field bound to an optional number.
struct NumberField: View {
    var title: String
    @Binding var value: Double?
    var body: some View {
        TextField(title, value: $value, format: .number.precision(.fractionLength(0...2)).grouping(.never))
            .keyboardType(.decimalPad)
    }
}

struct LabeledNumberField: View {
    var label: String
    var placeholder = "0"
    @Binding var value: Double?
    var body: some View {
        LabeledContent(label) {
            NumberField(title: placeholder, value: $value).multilineTextAlignment(.trailing)
        }
    }
}

/// Transient message shown at the top of the app.
struct BannerView: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 20)
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}

extension Date {
    /// "Aug 21st 10:18 AM", as in the transaction timeline.
    var timelineText: String {
        let day = Calendar.current.component(.day, from: self)
        let suffix: String
        switch (day % 10, day % 100) {
        case (1, let h) where h != 11: suffix = "st"
        case (2, let h) where h != 12: suffix = "nd"
        case (3, let h) where h != 13: suffix = "rd"
        default: suffix = "th"
        }
        let month = formatted(.dateTime.month(.abbreviated))
        let time = formatted(date: .omitted, time: .shortened)
        return "\(month) \(day)\(suffix) \(time)"
    }
}
