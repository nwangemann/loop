import Accelerate
import Foundation

/// A change to the play engine small enough to make while it plays. Commands are plain values,
/// so the main thread can queue them for the audio thread.
public enum PlayCommand: Sendable, Equatable {
    /// A pad touched: sound now.
    case noteOn(track: UInt8, note: UInt8, velocity: UInt8)
    case noteOff(track: UInt8, note: UInt8)
    /// Write a hit to the grid. `live` says the player has just been heard playing it, so the
    /// sequencer must not sound it again if the step is about to come round.
    case addHit(track: UInt8, step: UInt16, hit: Hit, live: Bool)
    case removeHit(track: UInt8, step: UInt16, note: UInt8)
    case clearTrack(UInt8)
    case setTempo(Double)
    case setSwing(Double)
    /// Starting always starts from the top of the loop.
    case setPlaying(Bool)
    case setMetronome(Bool)
    case setTrack(track: UInt8, patch: UInt8, octave: Int8, volume: Float, pan: Float, muted: Bool)
    case allNotesOff
    /// A layer's note repeat. While it is on, the layer's `noteOn` holds a note for the repeat
    /// and does not sound it: the engine plays the held notes on the steps of its rate.
    case setArp(track: UInt8, arp: Arp)
    /// Put a point of motion on a step of a layer, or with nil take it away.
    case setMotion(track: UInt8, step: UInt16, motion: Motion?)
    case clearMotion(UInt8)
    /// A finger is on the motion surface: the layer's filter goes where it is, whatever is
    /// recorded, until nil says the finger has lifted.
    case touchMotion(track: UInt8, motion: Motion?)
    /// The echo's time in steps and how much of each echo goes round again.
    case setEcho(steps: UInt8, feedback: Float)
    /// How much of a layer goes to the echo, 0 to 1.
    case setSend(track: UInt8, echo: Float)
    /// Semitones a synth layer sounds above where its notes are written. Notes held by hand on
    /// the layer are let go, since their `noteOff` would no longer find them.
    case setTranspose(track: UInt8, semitones: Int8)
    /// The backing loop's volume, 0 to 1, and whether it is muted.
    case setBacking(volume: Float, muted: Bool)
    /// Put scene 0 (A) or 1 (B) on screen: the commands that follow edit it, and the loop
    /// plays it from its next start, or at once while stopped.
    case setScene(UInt8)
    /// Make the scene that is not on screen a copy of the one that is.
    case copyScene
}

/// The play mode's sound: a step sequencer and the voices it fires, rendered into two buffers.
///
/// It is a plain value with no audio framework in it, so tests render it to arrays. `apply` and
/// `render` run on the audio thread and allocate nothing: every array is sized in `init` or
/// `load`, which belong to the main thread. Steps fire on exact frames (`PlayTiming`), and the
/// loop is the same samples every pass.
public struct PlayEngine: Sendable {
    private static let maxTracks = PlayPattern.maxTracks
    private static let maxSteps = PlayPattern.maxSteps
    private static let slots = PlayPattern.slotsPerStep
    private static let scenes = PlayPattern.sceneNames.count
    private static let pads = DrumKit.padCount
    private static let voices = SynthVoice.voicesPerTrack
    /// Frames mixed at a time; longer renders are done in pieces.
    private static let chunk = 1024
    /// Output below this passes unchanged; above it is bent to stay under 1.
    private static let knee: Float = 0.7

    public let sampleRate: Double
    public private(set) var timing: PlayTiming
    public private(set) var isPlaying = false
    /// Frames into the loop of the next frame to render.
    public private(set) var frame = 0
    /// Times the loop has wrapped since it last started.
    public private(set) var loopCount = 0
    public private(set) var metronomeOn = false

    private var tempo: Double
    private var meter: Meter
    private var bars: Int
    private var swing: Double
    /// The next step the sequencer will fire; `timing.stepCount` once the last has fired.
    private var nextStep = 0

    private var trackCount = 0
    private var lenses: [Lens]
    private var kits: [Int]
    private var octaves: [Int]
    private var transposes: [Int]
    private var muted: [Bool]
    private var leftGains: [Float]
    private var rightGains: [Float]

    /// The scene the commands edit, which is the one on screen, and the scene the loop is
    /// playing. They differ only from a change of scene until the loop next starts: the scene
    /// waiting is always the one being edited, so there is nothing else to remember.
    public private(set) var editScene = 0
    public private(set) var playScene = 0

    /// Hits by scene, track, step and slot; `counts` says how many slots of a step are in use.
    private var hits: [Hit]
    private var counts: [UInt8]
    /// Slots the sequencer passes over once, then clears (see `PlayCommand.addHit`).
    private var skips: [Bool]

    /// Eight drum voices for each track, used by the tracks whose lens is drums.
    private var drums: [DrumVoice]
    /// Six synth voices for each track, used by the tracks whose lens is synth.
    private var synths: [SynthVoice]
    /// The synth patch each track's voices were built for; -1 before the first.
    private var patches: [Int]
    /// Counts synth notes started, so the oldest can be found.
    private var noteCount = 0
    private var barClick: DrumVoice
    private var beatClick: DrumVoice
    /// Three stretches of `chunk` frames: a layer's sound, and what goes to the echo, left and
    /// right.
    private var scratch: [Float]
    /// A recorded loop played under the pattern, one pass of it to one pass of the pattern;
    /// empty for none. Replaced only by `setBacking`, on the main thread.
    private var backing: [Float] = []
    private var backingGain = PlayEngine.backingCentre * 0.8
    private var backingMuted = false
    /// The gain the backing is at now: it follows the gain wanted a few milliseconds behind,
    /// so a stop, a start or a mute does not click.
    private var backingLevel: Float = 0
    /// Where in the backing the next frame is read, kept for the fade after a stop.
    private var backingAt = 0.0
    /// A layer in the centre is at this gain in each channel, and so is the backing.
    private static let backingCentre: Float = 0.707_106_77
    /// The share of the way to the wanted gain covered each frame: about 5 ms to settle.
    private static let backingSlew: Float = 0.004

