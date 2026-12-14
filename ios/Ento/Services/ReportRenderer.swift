import UIKit
import EntoCore

/// Lays out report tables and item cards as paginated PDFs.
enum ReportRenderer {
    private static let margin: CGFloat = 36

    private static func draw(_ string: String, in rect: CGRect, font: UIFont, color: UIColor = .black,
                             align: NSTextAlignment = .left, wraps: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        (string as NSString).draw(with: rect, options: wraps ? [.usesLineFragmentOrigin, .truncatesLastVisibleLine] : [.usesLineFragmentOrigin],
                                  attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style], context: nil)
    }

    private static func header(_ title: String, subtitle: String, page: Int, bounds: CGRect) -> CGFloat {
        draw(title, in: CGRect(x: margin, y: margin, width: bounds.width - 2 * margin, height: 28), font: .systemFont(ofSize: 22, weight: .bold))
        draw(subtitle, in: CGRect(x: margin, y: margin + 28, width: bounds.width - 2 * margin, height: 14),
             font: .systemFont(ofSize: 10), color: .darkGray)
        draw("Page \(page)", in: CGRect(x: margin, y: bounds.height - margin + 8, width: bounds.width - 2 * margin, height: 12),
             font: .systemFont(ofSize: 8), color: .gray, align: .right)
        draw("Ento", in: CGRect(x: margin, y: bounds.height - margin + 8, width: 100, height: 12), font: .systemFont(ofSize: 8, weight: .semibold), color: .gray)
        return margin + 52
    }

    static func tablePDF(_ table: ReportTable, paper: PaperSize) -> Data {
        let size = paper.pointSize ?? (612, 792)
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let width = bounds.width - 2 * margin
        let weights = table.weights.count == table.columns.count ? table.weights : Array(repeating: 1, count: table.columns.count)
        let total = weights.reduce(0, +)
        let widths = weights.map { CGFloat($0 / total) * width }
        let rowHeight: CGFloat = 20
        let font = UIFont.systemFont(ofSize: 9), bold = UIFont.systemFont(ofSize: 9, weight: .semibold)

        func row(_ cells: [String], y: CGFloat, font: UIFont, fill: UIColor?) {
            if let fill {
                fill.setFill()
                UIRectFill(CGRect(x: margin, y: y, width: width, height: rowHeight))
            }
            var x = margin
            for (index, cell) in cells.enumerated() where index < widths.count {
                draw(cell, in: CGRect(x: x + 4, y: y + 4.5, width: widths[index] - 8, height: rowHeight - 6), font: font,
                     align: table.numeric.contains(index) ? .right : .left)
                x += widths[index]
            }
        }

        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { ctx in
            var page = 0
            var y: CGFloat = 0
            func newPage() {
                ctx.beginPage()
                page += 1
                y = header(table.title, subtitle: table.subtitle, page: page, bounds: bounds)
                row(table.columns, y: y, font: bold, fill: UIColor(white: 0.92, alpha: 1))
                y += rowHeight
            }
            newPage()
            if table.rows.isEmpty {
                draw("Nothing to report.", in: CGRect(x: margin, y: y + 12, width: width, height: 16), font: .systemFont(ofSize: 11), color: .gray)
            }
            for (index, cells) in table.rows.enumerated() {
                if y + rowHeight > bounds.height - margin - 4 { newPage() }
                row(cells, y: y, font: font, fill: index % 2 == 1 ? UIColor(white: 0.97, alpha: 1) : nil)
                y += rowHeight
            }
            if let footer = table.footer {
                if y + rowHeight > bounds.height - margin - 4 { newPage() }
                UIColor.black.setStroke()
                let rule = UIBezierPath()
                rule.move(to: CGPoint(x: margin, y: y)); rule.addLine(to: CGPoint(x: margin + width, y: y))
                rule.lineWidth = 0.75; rule.stroke()
                row(footer, y: y, font: bold, fill: nil)
            }
        }
    }

    /// Item cards: photo, name, details, quantity and a scannable QR code. Six per page.
    static func cardsPDF(items: [Item], data: InventoryData, paper: PaperSize, subtitle: String) -> Data {
        let size = paper.pointSize ?? (612, 792)
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let columns = 2, rows = 3, gap: CGFloat = 12
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { ctx in
            var page = 0
            var top: CGFloat = 0
            if items.isEmpty {
                ctx.beginPage()
                top = header("Item Cards", subtitle: subtitle, page: 1, bounds: bounds)
                draw("Nothing to report.", in: CGRect(x: margin, y: top + 12, width: 300, height: 16), font: .systemFont(ofSize: 11), color: .gray)
            }
            for (index, item) in items.enumerated() {
                let slot = index % (columns * rows)
                if slot == 0 {
                    ctx.beginPage()
                    page += 1
                    top = header("Item Cards", subtitle: subtitle, page: page, bounds: bounds)
                }
                let cardWidth = (bounds.width - 2 * margin - gap * CGFloat(columns - 1)) / CGFloat(columns)
                let cardHeight = (bounds.height - top - margin - gap * CGFloat(rows - 1)) / CGFloat(rows)
                let rect = CGRect(x: margin + CGFloat(slot % columns) * (cardWidth + gap), y: top + CGFloat(slot / columns) * (cardHeight + gap),
                                  width: cardWidth, height: cardHeight)
                let outline = UIBezierPath(roundedRect: rect, cornerRadius: 8)
                UIColor(white: 0.8, alpha: 1).setStroke()
                outline.lineWidth = 0.75
                outline.stroke()

                let inner = rect.insetBy(dx: 10, dy: 10)
                let photoSide: CGFloat = 78
                let photoRect = CGRect(x: inner.minX, y: inner.minY, width: photoSide, height: photoSide)
                if let id = item.photoIDs.first, let photo = PhotoStore.shared.image(id, thumbnail: true), let cg = UIGraphicsGetCurrentContext() {
                    cg.saveGState()
                    UIBezierPath(roundedRect: photoRect, cornerRadius: 6).addClip()
                    let scale = max(photoSide / photo.size.width, photoSide / photo.size.height)
                    let drawSize = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                    photo.draw(in: CGRect(x: photoRect.midX - drawSize.width / 2, y: photoRect.midY - drawSize.height / 2, width: drawSize.width, height: drawSize.height))
                    cg.restoreGState()
                } else {
                    UIColor(white: 0.93, alpha: 1).setFill()
                    UIBezierPath(roundedRect: photoRect, cornerRadius: 6).fill()
                }
                let qrSide: CGFloat = 60
                LabelRenderer.codeImage(item.code, type: .qr)?.draw(in: CGRect(x: inner.maxX - qrSide, y: inner.minY, width: qrSide, height: qrSide))
                let textX = photoRect.maxX + 8
                let textWidth = inner.maxX - qrSide - 8 - textX
                draw(item.name, in: CGRect(x: textX, y: inner.minY, width: textWidth, height: 40), font: .systemFont(ofSize: 11, weight: .semibold), wraps: true)
                let quantity = data.quantity(of: item.id)
                draw(Fmt.units(quantity, unit: item.unit), in: CGRect(x: textX, y: inner.minY + 44, width: textWidth, height: 16),
                     font: .systemFont(ofSize: 12, weight: .bold))
                draw(data.stockLevel(of: item).title, in: CGRect(x: textX, y: inner.minY + 60, width: textWidth, height: 12), font: .systemFont(ofSize: 8), color: .darkGray)

                var y = photoRect.maxY + 8
                var details = data.cardDetails(of: item)
                let places = data.locations(of: item).map { "\($0.name) \(Fmt.number($0.quantity))" }.joined(separator: ", ")
                if !places.isEmpty { details.append((label: "Locations", value: places)) }
                let tags = item.tagIDs.compactMap { data.get(Tag.self, $0)?.name }.joined(separator: ", ")
                if !tags.isEmpty { details.append((label: "Tags", value: tags)) }
                for detail in details {
                    guard y + 12 <= inner.maxY else { break }
                    draw(detail.label, in: CGRect(x: inner.minX, y: y, width: 70, height: 11), font: .systemFont(ofSize: 8), color: .gray)
                    draw(detail.value, in: CGRect(x: inner.minX + 72, y: y, width: inner.width - 72, height: 11), font: .systemFont(ofSize: 8))
                    y += 12
                }
            }
        }
    }
}
