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
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source) else { return image }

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
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source) else { return nil }

        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 1
        request.minimumConfidence = 0.65
        request.minimumAspectRatio = 0.3
        request.maximumAspectRatio = 2.2
        request.quadratureTolerance = 20

        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        try? handler.perform([request])

        guard let box = request.results?.first?.boundingBox,
              box.width.isFinite, box.height.isFinite,
              box.width > 0, box.height > 0 else { return nil }
        // Vision 原点在左下，转换为 UIKit 原点在左上。
        return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }

    // MARK: - 身份证自动裁切

    /// 身份证标准比例 85.6mm × 54mm。
    private static let idCardAspect: CGFloat = 85.6 / 54.0

    /// 检测身份证四角，返回归一化角点（UIKit 坐标，原点左上）。
    /// allowPortrait 为 true 时同时接受竖拍（旋转 90 度）的身份证。
    /// 采用「原图 + 降噪增强图」多轮检测，应对低对比度、强纹理背景的场景。
    static func detectIDCardCorners(in image: UIImage, allowPortrait: Bool = true) async -> CropCorners? {
        let source = image.fixedOrientation.resizedTo(maxDimension: 1600)
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source),
              ciImage.extent.width > 0, ciImage.extent.height > 0 else { return nil }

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
            guard width.isFinite, height.isFinite, width > 0, height > 0 else { return 0 }
            let raw = width / height
            let aspect = max(raw, 1 / raw)
            guard aspect.isFinite, aspect > 0 else { return 0 }
            let deviation = abs(log(aspect / idCardAspect))
            let aspectScore = exp(-deviation * 3.0)
            let box = observation.boundingBox
            guard box.width.isFinite, box.height.isFinite else { return 0 }
            let area = box.width * box.height
            // 排除整幅画面和过小的误检，避免背景被当成卡片。
            guard area > 0.03, area < 0.92 else { return 0 }
            let centerDistance = hypot(box.midX - 0.5, box.midY - 0.5)
            let centerScore = exp(-centerDistance * 1.5)
            return aspectScore * sqrt(area) * centerScore
        }

        // 低对比度/纹理背景（如毛绒布）会淹没卡片边缘，先降噪再拉伸对比度补一轮检测。
        let smoothed = ciImage
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.2])
            .cropped(to: ciImage.extent)
            .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.7])

        var best: VNRectangleObservation?
        var bestScore: CGFloat = 0
        for candidate in [ciImage, smoothed] {
            let request = VNDetectRectanglesRequest()
            request.maximumObservations = 8
            request.minimumConfidence = 0.3
            request.minimumAspectRatio = allowPortrait ? 0.45 : 1.1
            request.maximumAspectRatio = 2.4
            request.quadratureTolerance = 28

            let handler = VNImageRequestHandler(ciImage: candidate, options: [:])
            try? handler.perform([request])
            for observation in request.results ?? [] {
                let s = score(observation)
                if s > bestScore {
                    bestScore = s
                    best = observation
                }
            }
        }
        guard let best else { return nil }

        // 把越界或非法角点夹回 [0, 1]，避免 CIPerspectiveCorrection 收到 NaN 崩溃。
        func point(_ p: CGPoint) -> CGPoint {
            let x = min(max(p.x.isFinite ? p.x : 0, 0), 1)
            let y = min(max(p.y.isFinite ? p.y : 0, 0), 1)
            return CGPoint(x: x, y: 1 - y)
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
        let source = image.fixedOrientation.resizedTo(maxDimension: 1200)
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source) else { return 0 }

        let sampleRequest = VNRecognizeTextRequest()
        let supported = Set((try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .fast,
            revision: sampleRequest.revision
        )) ?? ["en-US"])
        var languageSets: [[String]] = [
            ["zh-Hans", "en-US"].filter { supported.contains($0) },
            ["en-US"].filter { supported.contains($0) }
        ].filter { !$0.isEmpty }
        if languageSets.isEmpty { languageSets = [["en-US"]] }

        var total: CGFloat = 0
        for languages in languageSets {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
            do {
                try handler.perform([request])
            } catch { continue }
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first,
                      candidate.confidence > 0.15 else { continue }
                total += CGFloat(candidate.confidence) * CGFloat(max(candidate.string.count, 1))
            }
        }
        return total.isFinite ? total : 0
    }

    /// 人脸朝向打分：眼睛在嘴上方为正立（+），反之为倒立（-）。
    /// 身份证人像面文字很少、OCR 打分接近 0，必须靠人脸特征点判断正倒。
    private static func faceScore(_ image: UIImage) async -> CGFloat {
        let source = image.fixedOrientation.resizedTo(maxDimension: 1000)
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source) else { return 0 }
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return 0
        }
        guard let faces = request.results as? [VNFaceObservation], !faces.isEmpty else { return 0 }

        var score: CGFloat = 0
        for face in faces {
            let area = CGFloat(face.boundingBox.width * face.boundingBox.height)
            let weight = CGFloat(face.confidence) * min(max(area * 4, 0.4), 2)
            guard let landmarks: VNFaceLandmarks2D = face.landmarks else {
                // 特征点不可用时退化为检测置信度（正立图通常置信更高）
                score += 8 * weight
                continue
            }
            let regions: [VNFaceLandmarkRegion2D] = [landmarks.leftEye, landmarks.rightEye]
                .compactMap { $0 }
            let eyePoints: [CGPoint] = regions.flatMap { $0.normalizedPoints }
            let mouthPoints: [CGPoint] = (landmarks.outerLips ?? landmarks.innerLips)?.normalizedPoints ?? []
            guard !eyePoints.isEmpty, !mouthPoints.isEmpty else {
                score += 8 * weight
                continue
            }
            let eyeY = eyePoints.map { $0.y }.reduce(0, +) / CGFloat(eyePoints.count)
            let mouthY = mouthPoints.map { $0.y }.reduce(0, +) / CGFloat(mouthPoints.count)
            // Vision 归一化坐标原点在左下：眼睛高于嘴即为正立。
            let upright = eyeY > mouthY + 0.005
            score += upright ? 25 * weight : -25 * weight
        }
        return score.isFinite ? score : 0
    }

    /// 综合方向打分：人像面由人脸主导，国徽面由文字主导。
    private static func orientationScore(_ image: UIImage) async -> CGFloat {
        let text = await textScore(image)
        let face = await faceScore(image)
        return text + face
    }

    /// 自动检测边缘 + 旋转摆正 + 透视校正；失败时返回 nil，调用方可回退原图。
    static func autoCropIDCard(image: UIImage, autoRotate: Bool = true) async -> UIImage? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        guard let corners = await detectIDCardCorners(in: image, allowPortrait: autoRotate) else { return nil }
        let ordered = autoRotate ? landscapeCorners(corners, in: image.fixedOrientation) : corners
        guard var result = perspectiveCorrect(image: image, corners: ordered) else { return nil }
        if autoRotate {
            let uprightScore = await orientationScore(result)
            let flipped = result.rotated(180)
            let flippedScore = await orientationScore(flipped)
            // 有明显差异即翻转；人脸打分带符号，倒立时会拉低分数从而触发翻转。
            if flippedScore > uprightScore + 1.0 {
                result = flipped
            }
        }
        return result
    }

    /// 只做自动旋转摆正（不裁切边缘），用于关闭自动裁切时。
    static func autoRotateIDCard(image: UIImage) async -> UIImage? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        guard let corners = await detectIDCardCorners(in: image, allowPortrait: true) else { return nil }
        let oriented = image.fixedOrientation
        let w = oriented.size.width
        let h = oriented.size.height
        func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * w, (a.y - b.y) * h)
        }
        let isPortrait = length(corners.topLeft, corners.topRight) < length(corners.topLeft, corners.bottomLeft)
        let candidates: [UIImage] = isPortrait
            ? [oriented.rotated(90), oriented.rotated(270)]
            : [oriented, oriented.rotated(180)]
        var best = candidates[0]
        var bestScore = await orientationScore(best)
        for candidate in candidates.dropFirst() {
            let score = await orientationScore(candidate)
            if score > bestScore {
                best = candidate
                bestScore = score
            }
        }
        return best
    }

    // MARK: - 透视校正

    /// 校验四个角点是否构成有效四边形，剔除退化/非法输入。
    private static func isValidQuad(_ corners: CropCorners) -> Bool {
        let points = [corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft]
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return false }
        var sum: CGFloat = 0
        for i in 0..<4 {
            let a = points[i]
            let b = points[(i + 1) % 4]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2 > 0.0001
    }

    /// 按四角坐标做透视变换，输出摆正后的图像。
    static func perspectiveCorrect(image: UIImage, corners: CropCorners) -> UIImage? {
        let source = image.fixedOrientation
        guard source.size.width > 0, source.size.height > 0,
              let ciImage = CIImage(image: source) else { return nil }
        let w = ciImage.extent.width
        let h = ciImage.extent.height
        guard w > 0, h > 0, isValidQuad(corners) else { return nil }

        func vector(_ p: CGPoint) -> CIVector {
            let x = min(max(p.x, 0), 1)
            let y = min(max(p.y, 0), 1)
            return CIVector(x: x * w, y: (1 - y) * h)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(vector(corners.topLeft), forKey: "inputTopLeft")
        filter.setValue(vector(corners.topRight), forKey: "inputTopRight")
        filter.setValue(vector(corners.bottomLeft), forKey: "inputBottomLeft")
        filter.setValue(vector(corners.bottomRight), forKey: "inputBottomRight")

        guard let output = filter.outputImage,
              output.extent.width.isFinite, output.extent.height.isFinite,
              output.extent.width > 0, output.extent.height > 0 else { return nil }
        let context = CIContext()
        guard let cgImage = context.createCGImage(output, from: output.extent),
              cgImage.width > 0, cgImage.height > 0 else { return nil }
        return UIImage(cgImage: cgImage, scale: source.scale, orientation: .up)
    }

    /// 按归一化矩形裁切（用于自动检测后的快速裁切）。
    static func crop(image: UIImage, to rect: CGRect) -> UIImage? {
        let source = image.fixedOrientation
        guard source.size.width > 0, source.size.height > 0,
              let cg = source.cgImage else { return nil }
        let w = source.size.width
        let h = source.size.height
        let pixelRect = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h)
        guard pixelRect.width > 0, pixelRect.height > 0 else { return nil }
        guard let cropped = cg.cropping(to: pixelRect) else { return nil }
        return UIImage(cgImage: cropped, scale: source.scale, orientation: .up)
    }
}
