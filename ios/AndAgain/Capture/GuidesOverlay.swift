import AndAgainKit
import SwiftUI

/// Vertical center line plus two horizontal lines (eyes, mouth), drawn as fractions of the frame.
struct GuidesOverlay: View {
    var guides: Guides

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Path { path in
                path.move(to: CGPoint(x: guides.centerX * size.width, y: 0))
                path.addLine(to: CGPoint(x: guides.centerX * size.width, y: size.height))
                for y in [guides.eyesY, guides.mouthY] {
                    path.move(to: CGPoint(x: 0, y: y * size.height))
                    path.addLine(to: CGPoint(x: size.width, y: y * size.height))
                }
            }
            .stroke(Color.chalk.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [10, 6]))
            .shadow(color: .black.opacity(0.5), radius: 1)

            Label("eyes", systemImage: "eye")
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.white.opacity(0.8))
                .position(x: 16, y: guides.eyesY * size.height - 10)
            Label("mouth", systemImage: "mouth")
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.white.opacity(0.8))
                .position(x: 16, y: guides.mouthY * size.height - 10)
        }
        .allowsHitTesting(false)
    }
}

/// Drag the eye and mouth lines (and the center line) directly on a sample frame.
struct GuidesEditor: View {
    @Binding var guides: Guides
    /// The latest photo, to place the lines on a real face.
    var sample: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                if let sample {
                    Image(uiImage: sample).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
                } else {
                    PaperFace(look: 0)
                }
                GuidesOverlay(guides: guides)
                handle(y: guides.eyesY * size.height, size: size) { y in
                    guides.eyesY = min(max(y / size.height, 0.1), guides.mouthY - 0.05)
                }
                handle(y: guides.mouthY * size.height, size: size) { y in
                    guides.mouthY = max(min(y / size.height, 0.95), guides.eyesY + 0.05)
                }
                Circle()
                    .fill(Color.lensBlue)
                    .stroke(Color.chalk, lineWidth: 3)
                    .frame(width: 28, height: 28)
                    .position(x: guides.centerX * size.width, y: size.height - 18)
                    .gesture(DragGesture().onChanged { value in
                        guides.centerX = min(max(value.location.x / size.width, 0.2), 0.8)
                    })
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .clipped()
    }

    private func handle(y: CGFloat, size: CGSize, onDrag: @escaping (CGFloat) -> Void) -> some View {
        Rectangle()
            .fill(Color.lensBlue)
            .stroke(Color.chalk, lineWidth: 3)
            .frame(width: 44, height: 20)
            .position(x: size.width - 30, y: y)
            .gesture(DragGesture().onChanged { onDrag($0.location.y) })
    }
}
