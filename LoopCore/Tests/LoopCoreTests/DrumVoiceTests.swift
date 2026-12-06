import Foundation
import Testing

@testable import LoopCore

/// `frames` of a voice, rendered in blocks of `block` frames from silence.
private func render(_ voice: inout DrumVoice, frames: Int, block: Int = 512) -> [Float] {
    var out = [Float](repeating: 0, count: frames)
    out.withUnsafeMutableBufferPointer { buffer in
        var done = 0
        while done < frames {
            let count = min(block, frames - done)
            voice.render(into: UnsafeMutableBufferPointer(rebasing: buffer[done..<done + count]))
            done += count
        }
    }
    return out
}

/// Magnitudes of one Hann frame of `samples`, and the width of a bin in Hz.
private func spectrum(_ samples: [Float], from start: Int, size: Int) -> (magnitudes: [Double], bin: Double) {
    (Spectrum(size: size).magnitudes(of: samples.map(Double.init), from: start), PlayTiming.sampleRate / Double(size))
}

@Suite struct DrumVoiceTests {
    static let kits = Array(DrumKit.all.indices)
    /// Every pad of every kit.
    static let pads = kits.flatMap { kit in (0..<DrumKit.padCount).map { (kit, $0) } }

    private func voice(_ pad: Int, kit: Int = 0) -> DrumVoice {
        DrumVoice(patch: DrumKit.all[kit].pads[pad], pad: pad)
    }

    /// The longest of a patch's decays, in seconds.
    private func longestDecay(_ patch: DrumPatch) -> Double {
        max(patch.toneLevel > 0 ? patch.toneDecay : 0, patch.noiseLevel > 0 ? patch.noiseDecay : 0)
    }

    /// A saved pattern keeps its kit by its place in the list, so the list only grows at its end.
    @Test func theKitsKeepTheirPlaces() {
        #expect(DrumKit.all.map(\.name) == ["Classic", "Tight", "Deep"])
    }

    @Test(arguments: kits) func aKitHasEightNamedPads(kit: Int) {
        let pads = DrumKit.all[kit].pads
        #expect(pads.count == DrumKit.padCount)
        #expect(Set(pads.map(\.name)).count == DrumKit.padCount)
        for patch in pads {
            #expect(patch.partials.count <= DrumVoice.maxPartials)
            #expect(patch.level <= 1)
        }
    }

    /// The pads mean the same in every kit, so a loop survives a change of kit.
    @Test(arguments: kits) func aKitKeepsThePadsOrder(kit: Int) {
        #expect(DrumKit.all[kit].pads.prefix(7).map(\.name) == DrumKit.classic.pads.prefix(7).map(\.name))
    }

    @Test(arguments: pads) func silentUntilHit(kit: Int, pad: Int) {
        var voice = voice(pad, kit: kit)
        #expect(render(&voice, frames: 1000).allSatisfy { $0 == 0 })
        #expect(!voice.isSounding)
    }

    @Test(arguments: pads) func soundsFromItsFirstFrame(kit: Int, pad: Int) {
        var voice = voice(pad, kit: kit)
        voice.trigger(velocity: 127)
        #expect(render(&voice, frames: 64)[0] != 0)
    }

    /// An envelope reaches the floor (0.0005) after 7.6 of its decays; the voice then stops, and
    /// what it renders after that is exact silence.
    @Test(arguments: pads) func diesAwayAndStops(kit: Int, pad: Int) {
        var voice = voice(pad, kit: kit)
        voice.trigger(velocity: 127)
        let settle = Int(8 * longestDecay(voice.patch) * PlayTiming.sampleRate) + 4800
        let out = render(&voice, frames: settle + 4800)
        #expect(out[settle...].allSatisfy { $0 == 0 })
        #expect(!voice.isSounding)
        // And it was fading, not cut: quiet for the last decay before it stopped.
        let late = Int(6 * longestDecay(voice.patch) * PlayTiming.sampleRate) + 4800
        #expect(out[late...].allSatisfy { abs($0) < 0.01 })
    }

    @Test(arguments: pads) func staysInRange(kit: Int, pad: Int) {
        var voice = voice(pad, kit: kit)
        voice.trigger(velocity: 127)
        let out = render(&voice, frames: 48_000)
        #expect(out.allSatisfy { abs($0) <= 1 && $0.isFinite })
        #expect(out.contains { abs($0) > 0.05 })
    }

    /// The same hit gives the same samples, whatever played before and whatever the block size.
    @Test(arguments: pads) func aHitIsAlwaysTheSame(kit: Int, pad: Int) {
        var first = voice(pad, kit: kit)
        first.trigger(velocity: 100)
        let once = render(&first, frames: 9000, block: 512)

        var second = voice(pad, kit: kit)
        second.trigger(velocity: 40)
        _ = render(&second, frames: 777, block: 64)
        second.trigger(velocity: 100)
        #expect(render(&second, frames: 9000, block: 4099) == once)
    }

