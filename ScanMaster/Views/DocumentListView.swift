import SwiftUI
import UIKit

/// 文档列表主界面：新建扫描、文档管理、导航到详情。
struct DocumentListView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var path = NavigationPath()
    @State private var showScanOptions = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var showIDCard = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.documents.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(store.documents) { document in
                            NavigationLink(value: document.id) {
                                DocumentRow(document: document)
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                store.deleteDocument(store.documents[index])
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("ScanMaster")
            .navigationDestination(for: UUID.self) { id in
                if let document = store.documents.first(where: { $0.id == id }) {
                    DocumentDetailView(document: document)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Spacer()
                    Button {
                        showScanOptions = true
                    } label: {
                        Label("新建扫描", systemImage: "plus")
                            .font(.headline)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Capsule())
                    Spacer()
                }
                .padding(.bottom, 8)
            }
            .confirmationDialog("添加扫描", isPresented: $showScanOptions, titleVisibility: .visible) {
                Button("相机扫描（自动裁切）") { showCamera = true }
                Button("从相册选择") { showPhotoPicker = true }
                Button("身份证模式") { showIDCard = true }
                Button("取消", role: .cancel) {}
            }
            .sheet(isPresented: $showCamera) {
                DocumentCameraView(
                    onCancel: {},
                    onScan: { images in
                        guard !images.isEmpty else { return }
                        let document = store.createDocument(images: images)
                        path.append(document.id)
                    }
                )
            }
            .sheet(isPresented: $showPhotoPicker) {
                PhotoPickerView(
                    onCancel: {},
                    onSelect: { images in
                        guard !images.isEmpty else { return }
                        let document = store.createDocument(images: images)
                        path.append(document.id)
                    }
                )
            }
            .sheet(isPresented: $showIDCard) {
                IDCardView()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 56))
                .foregroundStyle(Color.smSecondary)
            Text("还没有文档")
                .font(.headline)
            Text("点击底部「新建扫描」开始")
                .font(.subheadline)
                .foregroundStyle(Color.smSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.smBackground)
    }
}

// MARK: - 列表行

private struct DocumentRow: View {
    let document: ScannedDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(document.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(document.pageCountDescription)
                    .font(.caption)
                    .foregroundStyle(Color.smSecondary)
            }

            if let firstImage = document.pages.first?.image {
                Image(uiImage: firstImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 72)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Text(document.updatedAt, style: .date)
                .font(.caption2)
                .foregroundStyle(Color.smSecondary)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 文档详情

struct DocumentDetailView: View {
    @EnvironmentObject private var store: DocumentStore
    let document: ScannedDocument

    @State private var showScanOptions = false
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var exportURL: URL?
    @State private var showShare = false
    @State private var showRename = false
    @State private var newTitle = ""

    var body: some View {
        List {
            Section("页面（可拖动排序）") {
                ForEach(Array(document.pages.enumerated()), id: \.element.id) { index, page in
                    NavigationLink(value: page) {
                        PageRow(index: index, page: page)
                    }
                }
                .onMove { source, destination in
                    store.movePages(from: source, to: destination, in: document)
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        store.deletePage(document.pages[index], from: document)
                    }
                }
            }
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ScanPage.self) { page in
            PageEditView(document: document, page: page)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    newTitle = document.title
                    showRename = true
                } label: {
                    Image(systemName: "pencil")
                }
                Button {
                    let images = document.pages.compactMap { $0.image }
                    exportURL = PDFExporter.export(images: images, title: document.title)
                    showShare = exportURL != nil
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            ToolbarItem(placement: .bottomBar) {
                Button {
                    showScanOptions = true
                } label: {
                    Label("添加页面", systemImage: "plus")
                }
            }
        }
        .confirmationDialog("添加页面", isPresented: $showScanOptions, titleVisibility: .visible) {
            Button("相机扫描") { showCamera = true }
            Button("从相册选择") { showPhotoPicker = true }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showCamera) {
            DocumentCameraView(
                onCancel: {},
                onScan: { images in store.addPages(to: document, images: images) }
            )
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPickerView(
                onCancel: {},
                onSelect: { images in store.addPages(to: document, images: images) }
            )
        }
        .sheet(isPresented: $showShare) {
            if let url = exportURL {
                ActivityView(items: [url])
            }
        }
        .alert("重命名文档", isPresented: $showRename) {
            TextField("文档名称", text: $newTitle)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    store.renameDocument(document, to: trimmed)
                }
            }
        }
    }
}

/// 文档详情页的页面行，拆成独立视图以减轻 SwiftUI 类型检查负担。
private struct PageRow: View {
    let index: Int
    let page: ScanPage

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            info
        }
    }

    private var thumbnail: some View {
        Group {
            if let image = page.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.gray.opacity(0.2)
            }
        }
        .frame(width: 52, height: 66)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("第 \(index + 1) 页")
                .font(.body)
            if let text = page.ocrText, !text.isEmpty {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(Color.smSecondary)
                    .lineLimit(1)
            }
        }
    }
}
