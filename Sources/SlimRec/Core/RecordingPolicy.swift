import Foundation

/// Use the monotonic clock for the UI, segment intervals and timed stop.
/// The media timeline itself is measured in capture timestamps.
struct ActiveRecordingClock {
    private var accumulated: TimeInterval = 0
    private var resumedAt: TimeInterval?
    private(set) var started = false

    mutating func start(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !started else { return }
        started = true
        resumedAt = now
    }

    mutating func setPaused(_ paused: Bool, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard started else { return }
        if paused {
            accumulated = elapsed(at: now)
            resumedAt = nil
        } else if resumedAt == nil {
            resumedAt = now
        }
    }

    func elapsed(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        accumulated + (resumedAt.map { max(0, now - $0) } ?? 0)
    }
}

enum RecordingPolicy {
    static let minimumFreeBytes: Int64 = 120 * 1_048_576

    static func lowSpace(_ bytes: Int64?) -> Bool {
        bytes.map { $0 < minimumFreeBytes } ?? false
    }

    static func shouldStop(elapsed: TimeInterval, minutes: Int) -> Bool {
        minutes > 0 && elapsed >= Double(minutes) * 60
    }
}

/// AVCaptureFileOutput can receive a stop or a pause before didStart.
/// Keep the desired state until the delegate confirms startup.
struct MovieControl {
    enum Command { case pause, resume, stop }
    private(set) var started = false
    private(set) var stopping = false
    private var paused = false
    private var stopSent = false
    private var pauseSent = false

    mutating func didStart() -> Command? {
        started = true
        return reconcile()
    }

    mutating func setPaused(_ value: Bool) -> Command? {
        paused = value
        return reconcile()
    }

    mutating func stop() -> Command? {
        stopping = true
        return reconcile()
    }

    private mutating func reconcile() -> Command? {
        guard started, !stopSent else { return nil }
        if stopping {
            stopSent = true
            return .stop
        }
        guard pauseSent != paused else { return nil }
        pauseSent = paused
        return paused ? .pause : .resume
    }
}
