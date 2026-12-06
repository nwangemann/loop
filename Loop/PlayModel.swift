import Foundation
import LoopCore
import Observation

/// What the play screen shows and does: a loop made by playing pads. It owns the pattern, the
/// renderer that plays it and the audio engine behind that.
@MainActor
@Observable
final class PlayModel: AudioBreaksDelegate {
    /// The loop as the player sees it; the renderer holds its own copy.
    private(set) var pattern: PlayPattern
    /// The saved pattern this one was opened from or saved as, and the pattern as it then was.
    private(set) var savedPattern: SavedPattern?
    private var savedAs: PlayPattern?
    /// Something went wrong that the player should know; said on screen until the next edit.
    private(set) var notice: String?
    /// The name of the loop that plays under the pattern, when one does.
    private(set) var backingTitle: String?
    let library: LoopLibrary?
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
    private(set) var keyNames: [PadKey] = []
    /// The scale of every key, by `KeyName.id`.
    private var scales: [String: PlayScale] = [:]
    /// Taps on the pads are written to the loop. Off, they only sound.
    private(set) var isRecording = true
    /// Erase is under a finger: a pad tapped now loses its hits.
    private(set) var eraseHeld = false
    /// Erase was tapped: the next tap on a pad erases it, and the next on Erase empties the layer.
    private(set) var eraseArmed = false
    /// Each layer's note repeat. A way of playing, not part of the pattern: it is not saved.
    private(set) var arps = [Arp](repeating: Arp(), count: PlayPattern.maxTracks)
    /// The motion surface has the pads' place. Only a synth layer has one.
    private var motionOpen = false
    /// A finger on the surface is holding a texture's note.
    private var textureHeld = false
    /// Where a finger has the layer's filter, while one is on the motion surface.
    private(set) var motionTouch: Motion?
    /// The scene on screen was asked for while the loop was going round, and the loop is still
    /// playing the other: it changes when it next starts.
    private(set) var sceneIsWaiting = false
    /// The patterns to go back to.
    private var history = PlayHistory()

    /// A pad under a finger: the note it sounded, and where that note was written.
    private struct Held {
        var track: Int
        var note: UInt8
        var step: Int
        var since: Double
        /// Held for the layer's repeat, which plays it; nothing was written at the touch.
        var isRepeat = false
    }

    @ObservationIgnored private var held: [Int: Held] = [:]
    /// A pad was erased while Erase was held, so lifting the finger arms nothing.
    @ObservationIgnored private var erasedWhileHeld = false
    @ObservationIgnored private var wasArmed = false
    @ObservationIgnored private var disarming: Task<Void, Never>?
    @ObservationIgnored private var autosave: Task<Void, Never>?
    /// Collects the notes the repeats play while there may be any.
    @ObservationIgnored private var collector: Task<Void, Never>?
    /// Counts the holds a repeat has played, so that one undo takes back one hold.
    @ObservationIgnored private var repeatRun = 0
    /// Writes the finger's place on the motion surface to the steps that pass under it.
    @ObservationIgnored private var motionWriter: Task<Void, Never>?
    /// Looks for the loop's start after a change of scene.
    @ObservationIgnored private var sceneWatcher: Task<Void, Never>?
    /// Counts touches of the motion surface, so that one undo takes back one touch.
    @ObservationIgnored private var motionRun = 0
    /// The layer the touch is moving, and the last step it wrote.
    @ObservationIgnored private var motionTrack = 0
    @ObservationIgnored private var motionStep: Int?
    /// This touch erased the layer's motion: the rest of it does nothing.
    @ObservationIgnored private var motionSpent = false
    /// How deep the history was just after a pattern was opened or a new one started. An undo
    /// that goes below it brings back the pattern from before, which is not the saved one.
    @ObservationIgnored private var replacedAt: Int?
    /// The backing loop the engine holds, and its audio, which the bounce needs too.
    @ObservationIgnored private var backingLoaded: UUID?
    @ObservationIgnored private(set) var backingSamples: [Float] = []
    /// The loop as it was recorded, from which every transposition is made.
    @ObservationIgnored private var backingRecorded = Audio(samples: [], sampleRate: PlayTiming.sampleRate)
    /// The semitones the engine's copy is moved by, or will be once the shift is worked out.
    @ObservationIgnored private var backingAsked = 0
    @ObservationIgnored private var pitching: Task<Void, Never>?
    @ObservationIgnored private var analyzer: LoopAnalyzer?
    @ObservationIgnored private let renderer: PlayRenderer
    @ObservationIgnored private let audio: PlayAudio
    @ObservationIgnored private let breaks = AudioBreaks()
    @ObservationIgnored private var prepared = false
    /// Another mode or another app has the screen.
    @ObservationIgnored private var isSuspended = false
    /// A media services reset came while suspended: the engine is rebuilt on return.
    @ObservationIgnored private var needsRebuild = false