    /// The echo: what was sent to it one delay ago comes out, and goes back in a little
    /// quieter. Two lines in one array, left then right, each `echoCapacity` long and used as a
    /// ring of `echoFrames`, so the time between echoes is a number of steps at any tempo.
    private var echoLine: [Float]
    private let echoCapacity: Int
    private var echoFrames = 1
    private var echoAt = 0
    private var echoSteps = PlayEffects().echoSteps
    private var echoFeedback = PlayEffects().echoFeedback
    private var echoSends: [Float]
    /// Something has been sent since the lines were last emptied: there may be echoes to play.
    private var echoRings = false
    /// The longest time between echoes, in seconds; a slower one is held to it.
    private static let echoSeconds = 4.0

    /// The later sounds of the ratchets on the step that last fired, each waiting for its
    /// frame. They all fall before the next step, so the most there can be is known.
    private struct Pending {
        var frame = 0
        var track: UInt8 = 0
        var note: UInt8 = 0
        var velocity: UInt8 = 0
        var gate = 0
    }

    private static let pendingCapacity = maxTracks * slots * (Hit.ratchetRange.upperBound - 1)
    private var pending: [Pending]
    private var pendingCount = 0

    /// Each scene's and track's recorded motion by step: the points, and which steps have one.
    private var motionPoints: [Motion]
    private var motionSet: [Bool]
    private var motionCounts: [Int]
    /// The point a finger holds each track's filter at, while one does.
    private var touches: [Motion]
    private var touched: [Bool]

    /// The stretch of a track's motion the loop is in: the line between the recorded point
    /// behind and the one ahead, found when the loop enters it and kept until it leaves.
    private struct Stretch {
        var isKnown = false
        var start = 0
        var end = 0
        var from = Motion.rest
        var to = Motion.rest
    }

    private var stretches: [Stretch]

    /// Each track's note repeat, the notes held for it, and the turns it has taken since the
    /// first of them was pressed.
    private var arps: [Arp]
    private var held: [ArpHeld]
    private var ticks: [Int]
    /// The notes the repeats have played and nobody has collected yet.
    private var generated: [PlayGenerated]
    public private(set) var generatedCount = 0
    /// Repeats the engine remembers until they are collected; later ones are not remembered.
    public static let generatedCapacity = 64