    @Test func aSofterHitIsQuieter() {
        var loud = voice(0)
        var soft = voice(0)
        loud.trigger(velocity: 127)
        soft.trigger(velocity: 50)
        let peak: ([Float]) -> Float = { $0.map(abs).max() ?? 0 }
        #expect(peak(render(&soft, frames: 4800)) < 0.5 * peak(render(&loud, frames: 4800)))
    }

    /// Choking fades the open hat out within a few milliseconds, without a jump.
    @Test func chokingFadesQuickly() {
        var open = voice(3)
        open.trigger(velocity: 127)
        let before = render(&open, frames: 2400)
        open.choke()
        let after = render(&open, frames: 2400)
        #expect(after[960...].allSatisfy { $0 == 0 })
        #expect(!open.isSounding)
        // No click: the first choked frame is as close to the last free one as its neighbours were.
        let step = abs(after[0] - before[2399])
        let usual = zip(before.dropFirst(), before).map { abs($0 - $1) }.max() ?? 0
        #expect(step <= usual)
    }

    @Test(arguments: kits) func theHatsShareAChokeGroupAndNothingElseDoes(kit: Int) {
        let groups = DrumKit.all[kit].pads.map(\.choke)
        #expect(groups[2] == groups[3] && groups[2] != 0)
        #expect(groups.enumerated().filter { $0.offset != 2 && $0.offset != 3 }.allSatisfy { $0.element == 0 })
    }

    /// After its pitch has fallen, the kick is a low thump.
    @Test(arguments: kits) func theKickSettlesBelow100Hz(kit: Int) {
        var kick = voice(0, kit: kit)
        kick.trigger(velocity: 127)
        let (magnitudes, bin) = spectrum(render(&kick, frames: 16_384), from: 4800, size: 8192)
        let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] }!
        #expect(Double(peak) * bin < 100)
        #expect(Double(peak) * bin > 30)
    }

    @Test(arguments: kits) func theClosedHatIsBright(kit: Int) {
        var hat = voice(2, kit: kit)
        hat.trigger(velocity: 127)
        let (magnitudes, bin) = spectrum(render(&hat, frames: 4096), from: 0, size: 2048)
        let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] }!
        #expect(Double(peak) * bin > 5000)
        let energy = magnitudes.map { $0 * $0 }
        let high = energy.enumerated().filter { Double($0.offset) * bin > 5000 }.reduce(0) { $0 + $1.element }
        #expect(high > 0.8 * energy.reduce(0, +))
    }

    /// A clap is several bursts: the noise comes back up after first falling away.
    @Test func theClapHasBursts() {
        var clap = voice(4)
        clap.trigger(velocity: 127)
        let out = render(&clap, frames: 2400).map(abs)
        let gap = Int(0.011 * PlayTiming.sampleRate)
        let level: (Int) -> Float = { start in out[start..<start + 96].max() ?? 0 }
        // Just before the second burst is quieter than just after it starts.
        #expect(level(gap - 100) < 0.6 * level(gap + 48))
    }
}

@Suite struct PlayFilterTests {
    /// The level of a sine of `hertz` after the filter has settled.
    private func gain(_ mode: PlayFilter.Mode, cutoff: Double, at hertz: Double) -> Double {
        var filter = PlayFilter(mode: mode, cutoff: cutoff, q: 0.707)
        var peak = 0.0
        for frame in 0..<9600 {
            let out = filter.process(sin(2 * .pi * hertz * Double(frame) / PlayTiming.sampleRate))
            if frame > 4800 { peak = max(peak, abs(out)) }
        }
        return peak
    }

    @Test func lowPassKeepsLowsAndCutsHighs() {
        #expect(abs(gain(.lowPass, cutoff: 1000, at: 100) - 1) < 0.02)
        #expect(abs(gain(.lowPass, cutoff: 1000, at: 1000) - 0.707) < 0.02)
        #expect(gain(.lowPass, cutoff: 1000, at: 8000) < 0.03)
    }

    @Test func highPassKeepsHighsAndCutsLows() {
        #expect(abs(gain(.highPass, cutoff: 1000, at: 10_000) - 1) < 0.03)
        #expect(gain(.highPass, cutoff: 1000, at: 100) < 0.02)
    }

    @Test func bandPassPeaksAtItsCentre() {
        let centre = gain(.bandPass, cutoff: 1000, at: 1000)
        #expect(centre > gain(.bandPass, cutoff: 1000, at: 250))
        #expect(centre > gain(.bandPass, cutoff: 1000, at: 4000))
    }

    @Test func staysStableAtTheEdges() {
        var filter = PlayFilter(mode: .lowPass, cutoff: 1_000_000, q: 50)
        var seed: UInt32 = 1
        for _ in 0..<48_000 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let out = filter.process(Double(seed >> 8) / 8_388_608 - 1)
            #expect(out.isFinite && abs(out) < 100)
        }
        filter.tune(cutoff: 0, q: 0)
        #expect(filter.process(1).isFinite)
    }

    @Test func resetForgets() {
        var filter = PlayFilter(mode: .lowPass, cutoff: 500)
        let first = filter.process(1)
        _ = filter.process(-0.3)
        filter.reset()
        #expect(filter.process(1) == first)
    }
}
