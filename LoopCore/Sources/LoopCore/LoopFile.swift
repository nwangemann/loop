import AVFAudio
import Foundation

/// A loop on disk: a mono WAV of 32-bit float samples at the loop's own rate, so what is read
/// back is the loop that was written, sample for sample.
public enum LoopFile {
    public enum Failure: Error {
        case unsupportedFormat
        case emptyFile
    }

    /// Write `audio` to `url`, replacing any file there.
    public static func write(_ audio: Audio, to url: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: audio.sampleRate, channels: 1) else {
            throw Failure.unsupportedFormat
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: audio.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        try? FileManager.default.removeItem(at: url)
        let file = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        // AVAudioFile writes in blocks; close it so the last part is on disk before anyone reads.
        defer { file.close() }
        guard !audio.samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.samples.count)),
            let channel = buffer.floatChannelData?[0]
        else { throw Failure.unsupportedFormat }
        audio.samples.withUnsafeBufferPointer { samples in
            channel.update(from: samples.baseAddress!, count: samples.count)
        }
        buffer.frameLength = AVAudioFrameCount(audio.samples.count)
        try file.write(from: buffer)
    }

    /// Read the loop at `url`: the first channel, at the file's rate.
    public static func read(_ url: URL) throws -> Audio {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let rate = file.processingFormat.sampleRate
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0 else { return Audio(samples: [], sampleRate: rate) }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_384) else {
            throw Failure.unsupportedFormat
        }
        // One read can stop short of what was asked (at a block boundary), so read until the end.
        var samples: [Float] = []
        samples.reserveCapacity(Int(frames))
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { break }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        guard !samples.isEmpty else { throw Failure.emptyFile }
        return Audio(samples: samples, sampleRate: rate)
    }
}
