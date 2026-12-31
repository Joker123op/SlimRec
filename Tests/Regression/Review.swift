import Foundation
import AVFoundation
import CoreMedia
import ScreenCaptureKit

enum ProbeError: Error { case setup(String) }

@main
struct Review {
    static let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    static var failed = 0
    static var fps = 30
    static func check(_ condition: Bool, _ label: String) {
        print(condition ? "PASS" : "FAIL", label)
        if !condition { failed += 1 }
    }
    static func main() {
        do { try run() }
        catch { print("SETUP ERROR", error); exit(2) }
    }
    static func advanceMicClock(_ pts: CMTime, _ frames: Int) {
        let time = AudioPacketTime(host: pts, frames: frames, offset: .zero, sessionStart: .zero, previousEnd: SCContext.lastAudioPTS)
        SCContext.lastAudioPTS = time?.end ?? .invalid
    }

    static func run() throws {
        let mode = CommandLine.arguments[1]
        fps = mode.contains("hevc") ? 60 : 30
        let mix = mode == "av-mix" || mode == "audio-mix-48"
        let mic = mix || mode == "av-separate" || mode == "av-mic"
        let encoder = mode == "video-prores" ? "prores4444" : (fps == 60 ? "h265" : "h264")
        let rate = mode.hasSuffix("-48") ? 48000 : 44100
        let outputFormat = (mode.hasPrefix("audio-") && mode != "audio-file" && mode != "audio-clock") ? String(mode.split(separator:"-")[1]) : "aac"
        ud.register(defaults: ["saveDirectory":here.path, "encoder":encoder, "audioSampleRate":rate,
                              "frameRate":fps,"recordMic":mic,"recordWinSound":mode.hasPrefix("av-") && mode != "av-mic",
                              "remuxAudio":mix,"videoFormat":"mp4","withAlpha":mode == "video-alpha" || mode == "video-prores",
                              "recordHDR":mode == "video-hdr",
                              "audioFormat":outputFormat,"audioQuality":256,"autoSplitMinutes":15,"crashSafeFMP4":true])
        switch mode {
        case "policy": PolicyCases.run(check)
        case "pending-stop","empty-stop": try stopWhileSaving(empty: mode == "empty-stop")
        case "timing": try timing()
        case "audio-clock": try encodeClock()
        case "files": try files()
        case "bad-dir": try missingDirectory()
        case "av-pause","av-pause-48","av-mix","av-separate","av-mic": try audioVideo()
        case "audio-mix-48": try mixedAudioFile()
        case "video-alpha","video-prores","video-hdr","video-repeat": try video(pause: true)
        case "camera-name":
            SCContext.segmentBasePath = here.appendingPathComponent("session").path
            let first = CameraDualTrackRecorder.destination(base: SCContext.segmentBasePath)
            guard first.deletingLastPathComponent().standardizedFileURL.path == here.standardizedFileURL.path else {
                throw ProbeError.setup("unexpected fixture path")
            }
            let data = Data("Synthetic first take".utf8)
            try data.write(to:first,options:.withoutOverwriting)
            let second = CameraDualTrackRecorder.destination(base: SCContext.segmentBasePath)
            check((try? Data(contentsOf:first)) == data && second != first,
                  "path logic preserves take one: \(first.lastPathComponent) -> \(second.lastPathComponent)")
        case "video-control","video-hevc-control": try video(pause: false)
        case "video-pause","video-hevc-pause": try video(pause: true)
        case let m where m.hasPrefix("audio-"): try audioFile()
        default: throw ProbeError.setup("unknown case")
        }
        if failed > 0 { exit(1) }
    }
    static func timing() throws {
        let hz: Int32 = 48000
        for frames in [480,512,1024] {
            let packets = 3600 * Int(hz) / frames
            SCContext.lastAudioPTS = .invalid
            for i in 0..<packets {
                advanceMicClock(CMTime(value:Int64(i*frames),timescale:hz),frames)
            }
            let expected=CMTime(value:Int64(packets*frames),timescale:hz)
            let error=CMTimeSubtract(SCContext.lastAudioPTS,expected)
            check(error == .zero,"48 kHz × \(frames) frames, \(packets) adjacent packets. Timestamp drift \(error.seconds) s")
        }
        let src = [Float](repeating: 0.1, count: 960)
        guard let pcm = AudioCaptureEngine.shared.makeStereo48kSampleBuffer(interleavedFloats:src,frames:480,pts:CMTime(value:10,timescale:1)),
              let shifted = SCContext.adjustTime(sample:pcm,by:CMTime(value:2,timescale:1)) else { throw ProbeError.setup("audio sample") }
        var n = 0
        let status = CMSampleBufferGetSampleTimingInfoArray(shifted, entryCount:0,arrayToFill:nil,entriesNeededOut:&n)
        let last = try? shifted.sampleTimingInfo(at:479)
        let lastPTS = last?.presentationTimeStamp ?? .invalid
        print("PCM shift, status=\(status), entries=\(n), PTS=\(shifted.presentationTimeStamp.seconds), duration=\(shifted.duration.seconds), lastPTS=\(lastPTS.seconds)")
        check(shifted.presentationTimeStamp == CMTime(value:8,timescale:1), "first PCM sample moved to 8 s")
        check(lastPTS == CMTime(value:384479,timescale:48000),"last PCM sample preserved")
        check(shifted.duration == pcm.duration, "packet length preserved")
    }
    static func files() throws {
        let file = here.appendingPathComponent("probe.mp4")
        try Data().write(to:file,options:.withoutOverwriting)
        let target = SCContext.uniqueOutputFilePath(basePath:file.deletingPathExtension().path,ext:"mp4")
        check(fd.fileExists(atPath:file.path) && target != file.path, "existing empty file is preserved")
        try Data([0,1,2,3]).write(to:file)
        let next = SCContext.uniqueOutputFilePath(basePath:file.deletingPathExtension().path,ext:"mp4")
        check(next.lastPathComponent == "probe (2).mp4", "existing nonempty file gets suffix")
    }
    static func audioFile() throws {
        let app = AppDelegate()
        guard app.prepareAudioRecording(), let f = SCContext.audioFile else {throw ProbeError.setup("audio output")}
        let rate = f.fileFormat.sampleRate
        let selected = ud.integer(forKey:"audioSampleRate")
        let expected = ud.string(forKey:"audioFormat") == "opus" ? 48000 : selected
        check(rate == Double(expected), "expected \(expected) Hz, actual \(rate) Hz")
        let input = AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:48000,channels:2,interleaved:false)!
        guard let buf = AVAudioPCMBuffer(pcmFormat:input,frameCapacity:480) else {throw ProbeError.setup("audio PCM")}
        buf.frameLength=480
        for c in 0..<2 { buf.floatChannelData![c].update(repeating:0,count:480) }
        for _ in 0..<100 {
            f.append(buf)
        }
        try f.finish()
        SCContext.audioFile=nil
    }
    static func frame(_ index: Int, status: SCFrameStatus = .complete) throws -> CMSampleBuffer {
        var image: CVPixelBuffer?
        let rc = CVPixelBufferCreate(nil,320,180,kCVPixelFormatType_32BGRA, nil,&image)
        guard rc==kCVReturnSuccess, let image else {throw ProbeError.setup("pixel")}
        CVPixelBufferLockBaseAddress(image,[])
        memset(CVPixelBufferGetBaseAddress(image)!,Int32(index%160+15),CVPixelBufferGetDataSize(image))
        CVPixelBufferUnlockBaseAddress(image,[])
        var desc: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator:nil,imageBuffer:image,formatDescriptionOut:&desc)==0,
              let desc else {throw ProbeError.setup("format")}
        var timing = CMSampleTimingInfo(duration:CMTime(value:1,timescale:Int32(fps)),
                                      presentationTimeStamp:CMTime(value:Int64(100*fps+index),timescale:Int32(fps)),
                                      decodeTimeStamp:.invalid)
        var sb:CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator:nil,imageBuffer:image,formatDescription:desc,sampleTiming:&timing,sampleBufferOut:&sb)==0,
              let sb, let attachments = CMSampleBufferGetSampleAttachmentsArray(sb,createIfNecessary:true) else {throw ProbeError.setup("frame")}
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments,0),to:CFMutableDictionary.self)
        let key = SCStreamFrameInfo.status.rawValue as CFString
        let value = NSNumber(value:status.rawValue)
        CFDictionarySetValue(dict, Unmanaged.passUnretained(key).toOpaque(),Unmanaged.passUnretained(value).toOpaque())
        return sb
    }
    static func video(pause:Bool) throws {
        let app = AppDelegate()
        SCContext.streamType = .screen
        SCContext.window = [] // Non-nil target marker, no live desktop access.
        let config = SCStreamConfiguration()
        config.width = 320
        config.height = 180
        SCContext.currentStreamConfig = config
        SCContext.segmentBasePath = here.appendingPathComponent("Test").path
        try app.createSegmentWriter(conf:config,segmentIndex:1)
        guard let initial = SCContext.vW, initial.status == .writing else { throw ProbeError.setup("writer start: \(String(describing:SCContext.vW?.error))") }
        func feed(_ index:Int) throws {
            var n = 0
            while SCContext.vwInput?.isReadyForMoreMediaData == false && n < 500 {
                Thread.sleep(forTimeInterval:0.002)
                n+=1
            }
            guard SCContext.vW?.status == .writing else {throw ProbeError.setup("writer failed: \(String(describing:SCContext.vW?.error))")}
            app.processSample(try frame(index),of:.screen,source:nil)
            SCContext.writerQueue.sync {}
        }
        let gap = pause ? 2*fps : 0
        for i in 0..<(fps/2) {try feed(i)}
        if pause {
            SCContext.isResume = true
            app.processSample(try frame(fps/2, status: .idle), of: .screen, source: nil)
            SCContext.writerQueue.sync {}
            check(SCContext.isResume, "idle frame cannot release a paused timeline")
        }
        for i in (fps/2)..<fps {try feed(i+gap)}
        check(SCContext.timeOffset == CMTime(value:Int64(gap), timescale:Int32(fps)),"resume offset = \(SCContext.timeOffset.seconds) s")
        SCContext.clock = ActiveRecordingClock()
        SCContext.clock.start(at: ProcessInfo.processInfo.systemUptime - 901)
        SCContext.autoStop = 15
        SCContext.checkAndRolloverSegmentIfNeeded()
        SCContext.writerQueue.sync {}
        check(SCContext.segmentIndex == 1, "timed stop takes priority over a simultaneous split")
        SCContext.autoStop = 30
        SCContext.checkAndRolloverSegmentIfNeeded()
        SCContext.writerQueue.sync {}
        guard SCContext.segmentIndex==2, let next = SCContext.vW, next !== initial, next.status == .writing else { throw ProbeError.setup("second writer") }
        let repeatPause = CommandLine.arguments[1] == "video-repeat"
        for i in fps..<(5*fps) {
            if repeatPause && i == 3*fps { SCContext.isResume = true }
            try feed(i + gap + (repeatPause && i >= 3*fps ? fps : 0))
        }
        if repeatPause { check(SCContext.timeOffset.seconds == 3, "second resume adds only the new pause") }
        check(SCContext.currentActiveDuration() >= 901, "elapsed timer after split = \(SCContext.currentActiveDuration()) s, should keep previous 901 s")
        let offset = SCContext.sessionStartPTS.seconds-101
        check(abs(offset)<0.001,"part 2 session starts at \(SCContext.sessionStartPTS.seconds) s, expected 101 s. Difference=\(offset) s")
        check(SCContext.droppedFrameCount==0,"input backpressure dropped \(SCContext.droppedFrameCount) frames")
        SCContext.vwInput?.markAsFinished()
        SCContext.awInput?.markAsFinished()
        let done = DispatchSemaphore(value:0)
        next.finishWriting {done.signal()}
        guard done.wait(timeout:.now()+15) == .success else {throw ProbeError.setup("finish")}
        check(next.status == .completed, "second writer completed. Error=\(String(describing:next.error))")
        for _ in 0..<300 where initial.status == .writing {Thread.sleep(forTimeInterval:0.01)}
        check(initial.status == .completed,"first writer completed")
    }
}
