import AppKit
import AVFoundation
import Foundation

/// Session startup and teardown can block on USB or Continuity Camera.
private let sessionQueue = DispatchQueue(label: "io.github.joker123op.slimrec.camera", qos: .userInitiated)

/// One delegate per file. Keep the output and its session alive until didFinish,
/// including when a different camera is opened while the old file is closing.
/// All state transitions and the pending URL registry run on the main queue.
private final class MovieTake: NSObject, AVCaptureFileOutputRecordingDelegate {
    private static var pending: [ObjectIdentifier: MovieTake] = [:]
    private var destination: URL?
    private let session: AVCaptureSession
    private let output: AVCaptureMovieFileOutput
    private var control = MovieControl()
    private let completion: @MainActor (Bool, URL, Error?) -> Void

    init(session: AVCaptureSession, output: AVCaptureMovieFileOutput,
         completion: @escaping @MainActor (Bool, URL, Error?) -> Void) {
        self.session = session
        self.output = output
        self.completion = completion
    }

    static func destination(base: String) -> URL {
        SCContext.uniqueOutputFilePath(basePath: base, ext: "mov",
                                       reserved: Set(pending.values.compactMap { $0.destination?.path })).url
    }

    func start(at url: URL) {
        // macOS chooses the session's native movie codec. The list of supported
        // overrides on AVCaptureMovieFileOutput is only available on iOS.
        destination = url
        Self.pending[ObjectIdentifier(output)] = self
        SCContext.pendingWrites.enter()
        output.startRecording(to: url, recordingDelegate: self)
    }

    func setPaused(_ value: Bool) { apply(control.setPaused(value)) }
    func stop() { apply(control.stop()) }

    private func apply(_ command: MovieControl.Command?) {
        switch command {
        case .pause: output.pauseRecording()
        case .resume: output.resumeRecording()
        case .stop: output.stopRecording()
        case nil: break
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo url: URL,
                    from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async {
            guard Self.pending[ObjectIdentifier(self.output)] === self else { return }
            self.apply(self.control.didStart())
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async {
            guard Self.pending[ObjectIdentifier(self.output)] === self else { return }
            Self.pending[ObjectIdentifier(self.output)] = nil
            let saved = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
            let readable = SCContext.getRecordingFileSizeBytes(path: url.path) > 0
            self.completion(saved && readable, url, error)
            SCContext.pendingWrites.leave()
        }
    }
}

private func stopSession(_ session: AVCaptureSession) {
    sessionQueue.async {
        if session.isRunning { session.stopRunning() }
    }
}

private func startSession(_ session: AVCaptureSession, ready: @escaping @MainActor () -> Void) {
    sessionQueue.async {
        session.startRunning()
        DispatchQueue.main.async { ready() }
    }
}

private func captureSession(for device: AVCaptureDevice, preset: AVCaptureSession.Preset) -> AVCaptureSession? {
    let session = AVCaptureSession()
    if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
    guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
        SCContext.requestCameraPermission()
        return nil
    }
    session.addInput(input)
    return session
}

final class CameraDualTrackRecorder {
    static let shared = CameraDualTrackRecorder()
    private var take: MovieTake?
    private var waiting: AVCaptureSession?
    private var paused = false

    static func destination(base: String) -> URL {
        MovieTake.destination(base: base + "_Camera")
    }

    func attachAndStartIfEnabled(on session: AVCaptureSession) {
        guard ud.bool(forKey: "cameraDualTrack"), take == nil, SCContext.stream != nil,
              !SCContext.isStopping, SCContext.captureSession === session else { return }
        guard !paused else {
            waiting = session
            return
        }
        let output = AVCaptureMovieFileOutput()
        guard session.canAddOutput(output) else {
            showNotification(title: "Failed to Record".local, body: "Camera track unavailable".local)
            return
        }
        session.addOutput(output)
        let writer = MovieTake(session: session, output: output) { saved, url, error in
            if SCContext.captureSession === session {
                if session.outputs.contains(output) { session.removeOutput(output) }
                self.take = nil
            } else {
                stopSession(session)
            }
            showNotification(title: saved ? "Camera Track Saved".local : "Failed to save file".local,
                             body: saved ? url.lastPathComponent : (error?.localizedDescription ?? url.lastPathComponent))
        }
        take = writer
        let base = SCContext.segmentBasePath.isEmpty ? SCContext.getFilePath() : SCContext.segmentBasePath
        writer.start(at: Self.destination(base: base))
    }

