import XCTest
import notify

/// Drives the app the way a player does, with the demo input standing in for the microphone:
/// record a loop, read what the app says about it, change the reading, clear it.
@MainActor
final class AnalyzeModeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Silent, so the Mac running the tests stays quiet; the loop still plays and moves.
        // And in Analyze, whatever mode an earlier run left saved.
        app.launchArguments = ["-mutePlayback", "1", "-mode", "analyze"]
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

    /// Double time stops at the most beats the analysis is asked for: the button greys out rather
    /// than doing nothing.
    func testDoubleTimeGreysOutAtItsLimit() throws {
        recordDemoLoop()
        let double = app.buttons["double-time"]
        for tempo in ["240 BPM", "480 BPM", "960 BPM"] {
            XCTAssertTrue(double.waitForEnabled(true), "Double time disabled before \(tempo)")
            double.tap()
            expect(element("tempo"), toRead: tempo)
        }
        XCTAssertTrue(app.buttons["half-time"].waitForEnabled(true))
        XCTAssertFalse(double.isEnabled, "Double time still enabled at 128 beats")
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

    /// A saved loop comes back read as it was left: the tempo reading and the key the player set.
    func testASavedLoopKeepsItsCorrections() throws {
        recordDemoLoop()
        let key = app.buttons["key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        key.tap()
        app.buttons["key-use-rival"].tap()
        expect(element("key"), toRead: "A minor")
        app.buttons["half-time"].tap()
        expect(element("tempo"), toRead: "60 BPM")

        let save = app.buttons["save-loop"]
        save.tap()
        expect(save, toRead: "Saved")
        XCTAssertFalse(save.isEnabled)

        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForNonExistence(timeout: 5))

        app.buttons["loops-button"].tap()
        let row = element("loop-row-0")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("A minor"), row.label)
        row.tap()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "the saved loop was not read")
        expect(element("tempo"), toRead: "60 BPM")
        expect(element("key"), toRead: "A minor")
        expect(app.buttons["save-loop"], toRead: "Saved")
        expectThePlayheadToMove()
    }

    /// The ring stops drawing under the Loops sheet and picks up again when it closes.
    func testThePlayheadMovesAgainAfterTheLoopsSheet() throws {
        recordDemoLoop()
        app.buttons["loops-button"].tap()
        let done = app.buttons["loops-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        sleep(2)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        expectThePlayheadToMove()
    }

    /// A saved loop takes a name from a swipe in the list, and an empty name gives it back its key.
    func testRenamingASavedLoop() throws {
        recordDemoLoop()
        let save = app.buttons["save-loop"]
        save.tap()
        expect(save, toRead: "Saved")
        app.buttons["loops-button"].tap()
        let row = element("loop-row-0")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let keyName = element("loop-title").label

        rename(row, index: 0, to: "  Verse riff ")
        XCTAssertTrue(element("loop-title").waitForExistence(timeout: 5))
        expect(element("loop-title"), toRead: "Verse riff")
        XCTAssertTrue(row.label.contains(keyName), "a named row keeps its key: \(row.label)")

        rename(row, index: 0, to: "")
        expect(element("loop-title"), toRead: keyName)
    }

    /// Swipe a row of Loops to the right, tap Rename, replace the name and confirm.
    private func rename(_ row: XCUIElement, index: Int, to name: String) {
        row.swipeRight()
        let rename = app.buttons["rename-loop-\(index)"]
        XCTAssertTrue(rename.waitForExistence(timeout: 3))
        rename.tap()
        // A SwiftUI alert does not pass identifiers to its field and buttons: find them in it.
        let alert = app.alerts["Rename loop"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        let field = alert.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        // Clear whatever is there, then type the new name.
        if let current = field.value as? String, !current.isEmpty, current != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        if !name.isEmpty { field.typeText(name) }
        alert.buttons["Rename"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 3))
    }

    /// A saved loop can be shared, playing or from the list: the share button opens the system's
    /// share sheet, and nothing is sent until the player picks where.
    func testSharingASavedLoop() throws {
        recordDemoLoop()
        XCTAssertFalse(element("share-loop").exists, "an unsaved loop has no share button")
        app.buttons["save-loop"].tap()
        let share = element("share-loop")
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        expectShareSheet()

        let button = app.buttons["loop-button"]
        expect(button, toRead: "Clear loop")
        tapLoopButton()
        expect(button, toRead: "Start loop")
        app.buttons["loops-button"].tap()
        let rowShare = element("share-loop-0")
        XCTAssertTrue(rowShare.waitForExistence(timeout: 5))
        rowShare.tap()
        expectShareSheet()
    }

    private func expectShareSheet(file: StaticString = #filePath, line: UInt = #line) {
        let sheet = app.otherElements["ActivityListView"]
        if !sheet.waitForExistence(timeout: 10) {
            print(app.debugDescription)
            XCTFail("no share sheet", file: file, line: line)
            return
        }
        // Close it without sending anything.
        // Swipe the sheet itself: a swipe on the app starts at the screen's centre, on the loop
        // button, and clears the loop.
        let close = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["Cancel"]
        if close.exists { close.tap() } else { sheet.swipeDown(velocity: .fast) }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), file: file, line: line)
    }

    /// Any key can be chosen from the menu.
    /// Three bars of 4 read as three bars at the tempo played, not four bars of 3.
    func testAThreeBarLoop() throws {
        recordDemoLoop(bars: 3)
        expect(element("tempo"), toRead: "120 BPM")
        for (index, name) in ["C", "G", "Am"].enumerated() {
            XCTAssertTrue(element("chord-\(index)").label.hasPrefix(name), element("chord-\(index)").label)
        }
        XCTAssertFalse(element("chord-3").exists)

        element("tempo-menu").tap()
        XCTAssertTrue(app.buttons["120 BPM · 3 bars of 4"].waitForExistence(timeout: 3))
    }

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
        app.buttons["90 BPM · 3 bars of 4"].tap()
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
        expectThePlayheadToMove()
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

    /// After a media services reset (the system's audio server restarting) the loop plays on a
    /// new engine, and the next loop records and plays on it too.
    func testALoopSurvivesAMediaServicesReset() throws {
        recordDemoLoop()
        resetMediaServices()

        expect(element("tempo"), toRead: "120 BPM")
        expectThePlayheadToMove()

        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForNonExistence(timeout: 5))
        tapLoopButton()
        sleep(1)
        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "no analysis after the reset")
        expectThePlayheadToMove()
    }

    /// A media services reset drops a recording, as any break does.
    func testAMediaServicesResetDiscardsARecording() throws {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "4"]
        app.launch()
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        tapLoopButton()
        XCTAssertTrue(app.buttons["Close loop"].waitForExistence(timeout: 5))

        resetMediaServices()

        expect(element("prompt"), toRead: "Recording was interrupted. Tap to start again.")
    }

    /// An interruption that ends without the system saying to resume (another app took the audio)
    /// leaves the loop paused; a tap brings it back.
    func testAnInterruptionWithoutResumeWaitsForATap() throws {
        recordDemoLoop()
        notify_post("app.loop.Loop.interruptionBegan")
        notify_post("app.loop.Loop.interruptionEnded")

        expect(element("prompt"), toRead: "Paused. Tap to resume")
        XCTAssertEqual(app.buttons["loop-button"].label, "Resume")
        expectThePlayheadToStay()

        tapLoopButton()
        expect(element("prompt"), toRead: "Looping. Tap to clear")
        XCTAssertTrue(element("tempo").exists, "the loop's analysis should stay")
        expectThePlayheadToMove()
    }

    /// When the system says to resume, the loop comes back by itself.
    func testAnInterruptionWithResumePlaysOn() throws {
        recordDemoLoop()
        notify_post("app.loop.Loop.interruptionBegan")
        notify_post("app.loop.Loop.interruptionEndedResume")

        sleep(1)
        XCTAssertEqual(element("prompt").label, "Looping. Tap to clear")
        expectThePlayheadToMove()
    }

    /// A recording an interruption broke is cleared by the tap that resumes.
    func testResumingAfterABrokenRecordingStartsAfresh() throws {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "4", "-inMemoryStore", "1"]
        app.launch()
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        tapLoopButton()
        XCTAssertTrue(app.buttons["Close loop"].waitForExistence(timeout: 5))
        notify_post("app.loop.Loop.interruptionBegan")
        notify_post("app.loop.Loop.interruptionEnded")

        expect(element("prompt"), toRead: "Paused. Tap to resume")
        tapLoopButton()
        expect(element("prompt"), toRead: "Tap on the first beat to start a loop")
        XCTAssertEqual(app.buttons["loop-button"].label, "Start loop")
    }

    /// With the microphone refused, a tap asks again instead of starting a loop that cannot record,
    /// and the screen offers Settings.
    func testARefusedMicrophoneOffersSettings() throws {
        app.resetAuthorizationStatus(for: .microphone)
        app.launchArguments += ["-demoInput", "0", "-inMemoryStore", "1"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let refuse = springboard.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        XCTAssertTrue(refuse.waitForExistence(timeout: 15), "no microphone alert")
        refuse.tap()

        let denied = "Loop needs the microphone. Allow it in Settings, then come back."
        expect(element("prompt"), toRead: denied)
        XCTAssertTrue(app.buttons["open-settings"].exists)

        tapLoopButton()
        sleep(2)
        XCTAssertEqual(element("prompt").label, denied)
        XCTAssertEqual(app.buttons["loop-button"].label, "Start loop")

        app.buttons["open-settings"].tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10), "Settings did not open")
    }

    /// Setting the borrowed F minor to F major puts it back in the key: its card goes, and the
    /// detected chord can be had back.
    func testCorrectingABorrowedChord() throws {
        recordDemoLoop(arguments: ["-demoProgression", "borrowed"])
        element("chord-2").tap()
        expect(element("explanation-title"), toRead: "iv borrowed from C minor")

        app.buttons["quality-maj"].tap()
        expect(element("explanation-title"), toRead: "F belongs to C major.")
        XCTAssertFalse(element("card-title").exists)
        XCTAssertEqual(element("chord-note").label, "Set by you")

        app.buttons["chord-reset"].tap()
        expect(element("explanation-title"), toRead: "iv borrowed from C minor")
        XCTAssertTrue(element("card-title").waitForExistence(timeout: 3))
    }

    /// Roots out of the key read as their numerals spell them: Eb, Ab and Bb in C major, and F#.
    /// A borrowed Ab set by the player reads the same on the chord.
    func testRootsOutOfTheKeyAreSpelledByTheirNumeral() throws {
        recordDemoLoop()
        element("chord-3").tap()
        XCTAssertTrue(element("chord-sheet").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["root-3"].label, "Eb")
        XCTAssertEqual(app.buttons["root-6"].label, "F#")
        XCTAssertEqual(app.buttons["root-8"].label, "Ab")
        XCTAssertEqual(app.buttons["root-10"].label, "Bb")
        app.buttons["chord-sheet-done"].tap()
        XCTAssertTrue(element("chord-sheet").waitForNonExistence(timeout: 5))

        setChord(3, root: 8, quality: "maj")
        XCTAssertTrue(element("chord-3").label.hasPrefix("Ab,"), element("chord-3").label)
    }

    /// Two chords set to D and Em point to G major, which the panel then offers.
    func testCorrectedChordsSuggestAKey() throws {
        recordDemoLoop()
        setChord(2, root: 2, quality: "maj")
        setChord(3, root: 4, quality: "min")
        XCTAssertTrue(element("chord-2").label.hasPrefix("D,"), element("chord-2").label)
        XCTAssertTrue(element("chord-3").label.hasPrefix("Em,"), element("chord-3").label)

        let suggestion = app.buttons["key-suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        suggestion.tap()
        expect(element("key"), toRead: "G major")
        XCTAssertFalse(suggestion.waitForExistence(timeout: 1))
    }

    /// Open the chord at `index`, pick a root, then a quality, and close the sheet.
    private func setChord(_ index: Int, root: Int, quality: String) {
        element("chord-\(index)").tap()
        let sheet = element("chord-sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.buttons["root-\(root)"].tap()
        let qualityButton = app.buttons["quality-\(quality)"]
        XCTAssertTrue(qualityButton.waitForExistence(timeout: 3))
        qualityButton.tap()
        XCTAssertTrue(element("chord-note").waitForExistence(timeout: 5))
        // Not a swipe: the sheet has been scrolled to reach the picker, so a swipe scrolls back.
        app.buttons["chord-sheet-done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    /// Launch with the demo input and record a loop of exactly `bars` bars (`-demoBars` fixes the
    /// length, so the time between the two taps does not matter).
    private func recordDemoLoop(bars: Int = 4, arguments: [String] = []) {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "\(bars)", "-inMemoryStore", "1"] + arguments
        app.launch()
        let button = app.buttons["loop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        tapLoopButton()
        sleep(1)
        tapLoopButton()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "no analysis appeared")
    }

    /// Make the app believe the media services were reset (see `DebugHooks` in the app).
    private func resetMediaServices() {
        notify_post("app.loop.Loop.resetMediaServices")
    }

    /// The loop button's value names the chord under the playhead: within six seconds it names
    /// at least two.
    private func expectThePlayheadToMove(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["loop-button"]
        var heard = Set<String>()
        for _ in 0..<12 where heard.count < 2 {
            if let value = button.value as? String, !value.isEmpty { heard.insert(value) }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(heard.count, 2, "heard \(heard.sorted())", file: file, line: line)
    }

    /// The loop button's value (the chord under the playhead) does not change for three seconds,
    /// longer than any chord of the demo loop lasts.
    private func expectThePlayheadToStay(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["loop-button"]
        var heard = Set<String>()
        for _ in 0..<6 {
            heard.insert(button.value as? String ?? "")
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(heard.count, 1, "heard \(heard.sorted())", file: file, line: line)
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

private extension XCUIElement {
    /// Wait until the element's enabled state is `enabled`; the panel is disabled while an
    /// analysis runs.
    func waitForEnabled(_ enabled: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
