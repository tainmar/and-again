import AndAgainKit
import UIKit

/// Draws one frame of a video, with the eyes where the framing puts them. Used by both the live player
/// and the video exporter, so what you see is what you export.
enum FrameRenderer {
    static func render(_ image: UIImage, alignment: Alignment?, framing: Framing, canvas: CGSize, caption: String?) -> UIImage {
        let source = (width: Double(image.size.width), height: Double(image.size.height))
        let target = (width: Double(canvas.width), height: Double(canvas.height))
        let similarity = framing.transform(for: alignment, source: source, canvas: target)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: canvas))
            drawBackdrop(image, on: canvas, in: context.cgContext)
            context.cgContext.saveGState()
            context.cgContext.concatenate(CGAffineTransform(
                a: similarity.a, b: similarity.b, c: -similarity.b, d: similarity.a,
                tx: similarity.tx, ty: similarity.ty
            ))
            image.draw(at: .zero)
            context.cgContext.restoreGState()
            if let caption { draw(caption, on: canvas) }
        }
    }

    /// Where the photo doesn't reach, its own colours, blurred: a black edge would jump from day to day.
    private static func drawBackdrop(_ image: UIImage, on canvas: CGSize, in context: CGContext) {
        let small = CGSize(width: 24, height: (24 * canvas.height / canvas.width).rounded())
        let scale = max(small.width / image.size.width, small.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let blurred = UIGraphicsImageRenderer(size: small, format: format).image { _ in
            image.draw(in: CGRect(
                x: (small.width - size.width) / 2, y: (small.height - size.height) / 2, width: size.width, height: size.height
            ))
        }
        context.saveGState()
        context.interpolationQuality = .high
        blurred.draw(in: CGRect(origin: .zero, size: canvas))
        context.restoreGState()
    }

    private static func draw(_ caption: String, on canvas: CGSize) {
        let size = canvas.height / 32
        let text = NSAttributedString(string: caption, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: UIColor.white,
            // Negative: fills the letters as well as outlining them...
            .strokeColor: UIColor.black,
            .strokeWidth: -4,
        ])
        let width = text.size().width
        text.draw(at: CGPoint(x: (canvas.width - width) / 2, y: canvas.height * 17 / 18 - size))
    }
}
