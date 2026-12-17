import SwiftUI
import UIKit
import Photos

/// 把图片保存到系统相册。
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

    /// 保存到指定名称的相册（若不存在则创建）。
    /// 创建相册需要读写权限，因此这里请求 `.readWrite`；用户拒绝则回调 false。
    static func save(_ image: UIImage, toAlbum albumName: String, completion: ((Bool) -> Void)? = nil) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            guard status == .authorized else {
                completion?(false)
                return
            }
            PHPhotoLibrary.shared().performChanges {
                let creation = PHAssetChangeRequest.creationRequestForAsset(from: image)
                guard let placeholder = creation.placeholderForCreatedAsset else { return }
                let album = findOrCreateAlbum(named: albumName)
                let albumChange = PHAssetCollectionChangeRequest(for: album)
                albumChange?.addAssets([placeholder] as NSArray)
            } completionHandler: { success, _ in
                completion?(success)
            }
        }
    }

    /// 在 performChanges 闭包内调用：查找同名相册，没有则创建。
    private static func findOrCreateAlbum(named name: String) -> PHAssetCollection {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", name)
        options.fetchLimit = 1
        let result = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .albumRegular, options: options
        )
        if let existing = result.firstObject {
            return existing
        }
        let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
        return request.placeholderForCreatedAssetCollection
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
