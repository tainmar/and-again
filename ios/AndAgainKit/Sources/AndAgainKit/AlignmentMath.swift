import Foundation

/// A 2D similarity (uniform scale + rotation + translation):
/// x' = a·x − b·y + tx,  y' = b·x + a·y + ty.
/// Maps to `CGAffineTransform(a: a, b: b, c: -b, d: a, tx: tx, ty: ty)` on Apple platforms.
public struct Similarity: Equatable, Sendable {
    public var a: Double
    public var b: Double
    public var tx: Double
    public var ty: Double

    public static let identity = Similarity(a: 1, b: 0, tx: 0, ty: 0)

    public func apply(_ p: Point) -> Point {
        Point(x: a * p.x - b * p.y + tx, y: b * p.x + a * p.y + ty)
    }

    public var scale: Double { (a * a + b * b).squareRoot() }
    public var rotation: Double { atan2(b, a) }
}

/// Moves, turns and scales photos so the eyes stay in one place. This is what makes a decade of
/// handheld selfies (or a squirming dog) play back as a steady face. `Framing` decides which place.
public enum AlignmentMath {
    /// The unique similarity sending p1→q1 and p2→q2, or nil when p1 == p2.
    public static func similarity(mapping p: (Point, Point), to q: (Point, Point)) -> Similarity? {
        let dpx = p.1.x - p.0.x, dpy = p.1.y - p.0.y
        let dqx = q.1.x - q.0.x, dqy = q.1.y - q.0.y
        let denominator = dpx * dpx + dpy * dpy
        guard denominator > .ulpOfOne else { return nil }

        // Complex division (dq / dp) gives scale·e^{iθ} = a + bi...
        let a = (dqx * dpx + dqy * dpy) / denominator
        let b = (dqy * dpx - dqx * dpy) / denominator
        let tx = q.0.x - (a * p.0.x - b * p.0.y)
        let ty = q.0.y - (b * p.0.x + a * p.0.y)
        return Similarity(a: a, b: b, tx: tx, ty: ty)
    }

    /// In the middle, without turning: whole, or filling the canvas.
    public static func center(
        source: (width: Double, height: Double), canvas: (width: Double, height: Double), filling: Bool
    ) -> Similarity {
        guard source.width > 0, source.height > 0 else { return .identity }
        let x = canvas.width / source.width, y = canvas.height / source.height
        let scale = filling ? max(x, y) : min(x, y)
        return Similarity(
            a: scale,
            b: 0,
            tx: (canvas.width - source.width * scale) / 2,
            ty: (canvas.height - source.height * scale) / 2
        )
    }

    /// A detection whose geometry is implausible (eyes almost touching, or tilted past 60°) is
    /// worse than no alignment: it would make the frame jump.
    public static func isPlausible(_ alignment: Alignment) -> Bool {
        let dx = alignment.rightEye.x - alignment.leftEye.x
        let dy = alignment.rightEye.y - alignment.leftEye.y
        let distance = (dx * dx + dy * dy).squareRoot()
        let tilt = abs(atan2(dy, dx))
        return alignment.confidence >= 0.3 && distance >= 0.02 && tilt <= .pi / 3
    }
}
