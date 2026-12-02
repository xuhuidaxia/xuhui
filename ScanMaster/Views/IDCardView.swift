import SwiftUI
import UIKit

/// 身份证模式：支持一人或两人的正反面，自动裁切/旋转后按真实尺寸合成 A4。
struct IDCardView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var person1 = IDCardSet()
    @State private var person2 = IDCardSet()
    @State private var activePicker: PickerKind?
    @State private var autoCropEnabled = true
    @State private var autoRotateEnabled = true
    @State private var dualLayout = false
    @State private var isProcessing = false
    @State private var processFailed = false
    @AppStorage("autoSaveToPhotos") private var autoSaveToPhotos = true

    private struct IDCardSet {
        var front: UIImage?
        var back: UIImage?
        var originalFront: UIImage?
        var originalBack: UIImage?
    }

    enum PickerKind: Identifiable {
        case camera(person: Int, front: Bool)
        case library(person: Int, front: Bool)

        var id: String {
            switch self {
            case .camera(let p, let f): return "camera-\(p)-\(f)"
            case .library(let p, let f): return "library-\(p)-\(f)"
            }
        }

        var person: Int {
            switch self {
            case .camera(let p, _), .library(let p, _): return p
            }
        }

        var isFront: Bool {
            switch self {
            case .camera(_, let f), .library(_, let f): return f
            }
        }

        var isLibrary: Bool {
            switch self {
            case .camera: return false
            case .library: return true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text("分别扫描身份证的人像面与国徽面，按真实尺寸合成到 A4。开启双人排版后，一页可放两个人的正反面。")
                        .font(.subheadline)
                        .foregroundStyle(Color.smSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    personSection(person: 0, title: "第一个人")
                    if dualLayout {
                        personSection(person: 1, title: "第二个人")
                    }

                    processingControls
                    exportButton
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
                Group {
                    if kind.isLibrary {
                        PhotoPickerView(
                            onCancel: { activePicker = nil },
                            onSelect: { images in
                                if let first = images.first {
                                    accept(first, person: kind.person, isFront: kind.isFront)
                                }
                                activePicker = nil
                            },
                            selectionLimit: 1,
                            maxDimension: 2048
                        )
                    } else {
                        DocumentCameraView(
                            onCancel: { activePicker = nil },
                            onScan: { images in
                                if let first = images.first {
                                    accept(first, person: kind.person, isFront: kind.isFront)
                                }
                                activePicker = nil
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - 界面组件

    private func personSection(person: Int, title: String) -> some View {
        let set = person == 0 ? person1 : person2
        return VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)

            HStack(spacing: 14) {
                sideCard(title: "人像面", image: set.front) {
                    activePicker = .camera(person: person, front: true)
                } onRotate: {
                    rotate(person: person, isFront: true, by: 90)
                }
                sideCard(title: "国徽面", image: set.back) {
                    activePicker = .camera(person: person, front: false)
                } onRotate: {
                    rotate(person: person, isFront: false, by: 90)
                }
            }

            HStack(spacing: 12) {
                Button("相册选人像面") { activePicker = .library(person: person, front: true) }
                Button("相册选国徽面") { activePicker = .library(person: person, front: false) }
            }
            .buttonStyle(.bordered)
        }
    }

    private var processingControls: some View {
        VStack(spacing: 12) {
            Toggle("自动裁切身份证边缘", isOn: $autoCropEnabled)
                .onChange(of: autoCropEnabled) { _ in reprocess() }

            Toggle("自动旋转摆正", isOn: $autoRotateEnabled)
                .onChange(of: autoRotateEnabled) { _ in reprocess() }

            Toggle("A4 一页双人（正反各两张）", isOn: $dualLayout)
                .onChange(of: dualLayout) { _ in reprocess() }

            Toggle("自动保存处理结果到相册", isOn: $autoSaveToPhotos)

            Button {
                reprocess()
            } label: {
                Label("重新自动处理", systemImage: "crop.rotate")
            }
            .buttonStyle(.bordered)
            .disabled(!hasAnyImage || isProcessing)

            if isProcessing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在自动处理…")
                        .font(.caption)
                        .foregroundStyle(Color.smSecondary)
                }
            }

            if processFailed {
                Text("未检测到身份证边缘，已保留原图。可点图片右下角按钮手动旋转，或重新拍摄。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var exportButton: some View {
        Button {
            let url: URL?
            if dualLayout {
                guard let f1 = person1.front, let b1 = person1.back,
                      let f2 = person2.front, let b2 = person2.back else { return }
                url = PDFExporter.exportIDCardDual(front1: f1, back1: b1, front2: f2, back2: b2)
            } else {
                guard let f1 = person1.front, let b1 = person1.back else { return }
                url = PDFExporter.exportIDCard(front: f1, back: b1)
            }
            guard let url else { return }
            ShareHelper.present(items: [url])
        } label: {
            Label(dualLayout ? "导出 A4 PDF（双人）" : "导出 A4 PDF", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canExport)
    }

    private func sideCard(
        title: String,
        image: UIImage?,
        onScan: @escaping () -> Void,
        onRotate: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Group {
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
                .onTapGesture(perform: onScan)

                if image != nil {
                    Button(action: onRotate) {
                        Image(systemName: "rotate.right")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    .padding(8)
                }
            }

            Text(title)
                .font(.caption)
                .foregroundStyle(Color.smSecondary)
        }
    }

    // MARK: - 数据处理

    private var hasAnyImage: Bool {
        person1.front != nil || person1.back != nil || person2.front != nil || person2.back != nil
    }

    private var canExport: Bool {
        if dualLayout {
            return person1.front != nil && person1.back != nil && person2.front != nil && person2.back != nil
        }
        return person1.front != nil && person1.back != nil
    }

    private func set(_ value: IDCardSet, for person: Int) {
        if person == 0 { person1 = value } else { person2 = value }
    }

    /// 接收新拍/新选的图片，保存原图并按设置自动处理。
    private func accept(_ image: UIImage, person: Int, isFront: Bool) {
        let normalized = image.fixedOrientation.resizedTo(maxDimension: 2048)
        guard normalized.size.width > 0, normalized.size.height > 0 else {
            processFailed = true
            return
        }
        var current = person == 0 ? person1 : person2
        if isFront {
            current.originalFront = normalized
            current.front = normalized
        } else {
            current.originalBack = normalized
            current.back = normalized
        }
        set(current, for: person)
        processFailed = false
        if autoCropEnabled || autoRotateEnabled {
            process(person: person, isFront: isFront, saveResult: true)
        } else if autoSaveToPhotos {
            PhotoSaver.save(normalized)
        }
    }

    /// 手动旋转兜底：旋转原图并同步显示，避免自动判定失误时无法纠正。
    private func rotate(person: Int, isFront: Bool, by degrees: CGFloat) {
        var current = person == 0 ? person1 : person2
        if isFront {
            guard let source = current.originalFront else { return }
            let rotated = source.rotated(degrees)
            current.originalFront = rotated
            current.front = rotated
        } else {
            guard let source = current.originalBack else { return }
            let rotated = source.rotated(degrees)
            current.originalBack = rotated
            current.back = rotated
        }
        set(current, for: person)
        processFailed = false
        if autoSaveToPhotos {
            let saved = isFront ? current.front : current.back
            if let saved { PhotoSaver.save(saved) }
        }
    }

    private func reprocess() {
        processFailed = false
        process(person: 0, isFront: true)
        process(person: 0, isFront: false)
        if dualLayout {
            process(person: 1, isFront: true)
            process(person: 1, isFront: false)
        }
    }

    /// 从原图重新处理，失败时回退原图。
    private func process(person: Int, isFront: Bool, saveResult: Bool = false) {
        var current = person == 0 ? person1 : person2
        let source = isFront ? current.originalFront : current.originalBack
        guard let source else { return }

        if !autoCropEnabled && !autoRotateEnabled {
            if isFront { current.front = source } else { current.back = source }
            set(current, for: person)
            if saveResult && autoSaveToPhotos { PhotoSaver.save(source) }
            return
        }

        isProcessing = true
        Task {
            let result: UIImage?
            if autoCropEnabled {
                result = await ImageProcessor.autoCropIDCard(image: source, autoRotate: autoRotateEnabled)
            } else {
                result = await ImageProcessor.autoRotateIDCard(image: source)
            }
            await MainActor.run {
                isProcessing = false
                // 重新读取最新状态，避免与手动旋转或其它处理任务互相覆盖。
                var latest = person == 0 ? self.person1 : self.person2
                if let result {
                    if isFront { latest.front = result } else { latest.back = result }
                } else {
                    if isFront { latest.front = source } else { latest.back = source }
                    processFailed = true
                }
                self.set(latest, for: person)
                if saveResult && autoSaveToPhotos {
                    if isFront, let saved = latest.front { PhotoSaver.save(saved) }
                    if !isFront, let saved = latest.back { PhotoSaver.save(saved) }
                }
            }
        }
    }
}
