import SwiftUI
import UIKit
import Photos

/// 把图片保存到系统相册。使用「仅添加」权限，不读取用户已有照片。
enum PhotoSaver {
    /// 保存到相册，并通过回调告知结果（成功 / 失败）。
    static func save(_ image: UIImage, completion: ((Bool) -> Void)? = nil) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion?(false)
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, _ in
                completion?(success)
            }
        }
    }
}

extension UIImage {
    /// 按最大边长等比缩放，避免大图拖慢 Vision / Core Image 处理。
    func resizedTo(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide.isFinite, maxSide > 0, maxSide > maxDimension else { return self }
        let scale = maxDimension / maxSide
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        guard target.width > 0, target.height > 0 else { return self }
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 将拍摄方向烘焙进像素，Core Image 处理前必须调用，否则方向会错乱。
    /// 无效尺寸直接返回原图，避免 UIGraphicsImageRenderer(size: .zero) 崩溃。
    var fixedOrientation: UIImage {
        guard size.width > 0, size.height > 0 else { return self }
        guard imageOrientation != .up else { return self }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// 按任意角度旋转并把方向烘焙进像素（90/180/270 度均适用）。
    func rotated(_ degrees: CGFloat) -> UIImage {
        let source = fixedOrientation
        guard source.size.width > 0, source.size.height > 0 else { return source }
        let radians = degrees * .pi / 180
        let bounds = CGRect(origin: .zero, size: source.size)
        let rotatedBounds = bounds.applying(CGAffineTransform(rotationAngle: radians))
        let target = CGSize(width: abs(rotatedBounds.width), height: abs(rotatedBounds.height))
        guard target.width > 0, target.height > 0 else { return source }
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { context in
            context.cgContext.translateBy(x: target.width / 2, y: target.height / 2)
            context.cgContext.rotate(by: radians)
            source.draw(in: CGRect(
                x: -source.size.width / 2,
                y: -source.size.height / 2,
                width: source.size.width,
                height: source.size.height
            ))
        }
    }
}

extension Color {
    static let smAccent = Color.blue
    static let smBackground = Color(uiColor: .systemGroupedBackground)
    static let smCard = Color(uiColor: .secondarySystemGroupedBackground)
    static let smSecondary = Color(uiColor: .secondaryLabel)
}
