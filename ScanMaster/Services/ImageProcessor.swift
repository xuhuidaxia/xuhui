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
    /// allowPortrait 为 true 时同时接受竖拍（旋转 90 度）的身份证。
    static func detectIDCardCorners(in image: UIImage, allowPortrait: Bool = true) async -> CropCorners? {
        let source = image.fixedOrientation.resizedTo(maxDimension: 1600)
        guard let ciImage = CIImage(image: source) else { return nil }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 8
        request.minimumConfidence = 0.5
        request.minimumAspectRatio = allowPortrait ? 0.5 : 1.2
        request.maximumAspectRatio = 2.2
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try? handler.perform([request])
        guard let results = request.results, !results.isEmpty else { return nil }

        let imageWidth = source.size.width
        let imageHeight = source.size.height

        func score(_ observation: VNRectangleObservation) -> CGFloat {
            let topLeft = observation.topLeft
            let topRight = observation.topRight
            let bottomLeft = observation.bottomLeft
            let width = hypot(
                (topRight.x - topLeft.x) * imageWidth,
                (topRight.y - topLeft.y) * imageHeight
            )
            let height = hypot(
                (bottomLeft.x - topLeft.x) * imageWidth,
                (bottomLeft.y - topLeft.y) * imageHeight
            )
            guard width > 0, height > 0 else { return 0 }
            let raw = width / height
            let aspect = max(raw, 1 / raw)
            let deviation = abs(log(aspect / idCardAspect))
            let aspectScore = exp(-deviation * 2.5)
            let area = observation.boundingBox.width * observation.boundingBox.height
            return aspectScore * area
        }

        guard let best = results.max(by: { score($0) < score($1) }) else { return nil }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x, y: 1 - p.y)
        }

        return CropCorners(
            topLeft: point(best.topLeft),
            topRight: point(best.topRight),
            bottomLeft: point(best.bottomLeft),
            bottomRight: point(best.bottomRight)
        )
    }

    /// 判断矩形是否竖拍，并把角点重排为横向输出顺序。
    private static func landscapeCorners(_ corners: CropCorners, in image: UIImage) -> CropCorners {
        let w = image.size.width
        let h = image.size.height
        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * w, (a.y - b.y) * h)
        }
        let topEdge = length(corners.topLeft, corners.topRight)
        let sideEdge = length(corners.topLeft, corners.bottomLeft)
        guard sideEdge > topEdge else { return corners }
        // 竖拍：把原来的右边当作输出上边，透视校正后即变为横向。
        return CropCorners(
            topLeft: corners.topRight,
            topRight: corners.bottomRight,
            bottomLeft: corners.topLeft,
            bottomRight: corners.bottomLeft
        )
    }

    /// 用本地 Vision OCR 给图片文字打分，用来判断哪一面是正向。
    /// 中文语言包可能未下载，因此中英混合与纯英文各跑一次，避免得分为 0 而漏判倒置。
    private static func textScore(_ image: UIImage) async -> CGFloat {
        let source = image.resizedTo(maxDimension: 1200).fixedOrientation
        guard let ciImage = CIImage(image: source) else { return 0 }
        var total: CGFloat = 0
        let sampleRequest = VNRecognizeTextRequest()
        let supported = Set((try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .fast,
            revision: sampleRequest.revision
        )) ?? ["en-US"])
        let languageSets: [[String]] = [
            ["zh-Hans", "en-US"].filter { supported.contains($0) },
            ["en-US"].filter { supported.contains($0) }
        ].filter { !$0.isEmpty }
        for languages in languageSets {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
            try? handler.perform([request])
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first,
                      candidate.confidence > 0.15 else { continue }
                total += CGFloat(candidate.confidence) * CGFloat(max(candidate.string.count, 1))
            }
        }
        return total
    }

    /// 自动检测边缘 + 旋转摆正 + 透视校正；失败时返回 nil，调用方可回退原图。
    static func autoCropIDCard(image: UIImage, autoRotate: Bool = true) async -> UIImage? {
        guard let corners = await detectIDCardCorners(in: image, allowPortrait: autoRotate) else { return nil }
        let ordered = autoRotate ? landscapeCorners(corners, in: image) : corners
        guard var result = perspectiveCorrect(image: image, corners: ordered) else { return nil }
        if autoRotate {
            let uprightScore = await textScore(result)
            let flipped = result.rotated(180)
            let flippedScore = await textScore(flipped)
            if flippedScore > uprightScore * 1.15 + 1.0 {
                result = flipped
            }
        }
        return result
    }

    /// 只做自动旋转摆正（不裁切边缘），用于关闭自动裁切时。
    static func autoRotateIDCard(image: UIImage) async -> UIImage? {
        guard let corners = await detectIDCardCorners(in: image, allowPortrait: true) else { return nil }
        let w = image.size.width
        let h = image.size.height
        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * w, (a.y - b.y) * h)
        }
        let isPortrait = length(corners.topLeft, corners.topRight) < length(corners.topLeft, corners.bottomLeft)
        let candidates: [UIImage] = isPortrait
            ? [image.rotated(90), image.rotated(270)]
            : [image.fixedOrientation, image.rotated(180)]
        var best = candidates[0]
        var bestScore = await textScore(best)
        for candidate in candidates.dropFirst() {
            let score = await textScore(candidate)
            if score > bestScore {
                best = candidate
                bestScore = score
            }
        }
        return best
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
