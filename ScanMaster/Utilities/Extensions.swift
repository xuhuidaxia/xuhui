import SwiftUI
import UIKit

extension UIImage {
    /// 按最大边长等比缩放，避免大图拖慢 Vision / Core Image 处理。
    func resizedTo(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return self }
        let scale = maxDimension / maxSide
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 将拍摄方向烘焙进像素，Core Image 处理前必须调用，否则方向会错乱。
    var fixedOrientation: UIImage {
        guard imageOrientation != .up else { return self }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

extension Color {
    static let smAccent = Color.blue
    static let smBackground = Color(uiColor: .systemGroupedBackground)
    static let smCard = Color(uiColor: .secondarySystemGroupedBackground)
    static let smSecondary = Color(uiColor: .secondaryLabel)
}
