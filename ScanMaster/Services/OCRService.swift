import Foundation
import UIKit
import Vision

/// 可选识别语言。
enum OCRLanguage: String, CaseIterable, Identifiable {
    case mixed = "中英混合"
    case chinese = "简体中文"
    case english = "英文"

    var id: String { rawValue }

    var recognitionCodes: [String] {
        switch self {
        case .mixed: return ["zh-Hans", "en-US"]
        case .chinese: return ["zh-Hans"]
        case .english: return ["en-US"]
        }
    }
}

enum OCRError: LocalizedError {
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .noTextFound: return "未识别到文字，请尝试更清晰的图片"
        }
    }
}

/// 基于 Vision 的本地文字识别，数据不离开设备。
enum OCRService {
    static func recognizeText(in image: UIImage, language: OCRLanguage = .mixed) async throws -> String {
        let source = image.fixedOrientation.resizedTo(maxDimension: 2000)
        guard let cgImage = source.cgImage else { throw OCRError.noTextFound }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = language.recognitionCodes
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else {
            throw OCRError.noTextFound
        }

        let lines = observations.compactMap { observation -> String? in
            observation.topCandidates(1).first?.string
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw OCRError.noTextFound }
        return text
    }
}
