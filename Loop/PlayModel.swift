import Foundation
import LoopCore
import Observation

/// What the play screen shows and does: a loop made by playing pads. It owns the pattern, the
/// renderer that plays it and the audio engine behind that.
@MainActor
@Observable
final class PlayModel: AudioBreaksDelegate {
    /// The loop as the player sees it; the renderer holds its own copy.
    private(set) var pattern = PlayPattern()
    /// The loop is going round. It keeps its place through a break in the audio.
    private(set) var isPlaying = false
    /// The layer the pads play.
    private(set) var selectedTrack = 0
    /// A click on every beat while the loop goes round.
    private(set) var metronomeOn = false
    /// The audio is rendering.
    private(set) var isRunning = false
    /// The audio could not start; said on screen.
    private(set) var failure: String?
    /// An interruption ended without the system saying to resume: another app may be playing,
    /// so the audio stays stopped until the player asks.
    private(set) var isPaused = false
    /// Every key the synth pads can be laid out in, and the scale of the pattern's own key.
    /// Both come from the analysis script; until it answers there are no synth layers to add.
    private(set) var keyNames: [KeyName] = []
    private(set) var scale: PlayScale?

    /// A pad under a finger: the note it sounded, and where that note was written.
    private struct Held {
        var track: Int
        var note: UInt8
        var step: Int
        var since: Double
    }

    @ObservationIgnored private var held: [Int: Held] = [:]
    @ObservationIgnored private var analyzer: LoopAnalyzer?
    @ObservationIgnored private let renderer: PlayRenderer
    @ObservationIgnored private let audio: PlayAudio
    @ObservationIgnored private let breaks = AudioBreaks()
    @ObservationIgnored private var prepared = false
    /// Another mode or another app has the screen.
    @ObservationIgnored private var isSuspended = false
    /// A media services reset came while suspended: the engine is rebuilt on return.
    @ObservationIgnored private var needsRebuild = false

    init(mutesPlayback: Bool = UserDefaults.standard.bool(forKey: "mutePlayback")) {
        let renderer = PlayRenderer(pattern: PlayPattern())
        self.renderer = renderer
        audio = PlayAudio(renderer: renderer, mutesPlayback: mutesPlayback)
    }

