import SwiftUI

/// OCR 结果展示：可编辑、复制、系统分享，并可回写到页面。
struct OCRResultView: View {
    let onSave: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var editedText: String
    @State private var copied = false

    init(text: String, onSave: ((String) -> Void)? = nil) {
        self.onSave = onSave
        _editedText = State(initialValue: text)
    }

    var body: some View {
        VStack(spacing: 12) {
            TextEditor(text: $editedText)
                .font(.body)
                .padding(8)
                .background(Color.smCard)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = editedText
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                }

                Button {
                    ShareHelper.present(items: [editedText])
                } label: {
                    Label("分享", systemImage: "square.and.arrow.up")
                }

                Spacer()

                if let onSave {
                    Button("保存") {
                        onSave(editedText)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding()
        .background(Color.smBackground)
        .navigationTitle("识别结果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
        }
    }
}
