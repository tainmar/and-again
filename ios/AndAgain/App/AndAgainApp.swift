import AndAgainKit
import SwiftUI

@main
struct AndAgainApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    @ViewBuilder
    private var content: some View {
        if model.isSignedIn {
            HomeView()
        } else {
            OnboardingView(milestones: model.milestones)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if #available(iOS 18, *), ProcessInfo.processInfo.arguments.contains("-locked-camera") {
                    LockedCaptureView(photos: LockScreenPhotos.testFolder)
                } else {
                    content
                }
                #else
                content
                #endif
            }
            .font(.text)
            .environment(model)
            .onAppear { delegate.model = model }
            // Universal Links (https://and-again.procrastination.land/join/...) and and-again://join/...
            .onOpenURL { url in
                // The widget for iOS 17, see `TakePhotoWidget`.
                if url.scheme == "and-again" && url.host() == "camera" {
                    model.openSuggestedCamera()
                } else if let code = InviteCode(url: url) {
                    model.pendingInvite = code
                }
            }
            .onChange(of: model.cameraTracks, initial: true) { model.offerCameras() }
            .task { await LockScreenPhotos.watch { await model.collectLockScreenPhotos() } }
            .onChange(of: model.lastError) { _, message in
                guard let message else { return }
                model.lastError = nil
                Task { await ErrorAlert.show(message) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.checkReminderPermission() }
            Task {
                // Before the sync, which then has them...
                await model.collectLockScreenPhotos()
                await model.sync()
            }
        }
    }
}
