import SwiftUI
import UIKit

/// 身份证模式：分别扫描正反面，合成到一张 A4 并导出 PDF。
struct IDCardView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var activePicker: PickerKind?
    @State private var exportURL: URL?
    @State private var showShare = false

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

                    Button {
                        guard let front = frontImage, let back = backImage else { return }
                        exportURL = PDFExporter.exportIDCard(front: front, back: back)
                        showShare = exportURL != nil
                    } label: {
                        Label("导出 A4 PDF", systemImage: "square.and.arrow.up")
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
                                if kind == .cameraFront { frontImage = first } else { backImage = first }
                            }
                            activePicker = nil
                        }
                    )
                case .libraryFront, .libraryBack:
                    PhotoPickerView(
                        onCancel: { activePicker = nil },
                        onSelect: { images in
                            if let first = images.first {
                                if kind == .libraryFront { frontImage = first } else { backImage = first }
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