    init(
        mutesPlayback: Bool = UserDefaults.standard.bool(forKey: "mutePlayback"),
        library: LoopLibrary? = LoopLibrary.open()
    ) {
        self.library = library
        // The pattern of the last visit, if it was kept.
        let working = library?.loadWorking()
        let pattern = working?.pattern ?? PlayPattern()
        self.pattern = pattern
        if let id = working?.saved, let saved = library?.savedPattern(id) {
            savedPattern = saved
            savedAs = try? library?.pattern(of: saved)
        }
        let renderer = PlayRenderer(pattern: pattern)
        self.renderer = renderer
        audio = PlayAudio(renderer: renderer, mutesPlayback: mutesPlayback, reverb: pattern.fx.reverb)
        loadBacking()
    }

    /// Start the audio when the screen first appears. After a failure, tries again.
    func prepare() {
        guard !prepared else { return }
        do {
            try audio.start()
        } catch {
            Log.audio.error("Create audio did not start: \(error, privacy: .public)")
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
            let names = try await analyzer.padKeys()
            self.analyzer = analyzer
            keyNames = names
            scales = Dictionary(names.map { ($0.id, $0.scale) }) { first, _ in first }
        } catch {
            // The drums need no theory; only the synth layers are lost.
            Log.analysis.fault("Create mode could not load its scales: \(error, privacy: .public)")
        }
    }

