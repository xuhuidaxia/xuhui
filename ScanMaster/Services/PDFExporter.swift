import Foundation
import UIKit
import SwiftUI

/// PDF 导出服务：纯本地生成，不上传任何数据。
/// 约定：打印页面只绘制证件图片本身，绝不绘制任何文字（水印/标签/标题/页码）。
enum PDFExporter {
    /// A4 纸尺寸，72 dpi 下的点数。
    private static let a4 = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)

    /// 证件照目标打印分辨率（dpi）。300dpi 对打印已足够清晰。
    private static let printDPI: CGFloat = 300

    /// 将多张图片按顺序合成一个 PDF。
    static func export(images: [UIImage], title: String = "扫描文档") -> URL? {
        guard !images.isEmpty else { return nil }
        let data = NSMutableData()
        // 不写入 PDF 标题/创建者元数据（避免阅读器显示为页眉）。
        UIGraphicsBeginPDFContextToData(data, a4, nil)
        for image in images {
            UIGraphicsBeginPDFPage()
            let rect = fitRect(for: image.size, in: a4)
            let px = CGSize(width: rect.width / 72.0 * printDPI,
                            height: rect.height / 72.0 * printDPI)
            compressedForPrint(image, targetPixelSize: px).draw(in: rect)
        }
        UIGraphicsEndPDFContext()
        return write(data, fileName: title)
    }

    /// 身份证正反面合成到一张 A4 页面。
    static func exportIDCard(front: UIImage, back: UIImage) -> URL? {
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, nil)
        UIGraphicsBeginPDFPage()

        let px = cardPixelSize()
        let f = compressedForPrint(front, targetPixelSize: px)
        let b = compressedForPrint(back, targetPixelSize: px)
        let frames = cardFrames(count: 2, page: a4)
        f.draw(in: pdfFrame(frames[0].front))
        b.draw(in: pdfFrame(frames[0].back))

        UIGraphicsEndPDFContext()
        return write(data, fileName: "身份证正反面")
    }

    /// 一页 A4 放多人的身份证：每人一行（左人像、右国徽），每页最多 4 人，超出自动分页。
    /// 卡片保持 85.6×54mm 真实尺寸，4 行总高约 762pt，A4 高度 841.8pt 可完整容纳。
    static func exportIDCardMultiple(
        _ people: [(front: UIImage, back: UIImage)],
        fileName: String = "多人身份证正反面"
    ) -> URL? {
        guard !people.isEmpty else { return nil }
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, nil)

        let px = cardPixelSize()
        let perPage = 4
        for pageStart in stride(from: 0, to: people.count, by: perPage) {
            UIGraphicsBeginPDFPage()
            let slice = people[pageStart..<min(pageStart + perPage, people.count)]
            let frames = cardFrames(count: slice.count, page: a4)
            for (row, person) in slice.enumerated() {
                let f = compressedForPrint(person.front, targetPixelSize: px)
                let b = compressedForPrint(person.back, targetPixelSize: px)
                f.draw(in: pdfFrame(frames[row].front))
                b.draw(in: pdfFrame(frames[row].back))
            }
        }
        UIGraphicsEndPDFContext()
        return write(data, fileName: fileName)
    }

    /// 一页 A4 放两个人的身份证：左列第 1 人（上人像下国徽），右列第 2 人，共四张。
    static func exportIDCardDual(front1: UIImage, back1: UIImage, front2: UIImage, back2: UIImage) -> URL? {
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, a4, nil)
        UIGraphicsBeginPDFPage()

        let px = cardPixelSize()
        let images = [front1, back1, front2, back2].map { compressedForPrint($0, targetPixelSize: px) }
        // 两列布局：左列上下两张、右列上下两张。
        let mmToPoint: CGFloat = 72.0 / 25.4
        let cardW = 85.6 * mmToPoint
        let cardH = 54.0 * mmToPoint
        let colGap: CGFloat = 20
        let rowGap: CGFloat = 70
        let totalW = cardW * 2 + colGap
        let totalH = cardH * 2 + rowGap
        let x = (a4.width - totalW) / 2
        let y = (a4.height - totalH) / 2
        let rightX = x + cardW + colGap
        let bottomY = y + cardH + rowGap
        let rects = [
            CGRect(x: x, y: y, width: cardW, height: cardH),
            CGRect(x: x, y: bottomY, width: cardW, height: cardH),
            CGRect(x: rightX, y: y, width: cardW, height: cardH),
            CGRect(x: rightX, y: bottomY, width: cardW, height: cardH)
        ]
        for (img, rect) in zip(images, rects) { img.draw(in: rect) }

        UIGraphicsEndPDFContext()
        return write(data, fileName: "双人身份证正反面")
    }

    // MARK: - A4 整页图片（用于保存到相册）

    /// 把当前排版的 A4 页渲染成一张图片（白底、只有证件照、无文字），用于保存到相册。
    /// scale=2 时约 1190×1684 px，相册查看与打印都足够清晰；图片经过压缩，体积可控。
    static func renderA4Image(people: [(front: UIImage, back: UIImage)], scale: CGFloat = 2.0) -> UIImage? {
        guard !people.isEmpty else { return nil }
        let pagePx = CGSize(width: a4.width * scale, height: a4.height * scale)
        let renderer = UIGraphicsImageRenderer(size: pagePx)
        let px = cardPixelSize()

        let pageImage = renderer.image { ctx in
            // 白底
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: pagePx))
            // 把绘图层坐标换算成 pt，复用与 PDF 相同的排版坐标（原点左上）。
            ctx.cgContext.scaleBy(x: scale, y: scale)
            let perPage = 4
            let slice = people.prefix(perPage)
            let frames = cardFrames(count: slice.count, page: a4)
            for (row, person) in slice.enumerated() {
                let f = compressedForPrint(person.front, targetPixelSize: px)
                let b = compressedForPrint(person.back, targetPixelSize: px)
                // UIKit 渲染原点在左上，frame 的 y 直接可用。
                f.draw(in: frames[row].front)
                b.draw(in: frames[row].back)
            }
        }
        // 存入相册时以 JPEG 压缩，控制体积；视觉质量足够。
        if let data = pageImage.jpegData(compressionQuality: 0.92), let out = UIImage(data: data) {
            return out
        }
        return pageImage
    }

    // MARK: - 工具

    /// 证件照在 300dpi 下的目标像素尺寸（85.6mm × 54mm）。
    private static func cardPixelSize() -> CGSize {
        let mmToInch: CGFloat = 1.0 / 25.4
        return CGSize(width: 85.6 * mmToInch * printDPI,
                      height: 54.0 * mmToInch * printDPI)
    }

    /// 把源图降采样到目标像素并以 JPEG 重编码。
    /// 关键：原图（1600px PNG）直接画进 PDF 会让文件很大；按打印所需分辨率降采样 + JPEG 重编码后，
    /// 视觉上几乎无损（打印足够清晰），PDF 体积可下降 80% 以上。
    private static func compressedForPrint(_ image: UIImage, targetPixelSize: CGSize) -> UIImage {
        let src = image.fixedOrientation
        let w = src.size.width, h = src.size.height
        guard w > 0, h > 0, targetPixelSize.width > 0, targetPixelSize.height > 0 else { return src }
        // 等比降采样，且不放大小图。
        let scale = min(1.0, min(targetPixelSize.width / w, targetPixelSize.height / h))
        let target = CGSize(width: max(1, round(w * scale)), height: max(1, round(h * scale)))
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            src.draw(in: CGRect(origin: .zero, size: target))
        }
        if let data = resized.jpegData(compressionQuality: 0.9), let out = UIImage(data: data) {
            return out
        }
        return resized
    }

    /// 生成每页卡片在 UIKit 坐标（原点左上）下的排版位置。
    /// 以每页 4 行居中为基准，人数不足时保持位置一致（与旧版排版相同）。
    private static func cardFrames(count: Int, page: CGRect) -> [(front: CGRect, back: CGRect)] {
        let mmToPoint: CGFloat = 72.0 / 25.4
        let cardW = 85.6 * mmToPoint
        let cardH = 54.0 * mmToPoint
        let colGap: CGFloat = 20
        let rowGap: CGFloat = 50
        let perPage = 4
        let rowW = cardW * 2 + colGap
        let leftX = (page.width - rowW) / 2
        let rightX = leftX + cardW + colGap
        let pitch = cardH + rowGap
        let fullHeight = cardH * CGFloat(perPage) + rowGap * CGFloat(perPage - 1)
        let topY = (page.height - fullHeight) / 2

        var frames: [(front: CGRect, back: CGRect)] = []
        for row in 0..<max(0, min(count, perPage)) {
            let y = topY + CGFloat(row) * pitch
            frames.append((
                CGRect(x: leftX, y: y, width: cardW, height: cardH),
                CGRect(x: rightX, y: y, width: cardW, height: cardH)
            ))
        }
        return frames
    }

    /// 把 UIKit 坐标（原点左上）的 frame 转成 PDF 坐标（原点左下）。
    private static func pdfFrame(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: a4.height - r.maxY, width: r.width, height: r.height)
    }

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
        var safeName = fileName.replacingOccurrences(of: "/", with: "-")
        if safeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            safeName = "身份证扫描件"
        }
        // 文件名就是用户设置的名字（不带 UUID 后缀），分享/保存时看到的即此名称。
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
        // 同名文件先删除，保证导出的是最新内容。
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }
}

/// 分享面板：直接在 UIKit 层 present，避免 SwiftUI sheet 包装导致首次栏目为空。
enum ShareHelper {
    static func present(items: [Any]) {
        guard !items.isEmpty else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: { $0.isKeyWindow }),
              let root = window.rootViewController else { return }

        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }

        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = top.view
        controller.popoverPresentationController?.sourceRect = CGRect(
            x: top.view.bounds.midX,
            y: top.view.bounds.midY,
            width: 1,
            height: 1
        )
        DispatchQueue.main.async {
            top.present(controller, animated: true)
        }
    }
}

/// 兼容旧调用的分享面板包装。
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
