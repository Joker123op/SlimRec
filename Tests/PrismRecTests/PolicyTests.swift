import Foundation
import CoreMedia
import AVFoundation

#if !PRISMREC_TEST
import XCTest
@testable import PrismRec

final class PolicyTests: XCTestCase {
    func testRecordingPolicies() {
        PolicyCases.run { condition, message in XCTAssertTrue(condition, message) }
    }
}
#endif

// Also used by the standalone test executable on Macs without Xcode.
enum PolicyCases {
    static func run(_ check: (Bool, String) -> Void) {
        var clock = ActiveRecordingClock()
        clock.setPaused(false, at: 0)
        check(clock.elapsed(at: 500) == 0, "waiting for first video frame")
        clock.start(at: 100)
        clock.setPaused(true, at: 950)
        clock.setPaused(true, at: 980)
        check(clock.elapsed(at: 1500) == 850, "paused wall time is excluded")
        clock.setPaused(false, at: 1600)
        clock.start(at: 1649)
        check(clock.elapsed(at: 1650) == 900, "15 minutes across a pause and a segment")
        let elapsed = clock.elapsed(at: 2550)
        check(RecordingPolicy.shouldStop(elapsed: elapsed, minutes: 30), "stop at exactly 30 active minutes")
        check(!RecordingPolicy.shouldStop(elapsed: elapsed, minutes: 0), "zero disables timed stop")
        check(!RecordingPolicy.shouldStop(elapsed: elapsed - 0.1, minutes: 30), "no early stop")
        let floor = 120 * Int64(1_048_576)
        check(!RecordingPolicy.lowSpace(floor) && RecordingPolicy.lowSpace(floor - 1), "same 120 MiB boundary")
        check(RecordingPolicy.lowSpace(0) && !RecordingPolicy.lowSpace(nil), "zero and unknown capacity differ")

        var movie = MovieControl()
        check(movie.setPaused(true) == nil && movie.didStart() == .pause, "pause requested during camera startup")
        check(movie.setPaused(true) == nil && movie.setPaused(false) == .resume, "resume only once")
        check(movie.stop() == .stop && movie.stop() == nil && movie.setPaused(true) == nil, "stop is final")
        var slow = MovieControl()
        check(slow.stop() == nil && slow.didStart() == .stop, "stop requested during camera startup")

        let suite = "PrismRecTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { check(false, "temporary defaults"); return }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.register(defaults: ["encoder": "h264", "recordHDR": true, "withAlpha": true,
            "videoFormat": "mp4", "audioFormat": "opus", "audioSampleRate": 44100,
            "recordWinSound": false, "recordMic": true, "frameRate": Int.max, "audioQuality": Int.max])
        let hdr = RecordingPlan(defaults, hdrSupported: true)
        check(hdr.hdr && !hdr.alpha && hdr.encoder == .h265, "legacy HDR and alpha conflict")
        check(hdr.fps == 60 && hdr.audioKbps == 320, "invalid numeric settings bounded")
        check(!hdr.system && hdr.microphone && !hdr.mixed, "microphone-only video")
        check(hdr.audio == .aac && hdr.sampleRate == 44100, "Opus falls back to AAC in MP4")
        let alpha = RecordingPlan(defaults, hdrSupported: false)
        check(!alpha.hdr && alpha.alpha && alpha.container == .mov && alpha.encoder == .h265,
              "alpha selects HEVC with MOV when HDR is unsupported")
        defaults.set(VideoEncoder.proRes4444.rawValue, forKey: "encoder")
        defaults.set(false, forKey: "recordHDR")
        let pro = RecordingPlan(defaults)
        check(pro.alpha && pro.encoder == .proRes4444 && pro.container == .mov, "ProRes 4444 alpha")
        let audio = RecordingPlan(defaults, audioOnly: true, micGranted: false)
        check(audio.system && !audio.microphone && audio.sampleRate == 48000, "audio survives denied mic permission")
        check(!audio.hdr && !audio.alpha && !audio.mixed, "audio-only ignores video effects")
        defaults.set(120, forKey: "frameRate")
        check(hdr.fps == 60 && RecordingPlan(defaults).fps == 120, "preferences apply to next recording")

        let previous = CMTime(value: 960, timescale: 48000)
        let overlap = AudioPacketTime(host: CMTime(value: 950, timescale: 48000), frames: 480,
                                      offset: .zero, sessionStart: .zero, previousEnd: previous)
        check(overlap?.start == previous, "overlap clamps to previous end without extra sample")
        check(AudioPacketTime(host: .zero, frames: 480, offset: .zero, sessionStart: previous, previousEnd: .invalid) == nil,
              "pre-roll is discarded")
        let gap = AudioPacketTime(host: CMTime(value: 1, timescale: 1), frames: 480,
                                  offset: .zero, sessionStart: .zero, previousEnd: previous)
        check(gap?.start.seconds == 1, "gaps do not compress microphone time")
        check(StereoPacket(pts: .invalid, samples: [0, 0]) == nil, "invalid timestamp rejected")
        check(StereoPacket(pts: .zero, samples: [0]) == nil, "incomplete stereo rejected")
        testMixer(check)
    }

    private static func testMixer(_ check: (Bool, String) -> Void) {
        var mixer = StereoMixer()
        var result = [StereoPacket]()
        func send(_ i: Int, _ source: StereoMixer.Source, _ amplitude: Float) {
            let pts = CMTime(value: Int64(i * 480), timescale: 48_000)
            let packet = StereoPacket(pts: pts, samples: [Float](repeating: amplitude, count: 960))!
            result += mixer.push(packet, from: source, duckingGain: 1)
        }
        for i in 0..<200 {
            // Simulate microphone callback jitter, loss at 0.5s and recovery at 1.5s.
            send(i, .system, 0.25)
            if i >= 5 && (i < 55 || i >= 155) { send(i - 5, .microphone, 0.2) }
            if i == 81 { send(i, .system, 0.25) }
        }
        for i in 195..<200 { send(i, .microphone, 0.2) }
        result += mixer.finish()
        let output = result.flatMap(\.samples)
        check(output.count == 192_000, "two seconds of stereo through a disconnect and duplicate")
        let expected = [Float](repeating: 0.5, count: 48_000) + [Float](repeating: 0.25, count: 96_000)
            + [Float](repeating: 0.5, count: 48_000)
        check(output == expected, "system audio is intact for every frame while mic is missing")
        check(zip(result, result.dropFirst()).allSatisfy { $0.end == $1.start }, "mixed packets are adjacent")
        check(mixer.finish().isEmpty, "finishing twice never replays audio")
        result = []
        for i in 0..<50 { send(i, .microphone, 0.2) }
        result += mixer.finish()
        check(result.flatMap(\.samples) == [Float](repeating: 0.25, count: 48_000), "mic continues if system callback stalls")
    }
}
