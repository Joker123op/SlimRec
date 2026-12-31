import Foundation
import AVFoundation

extension Review {
    // Exercise the original packet-clock code with one minute of adjacent silence.
    // This is an audio-only AVAssetWriter, not a recording from a microphone.
    static func encodeClock() throws {
        let url = here.appendingPathComponent("Clock.m4a")
        let writer = try AVAssetWriter(outputURL: url, fileType:.m4a)
        let settings = SCContext.updateAudioSettings(format:"aac", rate:48000, channels:2)
        let input = AVAssetWriterInput(mediaType:.audio,outputSettings:settings)
        guard writer.canAdd(input) else { throw ProbeError.setup("clock track") }
        writer.add(input)
        guard writer.startWriting() else {throw ProbeError.setup("clock writer")}
        writer.startSession(atSourceTime: .zero)
        let samples = [Float](repeating:0.0,count:960)
        for i in 0..<6000 {
            let host = CMTime(value:CMTimeValue(i*480),timescale:48000)
            advanceMicClock(host,480)
            let pts = SCContext.lastAudioPTS - CMTime(value:480,timescale:48000)
            for _ in 0..<1000 where !input.isReadyForMoreMediaData && writer.status == .writing {
                Thread.sleep(forTimeInterval:0.001)
            }
            guard input.isReadyForMoreMediaData,
                  let buffer = AudioCaptureEngine.shared.makeStereo48kSampleBuffer(interleavedFloats:samples,frames:480,pts:pts),
                  input.append(buffer) else {throw ProbeError.setup("clock append at \(i)")}
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value:0)
        writer.finishWriting {done.signal()}
        guard done.wait(timeout:.now()+15) == .success, writer.status == .completed else {throw ProbeError.setup("clock finish")}
        check(abs(SCContext.lastAudioPTS.seconds - 60.0) < 0.0001, "60 seconds, last packet exclusive end = \(SCContext.lastAudioPTS.seconds) s")
    }
}
