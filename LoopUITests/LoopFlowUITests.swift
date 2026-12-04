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

        app.buttons["loop-button"].tap()
        XCTAssertTrue(element("tempo").waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["loop-button"].label, "Start loop")
    }

    /// Launch with the demo input and record a loop of exactly `bars` bars (`-demoBars` fixes the
    /// length, so the time between the two taps does not matter).
    private func recordDemoLoop(bars: Int = 4, arguments: [String] = []) {
        app.launchArguments += ["-demoInput", "1", "-demoBars", "\(bars)"] + arguments
        app.launch()
        let button = app.buttons["loop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        sleep(1)
        button.tap()
        XCTAssertTrue(element("tempo").waitForExistence(timeout: 10), "no analysis appeared")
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
