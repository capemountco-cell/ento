import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import EntoCore

/// Draws QR / barcode labels. The same drawing code feeds the on-screen
/// preview and the printed PDF, so what you see is what prints.
enum LabelRenderer {
    private static let context = CIContext()

    static func codeImage(_ payload: String, type: CodeType) -> UIImage? {
        let output: CIImage?
        switch type {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(payload.utf8)
            filter.correctionLevel = "M"
            output = filter.outputImage
        case .code128:
            guard Barcodes.canEncodeCode128(payload) else { return nil }
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = Data(payload.utf8)
            filter.quietSpace = 4
            output = filter.outputImage
        }
        guard let output, let cg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Draws one label into `rect` of the current UIKit graphics context.
    static func draw(item: Item, template: LabelTemplate, currency: String, in rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.interpolationQuality = .none
        UIColor.white.setFill()
        cg.fill(rect)

        let pad = max(4, min(rect.width, rect.height) * 0.08)
        let inner = rect.insetBy(dx: pad, dy: pad)
        let payload = Barcodes.labelPayload(for: item, type: template.codeType)
        let code = codeImage(payload, type: template.codeType)
        let base = max(6, min(inner.height * 0.17, inner.width * 0.075))
        let price = item.price.map { Fmt.money($0, currency: currency) }

        func text(_ string: String, font: UIFont, color: UIColor = .black, in box: CGRect, lines: Int, align: NSTextAlignment = .left) -> CGFloat {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = align
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            let height = min(box.height, ceil(font.lineHeight * CGFloat(lines)))
            let target = CGRect(x: box.minX, y: box.minY, width: box.width, height: height)
            (string as NSString).draw(with: target, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes, context: nil)
            let measured = (string as NSString).boundingRect(with: CGSize(width: box.width, height: height),
                                                              options: [.usesLineFragmentOrigin], attributes: attributes, context: nil)
            return min(height, ceil(measured.height))
        }

        switch template.codeType {
        case .qr:
            let side = min(inner.height, inner.width * 0.42)
            let qrRect = CGRect(x: inner.minX, y: inner.midY - side / 2, width: side, height: side)
            code?.draw(in: qrRect)
            var box = CGRect(x: qrRect.maxX + pad, y: inner.minY, width: inner.maxX - qrRect.maxX - pad, height: inner.height)
            guard box.width > 10 else { return }
            // Centre the text block vertically beside the code.
            var blockHeight: CGFloat = 0
            if template.showID { blockHeight += base * 0.8 * 1.3 }
            if template.showName { blockHeight += base * 1.25 * 2 }
            if template.showPrice && price != nil { blockHeight += base * 1.3 }
            box.origin.y = max(inner.minY, inner.midY - blockHeight / 2)
            box.size.height = inner.maxY - box.minY
            if template.showID {
                let used = text(item.code, font: .monospacedSystemFont(ofSize: base * 0.72, weight: .regular), color: .darkGray, in: box, lines: 1)
                box.origin.y += used + base * 0.2; box.size.height -= used + base * 0.2
            }
            if template.showName {
                let used = text(item.name, font: .systemFont(ofSize: base, weight: .semibold), in: box, lines: 3)
                box.origin.y += used + base * 0.2; box.size.height -= used + base * 0.2
            }
            if template.showPrice, let price, box.height > base {
                _ = text(price, font: .systemFont(ofSize: base, weight: .regular), in: box, lines: 1)
            }
        case .code128:
            var box = inner
            if template.showName {
                let used = text(item.name, font: .systemFont(ofSize: base, weight: .semibold), in: box, lines: 2, align: .center)
                box.origin.y += used + base * 0.25; box.size.height -= used + base * 0.25
            }
            let footerHeight = base * 0.95
            let barHeight = max(8, box.height - footerHeight - base * 0.2)
            let barRect = CGRect(x: box.minX, y: box.minY, width: box.width, height: barHeight)
            if let code {
                code.draw(in: barRect)
            } else {
                _ = text("Code can’t be shown as a barcode", font: .systemFont(ofSize: base * 0.7), color: .gray, in: barRect, lines: 2, align: .center)
            }
            var footer: [String] = []
            if template.showID || payload != item.code { footer.append(payload) }
            if template.showPrice, let price { footer.append(price) }
            let footerRect = CGRect(x: box.minX, y: barRect.maxY + base * 0.2, width: box.width, height: footerHeight)
            _ = text(footer.joined(separator: "   "), font: .monospacedSystemFont(ofSize: base * 0.7, weight: .regular), in: footerRect, lines: 1, align: .center)
        }
    }

    static func preview(item: Item, template: LabelTemplate, currency: String) -> UIImage {
        let size = CGSize(width: template.widthPoints, height: template.heightPoints)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 4
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(item: item, template: template, currency: currency, in: CGRect(origin: .zero, size: size))
        }
    }

    /// A print-ready PDF: one label per page for rolls, or a grid on US Letter / A4.
    static func pdf(items: [Item], template: LabelTemplate, paper: PaperSize, copies: Int, currency: String) -> Data {
        let labels = items.flatMap { Array(repeating: $0, count: max(1, copies)) }
        let labelSize = CGSize(width: template.widthPoints, height: template.heightPoints)
        guard let page = paper.pointSize else {
            let bounds = CGRect(origin: .zero, size: labelSize)
            return UIGraphicsPDFRenderer(bounds: bounds).pdfData { ctx in
                for item in labels {
                    ctx.beginPage()
                    draw(item: item, template: template, currency: currency, in: bounds)
                }
            }
        }
        let sheet = LabelLayout.sheet(labelWidth: labelSize.width, labelHeight: labelSize.height, pageWidth: page.width, pageHeight: page.height)
        let bounds = CGRect(x: 0, y: 0, width: page.width, height: page.height)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { ctx in
            for (index, item) in labels.enumerated() {
                let slot = index % sheet.perPage
                if slot == 0 { ctx.beginPage() }
                let column = slot % sheet.columns, row = slot / sheet.columns
                let rect = CGRect(x: sheet.marginX + Double(column) * (labelSize.width + sheet.gapX),
                                  y: sheet.marginY + Double(row) * (labelSize.height + sheet.gapY),
                                  width: labelSize.width, height: labelSize.height)
                draw(item: item, template: template, currency: currency, in: rect)
                UIColor(white: 0.85, alpha: 1).setStroke()
                let outline = UIBezierPath(roundedRect: rect, cornerRadius: 4)
                outline.lineWidth = 0.25
                outline.stroke()
            }
        }
    }
}

enum Exporter {
    /// Writes export data to a temporary file that can be shared or previewed.
    static func write(_ data: Data, name: String) -> URL? {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func print(_ data: Data, jobName: String) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = jobName
        info.outputType = .general
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true, completionHandler: nil)
    }
}