    func setPaused(_ value: Bool) {
        paused = value
        take?.setPaused(value)
        if !value, let session = waiting {
            waiting = nil
            attachAndStartIfEnabled(on: session)
        }
    }

    func close(_ session: AVCaptureSession) {
        waiting = nil
        if let current = take {
            take = nil
            current.stop()
        } else {
            stopSession(session)
        }
    }
}

extension AVCaptureDevice {
    var isContinuityCamera: Bool { deviceType == .continuityCamera }

    var cameraBadgeIcon: String {
        if deviceType == .continuityCamera { return "iphone.rear.camera" }
        if deviceType == .builtInWideAngleCamera { return "web.camera.fill" }
        return "video.fill"
    }
}

@MainActor
extension AppDelegate {
    func startConfiguredCameraForRecording() {
        let cameras = SCContext.getCameras()
        let preferred = ud.string(forKey: "preRecordCameraName") ?? ""
        guard let target = cameras.first(where: { $0.localizedName == preferred }) ?? cameras.first else {
            showNotification(title: "Failed to Record".local, body: "No Cameras Found!".local)
            return
        }
        closeCamera()
        recordingCamera(with: target)
    }

    func recordingCamera(with device: AVCaptureDevice) {
        guard let stream = SCContext.stream, !SCContext.isStopping else { return }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            Task { @MainActor in
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                guard SCContext.stream === stream, SCContext.captureSession == nil else { return }
                guard allowed else {
                    SCContext.recordCam = ""
                    SCContext.requestCameraPermission()
                    return
                }
                self.recordingCamera(with: device)
            }
            return
        }
        guard let session = captureSession(for: device, preset: .high) else {
            SCContext.recordCam = ""
            return
        }
        SCContext.recordCam = device.localizedName
        SCContext.captureSession = session
        startSession(session) {
            guard SCContext.captureSession === session, SCContext.stream === stream, !SCContext.isStopping else { return }
            guard session.isRunning else {
                self.closeCamera()
                showNotification(title: "Failed to Record".local, body: "Camera track unavailable".local)
                return
            }
            let dual = CameraDualTrackRecorder.shared
            dual.setPaused(RecordingTelemetry.shared.isPaused)
            dual.attachAndStartIfEnabled(on: session)
            RecordingTelemetry.shared.isCameraRunning = true
            StatusBarController.shared.refreshRecordingControls()
            self.startCameraOverlayer()
        }
    }

    func closeCamera() {
        if camWindow.isVisible { camWindow.close() }
        camWindow.contentView = nil
        SCContext.recordCam = ""
        if let session = SCContext.captureSession {
            SCContext.captureSession = nil
            CameraDualTrackRecorder.shared.close(session)
        }
        RecordingTelemetry.shared.isCameraRunning = false
        StatusBarController.shared.refreshRecordingControls()
    }

    func toggleCameraPiPVisibility() {
        if SCContext.captureSession != nil {
            if camWindow.isVisible { camWindow.orderOut(nil) } else { camWindow.orderFront(nil) }
        } else {
            startConfiguredCameraForRecording()
        }
    }
}

// A USB preview has its own session. It never changes the active screen recording.
@MainActor
final class AVOutputClass {
    static let shared = AVOutputClass()
    private var take: MovieTake?

