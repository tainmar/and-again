import AndAgainKit
import AVKit
import SwiftUI

/// The camera while the phone is locked. A photo is kept the moment it is taken: whoever locks the phone or
/// swipes away right after must still have it.
@available(iOS 18, *)
struct LockedCaptureView: View {
    let photos: LoosePhotos
    @StateObject private var camera = CameraController()
    @State private var tracks: [CameraTrack] = []
    @State private var track: CameraTrack?
    @State private var taken: (photo: LoosePhoto, image: UIImage, before: [CameraTrack])?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            if tracks.count > 1 {
                TrackChips(tracks: tracks, selected: track?.id) { track = $0 }
                    .disabled(taken != nil)
                    .opacity(taken == nil ? 1 : 0.35)
                    .padding(.vertical, 12)
            }
            Spacer(minLength: 0)
            ZStack {
                CameraPreview(camera: camera)
                if let taken { Image(uiImage: taken.image).resizable().scaledToFill() }
                GuidesOverlay(guides: track?.guides ?? .default)
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipped()
            Spacer(minLength: 0)

            VStack(spacing: 20) {
                Text(message).font(.text).multilineTextAlignment(.center).frame(minHeight: 48)
                if taken == nil { shutter } else { decision.frame(height: 88) }
            }
            .padding(20)
        }
        .foregroundStyle(Color.chalk)
        .tint(.chalk)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.coal)
        .environment(\.colorScheme, .dark)
        // The volume buttons too. iOS closes a locked camera that doesn't listen to them.
        .onCameraCaptureEvent(isEnabled: taken == nil) { event in
            if event.phase == .ended { take() }
        }
        .task {
            tracks = await (try? TakePhotoIntent.appContext) ?? []
            track = tracks.suggested(at: .now)
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
    }

    private var message: LocalizedStringKey {
        if failed { return "That photo wasn’t saved. Try again." }
        guard taken != nil else { return "Eyes on the top line, mouth on the other." }
        guard let track, tracks.count > 1 else { return "Saved. It joins the others when you open & again." }
        return "Saved for \(track.name). It joins the others when you open & again."
    }

    private var shutter: some View {
        HStack {
            Color.clear.frame(width: 72, height: 72)
            Spacer()
            Button(action: take) { Lens().frame(width: 88) }
                .buttonStyle(.tile)
                .disabled(!camera.isAuthorized || camera.isCapturing)
                .opacity(camera.isAuthorized ? 1 : 0.35)
                .accessibilityLabel("Take photo")
            Spacer()
            Button { camera.flip() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill").font(.system(size: 24))
                    .frame(width: 72, height: 72)
                    .contentShape(Rectangle())
            }
            .disabled(!camera.isAuthorized)
            .accessibilityLabel("Switch camera")
        }
    }

    private var decision: some View {
        HStack(spacing: 12) {
            Button("Retake") {
                if let taken {
                    try? photos.remove(taken.photo.id)
                    remember(taken.before)
                }
                taken = nil
            }
            .buttonStyle(.block(.chalk.opacity(0.18), text: .chalk))
            Button("Take another", action: next).buttonStyle(.block(.lensBlue, text: .chalk))
        }
    }

    private func take() {
        guard taken == nil, !camera.isCapturing else { return }
        let photo = LoosePhoto(track: track?.id)
        Task {
            guard let jpeg = await camera.capture(), let image = UIImage(data: jpeg) else { return }
            do {
                try photos.add(photo, jpeg: jpeg)
                failed = false
                taken = (photo, image, tracks)
                remember(tracks.map { each in
                    var each = each
                    if each.id == photo.track { each.lastDay = each.day(of: photo.capturedAt) }
                    return each
                })
            } catch {
                failed = true
            }
        }
    }

    /// On to whoever still needs a photo today.
    private func next() {
        track = tracks.suggested(at: .now)
        taken = nil
    }

    /// For the next time this opens too, which can be before the app does.
    private func remember(_ new: [CameraTrack]) {
        tracks = new
        Task { try? await TakePhotoIntent.updateAppContext(new) }
    }
}