    /// Another mode or the background took the screen: stop the audio.
    func suspend() {
        guard prepared else { return }
        renderer.send(.allNotesOff)
        held = [:]
        motionEnded()
        keepWorking()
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
        checkBacking()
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
    /// `run` names an edit that comes many at a time (a slider), so one undo takes back the lot;
    /// `remembered: false` is for an edit that finishes the one before it.
    private func apply(_ new: PlayPattern, run: String? = nil, remembered: Bool = true) {
        guard new != pattern else { return }
        if remembered { history.remember(pattern, run: run) }
        send(new)
    }

    /// Bring the engine to `new` and make it the pattern.
    private func send(_ new: PlayPattern) {
        if let commands = PlayPattern.commands(from: pattern, to: new) {
            for command in commands { renderer.send(command) }
        } else {
            renderer.load(new)
        }
        // The reverb is the audio engine's, not the renderer's.
        audio.setReverb(new.fx.reverb)
        let scene = pattern.sceneIndex
        pattern = new
        if new.sceneIndex != scene { watchScene() }
        // A layer that is gone takes its repeat with it, as it does in the engine.
        for track in new.tracks.count..<arps.count where arps[track] != Arp() { arps[track] = Arp() }
        patternChanged()
        loadBacking()
    }

    // MARK: Backing loop

    /// A recorded loop plays under the pattern, which is held to its length: the tempo, the
    /// bars and the meter cannot change until the loop is taken away.
    var isBacked: Bool { pattern.backing != nil }

    /// Put a saved loop under the pattern: the pattern takes the length and tempo that make a
    /// pass as long as the loop, and the pads its key, if it was read. One undo takes it back.
    func setBacking(_ loop: SavedLoop) {
        guard pattern.backing?.loop != loop.id else { return }
        // The reading counts beats; the tempo that was read may be double or half of them.
        let tempo = loop.beats.map { Double($0) * 60 / loop.duration } ?? loop.tempo
        var new = pattern.backed(by: loop.id, seconds: loop.duration, tempo: tempo, beatsPerBar: loop.beatsPerBar)
        guard new.backing != nil else { return }
        if let key = keyNames.first(where: { $0.name == loop.keyName }) {
            new = new.withKey(tonic: key.tonic, mode: key.mode)
        }
        releaseHeld()
        apply(new)
    }

    func removeBacking() { apply(pattern.withBacking(nil)) }

    /// Move the backing loop up or down in semitones; the pads' key goes with it.
    func setBackingTranspose(_ semitones: Int) {
        guard isBacked else { return }
        releaseHeld()
        apply(pattern.withBackingTransposed(semitones), run: "backing transpose")
    }

    func setBackingVolume(_ volume: Float) {
        guard var backing = pattern.backing else { return }
        backing = PlayPattern.Backing(
            loop: backing.loop, volume: volume, muted: backing.muted, transpose: backing.transpose)
        apply(pattern.withBacking(backing), run: "backing volume")
    }

    func toggleBackingMute() {
        guard var backing = pattern.backing else { return }
        backing.muted.toggle()
        apply(pattern.withBacking(backing))
    }

    /// Bring the engine's audio to the loop the pattern names: read it from the library when
    /// it is another than the one loaded, and let it go when the pattern names none. A loop
    /// that is no longer in the library is taken off the pattern, with a word to say so.
    private func loadBacking() {
        guard pattern.backing?.loop != backingLoaded else { return pitchBacking() }
        guard let id = pattern.backing?.loop, let library, let loop = library.savedLoop(id),
            let audio = try? library.audio(of: loop)
        else {
            if pattern.backing != nil {
                pattern.backing = nil
                notice = "The loop this pattern played over is no longer in the library."
            }
            backingLoaded = nil
            backingTitle = nil
            backingSamples = []
            backingRecorded = Audio(samples: [], sampleRate: PlayTiming.sampleRate)
            backingAsked = 0
            pitching?.cancel()
            renderer.loadBacking([])
            return
        }
        backingLoaded = id
        backingTitle = loop.title
        backingRecorded = audio
        backingSamples = audio.samples
        backingAsked = 0
        pitching?.cancel()
        // A transposed loop is heard as recorded for the moment its shift takes to work out.
        renderer.loadBacking(audio.samples)
        pitchBacking()
    }

    /// Bring the loop the engine holds to the pitch the pattern asks for. The shift is worked
    /// out off the main thread, and the loop goes on at its old pitch meanwhile; a newer
    /// request overtakes one still being worked out.
    private func pitchBacking() {
        let wanted = pattern.backing?.transpose ?? 0
        guard pattern.backing != nil, wanted != backingAsked else { return }
        backingAsked = wanted
        pitching?.cancel()
        let recorded = backingRecorded
        pitching = Task { [weak self] in
            let shifted = await Task.detached {
                try? BackingPitch.shifted(recorded.samples, sampleRate: recorded.sampleRate, semitones: wanted)
            }.value
            guard let self, !Task.isCancelled, let shifted else { return }
            self.backingSamples = shifted
            self.renderer.loadBacking(shifted)
        }
    }

    /// The loop may have been deleted in Analyze while this mode was away.
    private func checkBacking() {
        guard let id = pattern.backing?.loop, library?.savedLoop(id) == nil else { return }
        // Not the loop the pattern names, so `loadBacking` looks for it again and finds none.
        backingLoaded = nil
        loadBacking()
    }

    // MARK: Saving

    /// The pattern is kept, and has not changed since. Which scene is on screen is not a
    /// change: looking at the other scene leaves a saved pattern saved.
    var isSaved: Bool {
        guard savedPattern != nil, let savedAs else { return false }
        return savedAs == pattern || savedAs == pattern.showingScene(savedAs.sceneIndex)
    }

    /// Keep the pattern: as a new saved pattern, or over the one it was opened from.
    func save() {
        guard let library, !isSaved else { return }
        do {
            if let savedPattern {
                try savedPattern.update(from: pattern)
                try library.commit()
            } else {
                savedPattern = try library.save(pattern)
            }
            savedAs = pattern
            notice = nil
            keepWorking()
        } catch {
            notice = "The pattern could not be saved."
        }
    }

    /// Put a saved pattern on the pads. Undo goes back to what was there.
    func open(_ saved: SavedPattern) {
        guard let library else { return }
        do {
            let opened = try library.pattern(of: saved)
            replace(with: opened)
            savedPattern = saved
            savedAs = opened
            keepWorking()
        } catch {
            notice = "That pattern could not be opened."
        }
    }

    /// Start again from an empty pattern. Undo goes back to what was there.
    func startNew() {
        replace(with: PlayPattern())
        savedPattern = nil
        savedAs = nil
        keepWorking()
    }

    private func replace(with new: PlayPattern) {
        releaseHeld()
        disarm()
        notice = nil
        if new != pattern {
            history.remember(pattern)
            replacedAt = history.count
            send(new)
        }
        motionOpen = false
        selectedTrack = 0
    }

    /// Give a saved pattern the player's name, or with nothing typed its default.
    func rename(_ saved: SavedPattern, to text: String) {
        guard let library else { return }
        let name = LoopName.cleaned(text)
        guard name != saved.name else { return }
        saved.name = name
        do {
            try library.commit()
        } catch {
            notice = "The new name could not be saved."
        }
    }

    /// Remove a saved pattern. The one on the pads stays there, unsaved.
    func delete(_ saved: SavedPattern) {
        if saved.id == savedPattern?.id {
            savedPattern = nil
            savedAs = nil
        }
        library?.delete(saved)
        keepWorking()
    }

    /// The pattern changed: say nothing stale, and keep it for the next launch once the
    /// changes pause, so a run of taps is one write.
    private func patternChanged() {
        notice = nil
        autosave?.cancel()
        autosave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.keepWorking() }
        }
    }

    /// Write the pattern where the next launch finds it.
    private func keepWorking() {
        autosave?.cancel()
        autosave = nil
        library?.saveWorking(WorkingPattern(pattern: pattern, saved: savedPattern?.id))
    }

    /// The tempo, the length and the meter are a backing loop's while there is one.
    func setTempo(_ tempo: Double) {
        guard !isBacked else { return }
        apply(pattern.withTempo(tempo.rounded()), run: "tempo")
    }

    func setSwing(_ swing: Double) { apply(pattern.withSwing(swing), run: "swing") }

    /// Growing repeats the loop from its start; shrinking keeps the first bars.
    func setBars(_ bars: Int) {
        guard !isBacked else { return }
        apply(pattern.resized(bars: bars))
    }

    /// Empties the loop: steps counted in one meter mean nothing in another.
    func setMeter(_ meter: Meter) {
        guard !isBacked else { return }
        apply(pattern.withMeter(meter))
    }

    func toggleMetronome() {
        metronomeOn.toggle()
        renderer.send(.setMetronome(metronomeOn))
    }

    // MARK: Layers

    /// The selected layer plays notes, not drums.
    var selectedIsSynth: Bool { pattern.tracks[selectedTrack].lens == .synth }

    /// The selected layer's sound is a texture: held and swept on the surface, which it has in
    /// the pads' place for as long as it is the layer's sound.
    var selectedIsTexture: Bool { pattern.isTexture(selectedTrack) }

    /// The surface is in the pads' place: opened on a synth layer, or always for a texture.
    var showsMotion: Bool { motionOpen || selectedIsTexture }

    /// A layer can be added: there is room, and the scale its pads need is known.
    var canAddLayer: Bool { pattern.nextTrack != nil && scale != nil }

    func selectLayer(_ index: Int) {
        guard pattern.tracks.indices.contains(index), index != selectedTrack else { return }
        releaseHeld()
        disarm()
        motionOpen = false
        selectedTrack = index
    }

    /// Add a layer and give it the pads.
    func addLayer() {
        guard canAddLayer else { return }
        apply(pattern.addingTrack())
        selectLayer(pattern.tracks.count - 1)
    }

    func setMuted(_ muted: Bool, layer: Int) { apply(pattern.settingTrack(layer) { $0.muted = muted }) }

    func setVolume(_ volume: Double, layer: Int) {
        apply(pattern.settingTrack(layer) { $0.volume = Float(volume) }, run: "volume \(layer)")
    }

    /// How much of a layer goes to the echo, 0 to 1.
    func setEcho(_ send: Double, layer: Int) {
        apply(pattern.settingTrack(layer) { $0.echo = Float(send) }, run: "echo \(layer)")
    }

    /// Change the pattern's effects: the echo's time and tail, and the reverb. A slider is many
    /// of these and one undo, by the name of what it moves.
    func setEffects(_ name: String, _ change: (inout PlayEffects) -> Void) {
        var effects = pattern.fx
        change(&effects)
        apply(pattern.withEffects(effects), run: "effects \(name)")
    }

    /// Another sound for a synth layer, or another kit for the drums. The engine builds new
    /// voices, so notes ringing stop.
    func setPatch(_ patch: Int, layer: Int) {
        releaseHeld()
        apply(pattern.settingTrack(layer) { $0.patch = patch })
    }

    /// Move everything a synth layer plays up or down by semitones, as it sounds: the notes in
    /// the loop stay as written. Presses one after another are one undo.
    func setTranspose(_ semitones: Int, layer: Int) {
        releaseHeld()
        apply(pattern.settingTrack(layer) { $0.transpose = semitones }, run: "transpose \(layer)")
    }

    /// Move the selected layer's pads up or down an octave. The notes in the loop stay.
    func shiftOctave(by octaves: Int) {
        releaseHeld()
        apply(pattern.settingTrack(selectedTrack) { $0.octave += octaves })
    }

    /// Lay the synth pads out in another key. The notes in the loop stay.
    func setKey(_ key: PadKey) {
        guard scales[key.id] != nil else { return }
        releaseHeld()
        apply(pattern.withKey(tonic: key.tonic, mode: key.mode))
    }

    /// The scales the pads can be laid out in, by soundscape's names and in its order: the
    /// seven modes, major first, then the pentatonics.
    var scaleNames: [String] {
        var seen = Set<String>()
        return keyNames.map(\.mode).filter { seen.insert($0).inserted }
    }

    /// The same tonic in another scale.
    func setScale(_ mode: String) {
        guard let key = keyNames.first(where: { $0.tonic == pattern.tonic && $0.mode == mode }) else { return }
        setKey(key)
    }

    /// The scale of the pattern's key, once the analysis script has given it.
    var scale: PlayScale? { scales["\(pattern.tonic) \(pattern.mode)"] }

    /// The pattern's key by name, "Eb major".
    var keyName: String {
        keyNames.first { $0.tonic == pattern.tonic && $0.mode == pattern.mode }?.name ?? ""
    }

    /// Let go of every note a finger holds: the pads are about to mean something else.
    private func releaseHeld() {
        for (_, note) in held { renderer.send(.noteOff(track: UInt8(note.track), note: note.note)) }
        held = [:]
        motionEnded()
    }

    // MARK: Scenes

    /// The scene on screen, 0 for A and 1 for B: the one the pads, the step editor, the motion
    /// surface and Erase all work on.
    var scene: Int { pattern.sceneIndex }

    /// Put the other scene on screen. The first time, it is a copy of this one. A loop going
    /// round plays on in the scene it is in until it next starts; a stopped one changes at once.
    /// This is not an edit: undo does not step back through it, though undoing an edit brings
    /// back the scene the edit was made in.
    func switchScene() {
        releaseHeld()
        disarm()
        send(pattern.switchingScene())
    }

    /// The scene on screen changed: until the loop next starts, it is still playing the other.
    private func watchScene() {
        sceneWatcher?.cancel()
        sceneWatcher = nil
        sceneIsWaiting = isPlaying && isRunning
        guard sceneIsWaiting else { return }
        sceneWatcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard let self, !Task.isCancelled else { return }
                if !self.isPlaying || !self.isRunning || self.renderer.clock().scene == self.pattern.sceneIndex {
                    self.sceneIsWaiting = false
                    return
                }
            }
        }
    }

    // MARK: Motion

    /// Steps of the selected layer that have motion recorded.
    var motionCount: Int { pattern.motionCount(track: selectedTrack) }

    /// Swap the selected layer's pads for the motion surface, or back. Choosing another layer
    /// brings the pads back too.
    func showMotion(_ shown: Bool) {
        releaseHeld()
        motionOpen = shown && selectedIsSynth
    }

    /// A finger landed or moved on the motion surface: the selected layer's filter goes there
    /// at once, and with Record on and the loop going round, each step that passes while the
    /// finger is down keeps where it was. With Erase on, the touch takes the layer's motion away.
    /// On a texture the finger also holds the layer's note, the key's tonic in the layer's
    /// octave, as a finger on the first pad would: it sounds until the finger lifts, starts a
    /// stopped loop and, with Record on, is written as long as it was held.
    func motionMoved(_ point: Motion) {
        guard isRunning, selectedIsSynth, !motionSpent else { return }
        if motionTouch == nil {
            if isErasing {
                apply(pattern.clearingMotion(track: selectedTrack))
                if eraseHeld { erasedWhileHeld = true } else { disarm() }
                motionSpent = true
                return
            }
            motionRun += 1
            motionTrack = selectedTrack
            motionStep = nil
            // A finger held still sends no moves, and the steps passing under it are still its.
            motionWriter = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(30))
                    if !Task.isCancelled { self?.writeMotion() }
                }
            }
        }
        let landed = motionTouch == nil
        motionTouch = point
        renderer.send(.touchMotion(track: UInt8(motionTrack), motion: point))
        // After the filter has been sent where the finger is, so the note starts from there.
        if landed, selectedIsTexture {
            textureHeld = true
            padDown(0)
        }
        writeMotion()
    }

    /// The finger lifted: the filter goes back to what is recorded, or to rest.
    func motionEnded() {
        motionSpent = false
        if textureHeld {
            textureHeld = false
            padUp(0)
        }
        guard motionTouch != nil else { return }
        motionWriter?.cancel()
        motionWriter = nil
        motionTouch = nil
        renderer.send(.touchMotion(track: UInt8(motionTrack), motion: nil))
    }

    /// Take the selected layer's recorded motion away. Its notes stay.
    func clearMotion() { apply(pattern.clearingMotion(track: selectedTrack)) }

    /// Keep the finger's place on the step being heard, and on any the last look missed.
    private func writeMotion() {
        guard isRecording, let point = motionTouch, let heard = heardFrame(),
            pattern.tracks.indices.contains(motionTrack)
        else { return }
        let count = pattern.stepCount
        let step = PlayGrid.place(heardFrame: heard, timing: pattern.timing)
        var steps = [step]
        if let last = motionStep {
            let passed = (step - last + count) % count
            if passed > 1, passed <= Self.motionCatchUp { steps = (1...passed).map { (last + $0) % count } }
        }
        motionStep = step
        apply(pattern.settingMotion(point, track: motionTrack, steps: steps), run: "motion \(motionRun)")
    }

    /// Steps a touch may fill in behind itself when the main thread was late looking.
    private static let motionCatchUp = 4

    // MARK: Undo, erase, record

    var canUndo: Bool { history.canUndo }

    /// Go back one edit: a hit, a cleared pad, a setting, a layer.
    func undo() {
        guard let before = history.undo() else { return }
        releaseHeld()
        disarm()
        send(before)
        selectedTrack = min(selectedTrack, pattern.tracks.count - 1)
        if !selectedIsSynth { motionOpen = false }
        // Back past an open or a new: this pattern is no longer the saved one's, so saving it
        // must not write over that. (Once the history is full the depth stops counting and this
        // can come early; the cost is a second saved copy, never a lost one.)
        if let replacedAt, history.count < replacedAt {
            self.replacedAt = nil
            savedPattern = nil
            savedAs = nil
        }
    }

    func toggleRecording() { isRecording.toggle() }

    // MARK: Step editor

    /// The hit of one of the selected layer's notes on a step, if it has one.
    func stepHit(note: UInt8, step: Int) -> Hit? {
        pattern.hit(track: selectedTrack, step: step, note: note)
    }

    /// Turn a step of the selected layer on or off for a note.
    func toggleStep(note: UInt8, step: Int) {
        apply(pattern.toggling(Hit(note: note), track: selectedTrack, step: step))
    }

    /// How hard a step of the selected layer plays a note. A drag is many of these and one undo.
    func setStepVelocity(_ velocity: Int, note: UInt8, step: Int) {
        apply(
            pattern.settingVelocity(velocity, track: selectedTrack, step: step, note: note),
            run: "velocity \(selectedTrack) \(step) \(note)")
    }

    /// How often a step of the selected layer plays a note, as passes in a hundred; 100 is always.
    func setStepChance(_ percent: Int, note: UInt8, step: Int) {
        apply(pattern.settingChance(percent, track: selectedTrack, step: step, note: note))
    }

    /// How many times a step of the selected layer sounds a note, 1 to 4.
    func setStepRatchet(_ times: Int, note: UInt8, step: Int) {
        apply(pattern.settingRatchet(times, track: selectedTrack, step: step, note: note))
    }

    // MARK: Generators

    /// How many steps of the first bar hold a note of the selected layer: where a fill starts.
    func fillCount(note: UInt8) -> Int { pattern.hitsInFirstBar(track: selectedTrack, note: note) }

    /// Write a note of the selected layer as an even rhythm in every bar: `hits` to the bar,
    /// moved `shift` steps later. Trying one count after another is one undo.
    func fill(note: UInt8, hits: Int, shift: Int) {
        apply(
            pattern.filling(track: selectedTrack, note: note, hits: hits, rotation: shift),
            run: "fill \(selectedTrack) \(note)")
    }

    /// The selected layer has hits to change.
    var canEvolve: Bool { pattern.tracks[selectedTrack].hitCount > 0 }

    /// Change the selected layer a little: a few hits moved, dropped, copied, or played harder
    /// or softer. Each press is its own undo.
    func evolve() {
        apply(PlayGenerators.evolve(pattern, track: selectedTrack, amount: Self.evolveAmount, seed: .random(in: 0 ... .max)))
    }

    /// The share of a layer's hits one Evolve changes.
    private static let evolveAmount = 0.2

    // MARK: Repeat

    /// The selected layer's note repeat.
    var arp: Arp { arps[selectedTrack] }

    /// Change the selected layer's repeat. Notes under a finger are let go: they would mean
    /// something else.
    func setArp(_ new: Arp) {
        guard new != arp else { return }
        releaseHeld()
        arps[selectedTrack] = new
        renderer.send(.setArp(track: UInt8(selectedTrack), arp: new))
        collectWhileRepeating()
    }

    func toggleRepeat() {
        var new = arp
        new.isOn.toggle()
        setArp(new)
    }

    /// A repeat may be playing: the loop is going round and some layer's repeat is on.
    private var mayRepeat: Bool { isPlaying && isRunning && arps.contains { $0.isOn } }

    /// Keep collecting what the repeats play for as long as there may be any. The engine plays
    /// them on its own thread; this asks a few times a step, which is soon enough for the pads
    /// and the ring to show them.
    private func collectWhileRepeating() {
        guard collector == nil, mayRepeat else { return }
        // Anything left from before the loop last stopped belongs to no hold of now.
        _ = renderer.takeGenerated()
        collector = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.mayRepeat else { break }
                self.collectRepeats()
                try? await Task.sleep(for: .milliseconds(30))
            }
            self?.collector = nil
        }
    }

    /// Write the notes the repeats have played into the loop, if the player is recording. They
    /// sounded already, and their steps have passed, so the engine plays them from the next pass.
    private func collectRepeats() {
        let played = renderer.takeGenerated()
        guard isRecording, !played.isEmpty else { return }
        var new = pattern
        for note in played { new = new.adding(note.hit, track: Int(note.track), step: Int(note.step)) }
        apply(new, run: "repeat \(repeatRun)")
    }

    /// Erasing: the next tap on a pad takes its hits out of the loop.
    var isErasing: Bool { eraseHeld || eraseArmed }

    /// A finger came down on Erase. While it stays, tapped pads are erased.
    func eraseDown() {
        wasArmed = eraseArmed
        disarm()
        eraseHeld = true
        erasedWhileHeld = false
    }

    /// The finger lifted. If it erased pads, that was all. Otherwise this was a tap: the first
    /// arms Erase for a few seconds, and a second while it is armed empties the layer.
    func eraseUp() {
        guard eraseHeld else { return }
        eraseHeld = false
        if erasedWhileHeld { return }
        if wasArmed {
            apply(pattern.clearing(track: selectedTrack))
            return
        }
        eraseArmed = true
        disarming = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.eraseArmed = false }
        }
    }

    private func disarm() {
        disarming?.cancel()
        disarming = nil
        eraseArmed = false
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
        // A transposed layer sounds the same degrees of the scale that far up, and its pads are
        // named for what is heard: that scale, as soundscape spells it.
        let tonic = pattern.tonic + (track.transpose ?? 0)
        guard let sounding = scales["\(((tonic % 12) + 12) % 12) \(pattern.mode)"] else { return [] }
        return (0..<Self.padCount).map { sounding.name(pad: $0, tonic: tonic, octave: track.octave) }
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
        collectWhileRepeating()
    }

    /// The taps the ring is still answering. Not observed: the ring reads it as it draws.
    @ObservationIgnored let ringTaps = RingTaps()
    /// The step the tap being handled was written to, if it was written.
    @ObservationIgnored private var tapStep: Int?

    /// A finger came down on a pad: sound it now and write it to the step nearest what the
    /// player was hearing. The first tap of a stopped loop starts it, with that hit on step 0.
    /// `loudness` runs from 0 to 1.
    func padDown(_ pad: Int, loudness: Double = 0.8) {
        defer { tapStep = nil }
        let notes = padNotes
        guard isRunning, notes.indices.contains(pad) else { return }
        if isErasing {
            apply(pattern.clearing(track: selectedTrack, note: notes[pad]))
            if eraseHeld { erasedWhileHeld = true } else { disarm() }
            return
        }
        let track = UInt8(selectedTrack)
        // Whichever way the pad is played from here, the ring answers the tap.
        defer { ripple(loudness: loudness) }
        let velocity = UInt8(70 + (min(max(loudness, 0), 1) * 57).rounded())
        let hit = Hit(note: notes[pad], velocity: velocity)
        if arp.isOn {
            // The engine holds the note and plays it on the steps of the repeat, which needs the
            // loop going round: a stopped loop starts, whether or not Record is on.
            if !held.values.contains(where: \.isRepeat) { repeatRun += 1 }
            held[pad] = Held(track: selectedTrack, note: hit.note, step: -1, since: audio.now(), isRepeat: true)
            if !isPlaying {
                _ = renderer.takeGenerated()
                isPlaying = true
                renderer.send(.noteOn(track: track, note: hit.note, velocity: velocity))
                renderer.send(.setPlaying(true))
            } else {
                renderer.send(.noteOn(track: track, note: hit.note, velocity: velocity))
            }
            collectWhileRepeating()
            return
        }
        renderer.send(.noteOn(track: track, note: hit.note, velocity: velocity))
        guard isRecording else {
            // Sounded and nothing more: `padUp` lets a synth note go.
            held[pad] = Held(track: selectedTrack, note: hit.note, step: -1, since: audio.now())
            return
        }
        let step: Int
        if isPlaying {
            let heard = renderer.clock().heardFrame(at: audio.now(), outputLatency: audio.outputLatency)
            step = PlayGrid.place(heardFrame: heard, timing: pattern.timing)
        } else {
            step = 0
        }
        tapStep = step
        held[pad] = Held(track: selectedTrack, note: hit.note, step: step, since: audio.now())
        history.remember(pattern)
        pattern = pattern.adding(hit, track: selectedTrack, step: step)
        patternChanged()
        // `live`: the engine passes over it once if its step is about to come round, so the
        // tap is not heard twice.
        renderer.send(.addHit(track: track, step: UInt16(step), hit: hit, live: true))
        if !isPlaying {
            isPlaying = true
            renderer.send(.setPlaying(true))
        }
    }

    /// Put a ripple on the ring for a tap on the pads' layer: on the step the tap was written
    /// to, or with nothing written where the loop is being heard.
    private func ripple(loudness: Double) {
        let timing = pattern.timing
        let frame = tapStep.map { Double(timing.triggerFrame($0)) } ?? (isPlaying ? heardFrame() ?? 0 : 0)
        ringTaps.add(layer: selectedTrack, fraction: frame / Double(max(1, timing.loopFrames)), loudness: loudness)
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
        // The same edit as the tap that wrote the note: one undo takes both.
        apply(pattern.adding(longer, track: note.track, step: note.step), remembered: false)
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
        Log.audio.notice("Interruption ended without resume: Create paused")
    }

    func audioReturned() {
        guard prepared, !isSuspended, !isPaused else { return }
        do {
            try audio.resume()
            failure = nil
        } catch {
            Log.audio.error("Create audio did not restart: \(error, privacy: .public)")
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
            Log.audio.notice("Create audio rebuilt after a media services reset")
        } catch {
            Log.audio.error("Create audio did not rebuild: \(error, privacy: .public)")
            failure = "The audio could not start. Close other audio apps and try again."
        }
        isRunning = audio.isRunning
        breaks.watchRoutes(audio.routeChanges())
    }
}
