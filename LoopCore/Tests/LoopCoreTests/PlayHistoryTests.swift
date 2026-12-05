import Testing

@testable import LoopCore

@Suite struct PlayHistoryTests {
    @Test func undoGivesBackThePatternsNewestFirst() {
        var history = PlayHistory()
        #expect(!history.canUndo)
        #expect(history.undo() == nil)
        let empty = PlayPattern()
        let one = empty.adding(Hit(note: 0), track: 0, step: 0)
        history.remember(empty)
        history.remember(one)
        #expect(history.canUndo)
        #expect(history.undo() == one)
        #expect(history.undo() == empty)
        #expect(!history.canUndo)
    }

    @Test func theOldestIsForgottenPastTheLimit() {
        var history = PlayHistory(limit: 3)
        for tempo in 100..<110 { history.remember(PlayPattern(tempo: Double(tempo))) }
        #expect(history.count == 3)
        #expect(history.undo()?.tempo == 109)
        #expect(history.undo()?.tempo == 108)
        #expect(history.undo()?.tempo == 107)
        #expect(history.undo() == nil)
        #expect(PlayHistory().limit == 50)
    }

    /// A slider sends many edits; one undo takes back the whole drag.
    @Test func aRunOfEditsIsOneStep() {
        var history = PlayHistory()
        history.remember(PlayPattern(tempo: 100), run: "tempo")
        history.remember(PlayPattern(tempo: 101), run: "tempo")
        history.remember(PlayPattern(tempo: 102), run: "tempo")
        #expect(history.count == 1)
        // Another kind of edit ends the run, and so does an edit that is not of a run.
        history.remember(PlayPattern(tempo: 103), run: "swing")
        history.remember(PlayPattern(tempo: 104))
        history.remember(PlayPattern(tempo: 105), run: "swing")
        #expect(history.count == 4)
        // And so does an undo.
        #expect(history.undo()?.tempo == 105)
        history.remember(PlayPattern(tempo: 106), run: "swing")
        #expect(history.count == 4)
    }
}
