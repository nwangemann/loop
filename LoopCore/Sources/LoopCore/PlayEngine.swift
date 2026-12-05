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
    private var muted: [Bool]
    private var leftGains: [Float]
    private var rightGains: [Float]

    /// Hits by track, step and slot; `counts` says how many slots of a step are in use.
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
    private var scratch: [Float]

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
        muted = [Bool](repeating: false, count: Self.maxTracks)
        leftGains = [Float](repeating: 0, count: Self.maxTracks)
        rightGains = [Float](repeating: 0, count: Self.maxTracks)
        hits = [Hit](repeating: Hit(note: 0), count: Self.maxTracks * Self.maxSteps * Self.slots)
        counts = [UInt8](repeating: 0, count: Self.maxTracks * Self.maxSteps)
        skips = [Bool](repeating: false, count: Self.maxTracks * Self.maxSteps * Self.slots)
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
        scratch = [Float](repeating: 0, count: Self.chunk)
        load(pattern)
    }

    // MARK: Loading (main thread)

    /// Replace the whole pattern. For changes of structure (another pattern, a new length or
    /// meter); it may allocate, so it is not for the audio thread. A playing loop keeps its
    /// place, counted in steps.
    public mutating func load(_ pattern: PlayPattern) {
        let oldFramesPerStep = timing.framesPerStep
        tempo = pattern.tempo
        meter = pattern.meter
        bars = pattern.bars
        swing = pattern.swing
        timing = PlayTiming(tempo: tempo, meter: meter, bars: bars, swing: swing, sampleRate: sampleRate)
        frame = Int(Double(frame) / oldFramesPerStep * timing.framesPerStep) % max(1, timing.loopFrames)
        nextStep = firstStep(from: frame)

        trackCount = min(pattern.tracks.count, Self.maxTracks)
        for index in counts.indices { counts[index] = 0 }
        for index in skips.indices { skips[index] = false }
        for track in 0..<trackCount {
            let source = pattern.tracks[track]
            lenses[track] = source.lens
            octaves[track] = source.octave
            muted[track] = source.muted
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
            for (step, stepHits) in source.steps.prefix(min(timing.stepCount, Self.maxSteps)).enumerated() {
                for hit in stepHits.prefix(Self.slots) { store(hit, track: track, step: step) }
            }
        }
    }

    /// The hits the engine holds for one step. For tests and checks, not the audio thread.
    public func hits(track: Int, step: Int) -> [Hit] {
        guard track < trackCount, step < timing.stepCount else { return [] }
        let base = slot(track, step)
        return Array(hits[base..<base + Int(counts[track * Self.maxSteps + step])])
    }

    // MARK: Commands (audio thread)

    public mutating func apply(_ command: PlayCommand) {
        switch command {
        case let .noteOn(track, note, velocity):
            guard Int(track) < trackCount else { return }
            sound(track: Int(track), note: note, velocity: velocity, gateFrames: nil)
        case let .noteOff(track, note):
            // Drums ring out by themselves; a synth note held by hand is let go.
            let track = Int(track)
            guard track < trackCount, lenses[track] == .synth else { return }
            for index in track * Self.voices..<(track + 1) * Self.voices
            where synths[index].isHeld && synths[index].note == note {
                synths[index].release()
            }
        case let .addHit(track, step, hit, live):
            let track = Int(track), step = Int(step)
            guard track < trackCount, step < timing.stepCount else { return }
            let index = store(hit, track: track, step: step)
            skips[index] = live && isAboutToFire(step)
        case let .removeHit(track, step, note):
            remove(note: note, track: Int(track), step: Int(step))
        case let .clearTrack(track):
            guard Int(track) < trackCount else { return }
            let first = Int(track) * Self.maxSteps
            for index in first..<first + Self.maxSteps { counts[index] = 0 }
            for index in first * Self.slots..<(first + Self.maxSteps) * Self.slots { skips[index] = false }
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
            // A skip is a promise about the pass under way; stopping ends that pass. Starting
            // keeps them: the tap that starts the loop marks step 0 before it.
            if !playing { for index in skips.indices { skips[index] = false } }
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
                let stop = nextStep < timing.stepCount ? timing.triggerFrame(nextStep) : timing.loopFrames
                count = min(count, stop - frame)
            }
            mix(
                left: UnsafeMutableBufferPointer(rebasing: left[done..<done + count]),
                right: UnsafeMutableBufferPointer(rebasing: right[done..<done + count]))
            done += count
            if isPlaying {
                frame += count
                if frame >= timing.loopFrames {
                    frame = 0
                    nextStep = 0
                    loopCount += 1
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
                    for index in track * Self.voices..<(track + 1) * Self.voices where synths[index].isSounding {
                        if !sounding {
                            vDSP_vclr(mono, 1, length)
                            sounding = true
                        }
                        synths[index].render(into: bus)
                    }
                }
                // A muted track's voices still run down, unheard, so unmuting never plays a tail.
                guard sounding, !muted[track] else { continue }
                var leftGain = leftGains[track], rightGain = rightGains[track]
                vDSP_vsma(mono, 1, &leftGain, left, 1, left, 1, length)
                vDSP_vsma(mono, 1, &rightGain, right, 1, right, 1, length)
            }
            guard barClick.isSounding || beatClick.isSounding else { return }
            vDSP_vclr(mono, 1, length)
            barClick.render(into: bus)
            beatClick.render(into: bus)
            vDSP_vadd(mono, 1, left, 1, left, 1, length)
            vDSP_vadd(mono, 1, right, 1, right, 1, length)
        }
    }

    /// Sound everything on `step`: its hits on every track that is not muted, and the click.
    private mutating func fire(_ step: Int) {
        for track in 0..<trackCount {
            let base = slot(track, step)
            for index in base..<base + Int(counts[track * Self.maxSteps + step]) {
                if skips[index] {
                    skips[index] = false
                } else if !muted[track] {
                    // A sequenced note lets go a tenth of a step before its length is up, so
                    // repeated notes are heard as separate.
                    let gate = (Double(max(hits[index].length, 1)) - 0.1) * timing.framesPerStep
                    sound(track: track, note: hits[index].note, velocity: hits[index].velocity, gateFrames: Int(gate))
                }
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

    /// Start a note. `gateFrames` is how long the sequencer holds a synth note; nil is a note
    /// held by hand until its `noteOff`.
    private mutating func sound(track: Int, note: UInt8, velocity: UInt8, gateFrames: Int?) {
        if lenses[track] == .synth {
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

    // MARK: The grid

    private func slot(_ track: Int, _ step: Int) -> Int {
        (track * Self.maxSteps + step) * Self.slots
    }

    /// Put a hit on a step: in place of one with the same note, else in a free slot, else in
    /// place of the step's oldest. Returns where it went.
    @discardableResult
    private mutating func store(_ hit: Hit, track: Int, step: Int) -> Int {
        let base = slot(track, step)
        let count = Int(counts[track * Self.maxSteps + step])
        for index in base..<base + count where hits[index].note == hit.note {
            hits[index] = hit
            return index
        }
        if count < Self.slots {
            hits[base + count] = hit
            skips[base + count] = false
            counts[track * Self.maxSteps + step] = UInt8(count + 1)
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
        let base = slot(track, step)
        let count = Int(counts[track * Self.maxSteps + step])
        guard let found = (base..<base + count).first(where: { hits[$0].note == note }) else { return }
        for index in found..<base + count - 1 {
            hits[index] = hits[index + 1]
            skips[index] = skips[index + 1]
        }
        skips[base + count - 1] = false
        counts[track * Self.maxSteps + step] = UInt8(count - 1)
    }

    /// Whether the sequencer will reach `step` within the length of one step from now: the
    /// case in which a hit just played by hand would be heard a second time.
    private func isAboutToFire(_ step: Int) -> Bool {
        let trigger = timing.triggerFrame(step)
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
