import XCTest
import notify

/// The two modes side by side: switching between them, and the play mode's audio through the
/// breaks the simulator can produce.
@MainActor
final class PlayModeUITests: XCTestCase {
    private var app: XCUIApplication!
    /// What the play screen says when its audio is up and its loop is empty and stopped.
    private static let idle = "Tap a pad to start a loop"
    private static let playing = "Playing. Tap the pads to add to the loop"

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-mutePlayback", "1", "-demoInput", "1", "-demoBars", "4", "-inMemoryStore", "1"]
    }

    /// A loop recorded in Listen is still there, and playing, after a visit to Play.
    func testALoopIsKeptWhileThePlayModeHasTheScreen() throws {
        launch(in: "listen")
        recordLoop()

        choose("Play")
        expect(element("play-prompt"), toRead: Self.idle)
        XCTAssertFalse(app.buttons["loop-button"].exists)

        choose("Listen")
        expect(element("tempo"), toRead: "120 BPM")
        expect(element("prompt"), toRead: "Looping. Tap to clear")
        expectThePlayheadToMove()
    }

    /// Starting in Play, Listen has never run; it starts when first shown and records.
    func testListenStartsAfterTheAppOpenedInPlay() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)

        choose("Listen")
        recordLoop()
        expect(element("tempo"), toRead: "120 BPM")
        expectThePlayheadToMove()

        // And back and forth once more: each mode takes the audio session back.
        choose("Play")
        expect(element("play-prompt"), toRead: Self.idle)
        choose("Listen")
        expectThePlayheadToMove()
    }

    func testThePlayModeSurvivesTheBackground() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        expect(element("play-prompt"), toRead: Self.idle)
    }

    func testThePlayModeSurvivesAMediaServicesReset() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        notify_post("app.loop.Loop.resetMediaServices")
        sleep(1)
        expect(element("play-prompt"), toRead: Self.idle)
    }

    /// An interruption that ends without the system saying to resume pauses Play until asked.
    func testAnInterruptionWithoutResumePausesThePlayMode() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        notify_post("app.loop.Loop.interruptionBegan")
        notify_post("app.loop.Loop.interruptionEnded")
        expect(element("play-prompt"), toRead: "Paused. Tap to resume")
        XCTAssertEqual(app.buttons["play-transport"].label, "Resume")
        app.buttons["play-transport"].tap()
        expect(element("play-prompt"), toRead: Self.idle)
    }

    /// The mode on screen at the last switch is the mode the app opens in.
    func testTheModeIsRemembered() throws {
        // No `-mode` argument here: an argument would win over what the app saved.
        app.launch()
        XCTAssertTrue(app.segmentedControls["mode-picker"].waitForExistence(timeout: 15))
        choose("Play")
        expect(element("play-prompt"), toRead: Self.idle)
        app.terminate()
        app.launch()
        expect(element("play-prompt"), toRead: Self.idle)
        // Leave Listen saved, as the app ships.
        choose("Listen")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
    }

    /// The first tap on a pad starts the loop with that hit in it; later taps add to it.
    func testATapOnAPadStartsTheLoop() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        XCTAssertEqual(app.buttons["play-transport"].label, "Play")
        XCTAssertEqual(pad(0).label, "Kick")
        XCTAssertEqual(pad(0).value as? String, "No hits")

        pad(0).tap()
        expect(element("play-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertEqual(app.buttons["play-transport"].label, "Stop")
        expectTheLoopToMove()

        // Another pad is another hit, wherever in the bar the tap lands.
        pad(1).tap()
        XCTAssertEqual(pad(1).label, "Snare")
        XCTAssertEqual(pad(1).value as? String, "1 hit")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertTrue((app.buttons["play-transport"].value as? String ?? "").hasSuffix("2 hits"))
    }

    func testStoppingAndStartingKeepsThePattern() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        pad(2).tap()
        expect(element("play-prompt"), toRead: Self.playing)

        app.buttons["play-transport"].tap()
        expect(element("play-prompt"), toRead: "Stopped. Tap a pad or play to go on")
        XCTAssertEqual(app.buttons["play-transport"].label, "Play")
        XCTAssertEqual(app.buttons["play-transport"].value as? String, "1 hit")
        XCTAssertEqual(pad(2).value as? String, "1 hit")

        app.buttons["play-transport"].tap()
        expect(element("play-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(2).value as? String, "1 hit")
        expectTheLoopToMove()
    }

    /// The transport alone starts an empty loop going round.
    func testTheTransportStartsAnEmptyLoop() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        app.buttons["play-transport"].tap()
        expect(element("play-prompt"), toRead: Self.playing)
        expectTheLoopToMove()
        XCTAssertTrue((app.buttons["play-transport"].value as? String ?? "").hasSuffix("empty loop"))
    }

    /// A playing loop goes on, with its hits, after the background, a media services reset and
    /// a visit to Listen.
    func testAPlayingLoopComesBackAfterBreaks() throws {
        launch(in: "play")
        expect(element("play-prompt"), toRead: Self.idle)
        pad(0).tap()
        expectTheLoopToMove()

        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        expect(element("play-prompt"), toRead: Self.playing)
        expectTheLoopToMove()

        notify_post("app.loop.Loop.resetMediaServices")
        sleep(1)
        expectTheLoopToMove()

        choose("Listen")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        choose("Play")
        expect(element("play-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        expectTheLoopToMove()
    }

    private func pad(_ index: Int) -> XCUIElement {
        element("pad-\(index)")
    }

    /// The transport's value names the beat being heard: within four seconds it names two.
    private func expectTheLoopToMove(file: StaticString = #filePath, line: UInt = #line) {
        let transport = app.buttons["play-transport"]
        var heard = Set<String>()
        for _ in 0..<16 where heard.count < 2 {
            if let value = transport.value as? String, value.hasPrefix("Beat") {
                heard.insert(String(value.prefix { $0 != "," }))
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertGreaterThanOrEqual(heard.count, 2, "heard \(heard.sorted())", file: file, line: line)
    }

    private func launch(in mode: String) {
        app.launchArguments += ["-mode", mode]
        app.launch()
        XCTAssertTrue(app.segmentedControls["mode-picker"].waitForExistence(timeout: 15))
    }

    private func choose(_ mode: String) {
        app.segmentedControls["mode-picker"].buttons[mode].tap()
    }

    private func recordLoop() {
        let button = app.buttons["loop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        expect(element("prompt"), toRead: "Tap on the first beat to start a loop")
        tapLoopButton()
        sleep(1)
        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "no analysis appeared")
    }

    private func tapLoopButton() {
        app.buttons["loop-button"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func expectThePlayheadToMove(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["loop-button"]
        var heard = Set<String>()
        for _ in 0..<12 where heard.count < 2 {
            if let value = button.value as? String, !value.isEmpty { heard.insert(value) }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(heard.count, 2, "heard \(heard.sorted())", file: file, line: line)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func expect(_ element: XCUIElement, toRead text: String, file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "label == %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: matches, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: 10)
        XCTAssertEqual(result, .completed, "expected \"\(text)\", found \"\(element.label)\"", file: file, line: line)
    }
}
