import Foundation
import UIKit
import SwiftUI

/// PDF 导出服务：纯本地生成，不上传任何数据。
enum PDFExporter {
    /// A4 纸尺寸，72 dpi 下的点数。
    private static let a4 = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)

    /// 将多张图片按顺序合成一个 PDF。
    static func export(images: [UIImage], title: String = "扫描文档") -> URL? {
        guard !images.isEmpty else { return nil }
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, [
            kCGPDFContextTitle as String: title,
            kCGPDFContextCreator as String: "ScanMaster"
        ])
        for image in images {
            UIGraphicsBeginPDFPage()
            image.draw(in: fitRect(for: image.size, in: a4))
        }
        UIGraphicsEndPDFContext()
        return write(data, fileName: title)
    }

    /// 身份证正反面合成到一张 A4 页面。
    static func exportIDCard(front: UIImage, back: UIImage) -> URL? {
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, [kCGPDFContextTitle as String: "身份证正反面"])
        UIGraphicsBeginPDFPage()

        // 身份证标准尺寸 85.6mm × 54mm，按真实比例绘制。
        let mmToPoint: CGFloat = 72.0 / 25.4
        let cardWidth = 85.6 * mmToPoint
        let cardHeight = 54.0 * mmToPoint
        let x = (a4.width - cardWidth) / 2
        let gap: CGFloat = 28
        let totalHeight = cardHeight * 2 + gap
        let startY = (a4.height - totalHeight) / 2

        front.draw(in: CGRect(x: x, y: startY, width: cardWidth, height: cardHeight))
        back.draw(in: CGRect(x: x, y: startY + cardHeight + gap, width: cardWidth, height: cardHeight))

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 10),
            .foregroundColor: UIColor.secondaryLabel
        ]
        NSString(string: "人像面").draw(at: CGPoint(x: x, y: startY - 16), withAttributes: attributes)
        NSString(string: "国徽面").draw(at: CGPoint(x: x, y: startY + cardHeight + gap - 16), withAttributes: attributes)

        UIGraphicsEndPDFContext()
        return write(data, fileName: "身份证正反面")
    }

    /// 一页 A4 放两个人的身份证：左列第 1 人（上人像下国徽），右列第 2 人，共四张。
    static func exportIDCardDual(front1: UIImage, back1: UIImage, front2: UIImage, back2: UIImage) -> URL? {
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, [kCGPDFContextTitle as String: "双人身份证正反面"])
        UIGraphicsBeginPDFPage()

        let mmToPoint: CGFloat = 72.0 / 25.4
        let cardWidth = 85.6 * mmToPoint
        let cardHeight = 54.0 * mmToPoint
        let columnGap: CGFloat = 20
        let rowGap: CGFloat = 70
        let totalWidth = cardWidth * 2 + columnGap
        let totalHeight = cardHeight * 2 + rowGap
        let x = (a4.width - totalWidth) / 2
        let y = (a4.height - totalHeight) / 2
        let rightX = x + cardWidth + columnGap
        let bottomY = y + cardHeight + rowGap

        front1.draw(in: CGRect(x: x, y: y, width: cardWidth, height: cardHeight))
        back1.draw(in: CGRect(x: x, y: bottomY, width: cardWidth, height: cardHeight))
        front2.draw(in: CGRect(x: rightX, y: y, width: cardWidth, height: cardHeight))
        back2.draw(in: CGRect(x: rightX, y: bottomY, width: cardWidth, height: cardHeight))

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11),
            .foregroundColor: UIColor.secondaryLabel
        ]
        NSString(string: "第 1 人").draw(at: CGPoint(x: x, y: y - 20), withAttributes: attributes)
        NSString(string: "第 2 人").draw(at: CGPoint(x: rightX, y: y - 20), withAttributes: attributes)

        UIGraphicsEndPDFContext()
        return write(data, fileName: "双人身份证正反面")
    }

    // MARK: - 工具

    private static func fitRect(for size: CGSize, in page: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return page.insetBy(dx: 28, dy: 28) }
        let maxWidth = page.width - 56
        let maxHeight = page.height - 56
        let scale = min(maxWidth / size.width, maxHeight / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(
            x: (page.width - width) / 2,
            y: (page.height - height) / 2,
            width: width,
            height: height
        )
    }

    private static func write(_ data: NSMutableData, fileName: String) -> URL? {
        let safeName = fileName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName)-\(UUID().uuidString).pdf")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }
}

/// 系统分享面板（导出 PDF / 文本时弹出）。
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
