import AndAgainKit
import AppIntents

/// What the button on the Lock Screen, in Control Center and on the Action button does. iOS decides what opens:
/// the camera in `LockedCamera` while the phone is locked, the app otherwise, and only there does this run.
/// The type has to be part of all three: app, widgets and locked camera.
@available(iOS 18, *)
struct TakePhotoIntent: CameraCaptureIntent {
    /// All that the locked camera gets to know. iOS allows 4 KB.
    typealias AppContext = [CameraTrack]
    static let contextSize = 3000

    static let title: LocalizedStringResource = "Take a photo"
    static let description = IntentDescription("Opens the & again camera, also while the iPhone is locked.")

    /// Set by the app.
    @MainActor static var openCamera: () -> Void = {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Self.openCamera()
        return .result()
    }
}
