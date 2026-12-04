import XCTest

/// Drives the app the way a player does, with the demo input standing in for the microphone:
/// record a loop, read what the app says about it, change the reading, clear it.
@MainActor
final class LoopFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testRecordALoopReadItAndClearIt() throws {
        recordDemoLoop()

        expect(element("tempo"), toRead: "120 BPM")
        XCTAssertEqual(element("key").label, "C major")
        for (index, name) in ["C", "G", "Am", "F"].enumerated() {
            XCTAssertTrue(element("chord-\(index)").label.hasPrefix(name), element("chord-\(index)").label)
        }

        app.buttons["half-time"].tap()
        expect(element("tempo"), toRead: "60 BPM")
        app.buttons["double-time"].tap()
        expect(element("tempo"), toRead: "120 BPM")

        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["loop-button"].label, "Start loop")
    }

    /// The loop button's value names the chord under the playhead, so it changes as the loop plays.
    func testThePlayheadMovesThroughTheChords() throws {
        recordDemoLoop()
        let button = app.buttons["loop-button"]
        var heard = Set<String>()
        for _ in 0..<18 {
            if let value = button.value as? String, !value.isEmpty { heard.insert(value) }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(heard.intersection(["C", "G", "Am", "F"]).count, 3, "heard \(heard.sorted())")
    }

    /// Four bars cannot settle the key: it is marked as a guess, and a tap on it shows the key
    /// that fits almost as well.
    func testTheKeyIsOfferedAsAGuess() throws {
        recordDemoLoop()
        let key = app.buttons["key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertEqual(key.label, "C major")
        XCTAssertTrue(element("key-note").exists)
        XCTAssertFalse(element("key-rival").exists)

        key.tap()
        XCTAssertTrue(element("key-rival").waitForExistence(timeout: 3))
        XCTAssertTrue(element("key-rival").label.contains("A minor"), element("key-rival").label)

        key.tap()
        XCTAssertTrue(element("key-rival").waitForNonExistence(timeout: 3))
    }

    /// The rival key can be taken in one tap; it holds at another tempo, and the detected key can
    /// be had back.
    func testChoosingTheRivalKey() throws {
        recordDemoLoop()
        let key = app.buttons["key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))

        key.tap()
        app.buttons["key-use-rival"].tap()
        expect(element("key"), toRead: "A minor")
        XCTAssertTrue(element("chord-2").label.hasSuffix(", i"), element("chord-2").label)
        XCTAssertEqual(element("key-note").label, "Set by you")

        app.buttons["half-time"].tap()
        expect(element("tempo"), toRead: "60 BPM")
        XCTAssertEqual(element("key").label, "A minor")

        key.tap()
        app.buttons["key-reset"].tap()
        expect(element("key"), toRead: "C major")
    }

    /// Any key can be chosen from the menu.
    func testChoosingAnyKey() throws {
        recordDemoLoop()
        let key = app.buttons["key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        key.tap()
        element("key-menu").tap()
        let g = app.buttons["G major"]
        XCTAssertTrue(g.waitForExistence(timeout: 3))
        g.tap()
        expect(element("key"), toRead: "G major")
        XCTAssertTrue(element("chord-0").label.hasSuffix(", IV"), element("chord-0").label)
    }

    /// The tempo opens a menu of the loop's other readings; choosing one reads the loop that way.
    func testChoosingATempoReading() throws {
        recordDemoLoop()
        let menu = element("tempo-menu")
        XCTAssertTrue(menu.waitForExistence(timeout: 5))

        menu.tap()
        let sixty = app.buttons["60 BPM · 2 bars of 4"]
        XCTAssertTrue(sixty.waitForExistence(timeout: 3))
        sixty.tap()
        expect(element("tempo"), toRead: "60 BPM")

        menu.tap()
        app.buttons["90 BPM · 4 bars of 3"].tap()
        expect(element("tempo"), toRead: "90 BPM")
    }

    /// A chord from outside the key opens a teaching card; a chord in the key has none.
    func testABorrowedChordHasATeachingCard() throws {
        recordDemoLoop(arguments: ["-demoProgression", "borrowed"])
        let borrowed = element("chord-2")
        XCTAssertTrue(borrowed.waitForExistence(timeout: 5))
        borrowed.tap()
        expect(element("explanation-title"), toRead: "iv borrowed from C minor")
        expect(element("card-title"), toRead: "Borrowing a chord from the parallel key")

        let sheet = element("chord-sheet")
        sheet.swipeDown(velocity: .fast)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))

        element("chord-0").tap()
        XCTAssertTrue(element("explanation-title").waitForExistence(timeout: 5))
        XCTAssertFalse(element("card-title").exists)
    }

    /// A loop playing when the app goes to the background stops there and plays again, from its
    /// start, when the app comes back.
    func testALoopSurvivesTheBackground() throws {
        recordDemoLoop()
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()

        expect(element("tempo"), toRead: "120 BPM")
        let button = app.buttons["loop-button"]
        var heard = Set<String>()
        for _ in 0..<12 where heard.count < 2 {
            if let value = button.value as? String, !value.isEmpty { heard.insert(value) }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(heard.count, 2, "heard \(heard.sorted())")
    }

    /// A recording cannot carry on across a break: it is dropped with a message.
    func testTheBackgroundDiscardsARecording() throws {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "4"]
        app.launch()
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        tapLoopButton()
        XCTAssertTrue(app.buttons["Close loop"].waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()

        expect(element("prompt"), toRead: "Recording was interrupted. Tap to start again.")
        tapLoopButton()
        XCTAssertEqual(app.buttons["loop-button"].label, "Start loop")
    }

    /// Launch with the demo input and record a loop of exactly `bars` bars (`-demoBars` fixes the
    /// length, so the time between the two taps does not matter).
    private func recordDemoLoop(bars: Int = 4, arguments: [String] = []) {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "\(bars)"] + arguments
        app.launch()
        let button = app.buttons["loop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        tapLoopButton()
        sleep(1)
        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "no analysis appeared")
    }

    /// Tap the middle of the loop button, where a player taps. `tap()` on the element picks its
    /// own point, and with the ring inside the button that point can miss.
    private func tapLoopButton() {
        app.buttons["loop-button"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func expect(_ element: XCUIElement, toRead text: String, file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "label == %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: matches, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: 5)
        XCTAssertEqual(result, .completed, "expected \"\(text)\", found \"\(element.label)\"", file: file, line: line)
    }
}
