import Foundation
import SwiftUI
import UIKit

/// App 数据目录，供模型与服务共同使用。
enum ScanPaths {
    static let documentsDirectory: URL = {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("ScanMaster", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }()
}

/// 文档仓库：负责图片落盘与元数据 JSON 持久化。
@MainActor
final class DocumentStore: ObservableObject {
    static let shared = DocumentStore()

    @Published private(set) var documents: [ScannedDocument] = []

    private var metadataURL: URL {
        ScanPaths.documentsDirectory.appendingPathComponent("documents.json")
    }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        load()
    }

    // MARK: - 持久化

    func load() {
        guard let data = try? Data(contentsOf: metadataURL),
              let decoded = try? decoder.decode([ScannedDocument].self, from: data)
        else {
            documents = []
            return
        }
        documents = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func save() {
        guard let data = try? encoder.encode(documents) else { return }
        try? data.write(to: metadataURL, options: .atomic)
    }

    // MARK: - 文档操作

    /// 用一组图片创建新文档。
    @discardableResult
    func createDocument(title: String? = nil, images: [UIImage]) -> ScannedDocument {
        let now = Date()
        let document = ScannedDocument(
            title: title ?? Self.defaultTitle(for: now),
            createdAt: now,
            updatedAt: now,
            pages: images.compactMap { persistImage($0) }
        )
        documents.insert(document, at: 0)
        save()
        return document
    }

    func renameDocument(_ document: ScannedDocument, to title: String) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index].title = title
        documents[index].updatedAt = Date()
        save()
    }

    func deleteDocument(_ document: ScannedDocument) {
        for page in document.pages {
            try? FileManager.default.removeItem(at: page.imageURL)
        }
        documents.removeAll { $0.id == document.id }
        save()
    }

    // MARK: - 页面操作

    func addPages(to document: ScannedDocument, images: [UIImage]) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index].pages.append(contentsOf: images.compactMap { persistImage($0) })
        documents[index].updatedAt = Date()
        save()
    }

    func deletePage(_ page: ScanPage, from document: ScannedDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index].pages.removeAll { $0.id == page.id }
        documents[index].updatedAt = Date()
        try? FileManager.default.removeItem(at: page.imageURL)
        save()
    }

    /// 用处理后的图片覆盖原图（裁切/增强后调用），同时清除旧 OCR 结果。
    func replaceImage(of page: ScanPage, in document: ScannedDocument, with image: UIImage) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }),
              let pageIndex = documents[index].pages.firstIndex(where: { $0.id == page.id }),
              let data = image.jpegData(compressionQuality: 0.92)
        else { return }
        try? data.write(to: page.imageURL, options: .atomic)
        documents[index].pages[pageIndex].ocrText = nil
        documents[index].updatedAt = Date()
        save()
    }

    func setOCRText(_ text: String, for page: ScanPage, in document: ScannedDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }),
              let pageIndex = documents[index].pages.firstIndex(where: { $0.id == page.id })
        else { return }
        documents[index].pages[pageIndex].ocrText = text
        documents[index].updatedAt = Date()
        save()
    }

    /// 页面重排（用于导出 PDF 时控制页序）。
    func movePages(from source: IndexSet, to destination: Int, in document: ScannedDocument) {
        guard let index = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[index].pages.move(fromOffsets: source, toOffset: destination)
        documents[index].updatedAt = Date()
        save()
    }

    // MARK: - 工具

    @discardableResult
    private func persistImage(_ image: UIImage) -> ScanPage? {
        guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        let fileName = UUID().uuidString + ".jpg"
        let url = ScanPaths.documentsDirectory.appendingPathComponent(fileName)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return ScanPage(imageFileName: fileName)
    }

    private static func defaultTitle(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "扫描 \(formatter.string(from: date))"
    }
}
