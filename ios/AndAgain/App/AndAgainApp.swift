import AndAgainKit
import SwiftUI

@main
struct AndAgainApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isSignedIn {
                    HomeView()
                } else {
                    OnboardingView(milestones: model.milestones)
                }
            }
            .font(.text)
            .environment(model)
            .onAppear { delegate.model = model }
            // Universal Links (https://and-again.procrastination.land/join/...) and and-again://join/...
            .onOpenURL { url in
                if let code = InviteCode(url: url) { model.pendingInvite = code }
            }
            .onChange(of: model.lastError) { _, message in
                guard let message else { return }
                model.lastError = nil
                Task { await ErrorAlert.show(message) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.checkReminderPermission() }
            Task { await model.sync() }
        }
    }
}
