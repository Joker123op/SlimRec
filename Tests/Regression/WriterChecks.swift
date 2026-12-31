import Foundation
import AVFoundation
import ScreenCaptureKit

extension Review {
    static func missingDirectory() throws {
        let app = AppDelegate()
        let cfg = SCStreamConfiguration()
        cfg.width = 320
        cfg.height = 180
        SCContext.segmentBasePath = here.appendingPathComponent("absent/Test").path
        SCContext.filePath = here.appendingPathComponent("prior.mp4").path
        do {
            try app.createSegmentWriter(conf:cfg, segmentIndex:2)
            let status = SCContext.vW?.status.rawValue ?? -1
            let error = SCContext.vW?.error?.localizedDescription ?? "nil"
            check(false, "missing folder: createSegmentWriter returned without throwing, writer status=\(status), error=\(error)")
        } catch {
            check(true, "missing folder rejected: \(error.localizedDescription)")
        }
        check(SCContext.filePath.lastPathComponent == "prior.mp4","previous file path kept after unsuccessful writer attempt")
    }
    static func audioVideo() throws {
        let app = AppDelegate()
        let cfg = SCStreamConfiguration()
        cfg.width = 320
        cfg.height = 180
        SCContext.segmentBasePath = here.appendingPathComponent("AV").path
        SCContext.streamType = .screen
        SCContext.window = []
        try app.createSegmentWriter(conf:cfg,segmentIndex:1)
        guard let writer = SCContext.vW, writer.status == .writing, let audio = SCContext.awInput, let video = SCContext.vwInput else {
            throw ProbeError.setup("writer setup: \(String(describing:SCContext.vW?.error))")
        }
        let rate = (audio.outputSettings?[AVSampleRateKey] as? NSNumber)?.intValue
        check(rate == ud.integer(forKey:"audioSampleRate"), "movie audio requested \(ud.integer(forKey:"audioSampleRate")) Hz, writer \(rate ?? 0) Hz")
        var videoCount = 0
        var audioCount = 0
        let samples = [Float](repeating:0.0,count:960)
        guard let plan = SCContext.plan else { throw ProbeError.setup("plan") }
        let engine = AudioCaptureEngine.shared
        for t in 0..<900 {
            if t == 300 {
                SCContext.writerQueue.sync {
                    engine.flushMix()
                    SCContext.isResume = true
                }
            }
            let base = t >= 300 ? 600 : 0
            if t%10 == 0 {
                for _ in 0..<400 where !video.isReadyForMoreMediaData && writer.status == .writing { Thread.sleep(forTimeInterval:0.001) }
                guard writer.status == .writing, video.isReadyForMoreMediaData else {break}
                app.processSample(try frame((t+base)/10),of:.screen,source:nil)
                SCContext.writerQueue.sync {}
                videoCount += 1
            }
            if t%3 == 0 {
                for _ in 0..<400 where !audio.isReadyForMoreMediaData && writer.status == .writing { Thread.sleep(forTimeInterval:0.001) }
                let time = CMTime(value:CMTimeValue(t+base+30000), timescale:300)
                guard writer.status == .writing, audio.isReadyForMoreMediaData, let pcm = AudioCaptureEngine.shared.makeStereo48kSampleBuffer(interleavedFloats:samples,frames:480,pts:time) else { break }
                if plan.system { app.processSample(pcm,of:.audio,source:nil) }
                SCContext.writerQueue.sync {
                    if plan.microphone, !plan.mixed || t < 360 || t >= 600,
                       let mic = StereoPacket(pts: time, samples: samples) {
                        engine.writeMicrophone(mic, plan: plan)
                    }
                }
                audioCount += 1
            }
        }
        print("Inputs: video=\(videoCount) audio=\(audioCount) status=\(writer.status.rawValue)")
        if writer.status == .writing {
            SCContext.writerQueue.sync { engine.flushMix() }
            SCContext.micInput?.markAsFinished()
            video.markAsFinished()
            audio.markAsFinished()
            let done = DispatchSemaphore(value:0)
            writer.finishWriting {done.signal()}
            guard done.wait(timeout:.now()+15) == .success else {throw ProbeError.setup("finish")}
        }
        check(writer.status == .completed && audioCount == 300 && videoCount == 90, "writer finished with all synthetic frames and packets. Error=\(String(describing:writer.error))")
    }

    static func mixedAudioFile() throws {
        let app = AppDelegate()
        SCContext.streamType = .systemaudio
        guard app.prepareAudioRecording(), let plan = SCContext.plan, plan.mixed,
              let sink = SCContext.audioFile else { throw ProbeError.setup("mixed file") }
        let engine = AudioCaptureEngine.shared
        let samples = [Float](repeating: 0, count: 960)
        for i in 0..<100 {
            let pts = CMTime(value: Int64(i * 480), timescale: 48000)
            guard let system = engine.makeStereo48kSampleBuffer(interleavedFloats: samples, frames: 480, pts: pts),
                  let mic = StereoPacket(pts: pts, samples: samples) else { throw ProbeError.setup("pcm") }
            app.processSample(system, of: .audio, source: nil)
            SCContext.writerQueue.sync {
                if i < 20 || i > 80 { engine.writeMicrophone(mic, plan: plan) }
            }
        }
        SCContext.writerQueue.sync { engine.flushMix() }
        try sink.finish()
        check(SCContext.clock.started, "standalone mix started on received audio")
    }
}
