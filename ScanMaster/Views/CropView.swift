import SwiftUI
import UIKit

/// 四角可拖拽的手动裁切界面，输出归一化角点供透视校正使用。
struct CropView: View {
    let image: UIImage
    let onApply: (CropCorners) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var corners = CropCorners.full

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let display = displaySize(in: geo.size)
                let origin = CGPoint(
                    x: (geo.size.width - display.width) / 2,
                    y: (geo.size.height - display.height) / 2
                )

                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: display.width, height: display.height)
                        .overlay(
                            QuadShape(corners: corners)
                                .stroke(Color.yellow, lineWidth: 2)
                        )
                        .position(
                            x: origin.x + display.width / 2,
                            y: origin.y + display.height / 2
                        )

                    CornerHandle(point: $corners.topLeft, display: display, origin: origin)
                    CornerHandle(point: $corners.topRight, display: display, origin: origin)
                    CornerHandle(point: $corners.bottomLeft, display: display, origin: origin)
                    CornerHandle(point: $corners.bottomRight, display: display, origin: origin)
                }
                .coordinateSpace(name: "cropArea")
            }

            HStack(spacing: 14) {
                Button("重置") { corners = .full }
                Spacer()
                Button("取消") { dismiss() }
                Button("应用") {
                    onApply(corners)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .background(Color.smCard)
        }
        .background(Color.smBackground)
        .navigationTitle("手动裁切")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func displaySize(in container: CGSize) -> CGSize {
        guard image.size.width > 0, image.size.height > 0 else { return container }
        let scale = min(container.width / image.size.width, container.height / image.size.height)
        return CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }
}

// MARK: - 子组件

private struct QuadShape: Shape {
    var corners: CropCorners

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x * rect.width, y: p.y * rect.height)
        }
        path.move(to: point(corners.topLeft))
        path.addLine(to: point(corners.topRight))
        path.addLine(to: point(corners.bottomRight))
        path.addLine(to: point(corners.bottomLeft))
        path.closeSubpath()
        return path
    }
}

private struct CornerHandle: View {
    @Binding var point: CGPoint
    let display: CGSize
    let origin: CGPoint

    var body: some View {
        Circle()
            .fill(Color.yellow)
            .frame(width: 30, height: 30)
            .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
            .shadow(radius: 2)
            .position(
                x: origin.x + point.x * display.width,
                y: origin.y + point.y * display.height
            )
            .gesture(
                DragGesture(coordinateSpace: .named("cropArea"))
                    .onChanged { value in
                        let x = (value.location.x - origin.x) / display.width
                        let y = (value.location.y - origin.y) / display.height
                        point = CGPoint(
                            x: min(max(x, 0), 1),
                            y: min(max(y, 0), 1)
                        )
                    }
            )
    }
}
