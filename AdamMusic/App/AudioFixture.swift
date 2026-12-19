import AVFoundation
import SFBAudioEngine

/// Writes silent audio files. Used by tests and by the UI-test launch mode (`-uitest-library`).
enum AudioFixture {
    /// Format follows the extension: wav (PCM), m4a (AAC), flac, ogg (Vorbis).
    static func writeSilence(to url: URL, seconds: Double, sampleRate: Double = 8000) throws {
        if url.pathExtension.lowercased() == "ogg" { // Ogg Vorbis via SFBAudioEngine, from a temporary wav
            let wav = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
            defer { try? FileManager.default.removeItem(at: wav) }
            try writeSilence(to: wav, seconds: seconds, sampleRate: max(sampleRate, 44_100))
            try AudioConverter.convert(wav, to: url)
            return
        }
        let settings: [String: Any]
        switch url.pathExtension.lowercased() {
        case "m4a":
            settings = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1]
        case "flac":
            settings = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        default:
            settings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        var remaining = AVAudioFrameCount(seconds * format.sampleRate)
        while remaining > 0 {
            let n = min(chunk, remaining)
            buffer.frameLength = n
            for channel in 0..<Int(format.channelCount) {
                buffer.floatChannelData?[channel].update(repeating: 0, count: Int(n))
            }
            try file.write(from: buffer)
            remaining -= n
        }
    }
}
