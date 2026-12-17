import SwiftUI
import UIKit

/// 身份证模式：支持 1-4 人的正反面，自动裁切/旋转后按真实尺寸合成 A4。
struct IDCardView: View {
    @State private var people: [IDCardSet] = [IDCardSet()]
    @State private var peopleCount = 1
    @State private var activePicker: PickerKind?
    @State private var autoCropEnabled = true
    @State private var autoRotateEnabled = true
    @State private var isProcessing = false
    @State private var processFailed = false
    @State private var processingChain: Task<Void, Never>?
    @State private var pendingCount = 0
    @State private var saveStatus: String?
    @State private var showingClearConfirm = false
    @AppStorage("idcardExportName") private var exportName = "身份证扫描件"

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
                    Text("分别扫描身份证的人像面与国徽面，按真实尺寸合成到 A4。可选择 1-4 人，同一页最多放四人。")
                        .font(.subheadline)
                        .foregroundStyle(Color.smSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    peopleCountControl

                    ForEach(Array(people.indices.prefix(peopleCount)), id: \.self) { index in
                        personSection(person: index, title: "第 \(index + 1) 人")
                    }

                    processingControls
                    saveButton
                    exportButton
                }
                .padding()
            }
            .background(Color.smBackground)
            .navigationTitle("身份证模式")
            .navigationBarTitleDisplayMode(.inline)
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
                            maxDimension: 1600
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

    private var peopleCountControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("人数：\(peopleCount) 人")
                .font(.headline)
            HStack(spacing: 8) {
                ForEach(1...4, id: \.self) { count in
                    Button {
                        changePeopleCount(to: count)
                    } label: {
                        Text("\(count) 人")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(count == peopleCount ? .accentColor : nil)
                }
            }
        }
    }

    private func personSection(person: Int, title: String) -> some View {
        // 防御：渲染时以实际数组为准，索引失效也不越界。
        let set = people.indices.contains(person) ? people[person] : IDCardSet()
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
            VStack(alignment: .leading, spacing: 6) {
                Text("保存名称（导出 PDF / 存相册时使用）")
                    .font(.caption)
                    .foregroundStyle(Color.smSecondary)
                TextField("输入名称", text: $exportName)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }

            Toggle("自动裁切身份证边缘", isOn: $autoCropEnabled)
                .onChange(of: autoCropEnabled) { _ in reprocess() }

            Toggle("自动旋转摆正", isOn: $autoRotateEnabled)
                .onChange(of: autoRotateEnabled) { _ in reprocess() }

            HStack(spacing: 12) {
                Button {
                    reprocess()
                } label: {
                    Label("重新自动处理", systemImage: "crop.rotate")
                }
                .buttonStyle(.bordered)
                .disabled(!hasAnyImage || isProcessing)

                Button(role: .destructive) {
                    showingClearConfirm = true
                } label: {
                    Label("清空全部", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(!hasAnyImage || isProcessing)
            }

            if let status = saveStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(status.contains("失败") ? .orange : Color.smSecondary)
            }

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

    /// 独立的保存按钮：点一下直接把当前 A4 整页图存到相册，无需先导出 PDF。
    private var saveButton: some View {
        Button {
            saveA4ToPhotos()
        } label: {
            Label("保存 A4 整页图到相册", systemImage: "photo.on.rectangle.angled")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(!canExport)
    }

    private var exportButton: some View {
        Button {
            let entries = people.prefix(peopleCount).compactMap { set -> (front: UIImage, back: UIImage)? in
                guard let front = set.front, let back = set.back else { return nil }
                return (front, back)
            }
            guard entries.count == peopleCount,
                  let url = PDFExporter.exportIDCardMultiple(entries, fileName: resolvedName) else { return }
            ShareHelper.present(items: [url])
        } label: {
            Label("导出 A4 PDF（\(peopleCount) 人）", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canExport)
        .alert("确认清空", isPresented: $showingClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { clearAll() }
        } message: {
            Text("将清除所有已扫描的证件照片，且不可恢复。")
        }
    }

    /// 直接保存当前排版的 A4 整页图到相册（白底、只有证件照、无文字）。
    private func saveA4ToPhotos() {
        let entries = people.prefix(peopleCount).compactMap { set -> (front: UIImage, back: UIImage)? in
            guard let front = set.front, let back = set.back else { return nil }
            return (front, back)
        }
        guard entries.count == peopleCount else { return }
        guard let pageImage = PDFExporter.renderA4Image(people: entries) else {
            saveStatus = "生成 A4 整页图失败"
            return
        }
        let name = resolvedName
        saveStatus = "正在保存到相册「\(name)」…"
        // iOS 相册里的图片本身没有文件名概念，存进以名称命名的相册来体现自定义名字。
        PhotoSaver.save(pageImage, toAlbum: name) { success in
            DispatchQueue.main.async {
                saveStatus = success ? "已保存到相册「\(name)」" : "保存到相册失败，请在设置中允许「照片」读写权限"
            }
        }
    }

    /// 名称输入框为空时用默认值，避免生成空名文件/相册。
    private var resolvedName: String {
        let trimmed = exportName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "身份证扫描件" : trimmed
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
        people.prefix(peopleCount).contains { $0.front != nil || $0.back != nil }
    }

    private var canExport: Bool {
        people.prefix(peopleCount).allSatisfy { $0.front != nil && $0.back != nil }
    }

    private func changePeopleCount(to count: Int) {
        guard count != peopleCount else { return }
        // 先扩容数据，再更新人数，保证任何时刻 people.count >= peopleCount。
        if people.count < count {
            people.append(contentsOf: Array(repeating: IDCardSet(), count: count - people.count))
        }
        peopleCount = count
        processFailed = false
    }

    private func set(_ value: IDCardSet, for person: Int) {
        guard person < people.count else { return }
        people[person] = value
    }

    /// 接收新拍/新选的图片，保存原图并按设置自动处理。
    private func accept(_ image: UIImage, person: Int, isFront: Bool) {
        let normalized = image.fixedOrientation.resizedTo(maxDimension: 1600)
        guard normalized.size.width > 0, normalized.size.height > 0 else {
            processFailed = true
            return
        }
        guard person < people.count else { return }
        var current = people[person]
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
            process(person: person, isFront: isFront)
        }
    }

    /// 手动旋转兜底：旋转原图并同步显示，避免自动判定失误时无法纠正。
    private func rotate(person: Int, isFront: Bool, by degrees: CGFloat) {
        guard person < people.count else { return }
        var current = people[person]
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
    }

    private func reprocess() {
        processFailed = false
        for index in 0..<peopleCount {
            process(person: index, isFront: true)
            process(person: index, isFront: false)
        }
    }

    /// 把处理任务串行排入队列。多人一次性上传时避免多个 Vision 任务并发导致内存峰值 OOM。
    private func enqueue(operation: @escaping @MainActor () async -> Void) {
        pendingCount += 1
        isProcessing = true
        let previous = processingChain
        processingChain = Task { @MainActor in
            await previous?.value
            await operation()
            self.pendingCount -= 1
            if self.pendingCount == 0 { self.isProcessing = false }
        }
    }

    /// 从原图重新处理，失败时回退原图。
    private func process(person: Int, isFront: Bool) {
        guard person < people.count else { return }
        var current = people[person]
        let source = isFront ? current.originalFront : current.originalBack
        guard let source else { return }

        if !autoCropEnabled && !autoRotateEnabled {
            if isFront { current.front = source } else { current.back = source }
            set(current, for: person)
            return
        }

        // 捕获当前开关值，避免处理过程中用户切换设置造成状态不一致。
        let useCrop = autoCropEnabled
        let useRotate = autoRotateEnabled
        enqueue {
            let result: UIImage?
            if useCrop {
                result = await ImageProcessor.autoCropIDCard(image: source, autoRotate: useRotate)
            } else {
                result = await ImageProcessor.autoRotateIDCard(image: source)
            }
            // 重新读取最新状态，避免与手动旋转等操作互相覆盖。
            guard person < self.people.count else { return }
            var latest = self.people[person]
            if let result {
                if isFront { latest.front = result } else { latest.back = result }
            } else {
                if isFront { latest.front = source } else { latest.back = source }
                processFailed = true
            }
            self.set(latest, for: person)
        }
    }

    /// 清空全部已扫描的照片与状态。
    private func clearAll() {
        processingChain?.cancel()
        pendingCount = 0
        isProcessing = false
        people = [IDCardSet()]
        peopleCount = 1
        processFailed = false
        saveStatus = nil
    }
}
