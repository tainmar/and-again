import UIKit
import XCTest

/// Walks through the app against `fake-server.py` and keeps a picture of every screen. Light or dark is up to
/// the simulator: xcodebuild ignores `XCUIDevice.appearance`.
/// They run in alphabetical order. An account comes first, to see what someone gets who updates the app.
final class ScreensTests: XCTestCase {
    private let app = XCUIApplication()
    /// What the last picture showed, without the clock.
    private var shown: Data?

    override func setUp() {
        continueAfterFailure = false
    }

    /// Introduction, first photo, reminders, sign-in. The photo is taken before there is an account, and
    /// must be there once there is one.
    func testFirstRun() {
        app.launchArguments = ["-fresh"]
        app.launch()

        XCTAssert(title("one photo").waitForExistence(timeout: 20))
        keep("01 take")
        app.buttons["Next"].firstMatch.tap()
        XCTAssert(app.buttons["Skip to the camera"].waitForExistence(timeout: 5))
        keep("02 line up")
        app.buttons["Next"].firstMatch.tap()
        XCTAssert(app.buttons["Take the first photo"].waitForExistence(timeout: 5))
        keep("03 play")

        app.buttons["Take the first photo"].tap()
        waitForCamera()
        keep("04 camera")
        app.buttons["Take photo"].tap()
        XCTAssert(app.buttons["Use photo"].waitForExistence(timeout: 10))
        keep("05 first photo")
        app.buttons["Use photo"].tap()

        XCTAssert(app.buttons["Allow reminders"].waitForExistence(timeout: 20))
        keep("06 reminders")
        app.buttons["Allow reminders"].tap()
        XCTAssert(allow { self.title("day one").exists })
        keep("07 sign in")

        // Closed before signing in: nothing is lost, and nothing is asked twice...
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssert(title("day one").waitForExistence(timeout: 20))

        // Sign in with Apple needs a person...
        app.terminate()
        signIn(as: "new-\(UUID())")
        XCTAssert(app.buttons["Take another"].waitForExistence(timeout: 20), "today's photo is lost, or asked for again")
        XCTAssert(app.descendants(matching: .any)["1 photo"].exists)
        keep("08 home on day one")
    }

    /// "Later" to the camera still leads to an app that opens on the camera button.
    func testFirstRunWithoutPhoto() {
        app.launchArguments = ["-fresh"]
        app.launch()
        app.buttons["Next"].firstMatch.tap()
        XCTAssert(app.buttons["Skip to the camera"].waitForExistence(timeout: 5))
        app.buttons["Skip to the camera"].tap()
        waitForCamera()
        keep("30 camera, before later")
        app.buttons["Later"].tap()
        XCTAssert(app.buttons["Allow reminders"].waitForExistence(timeout: 20))
        keep("31 reminders, after later")
        app.buttons["Allow reminders"].tap()
        XCTAssert(allow { self.title("make it").exists })
        keep("32 sign in, without a photo")

        app.terminate()
        app.launchArguments = []
        signIn(as: "new-\(UUID())")
        XCTAssert(app.buttons["Take today’s photo"].waitForExistence(timeout: 20))
        keep("33 home, without a photo")
    }

    func testAccountWithOneTrack() {
        signIn(as: "one")
        XCTAssert(app.buttons["Take today’s photo"].waitForExistence(timeout: 20))
        keep("10 home")
        app.swipeUp()
        keep("12 home, further down")
        app.swipeDown()
        app.buttons["Play"].firstMatch.tap()
        XCTAssert(app.buttons["Make a video"].waitForExistence(timeout: 10))
        keep("13 player")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Take today’s photo"].tap()
        waitForCamera()
        keep("14 camera with the last photo")
        app.buttons["Close"].tap()

        open("Customize")
        XCTAssert(app.buttons["Random time"].waitForExistence(timeout: 10))
        keep("15 customize")
        app.buttons["Cancel"].tap()
        open("Settings")
        XCTAssert(app.buttons["Sign out"].waitForExistence(timeout: 10))
        keep("16 settings")
    }

    func testAccountWithSeveralTracks() {
        signIn(as: "several")
        XCTAssert(app.staticTexts["Luna"].waitForExistence(timeout: 20))
        keep("20 tracks")
        app.staticTexts["Luna"].tap()
        XCTAssert(app.buttons["Take another"].waitForExistence(timeout: 10))
        keep("22 track")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Add"].tap()
        app.buttons["New track"].tap()
        XCTAssert(app.textFields["Name"].waitForExistence(timeout: 10))
        keep("23 new track")
    }

    private func signIn(as account: String) {
        app.launchEnvironment["AND_AGAIN_TOKEN"] = account
        app.launch()
        // Whoever never went through the first run gets the explanation here, once...
        if app.buttons["Allow reminders"].waitForExistence(timeout: 6) {
            keep("09 reminders, for someone who already has an account")
            app.buttons["Allow reminders"].tap()
            XCTAssert(allow { !self.app.buttons["Allow reminders"].exists })
        }
    }

    /// Big type is shown in lowercase, and read out that way too.
    private func title(_ start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", start)).firstMatch
    }

    private func open(_ item: String) {
        XCTAssert(app.buttons["More"].waitForExistence(timeout: 10))
        app.buttons["More"].firstMatch.tap()
        XCTAssert(app.buttons[item].waitForExistence(timeout: 5))
        app.buttons[item].tap()
    }

    private func waitForCamera() {
        let shutter = app.buttons["Take photo"]
        XCTAssert(allow { shutter.exists && shutter.isEnabled }, "no camera")
    }

    /// iOS asks once per simulator, and on a busy machine it asks late. So this says yes whenever the question
    /// comes, until the app has moved on. False if it never does.
    private func allow(until isDone: () -> Bool) -> Bool {
        let button = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        let start = Date()
        while !isDone() {
            guard Date().timeIntervalSince(start) < 60 else { return false }
            if button.waitForExistence(timeout: 1) { button.tap() }
        }
        return true
    }

    /// An element that exists isn't always on screen yet: what is drawn can lag seconds behind on a busy
    /// machine. So this waits for a picture that differs from the last one. If none comes, the app is stuck
    /// on the old screen, whatever its elements say.
    private func keep(_ name: String) {
        let start = Date()
        while content(of: XCUIScreen.main.screenshot()) == shown, Date().timeIntervalSince(start) < 30 {
            Thread.sleep(forTimeInterval: 0.5)
        }
        print("Screen \(name): \(Date().ISO8601Format()), new after \(Date().timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))) s")
        Thread.sleep(forTimeInterval: 2) // Animations and pictures.

        let screenshot = XCUIScreen.main.screenshot()
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let new = content(of: screenshot)
        XCTAssert(new != shown, "still shows the screen before \(name)")
        shown = new
    }

    private func content(of screenshot: XCUIScreenshot) -> Data? {
        guard let image = screenshot.image.cgImage else { return nil }
        let statusBar = image.height / 14
        return image.cropping(to: CGRect(x: 0, y: statusBar, width: image.width, height: image.height - statusBar))
            .flatMap { UIImage(cgImage: $0).pngData() }
    }
}
