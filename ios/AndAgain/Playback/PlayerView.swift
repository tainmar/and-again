import AndAgainKit
import SwiftUI

struct PlayerView: View {
    let track: Track
    @Environment(AppModel.self) private var model

    @State private var index = 0
    @State private var current: UIImage?
    @State private var fps = 12
    @State private var isPlaying = false
    @State private var aligned = true
    @State private var mode = PlaybackMode.everyPhoto
    @State private var shape = VideoShape.photo
    @State private var showsDates = false
    @State private var video: URL?
    @State private var videoProgress: Double?
    @State private var frames = FrameCache()
    /// What the photos look like, for the framing. Nil until enough of them are on the phone.
    @State private var shots: [Framing.Shot]?

    private var all: [Photo] { model.photos[track.id] ?? [] }
    private var photos: [Photo] { Playback.frames(all, mode: mode) }
    private var hasSeveralPerDay: Bool { Playback.dayCount(all) < all.count }
    private var framing: Framing? { shots.map { Framing(shots: $0, aspect: shape.aspect) } }
    private var look: Look { Look(fps: fps, aligned: aligned, mode: mode, shape: shape, showsDates: showsDates) }

    var body: some View {
        VStack(spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                Color.coal
                if let current {
                    Image(uiImage: current).resizable().scaledToFit()
                }
                if !showsDates, photos.indices.contains(index) {
                    Text(label(for: photos[index]))
                        .font(.small)
                        .foregroundStyle(Color.chalk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.coal)
                }
            }
            .aspectRatio(framing?.aspect ?? shape.aspect ?? 3 / 4, contentMode: .fit)

            HStack(spacing: 16) {
                Button { isPlaying.toggle() } label: {
                    Color.playYellow
                        .overlay {
                            if isPlaying {
                                HStack(spacing: 7) {
                                    Rectangle().frame(width: 8)
                                    Rectangle().frame(width: 8)
                                }
                                .padding(.vertical, 18)
                            } else {
                                Triangle().padding(.vertical, 17).padding(.leading, 20).padding(.trailing, 16)
                            }
                        }
                        .foregroundStyle(Color.coal)
                        .frame(width: 60, height: 60)
                }
                .buttonStyle(.tile)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .disabled(photos.isEmpty)
                if photos.count > 1 {
                    Slider(
                        value: Binding(get: { Double(index) }, set: { index = Int($0) }),
                        in: 0...Double(photos.count - 1)
                    )
                    .tint(.ink)
                    .accessibilityLabel("Position")
                }
            }

            BlockPicker("Speed", selection: $fps, [(6, "Slow"), (12, "Normal"), (30, "Fast")])

            if hasSeveralPerDay {
                BlockPicker("Frames", selection: $mode, [(.everyPhoto, "Every photo"), (.onePerDay, "One per day")])
            }

            if let videoProgress {
                ProgressView(value: videoProgress) { Text("Making the video… Keep the app open.") }
                    .tint(.frameRed)
                    .frame(minHeight: 56)
            } else if let video {
                ShareLink("Share video", item: video).buttonStyle(.block(.lensBlue, text: .chalk))
            } else {
                Button("Make a video") { makeVideo() }
                    .buttonStyle(.block)
                    .disabled(photos.isEmpty || framing == nil)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper)
        .navigationTitle(track.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Options", systemImage: "slider.horizontal.3") {
                Picker("Shape", selection: $shape) {
                    Text("Same as the photos").tag(VideoShape.photo)
                    Text("Full screen (9:16)").tag(VideoShape.fullScreen)
                }
                Toggle("Line up faces", isOn: $aligned)
                Toggle("Show dates in the video", isOn: $showsDates)
            }
        }
        .task(id: photos.map(\.id)) { await measure() }
        .task(id: Position(index: index, look: look, framing: framing)) { await show(index) }
        .task(id: isPlaying) { await play() }
        .onChange(of: mode) { index = 0 }
        .onChange(of: look) { video = nil }
        .onChange(of: framing) { video = nil }
    }

    private func label(for photo: Photo) -> String {
        guard hasSeveralPerDay, mode == .everyPhoto else { return photo.takenOn.text }
        return "\(photo.takenOn.text), \(photo.capturedAt.formatted(date: .omitted, time: .shortened))"
    }

    /// Fetches a few at a time: on a new phone, none of them is here yet.
    private func measure() async {
        var sample = Playback.sample(photos, count: Framing.sampleSize)[...]
        var found: [Framing.Shot] = []
        while !sample.isEmpty {
            let batch = sample.prefix(8)
            sample = sample.dropFirst(8)
            await withTaskGroup(of: Framing.Shot?.self) { group in
                for photo in batch {
                    group.addTask { @MainActor in
                        guard let size = await model.frame(for: photo, in: track)?.size else { return nil }
                        return Framing.Shot(alignment: photo.alignment, width: size.width, height: size.height)
                    }
                }
                for await shot in group { if let shot { found.append(shot) } }
            }
            if Task.isCancelled { return }
        }
        shots = found
    }

    private func show(_ index: Int) async {
        let photos = self.photos
        guard photos.indices.contains(index), framing != nil else { return }
        let image = await preview(photos[index])
        if Task.isCancelled { return }
        current = image
        // Warm the next few frames so playback doesn't stall on storage round-trips...
        for photo in photos[index...].dropFirst().prefix(5) { _ = await preview(photo) }
    }

    private func preview(_ photo: Photo) async -> UIImage? {
        guard let framing else { return nil }
        let look = self.look
        let key = "\(photo.id) \(look.aligned) \(look.showsDates) \(framing)"
        if let hit = frames.image(for: key) { return hit }
        let video = framing.videoSize
        let canvas = CGSize(width: video.width / 2, height: video.height / 2)
        guard let image = await render(photo, canvas: canvas, framing: framing, look: look) else { return nil }
        frames.store(image, for: key)
        return image
    }

    private func render(_ photo: Photo, canvas: CGSize, framing: Framing, look: Look) async -> UIImage? {
        guard let source = await model.frame(for: photo, in: track) else { return nil }
        return FrameRenderer.render(
            source, alignment: look.aligned ? photo.alignment : nil, framing: framing, canvas: canvas,
            caption: look.showsDates ? photo.takenOn.text : nil
        )
    }

    private func play() async {
        while isPlaying, !photos.isEmpty {
            try? await Task.sleep(for: .seconds(1 / Double(fps)))
            index = (index + 1) % photos.count
        }
    }

    /// Works on the photos and settings of the moment it starts: both can change before it ends.
    private func makeVideo() {
        guard let framing else { return }
        let (photos, look) = (self.photos, self.look)
        let size = CGSize(width: framing.videoSize.width, height: framing.videoSize.height)
        isPlaying = false
        videoProgress = 0
        Task {
            let made = await model.run {
                try await ScreenAwake.during {
                    try await VideoExporter.export(count: photos.count, size: size, fps: Int32(look.fps)) { index in
                        videoProgress = Double(index) / Double(photos.count)
                        return await render(photos[index], canvas: size, framing: framing, look: look)
                    }
                }
            }
            videoProgress = nil
            if look == self.look, framing == self.framing { video = made }
        }
    }
}

/// What the person chose: changing any of it makes the finished video outdated.
private struct Look: Equatable {
    let fps: Int
    let aligned: Bool
    let mode: PlaybackMode
    let shape: VideoShape
    let showsDates: Bool
}

private enum VideoShape {
    /// The photos' own, so they are shown whole.
    case photo
    /// 9:16, for stories and reels: the photo's sides are cut.
    case fullScreen

    var aspect: Double? { self == .photo ? nil : 9 / 16 }
}

private struct Position: Equatable {
    let index: Int
    let look: Look
    let framing: Framing?
}

/// Bounded: NSCache evicts under memory pressure, and never holds more than 150 preview frames.
private final class FrameCache {
    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 150
        return cache
    }()

    func image(for key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func store(_ image: UIImage, for key: String) { cache.setObject(image, forKey: key as NSString) }
}
