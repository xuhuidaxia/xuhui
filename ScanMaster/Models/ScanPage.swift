import Foundation
import UIKit

/// 扫描文档中的单页，图片以文件形式保存在 App 的 Documents 目录。
struct ScanPage: Identifiable, Codable, Hashable {
    let id: UUID
    var imageFileName: String
    var createdAt: Date
    /// 该页最近一次 OCR 识别出的文字（可为空）。
    var ocrText: String?

    init(
        id: UUID = UUID(),
        imageFileName: String,
        createdAt: Date = Date(),
        ocrText: String? = nil
    ) {
        self.id = id
        self.imageFileName = imageFileName
        self.createdAt = createdAt
        self.ocrText = ocrText
    }

    var imageURL: URL {
        ScanPaths.documentsDirectory.appendingPathComponent(imageFileName)
    }

    var image: UIImage? {
        UIImage(contentsOfFile: imageURL.path)
    }
}
