import SwiftUI
import UIKit

/// 身份证模式：分别扫描正反面，合成到一张 A4 并导出 PDF。
struct IDCardView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var originalFront: UIImage?
    @State private var originalBack: UIImage?
    @State private var activePicker: PickerKind?
    @State private var exportURL: URL?
    @State private var showShare = false
    @State private var autoCropEnabled = true
    @State private var autoRotateEnabled = true
    @State private var dualLayout = false
    @State private var isCropping = false
    @State private var cropFailed = false

    enum PickerKind: Identifiable {
        case cameraFront, cameraBack, libraryFront, libraryBack

        var id: Int {
            switch self {
            case .cameraFront: return 0
            case .cameraBack: return 1
            case .libraryFront: return 2
            case .libraryBack: return 3
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text("分别扫描身份证的人像面与国徽面，将按真实尺寸合成到一张 A4 纸。")
                        .font(.subheadline)
                        .foregroundStyle(Color.smSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 14) {
                        sideCard(title: "人像面", image: frontImage) { activePicker = .cameraFront }
                        sideCard(title: "国徽面", image: backImage) { activePicker = .cameraBack }
                    }

                    HStack(spacing: 12) {
                        Button("相册选人像面") { activePicker = .libraryFront }
                        Button("相册选国徽面") { activePicker = .libraryBack }
                    }
                    .buttonStyle(.bordered)

                    controlSection

                    Button {
                        guard let front = frontImage, let back = backImage else { return }
                        exportURL = dualLayout
                            ? PDFExporter.exportIDCardDual(front: front, back: back)
                            : PDFExporter.exportIDCard(front: front, back: back)
                        showShare = exportURL != nil
                    } label: {
                        Label(dualLayout ? "导出 A4 PDF（正反双份）" : "导出 A4 PDF", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(frontImage == nil || backImage == nil)
                }
                .padding()
            }
            .background(Color.smBackground)
            .navigationTitle("身份证模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $activePicker) { kind in
                switch kind {
                case .cameraFront, .cameraBack:
                    DocumentCameraView(
                        onCancel: { activePicker = nil },
                        onScan: { images in
                            if let first = images.first {
                                accept(first, isFront: kind == .cameraFront)
                            }
                            activePicker = nil
                        }
                    )
                case .libraryFront, .libraryBack:
                    PhotoPickerView(
                        onCancel: { activePicker = nil },
                        onSelect: { images in
                            if let first = images.first {
                                accept(first, isFront: kind == .libraryFront)
                            }
                            activePicker = nil
                        }
                    )
                }
            }
            .sheet(isPresented: $showShare) {
                if let url = exportURL {
                    ActivityView(items: [url])
                }
            }
        }
    }

    /// 自动处理与排版控制区，拆出以减轻 SwiftUI 类型检查负担。
    private var controlSection: some View {
        VStack(spacing: 12) {
            Toggle("自动裁切身份证边缘", isOn: $autoCropEnabled)
                .onChange(of: autoCropEnabled) { enabled in
                    if !enabled {
                        frontImage = originalFront
                        backImage = originalBack
                    }
                    reprocess()
                }

            Toggle("自动旋转摆正", isOn: $autoRotateEnabled)
                .onChange(of: autoRotateEnabled) { _ in reprocess() }

            Toggle("A4 一页正反双份（共四张）", isOn: $dualLayout)

            Button {
                reprocess()
            } label: {
                Label("重新自动处理", systemImage: "crop.rotate")
            }
            .buttonStyle(.bordered)
            .disabled(originalFront == nil || originalBack == nil || isCropping)

            if isCropping {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在自动处理…")
                        .font(.caption)
                        .foregroundStyle(Color.smSecondary)
                }
            }

            if cropFailed {
                Text("未检测到身份证边缘，已保留原图。可重新拍摄，或关闭自动处理使用原图。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func reprocess() {
        cropFailed = false
        if originalFront != nil { crop(isFront: true) }
        if originalBack != nil { crop(isFront: false) }
    }

    /// 接收新拍/新选的图片，保存原图并按设置自动处理。
    private func accept(_ image: UIImage, isFront: Bool) {
        let normalized = image.fixedOrientation
        if isFront {
            originalFront = normalized
            frontImage = normalized
        } else {
            originalBack = normalized
            backImage = normalized
        }
        cropFailed = false
        if autoCropEnabled || autoRotateEnabled {
            crop(isFront: isFront)
        }
    }

    /// 按当前设置从原图重新处理，失败时回退原图。
    private func crop(isFront: Bool) {
        let source = isFront ? originalFront : originalBack
        guard let source else { return }
        if !autoCropEnabled && !autoRotateEnabled {
            if isFront { frontImage = source } else { backImage = source }
            cropFailed = false
            return
        }
        isCropping = true
        Task {
            let result: UIImage?
            if autoCropEnabled {
                result = await ImageProcessor.autoCropIDCard(image: source, autoRotate: autoRotateEnabled)
            } else {
                result = await ImageProcessor.autoRotateIDCard(image: source)
            }
            await MainActor.run {
                isCropping = false
                if let result {
                    if isFront { frontImage = result } else { backImage = result }
                    cropFailed = false
                } else {
                    if isFront { frontImage = source } else { backImage = source }
                    cropFailed = true
                }
            }
        }
    }

    private func sideCard(title: String, image: UIImage?, action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.title)
                        Text("点击扫描")
                            .font(.caption)
                    }
                    .foregroundStyle(Color.smSecondary)
                }
            }
            .frame(height: 125)
            .frame(maxWidth: .infinity)
            .background(Color.smCard)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture(perform: action)

            Text(title)
                .font(.caption)
                .foregroundStyle(Color.smSecondary)
        }
    }
}