    func startRecording(with device: AVCaptureDevice, mute: Bool = false,
                        preset: AVCaptureSession.Preset = .high, didOutput: Bool = true) {
        guard !SCContext.isStopping, !SCContext.isQuitting, take == nil else { return }
        if didOutput {
            guard SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown,
                  SCContext.ensureWritableOutputFolder(preferred: ud.string(forKey: "saveDirectory"),
                                                       allowInteractiveFallback: true) != nil else { return }
        } else {
            guard SCContext.stream != nil else { return }
        }
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            let activeStream = SCContext.stream
            Task { @MainActor in
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                guard SCContext.stream === activeStream, !SCContext.isQuitting else { return }
                guard allowed else { SCContext.requestCameraPermission(); return }
                self.startRecording(with: device, mute: mute, preset: preset, didOutput: didOutput)
            }
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            SCContext.requestCameraPermission()
            return
        }
        guard let session = captureSession(for: device, preset: preset) else {
            showNotification(title: "Failed to Record".local, body: "Device recording unavailable".local)
            return
        }
        closePreview()
        let output = AVCaptureMovieFileOutput()
        if didOutput {
            guard session.canAddOutput(output) else {
                showNotification(title: "Failed to Record".local, body: "Device recording unavailable".local)
                return
            }
            session.addOutput(output)
            if mute { output.connection(with: .audio)?.isEnabled = false }
            SCContext.streamType = .idevice
            SCContext.isPreparingOrCountingDown = true
        }
        SCContext.previewSession = session
        SCContext.recordDevice = device.localizedName
        startSession(session) {
            guard SCContext.previewSession === session, !SCContext.isStopping, !SCContext.isQuitting else { return }
            guard session.isRunning else {
                if didOutput { self.finishDeviceRecording() } else { self.closePreview() }
                showNotification(title: "Failed to Record".local, body: "Device recording unavailable".local)
                return
            }
            if didOutput {
                let url = MovieTake.destination(base: SCContext.getFilePath())
                let writer = MovieTake(session: session, output: output) { saved, url, error in
                    self.take = nil
                    self.finishDeviceRecording()
                    showNotification(title: saved ? "Recording Completed".local : "Failed to save file".local,
                                     body: saved ? String(format: "File saved to: %@".local, url.path) :
                                        (error?.localizedDescription ?? url.lastPathComponent))
                }
                self.take = writer
                SCContext.writerQueue.sync {
                    SCContext.filePath = url.path
                    SCContext.clock.start()
                }
                writer.start(at: url)
                SCContext.isPreparingOrCountingDown = false
                RecordingTelemetry.shared.isRecording = true
                RecordingTelemetry.shared.streamType = .idevice
                StatusBarController.shared.updateForCurrentState()
            }
            RecordingTelemetry.shared.isDeviceWindowVisible = true
            AppDelegate.shared.startDeviceOverlayer(size: NSSize(width: 300, height: 500))
        }
    }

    func stopRecording() {
        guard SCContext.streamType == .idevice else { return }
        RecordingTelemetry.shared.isFinalizing = true
        if let take { take.stop() } else { finishDeviceRecording() }
    }

    private func finishDeviceRecording() {
        SCContext.streamType = nil
        SCContext.isPreparingOrCountingDown = false
        SCContext.writerQueue.sync {
            SCContext.filePath = ""
            SCContext.clock = ActiveRecordingClock()
            SCContext.autoStop = 0
        }
        closePreview()
        controlPanel.close()
        RecordingTelemetry.shared.reset()
        StatusBarController.shared.updateForCurrentState()
    }

    func closePreview() {
        if deviceWindow.isVisible { deviceWindow.close() }
        RecordingTelemetry.shared.isDeviceWindowVisible = false
        guard SCContext.streamType != .idevice else { return }
        deviceWindow.contentView = nil
        SCContext.recordDevice = ""
        if let session = SCContext.previewSession { stopSession(session) }
        SCContext.previewSession = nil
    }
}
