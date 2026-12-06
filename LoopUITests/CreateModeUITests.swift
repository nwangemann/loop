import XCTest
import notify

/// The two modes side by side: switching between them, and Create mode's audio through the
/// breaks the simulator can produce.
@MainActor
final class CreateModeUITests: XCTestCase {
    private var app: XCUIApplication!
    /// What the play screen says when its audio is up and its loop is empty and stopped.
    private static let idle = "Tap a pad to start a loop"
    private static let playing = "Playing. Tap the pads to add to the loop"

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-mutePlayback", "1", "-demoInput", "1", "-demoBars", "4", "-inMemoryStore", "1"]
    }

    /// A loop recorded in Analyze is still there, and playing, after a visit to Create.
    func testALoopIsKeptWhileTheCreateModeHasTheScreen() throws {
        launch(in: "analyze")
        recordLoop()

        choose("Create")
        expect(element("create-prompt"), toRead: Self.idle)
        XCTAssertFalse(app.buttons["loop-button"].exists)

        choose("Analyze")
        expect(element("tempo"), toRead: "120 BPM")
        expect(element("prompt"), toRead: "Looping. Tap to clear")
        expectThePlayheadToMove()
    }

    /// A loop saved in Analyze goes under a pattern: the pattern takes its length, tempo and
    /// key and holds them, the loop has a mute of its own, and taking it away frees the pattern.
    func testASavedLoopPlaysUnderAPattern() throws {
        launch(in: "analyze")
        recordLoop()
        app.buttons["key"].tap()
        app.buttons["key-use-rival"].tap()
        expect(element("key"), toRead: "A minor")
        let save = app.buttons["save-loop"]
        save.tap()
        expect(save, toRead: "Saved")

        choose("Create")
        expect(element("create-prompt"), toRead: Self.idle)
        expect(element("tempo"), toRead: "100 BPM")
        expect(element("bars"), toRead: "1 bar")
        pick("Backing loop", from: "pattern-menu")
        let row = element("backing-row-0")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("A minor"), row.label)
        row.tap()

        expect(element("tempo"), toRead: "120 BPM")
        expect(element("bars"), toRead: "4 bars")
        XCTAssertFalse(app.buttons["tempo"].isEnabled)
        XCTAssertFalse(element("bars").isEnabled)
        XCTAssertFalse(element("meter").isEnabled)
        addLayer()
        expect(element("create-key"), toRead: "A minor")

        // The pattern plays over it as it does alone.
        pad(0).tap()
        expectTheLoopToMove()

        pick("Backing loop: on", from: "pattern-menu")
        XCTAssertTrue(element("backing-title").waitForExistence(timeout: 5))
        XCTAssertEqual(element("backing-row-0").value as? String, "Under the pattern")
        // Up two semitones: the pads go from A minor to B minor with the loop, and back.
        let transpose = element("backing-transpose")
        XCTAssertEqual(transpose.value as? String, "None")
        app.buttons["backing-transpose-Increment"].tap()
        app.buttons["backing-transpose-Increment"].tap()
        XCTAssertEqual(transpose.value as? String, "2 semitones up")
        app.buttons["backing-done"].tap()
        expect(element("create-key"), toRead: "B minor")
        expectTheLoopToMove()
        // The two presses are one undo.
        app.buttons["undo"].tap()
        expect(element("create-key"), toRead: "A minor")
        pick("Backing loop: on", from: "pattern-menu")
        XCTAssertTrue(transpose.waitForExistence(timeout: 5))
        XCTAssertEqual(transpose.value as? String, "None")

        let mute = app.switches["backing-mute"]
        XCTAssertEqual(mute.value as? String, "0")
        mute.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(mute.value as? String, "1")
        app.buttons["backing-remove"].tap()
        XCTAssertTrue(element("backing-title").waitForNonExistence(timeout: 5))
        app.buttons["backing-done"].tap()

        // The length and tempo stay where the loop put them, and can change again.
        expect(element("tempo"), toRead: "120 BPM")
        XCTAssertTrue(app.buttons["tempo"].isEnabled)
        pick("2 bars", from: "bars")
        expect(element("bars"), toRead: "2 bars")
        app.buttons["undo"].tap()
        app.buttons["undo"].tap()
        XCTAssertFalse(app.buttons["tempo"].isEnabled)
    }

    /// Starting in Create, Analyze has never run; it starts when first shown and records.
    func testAnalyzeStartsAfterTheAppOpenedInCreate() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)

        choose("Analyze")
        recordLoop()
        expect(element("tempo"), toRead: "120 BPM")
        expectThePlayheadToMove()

        // And back and forth once more: each mode takes the audio session back.
        choose("Create")
        expect(element("create-prompt"), toRead: Self.idle)
        choose("Analyze")
        expectThePlayheadToMove()
    }

    /// The modes were once named Listen and Play. A mode remembered under its old name still
    /// opens, so an update keeps the person where they were.
    func testAModeRememberedUnderItsOldNameStillOpens() throws {
        launch(in: "play")
        expect(element("create-prompt"), toRead: Self.idle)
        XCTAssertTrue(app.segmentedControls["mode-picker"].buttons["Create"].isSelected)
    }

    func testTheCreateModeSurvivesTheBackground() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        expect(element("create-prompt"), toRead: Self.idle)
    }

    func testTheCreateModeSurvivesAMediaServicesReset() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        notify_post("app.loop.Loop.resetMediaServices")
        sleep(1)
        expect(element("create-prompt"), toRead: Self.idle)
    }

    /// An interruption that ends without the system saying to resume pauses Create until asked.
    func testAnInterruptionWithoutResumePausesTheCreateMode() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        notify_post("app.loop.Loop.interruptionBegan")
        notify_post("app.loop.Loop.interruptionEnded")
        expect(element("create-prompt"), toRead: "Paused. Tap to resume")
        XCTAssertEqual(app.buttons["create-transport"].label, "Resume")
        app.buttons["create-transport"].tap()
        expect(element("create-prompt"), toRead: Self.idle)
    }

    /// The mode on screen at the last switch is the mode the app opens in.
    func testTheModeIsRemembered() throws {
        // No `-mode` argument here: an argument would win over what the app saved.
        app.launch()
        XCTAssertTrue(app.segmentedControls["mode-picker"].waitForExistence(timeout: 15))
        choose("Create")
        expect(element("create-prompt"), toRead: Self.idle)
        app.terminate()
        app.launch()
        expect(element("create-prompt"), toRead: Self.idle)
        // Leave Analyze saved, as the app ships.
        choose("Analyze")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
    }

    /// The first tap on a pad starts the loop with that hit in it; later taps add to it.
    func testATapOnAPadStartsTheLoop() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        XCTAssertEqual(app.buttons["create-transport"].label, "Play")
        XCTAssertEqual(pad(0).label, "Kick")
        XCTAssertEqual(pad(0).value as? String, "No hits")

        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertEqual(app.buttons["create-transport"].label, "Stop")
        expectTheLoopToMove()

        // Another pad is another hit, wherever in the bar the tap lands.
        pad(1).tap()
        XCTAssertEqual(pad(1).label, "Snare")
        XCTAssertEqual(pad(1).value as? String, "1 hit")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertTrue((app.buttons["create-transport"].value as? String ?? "").hasSuffix("2 hits"))
    }

    func testStoppingAndStartingKeepsThePattern() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pad(2).tap()
        expect(element("create-prompt"), toRead: Self.playing)

        app.buttons["create-transport"].tap()
        expect(element("create-prompt"), toRead: "Stopped. Tap a pad or play to go on")
        XCTAssertEqual(app.buttons["create-transport"].label, "Play")
        XCTAssertEqual(app.buttons["create-transport"].value as? String, "1 hit")
        XCTAssertEqual(pad(2).value as? String, "1 hit")

        app.buttons["create-transport"].tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(2).value as? String, "1 hit")
        expectTheLoopToMove()
    }

    /// The transport alone starts an empty loop going round.
    func testTheTransportStartsAnEmptyLoop() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        app.buttons["create-transport"].tap()
        expect(element("create-prompt"), toRead: Self.playing)
        expectTheLoopToMove()
        XCTAssertTrue((app.buttons["create-transport"].value as? String ?? "").hasSuffix("empty loop"))
    }

    /// A playing loop goes on, with its hits, after the background, a media services reset and
    /// a visit to Analyze.
    func testAPlayingLoopComesBackAfterBreaks() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pad(0).tap()
        expectTheLoopToMove()

        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        expect(element("create-prompt"), toRead: Self.playing)
        expectTheLoopToMove()

        notify_post("app.loop.Loop.resetMediaServices")
        sleep(1)
        expectTheLoopToMove()

        choose("Analyze")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        choose("Create")
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        expectTheLoopToMove()
    }

    // MARK: Loop setup

    func testTheTempoChangesByButtonAndSlider() throws {
        launch(in: "create")
        expect(element("tempo"), toRead: "100 BPM")
        element("tempo").tap()
        XCTAssertTrue(element("tempo-up").waitForExistence(timeout: 5))
        element("tempo-up").tap()
        expect(element("tempo-readout"), toRead: "101 BPM")
        element("tempo-down").tap()
        element("tempo-down").tap()
        expect(element("tempo-readout"), toRead: "99 BPM")

        app.sliders["tempo-slider"].adjust(toNormalizedSliderPosition: 1)
        expect(element("tempo-readout"), toRead: "200 BPM")
        XCTAssertTrue(app.sliders["swing-slider"].isEnabled)
        app.sliders["swing-slider"].adjust(toNormalizedSliderPosition: 1)
        XCTAssertNotEqual(app.sliders["swing-slider"].value as? String, "0%")

        // The row behind the panel followed.
        expect(element("tempo"), toRead: "200 BPM")
    }

    /// A longer loop repeats what was played; a shorter one keeps its first bars.
    func testChangingTheLengthRepeatsTheLoop() throws {
        launch(in: "create")
        expect(element("bars"), toRead: "1 bar")
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")

        pick("2 bars", from: "bars")
        expect(element("bars"), toRead: "2 bars")
        XCTAssertEqual(pad(0).value as? String, "2 hits")
        expectTheLoopToMove()

        pick("1 bar", from: "bars")
        expect(element("bars"), toRead: "1 bar")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
    }

    /// An empty loop changes meter at once; one with hits asks first, and is emptied.
    func testChangingTheMeterAsksBeforeClearing() throws {
        launch(in: "create")
        expect(element("meter"), toRead: "4/4")
        pick("3/4", from: "meter")
        expect(element("meter"), toRead: "3/4")

        pad(1).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        pick("6/8", from: "meter")
        XCTAssertTrue(app.buttons["Clear and change"].waitForExistence(timeout: 5))
        // The question is a popover with no Cancel button: a tap outside it says no.
        closePopover()
        XCTAssertTrue(app.buttons["Clear and change"].waitForNonExistence(timeout: 5))
        expect(element("meter"), toRead: "3/4")
        XCTAssertEqual(pad(1).value as? String, "1 hit")

        pick("6/8", from: "meter")
        // Asked a second time, the button is in the tree twice; either is the one on screen.
        let confirm = app.buttons["Clear and change"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        expect(element("meter"), toRead: "6/8")
        XCTAssertEqual(pad(1).value as? String, "No hits")
        // Still going round, in the new meter.
        expectTheLoopToMove()
    }

    func testTheMetronomeTurnsOnAndOff() throws {
        launch(in: "create")
        let metronome = app.buttons["metronome"]
        XCTAssertTrue(metronome.waitForExistence(timeout: 10))
        XCTAssertEqual(metronome.value as? String, "Off")
        metronome.tap()
        XCTAssertEqual(metronome.value as? String, "On")
        metronome.tap()
        XCTAssertEqual(metronome.value as? String, "Off")
    }

    // MARK: Layers

    /// A new layer is a bass with the pads; each layer keeps its own hits.
    func testAddingALayerGivesItThePads() throws {
        launch(in: "create")
        addLayer()
        XCTAssertEqual(element("layer-1").label, "Bass")
        XCTAssertEqual(element("layer-1").value as? String, "selected, no hits")
        XCTAssertEqual(element("layer-0").value as? String, "no hits")
        XCTAssertEqual(pad(0).label, "C2")
        XCTAssertEqual(pad(7).label, "C3")

        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")
        expectTheLoopToMove()

        // The drums are still there, with pads and hits of their own.
        element("layer-0").tap()
        XCTAssertEqual(pad(0).label, "Kick")
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertFalse(element("create-key").exists)
        pad(1).tap()
        XCTAssertEqual(element("layer-0").value as? String, "selected, 1 hit")

        element("layer-1").tap()
        XCTAssertEqual(pad(0).label, "C2")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertTrue((app.buttons["create-transport"].value as? String ?? "").hasSuffix("2 hits"))
    }

    /// The octave buttons and the key move the pads; notes already played stay where they are.
    func testTheOctaveAndKeyMoveThePads() throws {
        launch(in: "create")
        addLayer()
        expect(element("create-key"), toRead: "C major")
        expect(element("octave-readout"), toRead: "Octave 2")
        pad(0).tap()
        XCTAssertEqual(pad(0).value as? String, "1 hit")

        element("octave-up").tap()
        expect(element("octave-readout"), toRead: "Octave 3")
        XCTAssertEqual(pad(0).label, "C3")
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")

        pick("F major", from: "create-key")
        expect(element("create-key"), toRead: "F major")
        XCTAssertEqual(pad(0).label, "F3")
        XCTAssertEqual(pad(3).label, "Bb3")

        element("octave-down").tap()
        element("octave-down").tap()
        expect(element("octave-readout"), toRead: "Octave 1")
        XCTAssertFalse(element("octave-down").isEnabled)
    }

    /// The key menu has the scale first, then the twelve tonics in it. A pentatonic has five
    /// notes, so the sixth pad is the tonic again.
    func testThePadsFollowTheScale() throws {
        launch(in: "create")
        addLayer()
        expect(element("create-key"), toRead: "C major")

        chooseScale("Minor pentatonic")
        expect(element("create-key"), toRead: "C minor pentatonic")
        XCTAssertEqual((0..<8).map { pad($0).label }, ["C2", "Eb2", "F2", "G2", "Bb2", "C3", "Eb3", "F3"])

        // The tonics on offer are now that scale's.
        pick("A minor pentatonic", from: "create-key")
        expect(element("create-key"), toRead: "A minor pentatonic")
        XCTAssertEqual(pad(1).label, "C3")

        // A mode is spelled by its notes: A mixolydian has D major's C#.
        chooseScale("Mixolydian")
        expect(element("create-key"), toRead: "A mixolydian")
        XCTAssertEqual(pad(2).label, "C#3")
        XCTAssertEqual(pad(6).label, "G3")
    }

    /// A layer's transposition moves what it sounds and the names on its pads, not the notes
    /// written in the loop; the drums have none.
    func testALayerIsTransposed() throws {
        launch(in: "create")
        addLayer()
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).label, "C2")

        element("layer-1").tap()
        let up = app.buttons["layer-transpose-Increment"]
        XCTAssertTrue(up.waitForExistence(timeout: 5))
        up.tap()
        up.tap()
        XCTAssertEqual(element("layer-transpose").value as? String, "2 semitones up")
        closePopover()
        XCTAssertTrue(up.waitForNonExistence(timeout: 5))

        // The same degrees of D major, spelled as D major is, and the hit is still the pad's.
        XCTAssertEqual((0..<3).map { pad($0).label }, ["D2", "E2", "F#2"])
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        expect(element("create-key"), toRead: "C major")
        expectTheLoopToMove()

        // Both presses are one undo.
        app.buttons["undo"].tap()
        XCTAssertEqual(pad(0).label, "C2")
        XCTAssertEqual(pad(0).value as? String, "1 hit")

        element("layer-0").press(forDuration: 1)
        XCTAssertTrue(app.buttons["layer-steps"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["layer-transpose-Increment"].exists)
    }

    /// The key menu, its Scale row, then a scale.
    private func chooseScale(_ scale: String) {
        element("create-key").tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Scale'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no Scale row in the key menu")
        row.tap()
        let item = app.buttons[scale]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(scale) among the scales")
        item.tap()
    }

    /// A tap on the layer that has the pads opens its settings: mute and the sound.
    func testALayerIsMutedAndGivenAnotherSound() throws {
        launch(in: "create")
        addLayer()
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)

        element("layer-1").tap()
        let mute = app.switches["layer-mute"]
        XCTAssertTrue(mute.waitForExistence(timeout: 5))
        // The switch itself, at the row's right end; the middle of the row is its label.
        mute.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(mute.value as? String, "1")
        pick("Pad", from: "layer-patch")
        closePopover()
        XCTAssertTrue(mute.waitForNonExistence(timeout: 5))

        XCTAssertEqual(element("layer-1").label, "Pad")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit, muted")
        // Muted, the loop goes on round and the layer keeps its hit.
        expectTheLoopToMove()
        XCTAssertEqual(pad(0).value as? String, "1 hit")

        // A long press opens the settings of a layer that does not have the pads.
        element("layer-0").press(forDuration: 1)
        XCTAssertTrue(mute.waitForExistence(timeout: 5))
        // The drums' own switch, off, and no sounds to choose ("Pad" would find the layer).
        XCTAssertEqual(mute.value as? String, "0")
        XCTAssertFalse(app.buttons["Keys"].exists)
        XCTAssertEqual(element("layer-0").value as? String, "selected, no hits")

        // The drums have kits instead: the same pads, with other sounds, and the last differs.
        XCTAssertEqual(pad(7).label, "Cowbell")
        pick("Deep", from: "layer-kit")
        closePopover()
        XCTAssertTrue(mute.waitForNonExistence(timeout: 5))
        XCTAssertEqual(pad(7).label, "Clave")
        XCTAssertEqual(element("layer-0").label, "Drums")
    }

    /// Four layers fill the loop: the add button goes.
    func testTheLoopHoldsFourLayers() throws {
        launch(in: "create")
        addLayer()
        addLayer()
        addLayer()
        XCTAssertEqual(element("layer-2").label, "Keys")
        XCTAssertEqual(element("layer-3").label, "Lead")
        XCTAssertEqual(element("layer-3").value as? String, "selected, no hits")
        XCTAssertEqual(pad(0).label, "C4")
        XCTAssertFalse(element("layer-add").exists)
    }

    /// The add button works once the scales have come from the analysis script.
    private func addLayer(file: StaticString = #filePath, line: UInt = #line) {
        let add = app.buttons["layer-add"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: add)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 15), .completed, file: file, line: line)
        add.tap()
    }

    // MARK: Motion

    /// A finger moved over the motion surface while the loop plays is kept on the steps that
    /// passed under it; undo takes the whole sweep back, and Erase then a touch clears it.
    func testASweepOnTheSurfaceIsRecorded() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        // Drums have no filter to sweep.
        element("layer-0").tap()
        XCTAssertTrue(app.buttons["layer-steps"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["layer-motion"].exists)
        closePopover()
        XCTAssertTrue(app.buttons["layer-steps"].waitForNonExistence(timeout: 5))
        addLayer()
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)

        let surface = element("motion-surface")
        openTheMotionSurface()
        XCTAssertEqual(surface.value as? String, "No motion")
        XCTAssertFalse(pad(0).exists)
        expect(element("create-prompt"), toRead: "Playing. Move a finger on the surface to sweep the sound")

        sweep(surface)
        XCTAssertTrue((surface.value as? String ?? "").hasPrefix("Motion on"), "found \(surface.value ?? "nothing")")
        // The note played before is still the layer's only one.
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")
        expectTheLoopToMove()

        // One undo is one sweep.
        app.buttons["undo"].tap()
        XCTAssertEqual(surface.value as? String, "No motion")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")

        sweep(surface)
        XCTAssertTrue((surface.value as? String ?? "").hasPrefix("Motion on"))
        element("erase").tap()
        expect(element("create-prompt"), toRead: "Touch the surface to erase its motion, or Erase again to empty the layer")
        surface.tap()
        XCTAssertEqual(surface.value as? String, "No motion")
        XCTAssertEqual(element("erase").value as? String, "Off")

        // With Record off the surface is only played.
        app.buttons["record"].tap()
        sweep(surface)
        XCTAssertEqual(surface.value as? String, "No motion")

        // The pads come back as they were, by the surface's own button or by choosing a layer.
        app.buttons["motion-pads"].tap()
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertFalse(surface.exists)
        openTheMotionSurface()
        element("layer-0").tap()
        XCTAssertEqual(pad(0).label, "Kick")
        XCTAssertFalse(surface.exists)
    }

    /// A layer whose sound is a texture has the surface where its pads were: a finger on it
    /// holds the layer's note and sweeps it, and both are kept.
    func testATextureIsHeldAndSweptOnTheSurface() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        addLayer()
        element("layer-1").tap()
        XCTAssertTrue(app.buttons["layer-motion"].waitForExistence(timeout: 5))
        pick("Wind", from: "layer-patch")
        // The surface is the texture's own, so its settings no longer offer it.
        XCTAssertTrue(app.buttons["layer-motion"].waitForNonExistence(timeout: 5))
        closePopover()
        XCTAssertTrue(app.buttons["layer-steps"].waitForNonExistence(timeout: 5))

        let surface = element("motion-surface")
        XCTAssertTrue(surface.waitForExistence(timeout: 5))
        XCTAssertEqual(surface.label, "Texture")
        XCTAssertEqual(element("layer-1").label, "Wind")
        XCTAssertFalse(pad(0).exists)
        XCTAssertFalse(app.buttons["motion-pads"].exists)
        expect(element("create-prompt"), toRead: "Hold a finger on the surface to start a loop")

        // The touch starts the loop with the note on its first step, and its sweep is kept.
        sweep(surface)
        expect(element("create-prompt"), toRead: "Playing. Hold a finger on the surface to sound it, and move it to sweep")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")
        XCTAssertTrue((surface.value as? String ?? "").hasPrefix("Motion on"), "found \(surface.value ?? "nothing")")
        expectTheLoopToMove()

        // The sweep and the note are two edits.
        app.buttons["undo"].tap()
        XCTAssertEqual(surface.value as? String, "No motion")
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")
        app.buttons["undo"].tap()
        XCTAssertEqual(element("layer-1").value as? String, "selected, no hits")

        // Another sound, and the pads are back.
        element("layer-1").tap()
        pick("Keys", from: "layer-patch")
        closePopover()
        XCTAssertTrue(pad(0).waitForExistence(timeout: 5))
        XCTAssertFalse(surface.exists)
    }

    /// The selected layer's settings, then Motion.
    private func openTheMotionSurface() {
        element("layer-1").tap()
        XCTAssertTrue(app.buttons["layer-motion"].waitForExistence(timeout: 5))
        app.buttons["layer-motion"].tap()
        XCTAssertTrue(element("motion-surface").waitForExistence(timeout: 5))
    }

    /// A slow drag across the surface, bottom left to top right, and a moment held there.
    private func sweep(_ surface: XCUIElement) {
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)).press(
            forDuration: 0.2, thenDragTo: surface.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.35)),
            withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    // MARK: Effects

    /// The echo's time and tail and the reverb are the pattern's; each layer has its own
    /// amount of echo. With a reverb on, the pattern still goes to Analyze, room and all.
    func testEchoAndReverbAreSetAndBounced() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        addLayer()
        element("layer-1").tap()
        let echo = app.sliders["layer-echo"]
        XCTAssertTrue(echo.waitForExistence(timeout: 5))
        XCTAssertEqual(echo.value as? String, "0%")
        echo.adjust(toNormalizedSliderPosition: 0.6)
        XCTAssertNotEqual(echo.value as? String, "0%")
        closePopover()
        XCTAssertTrue(echo.waitForNonExistence(timeout: 5))

        pick("Effects", from: "pattern-menu")
        let reverb = app.sliders["reverb"]
        XCTAssertTrue(reverb.waitForExistence(timeout: 5))
        XCTAssertEqual(reverb.value as? String, "0%")
        XCTAssertTrue(app.segmentedControls["echo-time"].buttons["3 steps"].isSelected)
        app.segmentedControls["echo-time"].buttons["4 steps"].tap()
        XCTAssertTrue(app.segmentedControls["echo-time"].buttons["4 steps"].isSelected)
        reverb.adjust(toNormalizedSliderPosition: 0.7)
        let room = reverb.value as? String
        XCTAssertNotEqual(room, "0%")
        app.sliders["echo-tail"].adjust(toNormalizedSliderPosition: 0.2)
        closePopover()
        XCTAssertTrue(reverb.waitForNonExistence(timeout: 5))

        // The loop plays through them, and they are still set when the panel opens again.
        pad(0).tap()
        pad(4).tap()
        expectTheLoopToMove()
        pick("Effects", from: "pattern-menu")
        XCTAssertTrue(reverb.waitForExistence(timeout: 5))
        XCTAssertEqual(reverb.value as? String, room)
        XCTAssertTrue(app.segmentedControls["echo-time"].buttons["4 steps"].isSelected)
        closePopover()
        XCTAssertTrue(reverb.waitForNonExistence(timeout: 5))

        pick("Read it in Analyze", from: "pattern-menu")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 20))
        expect(element("prompt"), toRead: "Looping. Tap to clear")
        expect(element("tempo"), toRead: "100 BPM")
    }

    // MARK: Undo, erase, record

    private static let erasing = "Tap a pad to erase it, or Erase again to empty the layer"

    // MARK: Scenes

    /// The loop's second scene starts as a copy of the first, is changed apart from it, and the
    /// loop takes it up when it next comes round. Undo brings back the scene an edit was made in.
    func testTheLoopHasTwoScenes() throws {
        launch(in: "create")
        let scene = app.buttons["scene"]
        XCTAssertTrue(scene.waitForExistence(timeout: 10))
        XCTAssertEqual(scene.value as? String, "A")

        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        app.buttons["create-transport"].tap()

        // Stopped, the change is at once; B begins as A.
        scene.tap()
        XCTAssertEqual(scene.value as? String, "B")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        pad(1).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(1).value as? String, "1 hit")

        // Playing, the screen changes at once and the loop when it comes round.
        scene.tap()
        XCTAssertEqual(pad(1).value as? String, "No hits")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "A"), object: scene)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 10), .completed, "found \(scene.value ?? "nothing")")
        expect(element("create-prompt"), toRead: Self.playing)

        // The last edit was the hit in B: undoing it shows B without it.
        app.buttons["undo"].tap()
        XCTAssertTrue((scene.value as? String)?.hasPrefix("B") == true)
        XCTAssertEqual(pad(1).value as? String, "No hits")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
    }

    /// Undo takes back hits one at a time, then a setting, then a layer.
    func testUndoGoesBackAnEditAtATime() throws {
        launch(in: "create")
        let undo = app.buttons["undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertFalse(undo.isEnabled)

        pick("2 bars", from: "bars")
        addLayer()
        element("layer-0").tap()
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        pad(1).tap()
        XCTAssertEqual(pad(1).value as? String, "1 hit")

        undo.tap()
        XCTAssertEqual(pad(1).value as? String, "No hits")
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        undo.tap()
        XCTAssertEqual(pad(0).value as? String, "No hits")
        // The loop goes on round, empty.
        expectTheLoopToMove()

        XCTAssertTrue(element("layer-1").exists)
        undo.tap()
        XCTAssertFalse(element("layer-1").exists)
        expect(element("bars"), toRead: "2 bars")
        undo.tap()
        expect(element("bars"), toRead: "1 bar")
        XCTAssertFalse(undo.isEnabled)
    }

    /// Erase, then a pad: that pad's hits go and the others stay.
    func testEraseThenAPadClearsThatPad() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pad(0).tap()
        pad(1).tap()
        XCTAssertEqual(element("erase").value as? String, "Off")

        element("erase").tap()
        expect(element("create-prompt"), toRead: Self.erasing)
        XCTAssertEqual(element("erase").value as? String, "On")
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertEqual(pad(1).value as? String, "1 hit")
        XCTAssertEqual(element("erase").value as? String, "Off")

        // The next tap plays again.
        pad(0).tap()
        XCTAssertEqual(pad(0).value as? String, "1 hit")
    }

    /// Erase twice empties the layer the pads belong to, and no other; undo brings it back.
    func testEraseTwiceEmptiesTheLayer() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pad(0).tap()
        pad(1).tap()
        addLayer()
        pad(2).tap()
        XCTAssertEqual(element("layer-1").value as? String, "selected, 1 hit")

        element("layer-0").tap()
        element("erase").tap()
        expect(element("create-prompt"), toRead: Self.erasing)
        element("erase").tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(element("layer-0").value as? String, "selected, no hits")
        XCTAssertEqual(element("layer-1").value as? String, "1 hit")

        app.buttons["undo"].tap()
        XCTAssertEqual(element("layer-0").value as? String, "selected, 2 hits")
    }

    /// With record off the pads sound and the loop keeps nothing.
    func testRecordOffKeepsNothing() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        let record = app.buttons["record"]
        XCTAssertEqual(record.value as? String, "On")
        record.tap()
        XCTAssertEqual(record.value as? String, "Off")
        expect(element("create-prompt"), toRead: "Record is off. The pads sound and nothing is kept")

        pad(0).tap()
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertEqual(app.buttons["create-transport"].label, "Play")
        XCTAssertFalse(app.buttons["undo"].isEnabled)

        record.tap()
        pad(0).tap()
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertEqual(pad(0).value as? String, "1 hit")
    }

    // MARK: Repeat

    /// The number at the front of a pad's value: "5 hits" is 5, "No hits" is 0.
    private func hits(_ pad: XCUIElement) -> Int {
        Int((pad.value as? String ?? "").prefix { $0.isNumber }) ?? 0
    }

    /// With Repeat on, a held pad starts the loop and plays again and again into it, and one
    /// undo takes the whole hold back.
    func testAHeldPadRepeatsIntoTheLoop() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        let repeats = element("repeat")
        XCTAssertEqual(repeats.value as? String, "Off")
        repeats.tap()
        XCTAssertEqual(repeats.value as? String, "On, 1/8")

        // A bar at 100 is 2.4 s and holds eight eighths: two seconds of holding plays most.
        pad(0).press(forDuration: 2)
        expect(element("create-prompt"), toRead: Self.playing)
        XCTAssertGreaterThanOrEqual(hits(pad(0)), 4, "held pad reads \(pad(0).value ?? "nothing")")
        XCTAssertLessThanOrEqual(hits(pad(0)), 8)
        expectTheLoopToMove()

        app.buttons["undo"].tap()
        XCTAssertEqual(pad(0).value as? String, "No hits")

        // Off again, a pad is one hit at the touch.
        repeats.tap()
        XCTAssertEqual(repeats.value as? String, "Off")
        pad(1).tap()
        XCTAssertEqual(pad(1).value as? String, "1 hit")
    }

    /// A long press on Repeat gives its rate, and on a synth layer the order and the octaves;
    /// held notes are then played one at a time into the layer.
    func testASynthLayerPlaysAnArpeggio() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        let repeats = element("repeat")
        repeats.press(forDuration: 1)
        XCTAssertTrue(app.buttons["1/4"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Up and down"].exists, "a drum layer has no order")
        app.buttons["1/16"].tap()
        XCTAssertEqual(repeats.value as? String, "On, 1/16")

        // Each layer has its own repeat: the new one's is off.
        addLayer()
        XCTAssertEqual(repeats.value as? String, "Off")
        repeats.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Up and down"].waitForExistence(timeout: 5))
        app.buttons["2 octaves"].tap()
        XCTAssertEqual(repeats.value as? String, "On, 1/8")

        pad(0).press(forDuration: 2)
        expect(element("create-prompt"), toRead: Self.playing)
        // Two octaves of one note: the pad's own note and the one an octave up, which is the
        // last pad's. Both were written.
        XCTAssertGreaterThanOrEqual(hits(pad(0)), 2, "held pad reads \(pad(0).value ?? "nothing")")
        XCTAssertGreaterThanOrEqual(hits(pad(7)), 1, "top pad reads \(pad(7).value ?? "nothing")")

        element("layer-0").tap()
        XCTAssertEqual(repeats.value as? String, "On, 1/16")
    }

    /// With Record off a repeat sounds, the loop runs, and nothing is written.
    func testARepeatWithRecordOffKeepsNothing() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        app.buttons["record"].tap()
        element("repeat").tap()
        pad(0).press(forDuration: 1.5)
        XCTAssertEqual(app.buttons["create-transport"].label, "Stop")
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertFalse(app.buttons["undo"].isEnabled)
    }

    // MARK: Step editor

    /// The step editor, from a layer's settings: a tap turns a step on and off, a drag up plays
    /// it harder, the bars are paged, and what was made is on the pads afterwards.
    func testTheStepEditorTurnsStepsOnAndOff() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pick("2 bars", from: "bars")
        element("layer-0").tap()
        let open = app.buttons["layer-steps"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()

        let kick = element("step-0-4")
        XCTAssertTrue(kick.waitForExistence(timeout: 5))
        XCTAssertEqual(kick.label, "Kick, step 5")
        XCTAssertEqual(kick.value as? String, "Off")
        kick.tap()
        XCTAssertEqual(kick.value as? String, "On, velocity 100")

        // A drag up four rows is far enough to reach the top of the range.
        let hat = element("step-2-0")
        hat.tap()
        hat.press(forDuration: 0.2, thenDragTo: element("step-6-0"))
        XCTAssertEqual(hat.value as? String, "On, velocity 127")

        expect(element("bar-readout"), toRead: "Bar 1 of 2")
        app.buttons["bar-next"].tap()
        expect(element("bar-readout"), toRead: "Bar 2 of 2")
        XCTAssertFalse(kick.exists)
        element("step-0-16").tap()
        app.buttons["bar-previous"].tap()
        kick.tap()
        XCTAssertEqual(kick.value as? String, "Off")

        // Undo, in the sheet, brings the step back.
        app.buttons["steps-undo"].tap()
        XCTAssertEqual(kick.value as? String, "On, velocity 100")

        app.buttons["steps-done"].tap()
        XCTAssertTrue(kick.waitForNonExistence(timeout: 5))
        XCTAssertEqual(pad(0).value as? String, "2 hits")
        XCTAssertEqual(pad(2).value as? String, "1 hit")
        // Nothing started the loop: the editor only writes.
        XCTAssertEqual(app.buttons["create-transport"].label, "Play")
        XCTAssertEqual(app.buttons["create-transport"].value as? String, "3 hits")
    }

    private func openTheStepEditor() {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        element("layer-0").tap()
        let open = app.buttons["layer-steps"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(element("step-0-0").waitForExistence(timeout: 5))
    }

    /// Close a popover in the step editor by tapping above it, on the sheet's title.
    private func tapOutside() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
    }

    func testAStepIsGivenAChanceAndRepeats() throws {
        openTheStepEditor()
        let kick = element("step-0-4")
        kick.tap()
        XCTAssertEqual(kick.value as? String, "On, velocity 100")

        // Holding a step opens its chance and repeats, and leaves it on.
        kick.press(forDuration: 1)
        let half = app.segmentedControls["step-chance"].buttons["50%"]
        XCTAssertTrue(half.waitForExistence(timeout: 5))
        half.tap()
        app.segmentedControls["step-ratchet"].buttons["3×"].tap()
        tapOutside()
        XCTAssertTrue(half.waitForNonExistence(timeout: 5))
        XCTAssertEqual(kick.value as? String, "On, velocity 100, 50% chance, 3 times")

        // Each was its own edit.
        app.buttons["steps-undo"].tap()
        XCTAssertEqual(kick.value as? String, "On, velocity 100, 50% chance")

        // Holding an empty step turns it on and opens the same panel.
        let snare = element("step-1-8")
        snare.press(forDuration: 1)
        let always = app.segmentedControls["step-chance"].buttons["Always"]
        XCTAssertTrue(always.waitForExistence(timeout: 5))
        XCTAssertTrue(always.isSelected)
        app.segmentedControls["step-ratchet"].buttons["2×"].tap()
        tapOutside()
        XCTAssertTrue(always.waitForNonExistence(timeout: 5))
        XCTAssertEqual(snare.value as? String, "On, velocity 100, 2 times")

        // A tap still turns a step off, and the loop plays what is left.
        kick.tap()
        XCTAssertEqual(kick.value as? String, "Off")
        app.buttons["steps-done"].tap()
        XCTAssertTrue(kick.waitForNonExistence(timeout: 5))
        app.buttons["create-transport"].tap()
        expectTheLoopToMove()
    }

    func testFillAndEvolveWriteHits() throws {
        openTheStepEditor()
        func kicks() -> [String] { (0..<16).map { element("step-0-\($0)").value as? String ?? "" } }
        func on() -> [Int] {
            let values = kicks()
            return values.indices.filter { values[$0] != "Off" }
        }
        XCTAssertFalse(app.buttons["evolve"].isEnabled)

        app.buttons["fill"].tap()
        let more = app.buttons["fill-hits-Increment"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        for _ in 0..<4 { more.tap() }
        app.buttons["fill-shift-Increment"].tap()
        tapOutside()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5))
        XCTAssertEqual(on(), [1, 5, 9, 13])

        let filled = kicks()
        XCTAssertTrue(app.buttons["evolve"].isEnabled)
        app.buttons["evolve"].tap()
        XCTAssertNotEqual(kicks(), filled)
        app.buttons["steps-undo"].tap()
        XCTAssertEqual(kicks(), filled)
        // The whole fill is one undo.
        app.buttons["steps-undo"].tap()
        XCTAssertEqual(on(), [])
    }

    // MARK: Saving

    /// A saved pattern comes back, with every layer's hits, after the pads were emptied.
    func testASavedPatternIsOpenedAgain() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        let menu = element("pattern-menu")
        XCTAssertEqual(menu.value as? String, "Not saved")

        pad(0).tap()
        pad(1).tap()
        addLayer()
        pad(2).tap()
        pick("Save", from: "pattern-menu")
        XCTAssertEqual(menu.value as? String, "Saved")

        pick("Patterns", from: "pattern-menu")
        XCTAssertTrue(element("pattern-row-0").waitForExistence(timeout: 5))
        XCTAssertEqual(element("pattern-title").label, "4/4 at 100 BPM")
        app.buttons["new-pattern"].tap()
        XCTAssertTrue(element("patterns-list").waitForNonExistence(timeout: 5))
        XCTAssertFalse(element("layer-1").exists)
        XCTAssertEqual(pad(0).value as? String, "No hits")
        XCTAssertEqual(menu.value as? String, "Not saved")

        pick("Patterns", from: "pattern-menu")
        element("pattern-row-0").tap()
        XCTAssertTrue(element("patterns-list").waitForNonExistence(timeout: 5))
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertEqual(pad(1).value as? String, "1 hit")
        XCTAssertEqual(element("layer-1").value as? String, "1 hit")
        XCTAssertEqual(menu.value as? String, "Saved")
        // The loop was playing all along, and plays what was opened.
        expectTheLoopToMove()

        // A change makes it unsaved; saving again writes over the same pattern.
        pad(3).tap()
        XCTAssertEqual(menu.value as? String, "Not saved")
        pick("Save", from: "pattern-menu")
        XCTAssertEqual(menu.value as? String, "Saved")
        pick("Patterns", from: "pattern-menu")
        XCTAssertTrue(element("pattern-row-0").waitForExistence(timeout: 5))
        XCTAssertFalse(element("pattern-row-1").exists)
    }

    func testASavedPatternIsRenamedAndDeleted() throws {
        launch(in: "create")
        expect(element("create-prompt"), toRead: Self.idle)
        pad(0).tap()
        pick("Save", from: "pattern-menu")
        pick("Patterns", from: "pattern-menu")
        let row = element("pattern-row-0")
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        row.swipeRight()
        element("rename-pattern-0").tap()
        let alert = app.alerts["Rename pattern"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Verse")
        alert.buttons["Rename"].tap()
        expect(element("pattern-title"), toRead: "Verse")

        row.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        app.buttons["patterns-done"].tap()
        // The pattern on the pads stays, unsaved.
        XCTAssertEqual(pad(0).value as? String, "1 hit")
        XCTAssertEqual(element("pattern-menu").value as? String, "Not saved")
    }

    // MARK: The bridge to Analyze

    /// A pattern played on the keys becomes a loop in Analyze, read at the tempo it was made at.
    func testAPatternIsReadInAnalyze() throws {
        launch(in: "create")
        element("tempo").tap()
        XCTAssertTrue(element("tempo-up").waitForExistence(timeout: 5))
        element("tempo-up").tap()
        expect(element("tempo-readout"), toRead: "101 BPM")
        closePopover()

        addLayer()
        addLayer()
        XCTAssertEqual(element("layer-2").label, "Keys")
        // A chord of C: the first tap is on the loop's first step, the others where they land.
        pad(0).tap()
        pad(2).tap()
        pad(4).tap()
        XCTAssertEqual(element("layer-2").value as? String, "selected, 3 hits")

        pick("Read it in Analyze", from: "pattern-menu")
        XCTAssertTrue(app.buttons["loop-button"].waitForExistence(timeout: 15))
        expect(element("prompt"), toRead: "Looping. Tap to clear")
        XCTAssertFalse(element("create-prompt").exists)
        expect(element("tempo"), toRead: "101 BPM")
        // One chord all the way round, so the sounding chord never changes: that it is named is
        // the sign the loop is being read.
        XCTAssertTrue(element("chord-0").waitForExistence(timeout: 10))

        // The pattern is still on the pads, stopped by the switch as any visit to Analyze stops it.
        choose("Create")
        XCTAssertEqual(element("layer-2").value as? String, "selected, 3 hits")
    }

    /// Open a menu in the setup row and choose from it.
    private func pick(_ choice: String, from menu: String) {
        element(menu).tap()
        let item = app.buttons[choice]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(choice) in \(menu)")
        item.tap()
    }

    /// Close a popover by a tap on the empty strip between the status line and the tools, which
    /// no popover reaches. (A synth layer's settings cover the status line itself.)
    private func closePopover() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66)).tap()
    }

    private func pad(_ index: Int) -> XCUIElement {
        element("pad-\(index)")
    }

    /// The transport's value names the beat being heard: within four seconds it names two.
    private func expectTheLoopToMove(file: StaticString = #filePath, line: UInt = #line) {
        let transport = app.buttons["create-transport"]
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
