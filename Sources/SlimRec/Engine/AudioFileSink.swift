import AVFAudio
import Foundation

/// Accessed on writerQueue after preparation. The mixer stays at 48 kHz.
/// Convert only at the file boundary. Preserve converter state across chunks.
final class AudioFileSink {
    private var file: AVAudioFile?
    private var converter: AVAudioConverter?
    private var converted: AVAudioPCMBuffer?
    private var framesWritten: Int64 = 0
    private var failure: Error?
    let fileFormat: AVAudioFormat

    init(url: URL, settings: [String: Any]) throws {
        let opened = try AVAudioFile(forWriting: url, settings: settings,
                                     commonFormat: .pcmFormatFloat32, interleaved: false)
        fileFormat = opened.fileFormat
        file = opened
    }

    private func output(_ pcm: AVAudioPCMBuffer) throws {
        guard let file else { throw CocoaError(.fileWriteUnknown) }
        guard pcm.frameLength > 0 else { return }
        try file.write(from: pcm)
        framesWritten += Int64(pcm.frameLength)
    }

    private func convert(_ pcm: AVAudioPCMBuffer?) throws {
        guard let converter, let buffer = converted else { throw CocoaError(.fileWriteUnknown) }
        var pending = pcm
        while true {
            buffer.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: buffer, error: &error) { _, state in
                if let input = pending {
                    pending = nil
                    state.pointee = .haveData
                    return input
                }
                state.pointee = pcm == nil ? .endOfStream : .noDataNow
                return nil
            }
            if let error { throw error }
            guard status != .error else { throw CocoaError(.fileWriteUnknown) }
            try output(buffer)
            if status == .endOfStream || status == .inputRanDry { return }
            guard buffer.frameLength > 0 else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    func append(_ pcm: AVAudioPCMBuffer) {
        guard failure == nil, let file, pcm.frameLength > 0 else { return }
        do {
            if let old = converter, old.inputFormat != pcm.format {
                try convert(nil)
                converter = nil
                converted = nil
            }
            if pcm.format == file.processingFormat {
                try output(pcm)
                return
            }
            if converter == nil {
                converter = AVAudioConverter(from: pcm.format, to: file.processingFormat)
                converted = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)
            }
            try convert(pcm)
        } catch {
            failure = error
            SCContext.stopRecording()
        }
    }

    func finish() throws {
        defer { file = nil }
        if let failure { throw failure }
        if converter != nil { try convert(nil) }
        guard framesWritten > 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
