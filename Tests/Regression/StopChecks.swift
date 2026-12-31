import AppKit
import AVFoundation
import ScreenCaptureKit

extension Review {
    // Initialize AppKit for the real cleanup callbacks, with no app launch,
    // visible recording UI, input monitoring or hardware capture.
    static func stopWhileSaving(empty: Bool) throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        let app = AppDelegate()
        ud.register(defaults: ["showPreview":false, "trimAfterRecord":false, "showMenubar":false])
        let config = SCStreamConfiguration()
        config.width = 320
        config.height = 180
        SCContext.segmentBasePath = here.appendingPathComponent("Stop").path
        SCContext.streamType = .screen
        try app.createSegmentWriter(conf:config, segmentIndex:1)
        guard let writer = SCContext.vW else { throw ProbeError.setup("stop fixture") }
        let earlier = here.appendingPathComponent("Earlier.mov")
        let contents = Data("Synthetic prior file".utf8)
        try contents.write(to: earlier, options:.withoutOverwriting)
        if !empty {
            for i in 0..<10 {
                app.processSample(try frame(i), of:.screen, source:nil)
                SCContext.writerQueue.sync {}
            }
        }
        let started = ProcessInfo.processInfo.systemUptime
        let delay: TimeInterval = empty ? 0.05 : 4.3
        SCContext.pendingWrites.enter()
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { SCContext.pendingWrites.leave() }
        var replies = [Int]()
        SCContext.stopRecording { replies.append(1) }
        SCContext.stopRecording { replies.append(2) }
        let timeout = Date().addingTimeInterval(15)
        while replies.count < 2 && Date() < timeout {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        check(replies == [1, 2], "both stop callers complete once in order")
        check(elapsed >= delay && elapsed < 15, "wait for the last auxiliary write (\(elapsed) seconds)")
        check(!SCContext.isStopping && SCContext.streamType == nil && SCContext.filePath.isEmpty,
              "release all recording state")
        check((try? Data(contentsOf: earlier)) == contents, "cleanup leaves earlier recordings unchanged")
        check(writer.status == (empty ? .cancelled : .completed), "zero-frame cancellation or completed file")
    }
}
