import Foundation
import JavaScriptCore

/// Runs the theory half of soundscape's loop analysis (tempo readings, chords, key, Roman
/// numerals) in JavaScriptCore, from features computed natively by `Signal`. The bundled script
/// is soundscape's own TypeScript, built by `scripts/build-core.sh`.
public actor LoopAnalyzer {
    public enum Failure: Error, Equatable {
        case scriptMissing
        case script(String)
    }

    private let context: JSContext
    private let core: JSValue

    public init() throws {
        guard let url = Bundle.module.url(forResource: "loopcore", withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let context = JSContext()
        else { throw Failure.scriptMissing }
        context.evaluateScript(source, withSourceURL: url)
        guard context.exception == nil, let core = context.objectForKeyedSubscript("LoopCore"),
            core.hasProperty("analyze")
        else { throw Failure.script(context.exception?.toString() ?? "LoopCore.analyze is missing") }
        self.context = context
        self.core = core
    }

    /// Analyse a loop from its features. `beats` and `beatsPerBar` override the tempo reading,
    /// as when the player halves or doubles the beat; `corrections` are the player's key and
    /// chords, applied after the analysis.
    public func analyze(
        _ features: LoopFeatures, beats: Int? = nil, beatsPerBar: Int? = nil,
        corrections: Corrections = Corrections()
    ) throws -> LoopAnalysis {
        let input: [String: Any] = [
            "length": features.length,
            "chroma": try typedArray(features.chroma.values),
            "chromaHop": features.chroma.hop,
            "onsets": try typedArray(features.onsets.values),
            "onsetHop": features.onsets.hop,
        ]
        var options: [String: Any] = [:]
        if let beats { options["beats"] = beats }
        if let beatsPerBar { options["beatsPerBar"] = beatsPerBar }
        if !corrections.isEmpty { options["corrections"] = corrections.scriptValue }

        context.exception = nil
        let result = core.invokeMethod("analyze", withArguments: [input, options])
        if let exception = context.exception { throw Failure.script(exception.toString()) }
        guard let json = result?.toString()?.data(using: .utf8) else {
            throw Failure.script("no result")
        }
        return try JSONDecoder().decode(LoopAnalysis.self, from: json)
    }

    /// Every key the player can choose, major and minor, C first.
    public func keyNames() throws -> [KeyName] {
        context.exception = nil
        let result = core.invokeMethod("keyNames", withArguments: [])
        if let exception = context.exception { throw Failure.script(exception.toString()) }
        guard let json = result?.toString()?.data(using: .utf8) else { throw Failure.script("no result") }
        return try JSONDecoder().decode([KeyName].self, from: json)
    }

    /// Every scale the play mode's pads can be laid out in, each tonic with each of the seven
    /// modes and the two pentatonics, major first and C first: its name as a key is named
    /// ("Eb dorian"), and its degrees.
    public func padKeys() throws -> [PadKey] {
        context.exception = nil
        let result = core.invokeMethod("padKeys", withArguments: [])
        if let exception = context.exception { throw Failure.script(exception.toString()) }
        guard let json = result?.toString()?.data(using: .utf8) else { throw Failure.script("no result") }
        let keys = try JSONDecoder().decode([PadKey].self, from: json)
        guard keys.allSatisfy({ !$0.intervals.isEmpty && $0.names.count == $0.intervals.count }) else {
            throw Failure.script("empty scale")
        }
        return keys
    }

    /// The scale of a key, for the play mode's pads.
    public func scale(tonic: Int, mode: String) throws -> PlayScale {
        context.exception = nil
        let result = core.invokeMethod("scale", withArguments: [tonic, mode])
        if let exception = context.exception { throw Failure.script(exception.toString()) }
        guard let json = result?.toString()?.data(using: .utf8) else { throw Failure.script("no result") }
        let scale = try JSONDecoder().decode(PlayScale.self, from: json)
        guard !scale.intervals.isEmpty, scale.names.count == scale.intervals.count else {
            throw Failure.script("empty scale")
        }
        return scale
    }

    /// Every chord the player can set (each root with each quality, roots in order, qualities in
    /// soundscape's order: maj, min, dim, aug, sus2, sus4, 7, maj7, min7, dim7, hdim7), spelled for
    /// the key.
    public func chordNames(in key: Corrections.KeyChoice) throws -> [ChordName] {
        context.exception = nil
        let result = core.invokeMethod("chordNames", withArguments: [key.tonic, key.mode])
        if let exception = context.exception { throw Failure.script(exception.toString()) }
        guard let json = result?.toString()?.data(using: .utf8) else { throw Failure.script("no result") }
        return try JSONDecoder().decode([ChordName].self, from: json)
    }

    /// A Float64Array holding a copy of `values`.
    private func typedArray(_ values: [Double]) throws -> JSValue {
        let ref = context.jsGlobalContextRef
        var exception: JSValueRef?
        guard let array = JSObjectMakeTypedArray(ref, kJSTypedArrayTypeFloat64Array, values.count, &exception),
            exception == nil
        else { throw Failure.script("could not allocate a typed array") }
        if !values.isEmpty, let bytes = JSObjectGetTypedArrayBytesPtr(ref, array, &exception) {
            values.withUnsafeBytes { bytes.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        return JSValue(jsValueRef: array, in: context)
    }
}
