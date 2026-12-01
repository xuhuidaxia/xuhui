import Foundation

/// 一份扫描文档，包含若干有序页面。
struct ScannedDocument: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var pages: [ScanPage]

    init(
        id: UUID = UUID(),
        title: String = "未命名文档",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        pages: [ScanPage] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.pages = pages
    }

    /// 供列表展示的简短描述。
    var pageCountDescription: String {
        "\(pages.count) 页"
    }
}
