import Foundation
import Testing
@testable import AndAgainKit

struct AlignmentMathTests {
    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

    @Test func tiltedHeadsAreLeveled() {
        let p = (Point(x: 0, y: 0), Point(x: 1, y: 1))
        let q = (Point(x: 0, y: 0), Point(x: 2.squareRoot(), y: 0))
        let t = AlignmentMath.similarity(mapping: p, to: q)!
        #expect(close(t.rotation, -.pi / 4))
        #expect(close(t.scale, 1))
    }

    @Test func centeringShowsAllOrFillsAll() {
        let whole = AlignmentMath.center(source: (1000, 2000), canvas: (500, 500), filling: false)
        #expect(close(whole.a, 0.25) && close(whole.tx, 125) && close(whole.ty, 0))
        let filling = AlignmentMath.center(source: (1000, 2000), canvas: (500, 500), filling: true)
        #expect(close(filling.a, 0.5) && close(filling.tx, 0) && close(filling.ty, -250))
    }

    @Test func implausibleDetectionsAreRejected() {
        let good = Alignment(leftEye: Point(x: 0.4, y: 0.4), rightEye: Point(x: 0.6, y: 0.41), confidence: 0.9, detector: "t")
        var upsideDown = good
        upsideDown.rightEye = Point(x: 0.41, y: 0.7)
        var unsure = good
        unsure.confidence = 0.1

        #expect(AlignmentMath.isPlausible(good))
        #expect(!AlignmentMath.isPlausible(upsideDown))
        #expect(!AlignmentMath.isPlausible(unsure))
    }
}
