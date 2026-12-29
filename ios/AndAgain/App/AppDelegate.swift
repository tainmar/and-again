import AndAgainKit
import Sentry
import UIKit
import UserNotifications

/// Push plumbing SwiftUI doesn't expose: device token registration, background (silent) pushes,
/// and showing alerts while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    weak var model: AppModel? {
        didSet { openTappedReminder() }
    }
    /// A tap can start the app, before there is a model to tell.
    private var tappedReminder: UUID?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        startCrashReporting()
        Theme.applyToBars()
        UNUserNotificationCenter.current().delegate = self
        // Silent pushes need no permission prompt, so register even before reminders are allowed...
        application.registerForRemoteNotifications()
        return true
    }

    /// Crashes and hangs only: no screenshots, no view hierarchy, no PII. Photos never leave in a
    /// report. Off unless the build carries a DSN.
    private func startCrashReporting() {
        guard let dsn = Config.sentryDSN else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            options.sendDefaultPii = false
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            options.tracesSampleRate = 0.1
            #if DEBUG
            options.environment = "development"
            #else
            options.environment = "production"
            #endif
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await model?.didRegisterForPush(deviceToken: deviceToken) }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        guard let event = PushEvent(userInfo: userInfo) else { return .noData }
        await model?.handle(event)
        return .newData
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    /// A reminder opens the camera, not a screen with a camera button.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        tappedReminder = NotificationScheduler.track(of: response.notification)
        openTappedReminder()
    }

    private func openTappedReminder() {
        guard let model, let track = tappedReminder else { return }
        tappedReminder = nil
        model.openCamera(for: track)
    }
}
