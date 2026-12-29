import AndAgainKit
import Foundation
import LockedCameraCapture

/// Photos the locked camera took. iOS moves each session's folder to the app some time after the camera closes,
/// and keeps it until the app says that it is done with it.
enum LockScreenPhotos {
    #if DEBUG
    /// Stands in for a session's folder in the UI tests, because the simulator never opens the locked camera.
    static let testFolder = LoosePhotos(in: .temporaryDirectory.appending(path: "lock-screen"))
    #endif

    /// Runs `collect` for every folder that arrives while the app is open.
    static func watch(_ collect: () async -> Void) async {
        guard #available(iOS 18, *) else { return }
        for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
            if case .removed = update { continue }
            await collect()
        }
    }

    /// Asks for all folders each time: developers report that iOS doesn't announce every one.
    static func collect(into loose: LoosePhotos) async -> [LoosePhoto] {
        guard #available(iOS 18, *) else { return [] }
        var found: [LoosePhoto] = []
        #if DEBUG
        found += (try? loose.take(from: testFolder)) ?? []
        #endif
        for folder in LockedCameraCaptureManager.shared.sessionContentURLs {
            // On a failure the folder stays, for the next time the app opens...
            guard let photos = try? loose.take(from: LoosePhotos(in: folder)) else { continue }
            found += photos
            try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: folder)
        }
        return found
    }
}
