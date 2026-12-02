import SwiftUI
import PhotosUI

/// 从相册选择图片的 SwiftUI 包装。
/// - selectionLimit: 0 表示不限数量；身份证模式只需 1 张。
/// - maxDimension: 加载后统一下采样到该最大边长，避免超大原图造成内存峰值。
struct PhotoPickerView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onCancel: () -> Void
    let onSelect: ([UIImage]) -> Void
    var selectionLimit: Int = 0
    var maxDimension: CGFloat = 2048

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = selectionLimit
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self, dismiss: dismiss)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: PhotoPickerView
        private let dismiss: DismissAction

        init(parent: PhotoPickerView, dismiss: DismissAction) {
            self.parent = parent
            self.dismiss = dismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            // 把回调捕获为局部常量，避免 sheet 关闭后视图被释放导致回调丢失。
            let onSelect = parent.onSelect
            let onCancel = parent.onCancel
            let maxDimension = parent.maxDimension
            let dismiss = self.dismiss

            guard !results.isEmpty else {
                dismiss()
                onCancel()
                return
            }

            let group = DispatchGroup()
            let lock = NSLock()
            var images: [UIImage] = []

            for result in results {
                guard result.itemProvider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    defer { group.leave() }
                    guard let image = object as? UIImage else { return }
                    // 立即烘焙方向并下采样，防止超大原图进入预览/ Vision 流程造成 OOM。
                    let normalized = image.fixedOrientation.resizedTo(maxDimension: maxDimension)
                    guard normalized.size.width > 0, normalized.size.height > 0 else { return }
                    lock.lock()
                    images.append(normalized)
                    lock.unlock()
                }
            }

            group.notify(queue: .main) {
                dismiss()
                onSelect(images)
            }
        }
    }
}
