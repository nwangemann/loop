import Foundation
import LoopCore
import Testing

struct LoopNameTests {
    @Test func cleansWhatThePlayerTyped() {
        #expect(LoopName.cleaned("  Verse riff \n") == "Verse riff")
        #expect(LoopName.cleaned("Verse \t  riff") == "Verse riff")
        #expect(LoopName.cleaned("") == nil)
        #expect(LoopName.cleaned("   \n ") == nil)
        let long = LoopName.cleaned(String(repeating: "a", count: 100))
        #expect(long?.count == LoopName.maximumLength)
        // A cut that lands after a space does not leave it at the end.
        let spaced = String(repeating: "a", count: LoopName.maximumLength - 1) + " b"
        #expect(LoopName.cleaned(spaced) == String(repeating: "a", count: LoopName.maximumLength - 1))
    }

    @Test func titleIsTheNameElseTheKey() {
        #expect(LoopName.title(name: "Verse riff", keyName: "C major") == "Verse riff")
        #expect(LoopName.title(name: nil, keyName: "C major") == "C major")
        #expect(LoopName.title(name: nil, keyName: nil) == "—")
    }

    @Test func shareNameIsTheNameElseKeyTempoAndDate() throws {
        let created = try #require(ISO8601DateFormatter().date(from: "2026-12-04T12:00:00Z"))
        #expect(
            LoopName.shareName(name: nil, keyName: "C major", tempo: 119.6, created: created)
                == "C major 120 BPM 2026-12-04")
        #expect(LoopName.shareName(name: nil, keyName: nil, tempo: nil, created: created) == "2026-12-04")
        #expect(LoopName.shareName(name: "Verse riff", keyName: "C major", tempo: 120, created: created) == "Verse riff")
        #expect(LoopName.shareName(name: "AC/DC: Riff", keyName: nil, tempo: nil, created: created) == "AC-DC- Riff")
        #expect(
            LoopName.shareName(name: nil, keyName: "F#/Gb major", tempo: 90, created: created)
                == "F#-Gb major 90 BPM 2026-12-04")
    }
}