    /// Start the audio when the screen first appears. After a failure, tries again.
    func prepare() {
        guard !prepared else { return }
        do {
            try audio.start()
        } catch {
            Log.audio.error("Play audio did not start: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
            return
        }
        failure = nil
        prepared = true
        isRunning = audio.isRunning
        breaks.start(delegate: self)
        breaks.watchRoutes(audio.routeChanges())
        Task { await loadTheory() }
    }

    /// The keys and the scale of the pattern's key, asked of the analysis script once.
    private func loadTheory() async {
        guard analyzer == nil else { return }
        do {
            let analyzer = try LoopAnalyzer()
            let names = try await analyzer.keyNames()
            let scale = try await analyzer.scale(tonic: pattern.tonic, mode: pattern.mode)
            self.analyzer = analyzer
            keyNames = names
            self.scale = scale
        } catch {
            // The drums need no theory; only the synth layers are lost.
            Log.analysis.fault("Play mode could not load its scales: \(error, privacy: .public)")
        }
    }

    /// Another mode or the background took the screen: stop the audio.
    func suspend() {
        guard prepared else { return }
        renderer.send(.allNotesOff)
        held = [:]
        audio.suspend()
        isSuspended = true
        isRunning = false
    }

    /// The screen is back after `suspend()`.
    func unsuspend() {
        guard prepared else { return prepare() }
        guard isSuspended else { return }
        isSuspended = false
        isPaused = false
        if needsRebuild { rebuild() } else { audioReturned() }
    }

    /// The player asked for the audio back after a pause.
    func resumeFromPause() {
        isPaused = false
        audioReturned()
    }

    // MARK: Playing

    // MARK: The loop's settings

    /// Take up an edited pattern: as commands when the engine can be brought to it while it
    /// plays, else by loading it whole (a new length or meter).
    private func apply(_ new: PlayPattern) {
        guard new != pattern else { return }
        if let commands = PlayPattern.commands(from: pattern, to: new) {
            for command in commands { renderer.send(command) }
        } else {
            renderer.load(new)
        }
        pattern = new
    }

    func setTempo(_ tempo: Double) { apply(pattern.withTempo(tempo.rounded())) }

    func setSwing(_ swing: Double) { apply(pattern.withSwing(swing)) }

    /// Growing repeats the loop from its start; shrinking keeps the first bars.
    func setBars(_ bars: Int) { apply(pattern.resized(bars: bars)) }

    /// Empties the loop: steps counted in one meter mean nothing in another.
    func setMeter(_ meter: Meter) { apply(pattern.withMeter(meter)) }

    func toggleMetronome() {
        metronomeOn.toggle()
        renderer.send(.setMetronome(metronomeOn))
    }

    // MARK: Layers

    /// The selected layer plays notes, not drums.
    var selectedIsSynth: Bool { pattern.tracks[selectedTrack].lens == .synth }

    /// A layer can be added: there is room, and the scale its pads need is known.
    var canAddLayer: Bool { pattern.nextTrack != nil && scale != nil }

    func selectLayer(_ index: Int) {
        guard pattern.tracks.indices.contains(index), index != selectedTrack else { return }
        releaseHeld()
        selectedTrack = index
    }

    /// Add a layer and give it the pads.
    func addLayer() {
        guard canAddLayer else { return }
        apply(pattern.addingTrack())
        selectLayer(pattern.tracks.count - 1)
    }

    func setMuted(_ muted: Bool, layer: Int) { apply(pattern.settingTrack(layer) { $0.muted = muted }) }

    func setVolume(_ volume: Double, layer: Int) { apply(pattern.settingTrack(layer) { $0.volume = Float(volume) }) }

    /// Another sound for a synth layer. The engine builds new voices, so notes ringing stop.
    func setPatch(_ patch: Int, layer: Int) {
        releaseHeld()
        apply(pattern.settingTrack(layer) { $0.patch = patch })
    }

    /// Move the selected layer's pads up or down an octave. The notes in the loop stay.
    func shiftOctave(by octaves: Int) {
        releaseHeld()
        apply(pattern.settingTrack(selectedTrack) { $0.octave += octaves })
    }

    /// Lay the synth pads out in another key. The notes in the loop stay.
    func setKey(_ key: KeyName) {
        guard let analyzer, key.tonic != pattern.tonic || key.mode != pattern.mode else { return }
        Task {
            guard let scale = try? await analyzer.scale(tonic: key.tonic, mode: key.mode) else { return }
            releaseHeld()
            self.scale = scale
            apply(pattern.withKey(tonic: key.tonic, mode: key.mode))
        }
    }

    /// The pattern's key by name, "Eb major".
    var keyName: String {
        keyNames.first { $0.tonic == pattern.tonic && $0.mode == pattern.mode }?.name ?? ""
    }

    /// Let go of every note a finger holds: the pads are about to mean something else.
    private func releaseHeld() {
        for (_, note) in held { renderer.send(.noteOff(track: UInt8(note.track), note: note.note)) }
        held = [:]
    }

    // MARK: Pads

    static let padCount = 8

    /// The notes of the selected layer's pads: a drum layer's are its pads' numbers, a synth
    /// layer's climb the scale from the tonic in the layer's octave.
    var padNotes: [UInt8] {
        let track = pattern.tracks[selectedTrack]
        guard track.lens == .synth else { return (0..<Self.padCount).map { UInt8($0) } }
        guard let scale else { return [] }
        return (0..<Self.padCount).map { scale.note(pad: $0, tonic: pattern.tonic, octave: track.octave) }
    }

    /// The names on the pads of the selected layer.
    var padNames: [String] {
        let track = pattern.tracks[selectedTrack]
        guard track.lens == .synth else {
            return DrumKit.all[min(max(track.patch, 0), DrumKit.all.count - 1)].pads.map(\.name)
        }
        guard let scale else { return [] }
        return (0..<Self.padCount).map { scale.name(pad: $0, tonic: pattern.tonic, octave: track.octave) }
    }

    /// The transport button: start or stop the loop, or take the audio back after a pause.
    func toggleTransport() {
        if isPaused {
            resumeFromPause()
            return
        }
        guard isRunning else { return }
        isPlaying.toggle()
        renderer.send(.setPlaying(isPlaying))
    }

    /// A finger came down on a pad: sound it now and write it to the step nearest what the
    /// player was hearing. The first tap of a stopped loop starts it, with that hit on step 0.
    /// `loudness` runs from 0 to 1.
    func padDown(_ pad: Int, loudness: Double = 0.8) {
        let notes = padNotes
        guard isRunning, notes.indices.contains(pad) else { return }
        let track = UInt8(selectedTrack)
        let velocity = UInt8(70 + (min(max(loudness, 0), 1) * 57).rounded())
        let hit = Hit(note: notes[pad], velocity: velocity)
        renderer.send(.noteOn(track: track, note: hit.note, velocity: velocity))
        let step: Int
        if isPlaying {
            let heard = renderer.clock().heardFrame(at: audio.now(), outputLatency: audio.outputLatency)
            step = PlayGrid.place(heardFrame: heard, timing: pattern.timing)
        } else {
            step = 0
        }
        held[pad] = Held(track: selectedTrack, note: hit.note, step: step, since: audio.now())
        pattern = pattern.adding(hit, track: selectedTrack, step: step)
        // `live`: the engine passes over it once if its step is about to come round, so the
        // tap is not heard twice.
        renderer.send(.addHit(track: track, step: UInt16(step), hit: hit, live: true))
        if !isPlaying {
            isPlaying = true
            renderer.send(.setPlaying(true))
        }
    }

    /// The finger lifted. Drums ring out by themselves; a held synth note lets go, and the note
    /// in the loop is made as long as the pad was held, to the nearest step.
    func padUp(_ pad: Int) {
        guard let note = held.removeValue(forKey: pad) else { return }
        renderer.send(.noteOff(track: UInt8(note.track), note: note.note))
        guard pattern.tracks.indices.contains(note.track), pattern.tracks[note.track].lens == .synth,
            pattern.tracks[note.track].steps.indices.contains(note.step),
            let written = pattern.tracks[note.track].steps[note.step].first(where: { $0.note == note.note })
        else { return }
        let seconds = max(0, audio.now() - note.since)
        let steps = (seconds * PlayTiming.sampleRate / pattern.timing.framesPerStep).rounded()
        let length = UInt8(min(max(steps, 1), Double(min(pattern.stepCount, 255))))
        guard length != written.length else { return }
        var longer = written
        longer.length = length
        apply(pattern.adding(longer, track: note.track, step: note.step))
    }

    /// Frames into the loop of what is being heard now, or nil while it is stopped or the
    /// audio is.
    func heardFrame() -> Double? {
        guard isPlaying, isRunning else { return nil }
        let clock = renderer.clock()
        guard clock.isPlaying else { return 0 }
        return clock.heardFrame(at: audio.now(), outputLatency: audio.outputLatency)
    }

    // MARK: Breaks

    /// Nothing is lost when the audio breaks: the pattern and the place in it are the
    /// renderer's, not the engine's.
    func audioBroke() {
        guard prepared else { return }
        isRunning = audio.isRunning
    }

    func interruptionEnded(shouldResume: Bool) {
        guard prepared else { return }
        if shouldResume {
            audioReturned()
            return
        }
        audio.suspend()
        isRunning = false
        isPaused = true
        Log.audio.notice("Interruption ended without resume: play paused")
    }

    func audioReturned() {
        guard prepared, !isSuspended, !isPaused else { return }
        do {
            try audio.resume()
            failure = nil
        } catch {
            Log.audio.error("Play audio did not restart: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
        }
        isRunning = audio.isRunning
    }

    func audioReset() {
        guard prepared else { return }
        guard !isSuspended else {
            needsRebuild = true
            return
        }
        rebuild()
    }

    private func rebuild() {
        needsRebuild = false
        do {
            try audio.rebuild()
            failure = nil
            Log.audio.notice("Play audio rebuilt after a media services reset")
        } catch {
            Log.audio.error("Play audio did not rebuild: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
        }
        isRunning = audio.isRunning
        breaks.watchRoutes(audio.routeChanges())
    }
}
