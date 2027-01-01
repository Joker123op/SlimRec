import AVFAudio
import CoreMedia
import Foundation

/// A packet's end is exclusive. Consecutive packets may touch exactly.
struct AudioPacketTime {
    let start: CMTime
    let end: CMTime

    init?(host: CMTime, frames: Int, offset: CMTime, sessionStart: CMTime, previousEnd: CMTime) {
        guard host.isNumeric, frames > 0 else { return nil }
        let adjusted = host - offset
        guard adjusted.isNumeric, !sessionStart.isNumeric || adjusted >= sessionStart else { return nil }
        start = previousEnd.isNumeric && adjusted < previousEnd ? previousEnd : adjusted
        end = start + CMTime(value: Int64(frames), timescale: 48_000)
    }
}

struct StereoPacket {
    let start: Int64
    let samples: [Float]
    var frames: Int { samples.count / 2 }
    var end: Int64 { start + Int64(frames) }
    var pts: CMTime { CMTime(value: start, timescale: 48_000) }

    init?(pts: CMTime, samples: [Float]) {
        guard pts.isNumeric, !samples.isEmpty, samples.count.isMultiple(of: 2) else { return nil }
        let time = CMTimeConvertScale(pts, timescale: 48_000, method: .roundHalfAwayFromZero)
        guard time.isNumeric, time.value >= 0, time.value < Int64.max - Int64(samples.count) else { return nil }
        start = time.value
        self.samples = samples
    }

    init?(pts: CMTime, pcm: AVAudioPCMBuffer) {
        guard pcm.format.sampleRate == 48_000, let data = pcm.floatChannelData,
              pcm.frameLength > 0, (1...2).contains(pcm.format.channelCount) else { return nil }
        let count = Int(pcm.frameLength)
        var stereo = [Float](repeating: 0, count: count * 2)
        let right = pcm.format.channelCount == 1 ? data[0] :
            (pcm.format.isInterleaved ? data[0].advanced(by: 1) : data[1])
        let stride = pcm.stride
        for i in 0..<count {
            stereo[i * 2] = data[0][i * stride]
            stereo[i * 2 + 1] = right[i * stride]
        }
        self.init(pts: pts, samples: stereo)
    }

    var peak: Float { samples.reduce(0) { max($0, abs($1)) } }
}

/// Both inputs share the host clock. Hold up to 100 ms of media to absorb callback
/// jitter. Either source can advance the timeline, including after a disconnect.
/// All mutation happens on SCContext.writerQueue.
struct StereoMixer {
    enum Source { case system, microphone }
    private var pending: [(source: Source, packet: StereoPacket)] = []
    private var writtenUntil: Int64 = 0
    private var newestEnd: Int64 = 0
    private var gain: Float = 1
    private var ducking: Float = 1
    private let delay: Int64 = 4_800

    mutating func push(_ packet: StereoPacket, from source: Source, duckingGain: Float) -> [StereoPacket] {
        guard packet.end > writtenUntil else { return [] }
        ducking = duckingGain
        // Ignore duplicate callbacks instead of summing the same source twice.
        if pending.contains(where: { $0.source == source && $0.packet.start == packet.start }) { return [] }
        pending.append((source, packet))
        newestEnd = max(newestEnd, packet.end)
        return drain(through: newestEnd - delay)
    }

    mutating func finish() -> [StereoPacket] {
        let output = drain(through: newestEnd)
        self = StereoMixer()
        return output
    }

    static func softClip(_ x: Float) -> Float {
        if x > 0.95 { return 0.95 + 0.05 * tanh((x - 0.95) * 20) }
        if x < -0.95 { return -0.95 + 0.05 * tanh((x + 0.95) * 20) }
        return x
    }

    private mutating func drain(through limit: Int64) -> [StereoPacket] {
        var result: [StereoPacket] = []
        while let first = pending.map({ $0.packet.start }).min() {
            let start = max(first, writtenUntil)
            guard start < limit else { break }
            let end = start + min(1024, limit - start)
            let n = Int(end - start)
            var mic = [Float](repeating: 0, count: n * 2)
            var system = [Float](repeating: 0, count: n * 2)
            for (source, packet) in pending {
                let from = max(start, packet.start)
                let to = min(end, packet.end)
                guard from < to else { continue }
                let src = Int(from - packet.start) * 2
                let dst = Int(from - start) * 2
                for i in 0..<Int(to - from) * 2 {
                    if source == .system { system[dst + i] = packet.samples[src + i] }
                    else { mic[dst + i] = packet.samples[src + i] }
                }
            }
            let target: Float = ducking < 1 && mic.contains(where: { abs($0) > 0.022 }) ? ducking : 1
            for i in stride(from: 0, to: n * 2, by: 2) {
                gain += (target - gain) * (target < gain ? 0.004 : 0.00018)
                system[i] = Self.softClip(system[i] * gain + mic[i] * 1.25)
                system[i + 1] = Self.softClip(system[i + 1] * gain + mic[i + 1] * 1.25)
            }
            if let output = StereoPacket(pts: CMTime(value: start, timescale: 48_000), samples: system) {
                result.append(output)
            }
            writtenUntil = end
            pending.removeAll { $0.packet.end <= end }
        }
        return result
    }
}