    public init(pattern: PlayPattern = PlayPattern(), sampleRate: Double = PlayTiming.sampleRate) {
        self.sampleRate = sampleRate
        tempo = pattern.tempo
        meter = pattern.meter
        bars = pattern.bars
        swing = pattern.swing
        timing = PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing, sampleRate: sampleRate)
        lenses = [Lens](repeating: .drums, count: Self.maxTracks)
        kits = [Int](repeating: -1, count: Self.maxTracks)
        octaves = [Int](repeating: 4, count: Self.maxTracks)
        transposes = [Int](repeating: 0, count: Self.maxTracks)
        muted = [Bool](repeating: false, count: Self.maxTracks)
        leftGains = [Float](repeating: 0, count: Self.maxTracks)
        rightGains = [Float](repeating: 0, count: Self.maxTracks)
        let cells = Self.scenes * Self.maxTracks * Self.maxSteps
        hits = [Hit](repeating: Hit(note: 0), count: cells * Self.slots)
        counts = [UInt8](repeating: 0, count: cells)
        skips = [Bool](repeating: false, count: cells * Self.slots)
        drums = (0..<Self.maxTracks * Self.pads).map {
            DrumVoice(patch: DrumKit.classic.pads[$0 % Self.pads], pad: $0 % Self.pads, sampleRate: sampleRate)
        }
        synths = (0..<Self.maxTracks * Self.voices).map { _ in
            SynthVoice(patch: SynthPatch.all[0], sampleRate: sampleRate)
        }
        patches = [Int](repeating: 0, count: Self.maxTracks)
        let click = { (hertz: Double) in
            DrumVoice(
                patch: DrumPatch(
                    name: "Click", tone: .sine, startHz: hertz, endHz: hertz, toneDecay: 0.02, toneLevel: 1, level: 0.5),
                sampleRate: sampleRate)
        }
        barClick = click(1600)
        beatClick = click(1000)
        scratch = [Float](repeating: 0, count: 3 * Self.chunk)
        echoCapacity = Int(Self.echoSeconds * sampleRate)
        echoLine = [Float](repeating: 0, count: 2 * echoCapacity)
        echoSends = [Float](repeating: 0, count: Self.maxTracks)
        pending = [Pending](repeating: Pending(), count: Self.pendingCapacity)
        motionPoints = [Motion](repeating: .rest, count: cells)
        motionSet = [Bool](repeating: false, count: cells)
        motionCounts = [Int](repeating: 0, count: Self.scenes * Self.maxTracks)
        touches = [Motion](repeating: .rest, count: Self.maxTracks)
        touched = [Bool](repeating: false, count: Self.maxTracks)
        stretches = [Stretch](repeating: Stretch(), count: Self.maxTracks)
        arps = [Arp](repeating: Arp(), count: Self.maxTracks)
        held = [ArpHeld](repeating: ArpHeld(), count: Self.maxTracks)
        ticks = [Int](repeating: 0, count: Self.maxTracks)
        generated = [PlayGenerated](
            repeating: PlayGenerated(track: 0, step: 0, hit: Hit(note: 0)), count: Self.generatedCapacity)
        load(pattern)
    }

    // MARK: Loading (main thread)

    /// Replace the whole pattern. For changes of structure (another pattern, a new length or
    /// meter); it may allocate, so it is not for the audio thread. A playing loop keeps its
    /// place, counted in steps, and plays the scene on screen from there: a change of scene
    /// that was waiting for the loop's start does not wait.
    public mutating func load(_ pattern: PlayPattern) {
        let oldFramesPerStep = timing.framesPerStep
        tempo = pattern.tempo
        meter = pattern.meter
        bars = pattern.bars
        swing = pattern.swing
        timing = PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing, sampleRate: sampleRate)
        frame = Int(Double(frame) / oldFramesPerStep * timing.framesPerStep) % max(1, timing.loopFrames)
        nextStep = firstStep(from: frame)
        pendingCount = 0
        echoSteps = pattern.fx.echoSteps
        echoFeedback = pattern.fx.echoFeedback
        timeEcho()
        if let backing = pattern.backing {
            backingGain = Self.backingCentre * backing.volume
            backingMuted = backing.muted
        }

        trackCount = min(pattern.tracks.count, Self.maxTracks)
        // A layer that is gone takes its repeat with it; one added later starts without.
        for track in trackCount..<Self.maxTracks {
            arps[track] = Arp()
            held[track] = ArpHeld()
            touched[track] = false
            echoSends[track] = 0
        }
        for index in motionSet.indices { motionSet[index] = false }
        for index in motionCounts.indices { motionCounts[index] = 0 }
        for track in 0..<Self.maxTracks { stretches[track].isKnown = false }
        editScene = pattern.sceneIndex
        playScene = editScene
        for index in counts.indices { counts[index] = 0 }
        for index in skips.indices { skips[index] = false }
        for track in 0..<trackCount {
            let source = pattern.tracks[track]
            lenses[track] = source.lens
            octaves[track] = source.octave
            transposes[track] = source.lens == .synth ? source.transpose ?? 0 : 0
            muted[track] = source.muted
            echoSends[track] = min(max(source.echo ?? 0, 0), 1)
            setGains(track, volume: source.volume, pan: source.pan)
            if source.lens == .synth {
                let patch = min(max(source.patch, 0), SynthPatch.all.count - 1)
                if patches[track] != patch {
                    patches[track] = patch
                    for index in track * Self.voices..<(track + 1) * Self.voices {
                        synths[index] = SynthVoice(patch: SynthPatch.all[patch], sampleRate: sampleRate)
                    }
                }
            }
            if source.lens == .drums {
                let kit = min(max(source.patch, 0), DrumKit.all.count - 1)
                if kits[track] != kit {
                    kits[track] = kit
                    for pad in 0..<Self.pads {
                        drums[track * Self.pads + pad] = DrumVoice(
                            patch: DrumKit.all[kit].pads[pad], pad: pad, sampleRate: sampleRate)
                    }
                }
            }
            fill(scene: editScene, track: track, steps: source.steps, motion: source.lens == .synth ? source.motion : nil)
            if let other = pattern.other, other.indices.contains(track) {
                fill(
                    scene: 1 - editScene, track: track, steps: other[track].steps,
                    motion: source.lens == .synth ? other[track].motion : nil)
            }
        }
    }

    /// Write one layer's part of a scene into the grid, which `load` has emptied.
    private mutating func fill(scene: Int, track: Int, steps: [[Hit]], motion: [Motion?]?) {
        let count = min(timing.stepCount, Self.maxSteps)
        for (step, stepHits) in steps.prefix(count).enumerated() {
            for hit in stepHits.prefix(Self.slots) { store(hit, scene: scene, track: track, step: step) }
        }
        if let motion {
            for (step, point) in motion.prefix(count).enumerated() {
                setMotion(point, scene: scene, track: track, step: step)
            }
        }
    }

    /// The repeats played since the last call, oldest first. It allocates: for the main thread
    /// and tests. The audio thread reads them with `generated(_:)` and `forgetGenerated()`.
    public mutating func takeGenerated() -> [PlayGenerated] {
        defer { generatedCount = 0 }
        return Array(generated[0..<generatedCount])
    }

    public func generated(_ index: Int) -> PlayGenerated { generated[index] }

    public mutating func forgetGenerated() { generatedCount = 0 }

    /// The hits the engine holds for one step, in the scene on screen or the one named. For
    /// tests and checks, not the audio thread.
    public func hits(track: Int, step: Int, scene: Int? = nil) -> [Hit] {
        let scene = scene ?? editScene
        guard track < trackCount, step < timing.stepCount, scene >= 0, scene < Self.scenes else { return [] }
        let base = slot(scene, track, step)
        return Array(hits[base..<base + Int(counts[cell(scene, track, step)])])
    }

    /// Where a track's filter is at the frame about to be rendered: under a finger, else along
    /// its recorded motion while the loop plays, else at rest. For tests and checks.
    public func motion(track: Int) -> Motion {
        guard track < trackCount else { return .rest }
        if touched[track] { return touches[track] }
        guard isPlaying, motionCounts[playScene * Self.maxTracks + track] > 0 else { return .rest }
        let stretch = stretch(track)
        return PlayPattern.ramp(from: stretch.from, to: stretch.to, start: stretch.start, end: stretch.end, frame: frame)
            .motion()
    }

    // MARK: Commands (audio thread)

    public mutating func apply(_ command: PlayCommand) {
        switch command {
        case let .noteOn(track, note, velocity):
            let track = Int(track)
            guard track < trackCount else { return }
            if arps[track].isOn {
                // Held for the repeat, which sounds it on its next step.
                if held[track].count == 0 { ticks[track] = 0 }
                held[track].press(note: note, velocity: velocity)
            } else {
                sound(track: track, note: note, velocity: velocity, gateFrames: nil)
            }
        case let .noteOff(track, note):
            let track = Int(track)
            guard track < trackCount else { return }
            if arps[track].isOn { held[track].release(note: note) }
            // Drums ring out by themselves; a synth note held by hand is let go.
            guard lenses[track] == .synth else { return }
            let note = sounding(note, track: track)
            for index in track * Self.voices..<(track + 1) * Self.voices
            where synths[index].isHeld && synths[index].note == note {
                synths[index].release()
            }
        case let .addHit(track, step, hit, live):
            let track = Int(track), step = Int(step)
            guard track < trackCount, step < timing.stepCount else { return }
            let index = store(hit, scene: editScene, track: track, step: step)
            skips[index] = live && isAboutToFire(step)
        case let .removeHit(track, step, note):
            remove(note: note, track: Int(track), step: Int(step))
        case let .clearTrack(track):
            guard Int(track) < trackCount else { return }
            let first = cell(editScene, Int(track), 0)
            for index in first..<first + Self.maxSteps { counts[index] = 0 }
            for index in first * Self.slots..<(first + Self.maxSteps) * Self.slots { skips[index] = false }
        case let .setMotion(track, step, motion):
            guard Int(track) < trackCount, Int(step) < timing.stepCount else { return }
            setMotion(motion, scene: editScene, track: Int(track), step: Int(step))
        case let .clearMotion(track):
            let track = Int(track)
            guard track < trackCount else { return }
            var index = cell(editScene, track, 0)
            let end = index + Self.maxSteps
            while index < end {
                motionSet[index] = false
                index += 1
            }
            motionCounts[editScene * Self.maxTracks + track] = 0
            stretches[track].isKnown = false
        case let .setScene(scene):
            guard Int(scene) < Self.scenes else { return }
            editScene = Int(scene)
            // Stopped, or exactly at the loop's start with nothing of this pass sounded yet,
            // there is nothing to wait for.
            if !isPlaying || (frame == 0 && nextStep == 0) { takeUpScene() }
        case .copyScene:
            copyScene()
        case let .touchMotion(track, motion):
            let track = Int(track)
            guard track < Self.maxTracks else { return }
            touched[track] = motion != nil
            if let motion { touches[track] = motion }
        case let .setTempo(value):
            tempo = min(max(value, PlayPattern.tempoRange.lowerBound), PlayPattern.tempoRange.upperBound)
            retime()
        case let .setSwing(value):
            swing = min(max(value, PlayPattern.swingRange.lowerBound), PlayPattern.swingRange.upperBound)
            retime()
        case let .setPlaying(playing):
            guard playing != isPlaying else { return }
            isPlaying = playing
            frame = 0
            nextStep = 0
            loopCount = 0
            pendingCount = 0
            takeUpScene()
            forgetStretches()
            // A skip is a promise about the pass under way; stopping ends that pass. Starting
            // keeps them: the tap that starts the loop marks step 0 before it.
            if !playing {
                for index in skips.indices { skips[index] = false }
                for track in 0..<Self.maxTracks { held[track] = ArpHeld() }
            }
        case let .setMetronome(on):
            metronomeOn = on
        case let .setTrack(track, _, octave, volume, pan, isMuted):
            // A new kit or patch needs new voices, which `load` builds: it is not changed here.
            let track = Int(track)
            guard track < trackCount else { return }
            octaves[track] = Int(octave)
            muted[track] = isMuted
            setGains(track, volume: volume, pan: pan)
        case .allNotesOff:
            for index in drums.indices { drums[index].choke() }
            for index in synths.indices { synths[index].choke() }
            barClick.choke()
            beatClick.choke()
            pendingCount = 0
            for track in 0..<Self.maxTracks {
                held[track] = ArpHeld()
                touched[track] = false
            }
            emptyEcho()
        case let .setEcho(steps, feedback):
            echoSteps = Int(steps)
            echoFeedback = min(max(feedback, PlayEffects.feedbackRange.lowerBound), PlayEffects.feedbackRange.upperBound)
            timeEcho()
        case let .setSend(track, echo):
            guard Int(track) < trackCount else { return }
            echoSends[Int(track)] = min(max(echo, 0), 1)
        case let .setTranspose(track, semitones):
            let track = Int(track)
            guard track < trackCount, lenses[track] == .synth else { return }
            for index in track * Self.voices..<(track + 1) * Self.voices where synths[index].isHeld {
                synths[index].release()
            }
            transposes[track] = Int(semitones)
        case let .setBacking(volume, isMuted):
            backingGain = Self.backingCentre * min(max(volume, 0), 1)
            backingMuted = isMuted
        case let .setArp(track, arp):
            let track = Int(track)
            guard track < Self.maxTracks else { return }
            arps[track] = Arp(isOn: arp.isOn, rate: arp.rate, mode: arp.mode, octaves: arp.octaves)
            if !arp.isOn { held[track] = ArpHeld() }
        }
    }

    // MARK: Rendering (audio thread)

    /// Fill both buffers (the same length) with the next frames.
    public mutating func render(left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>) {
        let frames = min(left.count, right.count)
        guard frames > 0, let leftStart = left.baseAddress, let rightStart = right.baseAddress else { return }
        vDSP_vclr(leftStart, 1, vDSP_Length(frames))
        vDSP_vclr(rightStart, 1, vDSP_Length(frames))
        var done = 0
        while done < frames {
            var count = min(frames - done, Self.chunk)
            if isPlaying {
                if nextStep < timing.stepCount, timing.triggerFrame(nextStep) <= frame {
                    fire(nextStep)
                    nextStep += 1
                    continue
                }
                var stop = nextStep < timing.stepCount ? timing.triggerFrame(nextStep) : timing.loopFrames
                if pendingCount > 0 {
                    let due = soundPending()
                    if due <= frame { continue }
                    stop = min(stop, due)
                }
                count = min(count, stop - frame)
            }
            mix(
                left: UnsafeMutableBufferPointer(rebasing: left[done..<done + count]),
                right: UnsafeMutableBufferPointer(rebasing: right[done..<done + count]))
            mixBacking(left: leftStart + done, right: rightStart + done, count: count)
            done += count
            if isPlaying {
                frame += count
                if frame >= timing.loopFrames {
                    frame = 0
                    nextStep = 0
                    loopCount += 1
                    // The loop's start: a scene that was waiting plays from this frame.
                    takeUpScene()
                    forgetStretches()
                }
            }
        }
        Self.hold(leftStart, frames)
        Self.hold(rightStart, frames)
    }

    /// Apply the ceiling to a buffer; one pass to find its peak, and no more if that is under
    /// the knee, which it nearly always is.
    private static func hold(_ samples: UnsafeMutablePointer<Float>, _ count: Int) {
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(count))
        guard peak > knee else { return }
        var index = 0
        while index < count {
            samples[index] = ceiling(samples[index])
            index += 1
        }
    }

    /// Unchanged up to the knee, then bent so that nothing goes past 1.
    static func ceiling(_ x: Float) -> Float {
        let size = abs(x)
        guard size > knee else { return x }
        let bent = knee + (1 - knee) * tanh((size - knee) / (1 - knee))
        return x < 0 ? -bent : bent
    }

    /// Add every sounding voice's next frames to the buffers.
    private mutating func mix(left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>) {
        let count = left.count
        // The closure below works on the engine's voices, so the scratch buffer is moved out of
        // the engine while it is borrowed (an empty array allocates nothing) and put back after.
        var borrowed: [Float] = []
        swap(&borrowed, &scratch)
        defer { swap(&borrowed, &scratch) }
        borrowed.withUnsafeMutableBufferPointer { scratch in
            guard count > 0, let mono = scratch.baseAddress, let left = left.baseAddress, let right = right.baseAddress
            else { return }
            let bus = UnsafeMutableBufferPointer(start: mono, count: count)
            let length = vDSP_Length(count)
            let sendLeft = mono + Self.chunk, sendRight = mono + 2 * Self.chunk
            var sent = false
            for track in 0..<trackCount {
                var sounding = false
                switch lenses[track] {
                case .drums:
                    for index in track * Self.pads..<(track + 1) * Self.pads where drums[index].isSounding {
                        if !sounding {
                            vDSP_vclr(mono, 1, length)
                            sounding = true
                        }
                        drums[index].render(into: bus)
                    }
                case .synth:
                    var ramp = MotionRamp.rest
                    for index in track * Self.voices..<(track + 1) * Self.voices where synths[index].isSounding {
                        if !sounding {
                            vDSP_vclr(mono, 1, length)
                            sounding = true
                            ramp = motionRamp(track)
                        }
                        synths[index].render(into: bus, motion: ramp)
                    }
                }
                // A muted track's voices still run down, unheard, so unmuting never plays a tail.
                guard sounding, !muted[track] else { continue }
                var leftGain = leftGains[track], rightGain = rightGains[track]
                vDSP_vsma(mono, 1, &leftGain, left, 1, left, 1, length)
                vDSP_vsma(mono, 1, &rightGain, right, 1, right, 1, length)
                // What the layer sends to the echo, from where it sits between left and right.
                let send = echoSends[track]
                guard send > 0 else { continue }
                if !sent {
                    vDSP_vclr(sendLeft, 1, length)
                    vDSP_vclr(sendRight, 1, length)
                    sent = true
                }
                leftGain *= send
                rightGain *= send
                vDSP_vsma(mono, 1, &leftGain, sendLeft, 1, sendLeft, 1, length)
                vDSP_vsma(mono, 1, &rightGain, sendRight, 1, sendRight, 1, length)
            }
            if sent {
                echoRings = true
            } else if echoRings {
                vDSP_vclr(sendLeft, 1, length)
                vDSP_vclr(sendRight, 1, length)
            }
            if echoRings { echo(left: left, right: right, sendLeft: sendLeft, sendRight: sendRight, count: count) }
            // The click is not a layer: it has no echo.
            if barClick.isSounding || beatClick.isSounding {
                vDSP_vclr(mono, 1, length)
                barClick.render(into: bus)
                beatClick.render(into: bus)
                vDSP_vadd(mono, 1, left, 1, left, 1, length)
                vDSP_vadd(mono, 1, right, 1, right, 1, length)
            }
        }
    }

    // MARK: Backing

    /// Play `samples` under the pattern from now on, or nothing for an empty array: a loop of
    /// audio at any sample rate, one pass of it stretched over exactly one pass of the pattern,
    /// so the two stay together at whatever tempo the pattern is. It may allocate and free, so
    /// it is for the main thread, like `load`.
    public mutating func setBacking(_ samples: [Float]) {
        backing = samples
        backingLevel = 0
        backingAt = 0
    }

    /// Hand the backing out and leave the engine with none, so the caller frees it.
    mutating func takeBacking() -> [Float] {
        var taken: [Float] = []
        swap(&taken, &backing)
        return taken
    }

    /// Frames of backing the engine holds. For tests and checks.
    public var backingFrames: Int { backing.count }

    /// Add the backing's next `count` frames to the output. While the loop plays, the place
    /// read is worked out from the loop's own frame, not counted along, so the backing cannot
    /// drift from the steps and a render is the same however it is cut. Between its samples
    /// it is read along a straight line. It has no echo and is not swept.
    private mutating func mixBacking(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        let total = backing.count
        guard total > 1 else { return }
        let wanted: Float = isPlaying && !backingMuted ? backingGain : 0
        guard wanted > 0 || backingLevel > 0 else { return }
        let step = Double(total) / Double(max(1, timing.loopFrames))
        // Playing, each frame's place is worked out from its own number: counting along from the
        // first frame of a render would round differently in renders cut differently.
        let playing = isPlaying
        let first = Double(frame)
        var position = playing ? first * step : backingAt
        var level = backingLevel
        let slew = Self.backingSlew
        // Moved out while it is read, as the scratch buffer is: nothing is copied or allocated.
        var borrowed: [Float] = []
        swap(&borrowed, &backing)
        defer { swap(&borrowed, &backing) }
        borrowed.withUnsafeBufferPointer { samples in
            guard let source = samples.baseAddress else { return }
            var index = 0
            while index < count {
                level += (wanted - level) * slew
                var whole = Int(position)
                let part = Float(position - Double(whole))
                if whole >= total { whole %= total }
                let next = whole + 1 == total ? 0 : whole + 1
                let sample = (source[whole] + (source[next] - source[whole]) * part) * level
                left[index] += sample
                right[index] += sample
                index += 1
                position = playing ? (first + Double(index)) * step : position + step
            }
        }
        // Faded right out: exact silence from here, and nothing more to do until it plays.
        backingLevel = wanted == 0 && level < 0.0001 ? 0 : level
        backingAt = position.truncatingRemainder(dividingBy: Double(total))
    }

    // MARK: Echo

    /// Add the echoes due over the next `count` frames to the output, and put what was sent,
    /// with a share of those echoes, into the lines to come round again. The lines are worked
    /// on in runs that stop at the ring's end, so each frame reads what was written exactly
    /// one delay before it, however the render is cut.
    private mutating func echo(
        left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, sendLeft: UnsafeMutablePointer<Float>,
        sendRight: UnsafeMutablePointer<Float>, count: Int
    ) {
        let frames = echoFrames, capacity = echoCapacity
        var at = echoAt
        var feedback = echoFeedback
        echoLine.withUnsafeMutableBufferPointer { line in
            guard let base = line.baseAddress, frames > 0 else { return }
            var done = 0
            while done < count {
                let run = min(count - done, frames - at)
                let length = vDSP_Length(run)
                let lineLeft = base + at, lineRight = base + capacity + at
                vDSP_vadd(lineLeft, 1, left + done, 1, left + done, 1, length)
                vDSP_vadd(lineRight, 1, right + done, 1, right + done, 1, length)
                vDSP_vsma(lineLeft, 1, &feedback, sendLeft + done, 1, lineLeft, 1, length)
                vDSP_vsma(lineRight, 1, &feedback, sendRight + done, 1, lineRight, 1, length)
                at += run
                if at >= frames { at = 0 }
                done += run
            }
        }
        echoAt = at
    }

    /// Set the time between echoes from the tempo. A new time empties the lines: what is in
    /// them was timed for the old one.
    private mutating func timeEcho() {
        let wanted = min(max(Int((Double(echoSteps) * timing.framesPerStep).rounded()), 1), echoCapacity)
        guard wanted != echoFrames else { return }
        echoFrames = wanted
        emptyEcho()
    }

    private mutating func emptyEcho() {
        echoAt = 0
        guard echoRings else { return }
        echoRings = false
        echoLine.withUnsafeMutableBufferPointer { line in
            guard let base = line.baseAddress else { return }
            vDSP_vclr(base, 1, vDSP_Length(line.count))
        }
    }

    /// Sound the ratchets whose frame has come, and give the frame of the earliest still
    /// waiting (`Int.max` with none). A sound that has gone is replaced by the last in the list.
    private mutating func soundPending() -> Int {
        var earliest = Int.max
        var index = 0
        while index < pendingCount {
            let next = pending[index]
            if next.frame <= frame {
                if !muted[Int(next.track)] {
                    sound(track: Int(next.track), note: next.note, velocity: next.velocity, gateFrames: next.gate)
                }
                pendingCount -= 1
                pending[index] = pending[pendingCount]
            } else {
                if next.frame < earliest { earliest = next.frame }
                index += 1
            }
        }
        return earliest
    }

    /// Sound everything on `step`: its hits on every track that is not muted, and the click.
    private mutating func fire(_ step: Int) {
        // A ratchet divides the time to the next step, which swing makes longer or shorter.
        let start = timing.triggerFrame(step)
        let span = (step + 1 < timing.stepCount ? timing.triggerFrame(step + 1) : timing.loopFrames) - start
        for track in 0..<trackCount {
            let base = slot(playScene, track, step)
            for index in base..<base + Int(counts[cell(playScene, track, step)]) {
                if skips[index] {
                    skips[index] = false
                } else if !muted[track] {
                    let hit = hits[index]
                    guard hit.plays(pass: loopCount, track: track, step: step) else { continue }
                    let sounds = hit.sounds
                    if sounds > 1 {
                        // Each sound of a ratchet lets go before the next.
                        let gate = Int(0.9 * Double(span) / Double(sounds))
                        sound(track: track, note: hit.note, velocity: hit.velocity, gateFrames: gate)
                        var turn = 1
                        while turn < sounds, pendingCount < Self.pendingCapacity {
                            pending[pendingCount] = Pending(
                                frame: start + span * turn / sounds, track: UInt8(track), note: hit.note,
                                velocity: hit.velocity, gate: gate)
                            pendingCount += 1
                            turn += 1
                        }
                        continue
                    }
                    // A sequenced note lets go a tenth of a step before its length is up, so
                    // repeated notes are heard as separate.
                    let gate = (Double(max(hit.length, 1)) - 0.1) * timing.framesPerStep
                    sound(track: track, note: hit.note, velocity: hit.velocity, gateFrames: Int(gate))
                }
            }
            if arps[track].isOn, held[track].count > 0, step.isMultiple(of: arps[track].rate) {
                repeatNotes(track: track, step: step)
            }
        }
        if metronomeOn, step.isMultiple(of: meter.stepsPerBeat) {
            if step.isMultiple(of: meter.stepsPerBar) {
                barClick.trigger(velocity: 127)
            } else {
                beatClick.trigger(velocity: 100)
            }
        }
    }

    /// One turn of a track's repeat, on `step`: a drum layer plays every held pad, a synth layer
    /// the next note of its arpeggio, held until just short of the next turn.
    private mutating func repeatNotes(track: Int, step: Int) {
        let arp = arps[track]
        let notes = held[track]
        let gate = Int((Double(arp.rate) - 0.1) * timing.framesPerStep)
        if lenses[track] == .drums {
            var index = 0
            while index < notes.count {
                play(Hit(note: notes.note(index), velocity: notes.velocity(index)), track: track, step: step, gate: gate)
                index += 1
            }
        } else if let next = Arp.next(notes, tick: ticks[track], mode: arp.mode, octaves: arp.octaves) {
            let length = UInt8(clamping: arp.rate)
            play(Hit(note: next.note, velocity: next.velocity, length: length), track: track, step: step, gate: gate)
        }
        ticks[track] += 1
        held[track].sounded()
    }

    /// Sound a repeated note and remember it for whoever is recording.
    private mutating func play(_ hit: Hit, track: Int, step: Int, gate: Int) {
        sound(track: track, note: hit.note, velocity: hit.velocity, gateFrames: gate)
        guard generatedCount < Self.generatedCapacity else { return }
        generated[generatedCount] = PlayGenerated(track: UInt8(track), step: UInt16(step), hit: hit)
        generatedCount += 1
    }

    /// Start a note. `gateFrames` is how long the sequencer holds a synth note; nil is a note
    /// held by hand until its `noteOff`.
    private mutating func sound(track: Int, note: UInt8, velocity: UInt8, gateFrames: Int?) {
        if lenses[track] == .synth {
            let note = sounding(note, track: track)
            // The voice already on this note, else a free one, else the one that started first.
            let first = track * Self.voices
            var chosen = first
            var found = false
            for index in first..<first + Self.voices where synths[index].isSounding && synths[index].note == note {
                chosen = index
                found = true
                break
            }
            if !found {
                for index in first..<first + Self.voices {
                    if !synths[index].isSounding {
                        chosen = index
                        found = true
                        break
                    }
                    if synths[index].order < synths[chosen].order { chosen = index }
                }
            }
            noteCount += 1
            synths[chosen].trigger(note: note, velocity: velocity, gateFrames: gateFrames, order: noteCount)
            return
        }
        guard Int(note) < Self.pads else { return }
        let first = track * Self.pads
        let group = drums[first + Int(note)].patch.choke
        if group != 0 {
            for index in first..<first + Self.pads where index != first + Int(note) && drums[index].patch.choke == group {
                drums[index].choke()
            }
        }
        drums[first + Int(note)].trigger(velocity: velocity)
    }

    /// The note a synth layer sounds for one written as `note`: moved by the layer's
    /// transposition and held within MIDI's range.
    private func sounding(_ note: UInt8, track: Int) -> UInt8 {
        UInt8(min(max(Int(note) + transposes[track], 0), 127))
    }

    /// Semitones a track sounds above where it is written. For tests and checks.
    public func transpose(track: Int) -> Int { track < trackCount ? transposes[track] : 0 }

    // MARK: Motion

    private mutating func setMotion(_ motion: Motion?, scene: Int, track: Int, step: Int) {
        let index = cell(scene, track, step)
        if motionSet[index] != (motion != nil) {
            motionSet[index] = motion != nil
            motionCounts[scene * Self.maxTracks + track] += motion == nil ? -1 : 1
        }
        if let motion { motionPoints[index] = motion }
        stretches[track].isKnown = false
    }

    private mutating func forgetStretches() {
        var track = 0
        while track < Self.maxTracks {
            stretches[track].isKnown = false
            track += 1
        }
    }

    /// The line a track's filter follows over the frames about to be mixed: still under a
    /// finger, along the recorded motion while the loop plays, and at rest otherwise.
    private mutating func motionRamp(_ track: Int) -> MotionRamp {
        if touched[track] { return MotionRamp(touches[track]) }
        guard isPlaying, motionCounts[playScene * Self.maxTracks + track] > 0 else { return .rest }
        var stretch = stretches[track]
        if !stretch.isKnown || frame < stretch.start || frame >= stretch.end {
            stretch = self.stretch(track)
            stretches[track] = stretch
        }
        return PlayPattern.ramp(from: stretch.from, to: stretch.to, start: stretch.start, end: stretch.end, frame: frame)
    }

    /// Find the recorded points either side of where the loop is, each looked for once round
    /// the loop from the step that last fired. The track has at least one.
    private func stretch(_ track: Int) -> Stretch {
        let steps = timing.stepCount
        let base = cell(playScene, track, 0)
        let current = min(max(nextStep - 1, 0), steps - 1)
        var behind = current
        var back = 0
        while back < steps {
            let step = current - back < 0 ? current - back + steps : current - back
            if motionSet[base + step] {
                behind = step
                break
            }
            back += 1
        }
        var ahead = behind
        var forward = 1
        while forward <= steps {
            let step = current + forward >= steps ? current + forward - steps : current + forward
            if motionSet[base + step] {
                ahead = step
                break
            }
            forward += 1
        }
        var start = timing.triggerFrame(behind)
        var end = timing.triggerFrame(ahead)
        if behind > current { start -= timing.loopFrames }
        if ahead <= current { end += timing.loopFrames }
        return Stretch(isKnown: true, start: start, end: end, from: motionPoints[base + behind], to: motionPoints[base + ahead])
    }

    // MARK: The grid

    /// Where a step of a track of a scene is in the arrays that hold one entry a step.
    private func cell(_ scene: Int, _ track: Int, _ step: Int) -> Int {
        (scene * Self.maxTracks + track) * Self.maxSteps + step
    }

    private func slot(_ scene: Int, _ track: Int, _ step: Int) -> Int {
        cell(scene, track, step) * Self.slots
    }

    // MARK: Scenes

    /// Play the scene on screen from here. Called only where the loop starts.
    private mutating func takeUpScene() {
        guard playScene != editScene else { return }
        playScene = editScene
        forgetStretches()
    }

    /// Copy the scene on screen over the other: its hits and its motion. The arrays are their
    /// full size already, so nothing is allocated.
    private mutating func copyScene() {
        let from = cell(editScene, 0, 0), to = cell(1 - editScene, 0, 0)
        let cells = Self.maxTracks * Self.maxSteps
        var index = 0
        while index < cells {
            counts[to + index] = counts[from + index]
            motionSet[to + index] = motionSet[from + index]
            motionPoints[to + index] = motionPoints[from + index]
            index += 1
        }
        index = 0
        while index < cells * Self.slots {
            hits[to * Self.slots + index] = hits[from * Self.slots + index]
            // A skip is a promise about a tap just heard, which the copy was not.
            skips[to * Self.slots + index] = false
            index += 1
        }
        index = 0
        while index < Self.maxTracks {
            motionCounts[(1 - editScene) * Self.maxTracks + index] = motionCounts[editScene * Self.maxTracks + index]
            index += 1
        }
        if playScene != editScene { forgetStretches() }
    }

    /// Put a hit on a step: in place of one with the same note, else in a free slot, else in
    /// place of the step's oldest. Returns where it went.
    @discardableResult
    private mutating func store(_ hit: Hit, scene: Int, track: Int, step: Int) -> Int {
        let base = slot(scene, track, step)
        let place = cell(scene, track, step)
        let count = Int(counts[place])
        for index in base..<base + count where hits[index].note == hit.note {
            hits[index] = hit
            return index
        }
        if count < Self.slots {
            hits[base + count] = hit
            skips[base + count] = false
            counts[place] = UInt8(count + 1)
            return base + count
        }
        for index in base..<base + count - 1 {
            hits[index] = hits[index + 1]
            skips[index] = skips[index + 1]
        }
        hits[base + count - 1] = hit
        skips[base + count - 1] = false
        return base + count - 1
    }

    private mutating func remove(note: UInt8, track: Int, step: Int) {
        guard track < trackCount, step < timing.stepCount else { return }
        let base = slot(editScene, track, step)
        let count = Int(counts[cell(editScene, track, step)])
        guard let found = (base..<base + count).first(where: { hits[$0].note == note }) else { return }
        for index in found..<base + count - 1 {
            hits[index] = hits[index + 1]
            skips[index] = skips[index + 1]
        }
        skips[base + count - 1] = false
        counts[cell(editScene, track, step)] = UInt8(count - 1)
    }

    /// Whether the sequencer will reach `step` within the length of one step from now: the
    /// case in which a hit just played by hand would be heard a second time.
    private func isAboutToFire(_ step: Int) -> Bool {
        let trigger = timing.triggerFrame(step)
        // A hit written to a scene that is waiting for the loop's start is not played before
        // then: only a step on the far side of the seam can be about to come round.
        if playScene != editScene, isPlaying, trigger >= frame { return false }
        // On its very frame, the step has fired already if the sequencer has moved past it.
        if trigger == frame, step < nextStep, isPlaying { return false }
        var ahead = trigger - frame
        if ahead < 0 { ahead += timing.loopFrames }
        return Double(ahead) < timing.framesPerStep
    }

    // MARK: Time

    /// Take up a new tempo or swing, keeping the place in the loop counted in steps. The next
    /// step to fire stays the same: if its frame is now behind, it fires at once.
    private mutating func retime() {
        let old = timing.framesPerStep
        timing = PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing, sampleRate: sampleRate)
        frame = min(Int(Double(frame) / old * timing.framesPerStep), timing.loopFrames - 1)
        // Their frames were counted at the old tempo: the rest of a ratchet under way is dropped.
        pendingCount = 0
        forgetStretches()
        timeEcho()
    }

    private func firstStep(from frame: Int) -> Int {
        (0..<timing.stepCount).first { timing.triggerFrame($0) >= frame } ?? timing.stepCount
    }

    private mutating func setGains(_ track: Int, volume: Float, pan: Float) {
        let angle = (min(max(pan, -1), 1) + 1) * .pi / 4
        leftGains[track] = volume * cos(angle)
        rightGains[track] = volume * sin(angle)
    }
}
