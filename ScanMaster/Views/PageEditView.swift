import SwiftUI
import UIKit

/// 单页编辑：滤镜增强、自动/手动裁切、OCR 识别。
struct PageEditView: View {
    @EnvironmentObject private var store: DocumentStore
    @Environment(\.dismiss) private var dismiss

    let document: ScannedDocument
    let page: ScanPage

    @State private var workingImage: UIImage
    @State private var selectedFilter: ImageFilter = .original
    @State private var showCrop = false
    @State private var ocrLanguage: OCRLanguage = .mixed
    @State private var isRecognizing = false
    @State private var ocrResult: String?
    @State private var showOCRResult = false
    @State private var errorMessage: String?

    init(document: ScannedDocument, page: ScanPage) {
        self.document = document
        self.page = page
        _workingImage = State(initialValue: page.image ?? UIImage())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(uiImage: workingImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 3)

                // 增强滤镜
                VStack(alignment: .leading, spacing: 10) {
                    Text("图像增强").font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ImageFilter.allCases) { filter in
                                Button(filter.rawValue) {
                                    selectedFilter = filter
                                    if let original = page.image {
                                        workingImage = ImageProcessor.applyFilter(original, filter: filter)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(selectedFilter == filter ? .blue : nil)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // 裁切
                VStack(alignment: .leading, spacing: 10) {
                    Text("裁切校正").font(.headline)
                    HStack(spacing: 12) {
                        Button("自动检测边缘") {
                            Task { await autoCrop() }
                        }
                        Button("手动四角裁切") { showCrop = true }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // OCR
                VStack(alignment: .leading, spacing: 10) {
                    Text("文字识别").font(.headline)
                    Picker("识别语言", selection: $ocrLanguage) {
                        ForEach(OCRLanguage.allCases) { language in
                            Text(language.rawValue).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button {
                        Task { await recognize() }
                    } label: {
                        HStack {
                            if isRecognizing {
                                ProgressView()
                            } else {
                                Label("识别文字", systemImage: "text.viewfinder")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRecognizing)

                    if let text = page.ocrText, !text.isEmpty {
                        Button("查看已保存的识别结果") {
                            ocrResult = text
                            showOCRResult = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .background(Color.smBackground)
        .navigationTitle("编辑页面")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("保存") {
                store.replaceImage(of: page, in: document, with: workingImage)
                dismiss()
            }
        }
        .sheet(isPresented: $showCrop) {
            NavigationStack {
                CropView(image: workingImage) { corners in
                    if let corrected = ImageProcessor.perspectiveCorrect(image: workingImage, corners: corners) {
                        workingImage = corrected
                        selectedFilter = .original
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showOCRResult) {
            if let text = ocrResult {
                OCRResultView(text: text) { newText in
                    store.setOCRText(newText, for: page, in: document)
                }
            }
        }
        .alert("提示", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - 操作

    private func autoCrop() async {
        guard let rect = await ImageProcessor.detectDocumentRect(in: workingImage),
              let cropped = ImageProcessor.crop(image: workingImage, to: rect)
        else {
            await MainActor.run { errorMessage = "未检测到文档边缘，可尝试手动裁切" }
            return
        }
        await MainActor.run {
            workingImage = cropped
            selectedFilter = .original
        }
    }

    private func recognize() async {
        await MainActor.run { isRecognizing = true }
        do {
            let text = try await OCRService.recognizeText(in: workingImage, language: ocrLanguage)
            await MainActor.run {
                store.setOCRText(text, for: page, in: document)
                ocrResult = text
                showOCRResult = true
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
        await MainActor.run { isRecognizing = false }
    }
}
