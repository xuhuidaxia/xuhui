import Foundation
import UIKit
import CoreImage
import Vision

/// 用户手动裁切的四个角点，坐标为归一化值（0...1，原点在左上）。
struct CropCorners {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomLeft: CGPoint
    var bottomRight: CGPoint

    static let full = CropCorners(
        topLeft: CGPoint(x: 0, y: 0),
        topRight: CGPoint(x: 1, y: 0),
        bottomLeft: CGPoint(x: 0, y: 1),
        bottomRight: CGPoint(x: 1, y: 1)
    )
}

/// 图像滤镜类型。
enum ImageFilter: String, CaseIterable, Identifiable {
    case original = "原图"
    case auto = "自动增强"
    case grayscale = "灰度"
    case bw = "黑白文档"
    case sharpen = "锐化"

    var id: String { rawValue }
}

/// 图像处理服务：边缘检测、透视校正、滤镜增强。
enum ImageProcessor {

    // MARK: - 滤镜

    static func applyFilter(_ image: UIImage, filter: ImageFilter) -> UIImage {
        guard filter != .original else { return image }
        let source = image.fixedOrientation
        guard let ciImage = CIImage(image: source) else { return image }

        let output: CIImage
        switch filter {
        case .original:
            return image
        case .auto:
            output = ciImage
                .applyingFilter("CIDocumentEnhancer", parameters: [kCIInputAmountKey: 1.0])
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.2])
        case .grayscale:
            output = ciImage.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0])
        case .bw:
            output = ciImage
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0.0,
                    kCIInputContrastKey: 1.8
                ])
                .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.04])
        case .sharpen:
            output = ciImage.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.85])
        }

        let context = CIContext()
        guard let cgImage = context.createCGImage(output, from: output.extent) else { return image }
        return UIImage(cgImage: cgImage, scale: source.scale, orientation: .up)
    }

    // MARK: - 自动边缘检测

    /// 使用 Vision 检测图中最显著的矩形文档区域。
    /// 返回归一化 CGRect，坐标为 UIKit 约定（原点在左上）。
    static func detectDocumentRect(in image: UIImage) async -> CGRect? {
        let source = image.fixedOrientation.resizedTo(maxDimension: 1600)
        guard let ciImage = CIImage(image: source) else { return nil }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.65
        request.minimumAspectRatio = 0.3
        request.maximumAspectRatio = 2.2
        request.quadratureTolerance = 20

        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try? handler.perform([request])

        guard let box = request.results?.first?.boundingBox else { return nil }
        // Vision 原点在左下，转换为 UIKit 原点在左上。
        return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    // MARK: - 身份证自动裁切

    /// 身份证标准比例 85.6mm × 54mm。
    private static let idCardAspect: CGFloat = 85.6 / 54.0

    /// 检测身份证四角，返回归一化角点（UIKit 坐标，原点左上）。
    /// 会优先选择面积大且比例接近真实身份证的矩形。
    static func detectIDCardCorners(in image: UIImage) async -> CropCorners? {
        let source = image.fixedOrientation.resizedTo(maxDimension: 1600)
        guard let ciImage = CIImage(image: source) else { return nil }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 8
        request.minimumConfidence = 0.5
        request.minimumAspectRatio = 1.2
        request.maximumAspectRatio = 2.0
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try? handler.perform([request])
        guard let results = request.results, !results.isEmpty else { return nil }

        let imageWidth = source.size.width
        let imageHeight = source.size.height

        func score(_ observation: VNRectangleObservation) -> CGFloat {
            let topLeft = observation.quadTopLeft
            let topRight = observation.quadTopRight
            let bottomLeft = observation.quadBottomLeft
            let width = hypot(
                CGFloat(topRight.x - topLeft.x) * imageWidth,
                CGFloat(topRight.y - topLeft.y) * imageHeight
            )
            let height = hypot(
                CGFloat(bottomLeft.x - topLeft.x) * imageWidth,
                CGFloat(bottomLeft.y - topLeft.y) * imageHeight
            )
            guard width > 0, height > 0 else { return 0 }
            let aspect = width / height
            let deviation = abs(log(aspect / idCardAspect))
            let aspectScore = exp(-deviation * 2.5)
            let area = observation.boundingBox.width * observation.boundingBox.height
            return aspectScore * area
        }

        guard let best = results.max(by: { score($0) < score($1) }) else { return nil }

        func point(_ p: VNPoint) -> CGPoint {
            CGPoint(x: CGFloat(p.x), y: 1 - CGFloat(p.y))
        }

        return CropCorners(
            topLeft: point(best.quadTopLeft),
            topRight: point(best.quadTopRight),
            bottomLeft: point(best.quadBottomLeft),
            bottomRight: point(best.quadBottomRight)
        )
    }

    /// 自动检测身份证边缘并做透视校正；检测失败时返回 nil，调用方可回退原图。
    static func autoCropIDCard(image: UIImage) async -> UIImage? {
        guard let corners = await detectIDCardCorners(in: image) else { return nil }
        return perspectiveCorrect(image: image, corners: corners)
    }

    // MARK: - 透视校正

    /// 按四角坐标做透视变换，输出摆正后的图像。
    static func perspectiveCorrect(image: UIImage, corners: CropCorners) -> UIImage? {
        let source = image.fixedOrientation
        guard let ciImage = CIImage(image: source) else { return nil }
        let w = ciImage.extent.width
        let h = ciImage.extent.height

        func vector(_ p: CGPoint) -> CIVector {
            CIVector(x: p.x * w, y: (1 - p.y) * h)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(vector(corners.topLeft), forKey: "inputTopLeft")
        filter.setValue(vector(corners.topRight), forKey: "inputTopRight")
        filter.setValue(vector(corners.bottomLeft), forKey: "inputBottomLeft")
        filter.setValue(vector(corners.bottomRight), forKey: "inputBottomRight")

        guard let output = filter.outputImage else { return nil }
        let context = CIContext()
        guard let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage, scale: source.scale, orientation: .up)
    }

    /// 按归一化矩形裁切（用于自动检测后的快速裁切）。
    static func crop(image: UIImage, to rect: CGRect) -> UIImage? {
        let source = image.fixedOrientation
        let w = source.size.width
        let h = source.size.height
        let pixelRect = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h)
        guard let cg = source.cgImage?.cropping(to: pixelRect) else { return nil }
        return UIImage(cgImage: cg, scale: source.scale, orientation: .up)
    }
}
