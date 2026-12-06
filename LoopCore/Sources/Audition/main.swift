// Writes the play mode's sounds as WAV files, to listen to without the app:
//
//     swift run --package-path LoopCore -c release Audition <folder>
//
// One file for each drum pad (three hits, soft to loud), one for the whole kit, one for each
// synth patch (single notes low to high, then a chord), and a short demo pattern played twice.
import Foundation
import LoopCore

let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "audition", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let rate = PlayTiming.sampleRate

/// Runs an engine by a script of timed commands and collects what it plays, in mono.
struct Take {
    var engine: PlayEngine
    var samples: [Float] = []

    init(_ pattern: PlayPattern = PlayPattern()) {
        engine = PlayEngine(pattern: pattern)
    }

    mutating func run(_ seconds: Double) {
        let frames = Int(seconds * rate)
        var left = [Float](repeating: 0, count: frames)
        var right = left
        left.withUnsafeMutableBufferPointer { left in
            right.withUnsafeMutableBufferPointer { right in engine.render(left: left, right: right) }
        }
        samples += zip(left, right).map { 0.5 * ($0 + $1) }
    }

    func write(_ name: String) throws {
        let url = folder.appendingPathComponent(name + ".wav")
        try LoopFile.write(Audio(samples: samples, sampleRate: rate), to: url)
        print(url.path)
    }
}

func slug(_ name: String) -> String { name.lowercased().replacingOccurrences(of: " ", with: "-") }

// Drums: each pad alone, then the kit in order.
for (index, kit) in DrumKit.all.enumerated() {
    var pattern = PlayPattern()
    pattern.tracks[0].patch = index
    var whole = Take(pattern)
    for (pad, patch) in kit.pads.enumerated() {
        var take = Take(pattern)
        for velocity in [60, 100, 127] as [UInt8] {
            take.engine.apply(.noteOn(track: 0, note: UInt8(pad), velocity: velocity))
            take.run(0.75)
        }
        take.run(1.5)
        try take.write("drum-\(slug(kit.name))-\(pad)-\(slug(patch.name))")
        whole.engine.apply(.noteOn(track: 0, note: UInt8(pad), velocity: 110))
        whole.run(0.6)
    }
    whole.run(1.5)
    try whole.write("kit-\(slug(kit.name))")
}

// Synth patches: C2, C3, C4, G4, C5 one at a time, then a C major chord, held and released.
for (index, patch) in SynthPatch.all.enumerated() {
    var pattern = PlayPattern()
    pattern.tracks = [PlayPattern.Track(lens: .synth, patch: index, stepCount: pattern.stepCount)]
    var take = Take(pattern)
    for note in [36, 48, 60, 67, 72] as [UInt8] {
        take.engine.apply(.noteOn(track: 0, note: note, velocity: 110))
        take.run(0.5)
        take.engine.apply(.noteOff(track: 0, note: note))
        take.run(0.25)
    }
    for note in [60, 64, 67] as [UInt8] { take.engine.apply(.noteOn(track: 0, note: note, velocity: 100)) }
    take.run(2)
    for note in [60, 64, 67] as [UInt8] { take.engine.apply(.noteOff(track: 0, note: note)) }
    take.run(2)
    try take.write("synth-\(index)-\(slug(patch.name))")
}

// A demo: two bars at 100 with drums, bass and keys, bounced and played twice.
var demo = PlayPattern(tempo: 100, bars: 2, swing: 0.12)
demo.tracks.append(PlayPattern.Track(lens: .synth, patch: 1, stepCount: demo.stepCount))
demo.tracks.append(PlayPattern.Track(lens: .synth, patch: 4, volume: 0.7, pan: 0.3, stepCount: demo.stepCount))
for step in 0..<32 {
    if step.isMultiple(of: 2) { demo = demo.adding(Hit(note: 2, velocity: step % 4 == 0 ? 100 : 60), track: 0, step: step) }
    if [0, 10, 16, 19, 26].contains(step) { demo = demo.adding(Hit(note: 0, velocity: 120), track: 0, step: step) }
    if [4, 12, 20, 28].contains(step) { demo = demo.adding(Hit(note: 1, velocity: 110), track: 0, step: step) }
}
demo = demo.adding(Hit(note: 3, velocity: 90), track: 0, step: 30)
demo = demo.adding(Hit(note: 4, velocity: 90), track: 0, step: 28)
// Bass: A, A, F, G. Keys: Am, F, G chords.
for (step, note, length) in [(0, 33, 3), (6, 33, 2), (10, 45, 2), (16, 29, 3), (22, 29, 2), (24, 31, 3), (30, 31, 2)] {
    demo = demo.adding(Hit(note: UInt8(note), velocity: 110, length: UInt8(length)), track: 1, step: step)
}
for (step, notes) in [(0, [57, 60, 64]), (7, [57, 60, 64]), (16, [53, 57, 60]), (24, [55, 59, 62]), (27, [55, 59, 62])] {
    for note in notes {
        demo = demo.adding(Hit(note: UInt8(note), velocity: 90, length: 4), track: 2, step: step)
    }
}
let loop = PlayBounce.render(demo)
var twice = Take()
twice.samples = loop.samples + loop.samples
try twice.write("demo-loop")
