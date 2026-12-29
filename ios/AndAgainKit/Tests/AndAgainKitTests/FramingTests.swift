import Foundation
import Testing
@testable import AndAgainKit

struct FramingTests {
    /// `spacing` is the distance between the eyes over the photo's width.
    func shot(_ width: Double = 3024, _ height: Double = 4032, spacing: Double = 0.2, x: Double = 0.5, y: Double = 0.42) -> Framing.Shot {
        let alignment = Alignment(
            leftEye: Point(x: x - spacing / 2, y: y), rightEye: Point(x: x + spacing / 2, y: y), confidence: 0.9, detector: "t"
        )
        return Framing.Shot(alignment: alignment, width: width, height: height)
    }

    /// Where the photo's edges and the middle of its eyes end up, as fractions of the video.
    func place(_ shot: Framing.Shot, in framing: Framing) -> (left: Double, top: Double, right: Double, bottom: Double, eyes: Point, spacing: Double) {
        let size = framing.videoSize
        let (width, height) = (Double(size.width), Double(size.height))
        let t = framing.transform(for: shot.alignment, source: (shot.width, shot.height), canvas: (width, height))
        func at(_ p: Point) -> Point {
            let q = t.apply(Point(x: p.x * shot.width, y: p.y * shot.height))
            return Point(x: q.x / width, y: q.y / height)
        }
        let (start, end) = (at(Point(x: 0, y: 0)), at(Point(x: 1, y: 1)))
        let left = at(shot.alignment?.leftEye ?? Point(x: 0.5, y: 0.5)), right = at(shot.alignment?.rightEye ?? Point(x: 0.5, y: 0.5))
        return (start.x, start.y, end.x, end.y, Point(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2), right.x - left.x)
    }

    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.002 }

    @Test func aPhotoIsShownWholeWhateverTheSizeOfTheFace() {
        for (width, height) in [(3024.0, 4032.0), (4032, 3024), (1080, 1920), (2000, 2000)] {
            for spacing in [0.05, 0.2, 0.35] {
                let photo = shot(width, height, spacing: spacing, x: 0.4, y: 0.3)
                let place = place(photo, in: Framing(shots: [photo]))
                #expect(close(place.left, 0) && close(place.top, 0) && close(place.right, 1) && close(place.bottom, 1))
            }
        }
    }

    @Test func theVideoHasTheShapeOfThePhotos() {
        #expect(Framing(shots: [shot()]).videoSize == (1080, 1440))
        #expect(Framing(shots: [shot(4032, 3024)]).videoSize == (1440, 1080))
        #expect(Framing(shots: [shot(1080, 1920)]).videoSize == (1080, 1920))
        #expect(Framing(shots: [shot(9000, 1000)]).videoSize == (1920, 1080))
        #expect(Framing(shots: []).videoSize == (1080, 1440))
        #expect(Framing(shots: [shot(), shot(4032, 3024), shot()]).videoSize == (1080, 1440))
    }

    @Test func facesStayInPlaceAndPhotosWhole() {
        let photos = [shot(spacing: 0.223, y: 0.43), shot(spacing: 0.198, y: 0.42), shot(spacing: 0.21, x: 0.53)]
        let places = photos.map { place($0, in: Framing(shots: photos)) }
        for each in places {
            #expect(close(each.eyes.x, places[0].eyes.x) && close(each.eyes.y, places[0].eyes.y) && close(each.spacing, places[0].spacing))
            #expect(each.left > -0.002 && each.top > -0.002 && each.right < 1.002 && each.bottom < 1.002)
            #expect(each.right - each.left > 0.8)
        }
    }

    @Test func aFewUnusualPhotosDoNotShrinkTheOthers() {
        let usual = shot()
        let few = Framing(shots: Array(repeating: usual, count: 19) + [shot(spacing: 0.04)])
        #expect(few == Framing(shots: [usual]))
        let many = place(usual, in: Framing(shots: [usual, usual, usual, shot(spacing: 0.04), shot(spacing: 0.04)]))
        #expect(close(many.right - many.left, 1 / Framing.mostWidening))
    }

    @Test func aLandscapePhotoInAPortraitTrackKeepsItsFaceInPlace() {
        let framing = Framing(shots: Array(repeating: shot(), count: 3) + Array(repeating: shot(4032, 3024, spacing: 0.1), count: 2))
        #expect(framing == Framing(shots: [shot()]))
        let (usual, other) = (place(shot(), in: framing), place(shot(4032, 3024, spacing: 0.1), in: framing))
        #expect(close(usual.eyes.x, other.eyes.x) && close(usual.eyes.y, other.eyes.y) && close(usual.spacing, other.spacing))
    }

    @Test func aPhotoWithoutAFaceIsShownWhole() {
        let landscape = Framing.Shot(alignment: nil, width: 4000, height: 3000)
        let place = place(landscape, in: Framing(shots: [shot(), shot(), landscape]))
        #expect(close(place.left, 0) && close(place.right, 1))
        #expect(close(place.bottom - place.top, 0.5625))
    }

    @Test func anotherShapeIsFilled() {
        for photo in [shot(x: 0.35), Framing.Shot(alignment: nil, width: 3024, height: 4032)] {
            let framing = Framing(shots: [photo], aspect: 9 / 16)
            #expect(framing.videoSize == (1080, 1920))
            let place = place(photo, in: framing)
            #expect(close(place.top, 0) && close(place.bottom, 1) && place.left < 0 && place.right > 1)
        }
    }

    @Test func samplesAreSpreadEvenly() {
        #expect(Playback.sample([1, 2, 3], count: 5) == [1, 2, 3])
        #expect(Playback.sample(Array(0..<10), count: 4) == [0, 2, 5, 7])
    }
}
