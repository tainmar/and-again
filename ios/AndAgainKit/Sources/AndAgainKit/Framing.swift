import Foundation

/// The frame of a video: its shape, and where the eyes go in it. Both come from the photos themselves,
/// so the video shows what was photographed. `backend/docs/make-video.py` has the same rules for agents:
/// change them together.
public struct Framing: Equatable, Sendable {
    /// One photo of the video. The size only matters as a shape.
    public struct Shot: Equatable, Sendable {
        public var alignment: Alignment?
        public var width: Double
        public var height: Double

        public init(alignment: Alignment?, width: Double, height: Double) {
            self.alignment = alignment
            self.width = width
            self.height = height
        }
    }

    /// Where the middle of the eyes goes, as fractions of the frame, and their distance as a fraction of its height.
    struct Eyes: Equatable, Sendable {
        var center: Point
        var spacing: Double
    }

    /// Width over height.
    public let aspect: Double
    /// A frame of another shape than the photos is filled, which cuts them. Otherwise they are shown whole.
    let fills: Bool
    let eyes: Eyes?

    /// How many photos are enough to choose a frame. The rest needn't be fetched before playback starts.
    public static let sampleSize = 60

    /// Lining up faces moves some photos partly out of the frame. It is widened until 9 photos in 10 are
    /// whole, but never by more than this, so the usual photo doesn't get small for a few unusual ones.
    static let mostWidening = 1.25

    /// - Parameter aspect: the shape of the video. Nil for the photos' own: the median, so a few landscape
    ///   ones don't change a portrait track.
    public init(shots: [Shot], aspect: Double? = nil) {
        let shots = shots.filter { $0.width > 0 && $0.height > 0 }
        let own = min(max(Self.value(at: 0.5, of: shots.map { $0.width / $0.height }) ?? 0.75, 9 / 16), 16 / 9)
        let aspect = aspect ?? own
        self.aspect = aspect
        fills = !Self.isClose(aspect, own)

        // How far each photo reaches around the middle of the eyes, measured in eye distances: the same
        // unit in every photo once the faces are the same size. A tilted photo may lose the tip of a corner.
        func reach(_ shot: Shot) -> [Double]? {
            guard let alignment = shot.alignment, AlignmentMath.isPlausible(alignment) else { return nil }
            let (left, right) = (alignment.leftEye, alignment.rightEye)
            let distance = hypot((right.x - left.x) * shot.width, (right.y - left.y) * shot.height)
            let x = (left.x + right.x) / 2, y = (left.y + right.y) / 2
            return [x * shot.width, (1 - x) * shot.width, y * shot.height, (1 - y) * shot.height].map { $0 / distance }
        }
        // A photo of another shape can't be whole next to the others at the same face size: it doesn't count.
        let alike = shots.filter { Self.isClose($0.width / $0.height, own) }.compactMap(reach)
        let reaches = alike.isEmpty ? shots.compactMap(reach) : alike
        guard !reaches.isEmpty else {
            eyes = nil
            return
        }
        let usual = (0..<4).map { side in Self.value(at: 0.5, of: reaches.map { $0[side] })! }
        let wide = (0..<4).map { side in min(Self.value(at: 0.9, of: reaches.map { $0[side] })!, usual[side] * Self.mostWidening) }

        // In a frame of height 1...
        let sides = fills ? usual : wide
        let width = sides[0] + sides[1], height = sides[2] + sides[3]
        if fills {
            eyes = Eyes(center: Point(x: sides[0] / width, y: sides[2] / height), spacing: max(aspect / width, 1 / height))
        } else {
            let spacing = min(aspect / width, 1 / height)
            eyes = Eyes(
                center: Point(x: 0.5 + (sides[0] - sides[1]) / 2 * spacing / aspect, y: 0.5 + (sides[2] - sides[3]) / 2 * spacing),
                spacing: spacing
            )
        }
    }

    /// Pixels: the short side is 1080, the long one 1920 at most. H.264 needs even sides.
    public var videoSize: (width: Int, height: Int) {
        func even(_ value: Double) -> Int { Int((value / 2).rounded()) * 2 }
        return aspect < 1 ? (1080, even(1080 / aspect)) : (even(1080 * aspect), 1080)
    }

    /// From the photo's pixels to the canvas's. Pass no alignment to leave the face where it is.
    public func transform(
        for alignment: Alignment?, source: (width: Double, height: Double), canvas: (width: Double, height: Double)
    ) -> Similarity {
        if let eyes, let alignment, AlignmentMath.isPlausible(alignment) {
            let x = eyes.center.x * canvas.width, y = eyes.center.y * canvas.height
            let half = eyes.spacing * canvas.height / 2
            let left = Point(x: alignment.leftEye.x * source.width, y: alignment.leftEye.y * source.height)
            let right = Point(x: alignment.rightEye.x * source.width, y: alignment.rightEye.y * source.height)
            if let similarity = AlignmentMath.similarity(
                mapping: (left, right), to: (Point(x: x - half, y: y), Point(x: x + half, y: y))
            ) { return similarity }
        }
        return AlignmentMath.center(source: source, canvas: canvas, filling: fills)
    }

    /// Whether two shapes are the same, give or take the rounding of pixels.
    private static func isClose(_ a: Double, _ b: Double) -> Bool { abs(a / b - 1) <= 0.02 }

    /// The smallest value that at least this share of them doesn't exceed.
    private static func value(at share: Double, of values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[max(Int((share * Double(values.count)).rounded(.up)) - 1, 0)]
    }
}
