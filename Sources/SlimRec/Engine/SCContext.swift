//
//  SCContext.swift
//  SlimRec
//
//  ScreenCaptureKit discovery, output management and recording lifecycle
//

import AppKit
import ApplicationServices
import AVFAudio
import AVFoundation
import CoreAudio
import Foundation
import ScreenCaptureKit
import SwiftUI

final class SCContext {
    static var trimingList = [URL]()
    static var firstFrame: CMSampleBuffer?
    static var latestFrameImage: NSImage?
    static var autoStop: Int = 0
    static var recordCam: String = ""
    static var recordDevice: String = ""
    static var captureSession: AVCaptureSession?
    static var previewSession: AVCaptureSession?
    static var filter: SCContentFilter?
    static var isMagnifierEnabled: Bool = false
    static var saveFrame: Bool = false

    // Synchronized recording state (guarded by writerQueue)
    static let writerQueue = DispatchQueue(label: "io.github.joker123op.slimrec.writerQueue", qos: .userInteractive)
    static let videoSampleQueue = DispatchQueue(label: "io.github.joker123op.slimrec.videoQueue", qos: .userInteractive)
    static let audioSampleQueue = DispatchQueue(label: "io.github.joker123op.slimrec.audioQueue", qos: .userInteractive)

    static var isPaused: Bool = false
    static var isResume: Bool = false
    static var isStopping: Bool = false
    static var isPreparingOrCountingDown: Bool = false
    static var sessionStarted: Bool = false
    static var sessionStartPTS: CMTime = .invalid
    static var lastAudioPTS: CMTime = .invalid
    static var lastPTS: CMTime?
    static var timeOffset: CMTime = .zero
    static var screenArea: NSRect?
    static var backgroundColor: CGColor = CGColor.black
    private static var pendingStopCompletionHandlers: [() -> Void] = []

    static var filePath: String = ""
    static var audioFile: AudioFileSink?
    static var vW: AVAssetWriter?
    static var vwInput: AVAssetWriterInput?
    static var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    static var awInput: AVAssetWriterInput?
    static var micInput: AVAssetWriterInput?

    // Auto-Split segmentation state (guarded by writerQueue)
    static var currentStreamConfig: SCStreamConfiguration?
    static var segmentBasePath: String = ""
    static var segmentIndex: Int = 1
    static var segmentStartActiveDuration: TimeInterval = 0
    static var isRollingSegment: Bool = false

    // GPU Smooth Zoom Focus state (guarded by writerQueue)
    static var isZoomTargetActive: Bool = false
    static var currentZoomScale: CGFloat = 1.0
    static var currentZoomCenter: CGPoint = CGPoint(x: 0.5, y: 0.5)
    static var liveCursorNormalized: CGPoint = CGPoint(x: 0.5, y: 0.5)

    static var clock = ActiveRecordingClock()
    static var plan: RecordingPlan?
    static let pendingWrites = DispatchGroup()
    static var isQuitting = false
    static var stream: SCStream?
    static var screen: SCDisplay?
    static var window: [SCWindow]?
    static var application: [SCRunningApplication]?
    static var streamType: StreamType?
    static var availableContent: SCShareableContent?

    // Telemetry counters (updated on writerQueue, sampled by UI timer)
    static var recentFrameTimestamps: [CFTimeInterval] = []
    static var droppedFrameCount: Int = 0
    static var lastMeasuredBytes: Int64 = 0
    static var lastMeasuredTime: CFTimeInterval = 0

    static let excludedApps: Set<String> = [
        "", "com.apple.dock", "com.apple.screencaptureui",
        "com.apple.controlcenter", "com.apple.notificationcenterui",
        "com.apple.systemuiserver", "com.apple.WindowManager",
        "dev.mnpn.Azayaka", "com.gaosun.eul", "com.pointum.hazeover",
        "net.matthewpalmer.Vanilla", "com.dwarvesv.minimalbar", "com.bjango.istatmenus.status"
    ]

    // MARK: - Content Discovery

    static func updateAvailableContent(onScreenOnly: Bool = false, completion: @escaping () -> Void) {
        Task { @MainActor in
            guard await fetchAvailableContent(onScreenOnly: onScreenOnly) != nil, !isQuitting else { return }
            completion()
        }
    }

    @MainActor
    static func fetchAvailableContent(onScreenOnly: Bool = false) async -> SCShareableContent? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: onScreenOnly)
            availableContent = content
            return content
        } catch {
            availableContent = nil
            if case SCStreamError.userDeclined = error {
                requestPermissions()
            } else {
                showNotification(title: "Failed to Record".local, body: error.localizedDescription)
            }
            return nil
        }
    }

    static func getSelf() -> SCRunningApplication? {
        availableContent?.applications.first(where: { $0.bundleIdentifier == Bundle.main.bundleIdentifier })
    }

    static func getSelfWindows() -> [SCWindow] {
        guard let windows = availableContent?.windows else { return [] }
        return windows.filter {
            guard let title = $0.title else { return false }
            return $0.owningApplication?.bundleIdentifier == Bundle.main.bundleIdentifier
                && title != "Mouse Pointer".local
                && title != "Screen Magnifier".local
                && title != "Camera Overlayer".local
                && title != "iDevice Overlayer".local
                && title != "Keystroke Overlay".local
        }
    }

    static func getWindows(isOnScreen: Bool = true, hideSelf: Bool = true) -> [SCWindow] {
        guard let allWindows = availableContent?.windows else { return [] }
        var windows = allWindows.filter {
            guard let app = $0.owningApplication, let title = $0.title else { return false }
            return !excludedApps.contains(app.bundleIdentifier)
                && !title.contains("Item-0")
                && title != "Window"
                && $0.frame.width > 40
                && $0.frame.height > 40
        }
        if isOnScreen { windows = windows.filter { $0.isOnScreen } }
        if hideSelf && ud.bool(forKey: "hideSelf") {
            windows = windows.filter { $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier }
        }
        return windows
    }

    static func getAppIcon(_ app: SCRunningApplication) -> NSImage {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            icon.size = NSSize(width: 64, height: 64)
            return icon
        }
        let icon = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "App") ?? NSImage()
        icon.size = NSSize(width: 64, height: 64)
        return icon
    }

    static func getScreenWithMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
    }

    static func getSCDisplayWithMouse() -> SCDisplay? {
        guard let displays = availableContent?.displays, !displays.isEmpty else { return nil }
        if let currentID = getScreenWithMouse()?.displayID,
           let matched = displays.first(where: { $0.displayID == currentID }) {
            return matched
        }
        return displays.first
    }

    static func getFilePath(capture: Bool = false) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let dir = ud.string(forKey: "saveDirectory")
            ?? (NSSearchPathForDirectoriesInDomains(.desktopDirectory, .userDomainMask, true).first ?? NSHomeDirectory())
        let prefix = capture ? "/Capturing at ".local : "/Recording at ".local
        return dir + prefix + df.string(from: Date())
    }

    /// Collision-proof file path resolver: prevents AVAssetWriter "File already exists" errors on rapid starts
    static func uniqueOutputFilePath(basePath: String, ext: String, reserved: Set<String> = []) -> String {
        let candidate = "\(basePath).\(ext)"
        if !reserved.contains(candidate), !fd.fileExists(atPath: candidate) {
            return candidate
        }
        // A zero-byte candidate may still be in use by a pending writer.
        var suffix = 2
        while suffix < 1000 {
            let next = "\(basePath) (\(suffix)).\(ext)"
            if !reserved.contains(next), !fd.fileExists(atPath: next) { return next }
            suffix += 1
        }
        return "\(basePath)_\(UUID().uuidString.prefix(6)).\(ext)"
    }

    /// Fast available disk capacity query in bytes
    static func availableDiskBytes(at folderPath: String) -> Int64? {
        let url = URL(fileURLWithPath: folderPath)
        if let vals = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let cap = vals.volumeAvailableCapacityForImportantUsage, cap >= 0 {
            return cap
        }
        if let attrs = try? fd.attributesOfFileSystem(forPath: folderPath),
           let free = attrs[.systemFreeSize] as? Int64 {
            return free
        }
        return nil
    }

    /// Offer a Desktop fallback only after the user confirms it.
    static func ensureWritableOutputFolder(preferred: String?, allowInteractiveFallback: Bool) -> String? {
        let desktop = NSSearchPathForDirectoriesInDomains(.desktopDirectory, .userDomainMask, true).first ?? NSHomeDirectory()
        let rawPath = (preferred?.isEmpty == false) ? preferred! : desktop

        func isUsableDirectory(_ path: String) -> Bool {
            var isDir: ObjCBool = false
            if fd.fileExists(atPath: path, isDirectory: &isDir) {
                return isDir.boolValue && fd.isWritableFile(atPath: path)
            }
            // Never recreate a missing mount point on the boot volume.
            if path.hasPrefix("/Volumes/") { return false }
            do {
                try fd.createDirectory(atPath: path, withIntermediateDirectories: true)
                return fd.isWritableFile(atPath: path)
            } catch {
                return false
            }
        }

        var chosen = rawPath
        if !isUsableDirectory(chosen) {
            if !allowInteractiveFallback {
                showNotification(title: "Output Folder Unavailable".local, body: "Recording cancelled.".local)
                return nil
            }
            if chosen != desktop && isUsableDirectory(desktop) {
                if allowInteractiveFallback {
                    let resp = createAlert(
                        title: "Output Folder Unavailable",
                        message: "The configured save folder does not exist or is read-only (e.g. unplugged external drive). Switch output folder to Desktop automatically?",
                        button1: "Save to Desktop",
                        button2: "Cancel"
                    ).runModal()
                    guard resp == .alertFirstButtonReturn else { return nil }
                }
                ud.set(desktop, forKey: "saveDirectory")
                chosen = desktop
            } else {
                if allowInteractiveFallback {
                    _ = createAlert(
                        title: "Failed to Record",
                        message: "Unable to create or write to the output folder!",
                        button1: "OK"
                    ).runModal()
                }
                return nil
            }
        }

        if let freeBytes = availableDiskBytes(at: chosen) {
            let lowWarningBytes: Int64 = 1_073_741_824    // 1 GB warning threshold
            if RecordingPolicy.lowSpace(freeBytes) {
                if allowInteractiveFallback {
                    _ = createAlert(
                        level: .critical,
                        title: "Low Disk Space",
                        message: "Available disk space is below 120 MiB. Please free up disk space before recording to prevent corrupted files.",
                        button1: "OK"
                    ).runModal()
                } else {
                    showNotification(
                        title: "Low Disk Space".local,
                        body: "Available disk space is below 120 MiB. Recording cancelled.".local
                    )
                }
                return nil
            } else if freeBytes < lowWarningBytes {
                showNotification(
                    title: "Low Disk Space Warning".local,
                    body: "Less than 1 GiB available. Recording will stop below 120 MiB.".local
                )
            }
        }
        return chosen
    }

    // MARK: - Audio Settings

    static func updateAudioSettings(
        format: String = ud.string(forKey: "audioFormat") ?? AudioFormat.aac.rawValue,
        rate: Int? = nil,
        channels: Int = 2,
        isAudioOnlyFile: Bool = false,
        plan: RecordingPlan? = nil
    ) -> [String: Any] {
        let selectedRate = plan?.sampleRate ?? (ud.integer(forKey: "audioSampleRate") == 44100 ? 44100 : 48000)
        let container = plan?.container.rawValue ?? ud.string(forKey: "videoFormat") ?? "mp4"
        let useOpus = format == AudioFormat.opus.rawValue &&
            (isAudioOnlyFile || container == VideoFormat.mov.rawValue)
        let sampleRate = useOpus ? 48000 : (rate ?? selectedRate)
        let ch = max(1, min(2, channels))
        var bitRate = (plan?.audioKbps ?? min(320, max(96, ud.integer(forKey: "audioQuality")))) * 1000
        if sampleRate < 44100 { bitRate = min(64000, bitRate / 2) }

        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = (ch == 1) ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        let layoutData = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)

        var audioSettings: [String: Any] = [
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: ch,
            AVChannelLayoutKey: layoutData
        ]

        switch format {
        case AudioFormat.alac.rawValue:
            audioSettings[AVFormatIDKey] = kAudioFormatAppleLossless
            audioSettings[AVEncoderBitDepthHintKey] = 16
        case AudioFormat.flac.rawValue:
            audioSettings[AVFormatIDKey] = kAudioFormatFLAC
        case AudioFormat.wav.rawValue:
            audioSettings[AVFormatIDKey] = kAudioFormatLinearPCM
            audioSettings[AVLinearPCMBitDepthKey] = 16
            audioSettings[AVLinearPCMIsFloatKey] = false
            audioSettings[AVLinearPCMIsBigEndianKey] = false
            audioSettings[AVLinearPCMIsNonInterleaved] = false
        case AudioFormat.opus.rawValue:
            let allowOpus = isAudioOnlyFile || (container != VideoFormat.mp4.rawValue)
            audioSettings[AVFormatIDKey] = allowOpus ? kAudioFormatOpus : kAudioFormatMPEG4AAC
            audioSettings[AVEncoderBitRateKey] = bitRate
        default: // aac
            audioSettings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            audioSettings[AVEncoderBitRateKey] = bitRate
        }
        return audioSettings
    }

    // MARK: - Background Color

    static func getBackgroundColor() -> CGColor {
        guard let color = ud.string(forKey: "background") else { return CGColor.black }
        switch color {
        case "wallpaper": return CGColor.black
        case "clear":     return CGColor.clear
        case "black":     return CGColor.black
        case "white":     return CGColor.white
        case "gray":      return NSColor.systemGray.cgColor
        case "yellow":    return NSColor.systemYellow.cgColor
        case "orange":    return NSColor.systemOrange.cgColor
        case "green":     return NSColor.systemGreen.cgColor
        case "blue":      return NSColor.systemBlue.cgColor
        case "red":       return NSColor.systemRed.cgColor
        default:          return ud.cgColor(forKey: "userColor") ?? CGColor.black
        }
    }

    // MARK: - Permissions

    static func performMicCheck() async {
        guard ud.bool(forKey: "recordMic") else { return }
        if await AVCaptureDevice.requestAccess(for: .audio) { return }
        ud.setValue(false, forKey: "recordMic")
        await MainActor.run {
            let alert = createAlert(
                title: "Permission Required",
                message: "SlimRec needs permission to record your microphone.",
                button1: "Open Settings",
                button2: "Cancel"
            )
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    static func requestPermissions() {
        DispatchQueue.main.async {
            let alert = createAlert(
                title: "Permission Required",
                message: "SlimRec needs screen recording permissions, even if you only intend on recording audio.",
                button1: "Open Settings",
                button2: "Cancel"
            )
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    static func requestCameraPermission() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in }
        } else if status == .denied || status == .restricted {
            DispatchQueue.main.async {
                let alert = createAlert(
                    title: "Permission Required",
                    message: "SlimRec needs camera permission to record your camera or mobile device.",
                    button1: "Open Settings",
                    button2: "Cancel"
                )
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    /// Accessibility permission for the optional keystroke overlay.
    @discardableResult
    static func ensureAccessibilityPermission(prompt: Bool) -> Bool {
        if AXIsProcessTrusted() { return true }
        if prompt {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let opts = [key: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        return false
    }

    // MARK: - Modern Device Discovery (macOS 14–27, zero deprecated APIs)

    static func getCameras() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        types.append(.continuityCamera)
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        return session.devices
    }

    static func getMicrophone() -> [AVCaptureDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        return session.devices.filter { !$0.localizedName.contains("CADefaultDeviceAggregate") }
    }

    static func getiDevice() -> [AVCaptureDevice] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external],
            mediaType: .muxed,
            position: .unspecified
        )
        return session.devices
    }

    static func getCurrentMic() -> AVCaptureDevice? {
        let deviceName = ud.string(forKey: "micDevice")
        return getMicrophone().first(where: { $0.localizedName == deviceName })
    }

    static func getSampleRate() -> Int {
        if let device = getCurrentMic() {
            let desc = device.activeFormat.formatDescription
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                return Int(asbd.mSampleRate)
            }
        }
        return getDefaultSampleRate() ?? max(44100, ud.integer(forKey: "audioSampleRate"))
    }

    static func getMicChannelCount() -> Int {
        if let device = getCurrentMic() {
            let desc = device.activeFormat.formatDescription
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                return max(1, min(2, Int(asbd.mChannelsPerFrame)))
            }
        }
        return 1 // Built-in MacBook microphone is mono (1ch); CoreAudio/AAC handles 1ch cleanly
    }

    static func getDefaultSampleRate() -> Int? {
        var deviceID = AudioObjectID(0)
        var propertySize = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &propertySize, &deviceID) == noErr else {
            return nil
        }

        var sampleRate: Double = 0
        propertySize = UInt32(MemoryLayout<Double>.size)
        address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &propertySize, &sampleRate) == noErr else {
            return nil
        }
        return Int(sampleRate)
    }

    // MARK: - Wallpaper & Elapsed Time

    static func getWallpaper(_ display: SCDisplay) -> NSImage? {
        guard let screen = display.nsScreen,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let data = try? Data(contentsOf: url) else { return nil }
        return NSImage(data: data)
    }

    static func currentActiveDuration() -> TimeInterval { clock.elapsed() }

    static func getRecordingFileSizeBytes(path filePath: String = SCContext.filePath) -> Int64 {
        guard !filePath.isEmpty,
              let attrs = try? fd.attributesOfItem(atPath: filePath),
              let size = attrs[.size] as? Int64 else { return 0 }
        return size
    }

    // Updates to media state are serialized with the sample callbacks.
    static func pauseRecording() {
        writerQueue.async {
            guard !isStopping, stream != nil else { return }
            if !isPaused {
                AudioCaptureEngine.shared.flushMix()
            } else {
                isResume = true
            }
            isPaused.toggle()
            clock.setPaused(isPaused)
            let pausedNow = isPaused
            DispatchQueue.main.async {
                CameraDualTrackRecorder.shared.setPaused(pausedNow)
                RecordingTelemetry.shared.isPaused = pausedNow
                StatusBarController.shared.refreshRecordingControls()
            }
        }
    }

    // MARK: - Stop and wait for all pending files

    static func stopRecording(stopReasonNotice: String? = nil, onCompleted: (() -> Void)? = nil) {
        writerQueue.async {
            if let onCompleted {
                pendingStopCompletionHandlers.append(onCompleted)
            }
            guard !isStopping else { return }
            guard streamType != nil || stream != nil || vW != nil || audioFile != nil else {
                let handlers = pendingStopCompletionHandlers
                pendingStopCompletionHandlers.removeAll()
                DispatchQueue.main.async { handlers.forEach { $0() } }
                return
            }
            isStopping = true
            isPreparingOrCountingDown = false

            let currentType = streamType
            let currentPath = filePath
            let wasSessionStarted = sessionStarted && firstFrame != nil
            let showPreviewFlag = ud.bool(forKey: "showPreview")
            let trimAfterRecord = ud.bool(forKey: "trimAfterRecord")

            // Register the main-queue teardown before waiting for any file.
            pendingWrites.enter()
            DispatchQueue.main.async {
                RecordingTelemetry.shared.isFinalizing = true
                StatusBarController.shared.refreshRecordingControls()
                mousePointer.orderOut(nil)
                screenMagnifier.orderOut(nil)
                KeystrokeOverlayController.shared.stop()
                AppDelegate.shared.stopGlobalMouseMonitor()
                for w in NSApp.windows where w.title == "Area Overlayer".local || w.title == "Countdown Panel".local { w.close() }
                controlPanel.close()
                AppDelegate.shared.closeCamera()
                AVOutputClass.shared.closePreview()
                pendingWrites.leave()
            }

            let activeStream = stream
            stream = nil

            // Always stop unified microphone capture engine cleanly
            AudioCaptureEngine.shared.stopRecording()
            AudioCaptureEngine.shared.flushMix()

            let finalizeCleanup: (Bool, String) -> Void = { success, savedPath in
                pendingWrites.notify(queue: writerQueue) {
                    autoStop = 0
                    lastPTS = nil
                    timeOffset = .zero
                    recordCam = ""
                    recordDevice = ""
                    isMagnifierEnabled = false
                    isPaused = false
                    isResume = false
                    isPreparingOrCountingDown = false
                    sessionStarted = false
                    sessionStartPTS = .invalid
                    lastAudioPTS = .invalid
                    clock = ActiveRecordingClock()
                    plan = nil
                    filter = nil
                    lastMeasuredBytes = 0
                    lastMeasuredTime = 0
                    window = nil
                    screen = nil
                    application = nil
                    streamType = nil
                    filePath = ""
                    saveFrame = false
                    vW = nil
                    vwInput = nil
                    pixelBufferAdaptor = nil
                    awInput = nil
                    micInput = nil
                    audioFile = nil
                    currentStreamConfig = nil
                    segmentBasePath = ""
                    segmentIndex = 1
                    segmentStartActiveDuration = 0
                    isRollingSegment = false
                    isZoomTargetActive = false
                    currentZoomScale = 1.0
                    currentZoomCenter = CGPoint(x: 0.5, y: 0.5)
                    recentFrameTimestamps.removeAll()
                    droppedFrameCount = 0
                    isStopping = false
                    let previewFrame = firstFrame
                    firstFrame = nil
                    latestFrameImage = nil
                    let completionCallbacks = pendingStopCompletionHandlers
                    pendingStopCompletionHandlers.removeAll()

                    DispatchQueue.main.async {
                        SleepPreventer.shared.allowSleep()
                        hideMousePointer = false
                        hideScreenMagnifier = false
                        RecordingTelemetry.shared.reset()
                        StatusBarController.shared.updateForCurrentState()

                        if success, let notice = stopReasonNotice, !notice.isEmpty {
                            showNotification(title: "Recording Auto-Saved".local, body: notice)
                        }

                        if success, !savedPath.isEmpty {
                            if trimAfterRecord && currentType != .systemaudio && completionCallbacks.isEmpty {
                                AppDelegate.shared.createNewWindow(
                                    view: VideoTrimmerView(videoURL: savedPath.url),
                                    title: savedPath.lastPathComponent,
                                    only: false
                                )
                            } else if showPreviewFlag && completionCallbacks.isEmpty {
                                showPreview(path: savedPath, sampleBuffer: previewFrame, isAudio: currentType == .systemaudio)
                            } else {
                                showNotification(
                                    title: "Recording Completed".local,
                                    body: String(format: "File saved to: %@".local, savedPath)
                                )
                            }
                        }

                        completionCallbacks.forEach { $0() }
                    }
                }
            }

            // Stop SCStream asynchronously, then finish AVAssetWriter safely
            let finishWriterBlock = {
                if currentType != .systemaudio, let writer = vW {
                    // CRITICAL CRASH GUARD: Calling markAsFinished/finishWriting before startSession throws NSInternalInconsistencyException!
                    guard wasSessionStarted else {
                        if writer.status == .writing { writer.cancelWriting() }
                        showNotification(
                            title: "No Frames Captured".local,
                            body: "Recording ended before any visible frame arrived (check if target window was minimized).".local
                        )
                        finalizeCleanup(false, "")
                        return
                    }

                    if writer.status == .writing {
                        vwInput?.markAsFinished()
                        awInput?.markAsFinished()
                        micInput?.markAsFinished()
                        writer.finishWriting {
                            if writer.status != .completed || getRecordingFileSizeBytes() <= 0 {
                                let err = writer.error?.localizedDescription ?? "Unknown Error".local
                                showNotification(title: "Failed to save file".local, body: err)
                                finalizeCleanup(false, "")
                            } else {
                                finalizeCleanup(true, currentPath)
                            }
                        }
                    } else {
                        let err = writer.error?.localizedDescription ?? "Unknown Error".local
                        showNotification(title: "Failed to save file".local, body: err)
                        finalizeCleanup(false, "")
                    }
                } else {
                    do {
                        guard currentType == .systemaudio, let sink = audioFile else {
                            // Startup may have failed before a writer was created.
                            finalizeCleanup(false, "")
                            return
                        }
                        try sink.finish()
                        guard getRecordingFileSizeBytes() > 0 else { throw CocoaError(.fileWriteUnknown) }
                        finalizeCleanup(true, currentPath)
                    } catch {
                        showNotification(title: "Failed to save file".local, body: error.localizedDescription)
                        finalizeCleanup(false, "")
                    }
                }
            }

            if let activeStream {
                Task {
                    try? await activeStream.stopCapture()
                    writerQueue.async { finishWriterBlock() }
                }
            } else {
                finishWriterBlock()
            }
        }
    }

    static func requestSnapshot() {
        writerQueue.async {
            guard stream != nil, streamType != .systemaudio, !isStopping, !isPaused else { return }
            saveFrame = true
        }
    }

    // MARK: - Smooth Zoom Focus Control

    static func setZoomActive(_ active: Bool) {
        writerQueue.async {
            let enabled = active && plan?.hdr != true
            isZoomTargetActive = enabled
            DispatchQueue.main.async { RecordingTelemetry.shared.isZoomActive = enabled }
        }
    }

    static func toggleZoom() {
        writerQueue.async {
            guard plan?.hdr != true else {
                showNotification(title: "HDR", body: "Zoom is unavailable in HDR mode.".local)
                return
            }
            let next = !isZoomTargetActive
            isZoomTargetActive = next
            DispatchQueue.main.async {
                RecordingTelemetry.shared.isZoomActive = next
            }
        }
    }

    static func updateCursorPositionForZoom(screenPoint: NSPoint) {
        guard let screen = (screen?.nsScreen ?? getScreenWithMouse()) else { return }
        let nx = max(0.0, min(1.0, (screenPoint.x - screen.frame.minX) / max(1.0, screen.frame.width)))
        let ny = max(0.0, min(1.0, (screenPoint.y - screen.frame.minY) / max(1.0, screen.frame.height)))
        writerQueue.async {
            liveCursorNormalized = CGPoint(x: nx, y: ny)
        }
    }

    // MARK: - Seamless Auto-Split Segment Rollover (Feature 8)

    static func checkAndRolloverSegmentIfNeeded() {
        writerQueue.async {
            let splitMins = plan?.splitMinutes ?? ud.integer(forKey: "autoSplitMinutes")
            guard splitMins > 0, streamType != .systemaudio, streamType != .idevice,
                  !RecordingPolicy.shouldStop(elapsed: currentActiveDuration(), minutes: autoStop) else { return }
            guard !isStopping, !isRollingSegment, !isPaused, !isResume,
                  sessionStarted,
                  let conf = currentStreamConfig,
                  currentActiveDuration() - segmentStartActiveDuration >= Double(splitMins) * 60 else { return }

            isRollingSegment = true
            AudioCaptureEngine.shared.flushMix()
            guard let oldWriter = vW, oldWriter.status == .writing else {
                isRollingSegment = false
                stopRecording()
                return
            }
            let oldVW = vwInput
            let oldAW = awInput
            let oldMic = micInput
            let finishedPath = filePath
            let finishedPart = segmentIndex

            // Keep the current segment intact if the next output destination is unavailable.
            let nextIndex = segmentIndex + 1
            do {
                try AppDelegate.shared.createSegmentWriter(conf: conf, segmentIndex: nextIndex)
            } catch {
                isRollingSegment = false
                showNotification(title: "Failed to Record".local, body: error.localizedDescription)
                stopRecording()
                return
            }
            // Finalize the old segment asynchronously after the new writer is ready.
            oldVW?.markAsFinished()
            oldAW?.markAsFinished()
            oldMic?.markAsFinished()
            pendingWrites.enter()
            oldWriter.finishWriting {
                defer { pendingWrites.leave() }
                if oldWriter.status == .completed {
                    showNotification(
                        title: String(format: "Segment %d Saved".local, finishedPart),
                        body: finishedPath.lastPathComponent
                    )
                } else {
                    showNotification(title: "Failed to save file".local,
                                     body: oldWriter.error?.localizedDescription ?? finishedPath.lastPathComponent)
                }
            }

            firstFrame = nil
            lastMeasuredTime = 0
            segmentIndex = nextIndex
            sessionStarted = false
            sessionStartPTS = .invalid
            lastAudioPTS = .invalid
            segmentStartActiveDuration = currentActiveDuration()

            DispatchQueue.main.async {
                RecordingTelemetry.shared.currentSegmentIndex = nextIndex
            }
            isRollingSegment = false
        }
    }

    // MARK: - Preview Window

    @MainActor
    static func showPreview(path: String, sampleBuffer: CMSampleBuffer? = nil, isAudio: Bool = false) {
        guard ud.bool(forKey: "showPreview"), let screen = getScreenWithMouse() else { return }
        let previewImage: NSImage
        if isAudio {
            previewImage = NSImage(systemSymbolName: "waveform.circle.fill", accessibilityDescription: "Audio")
                ?? NSImage(size: NSSize(width: 120, height: 120))
        } else if let img = sampleBuffer?.nsImage {
            previewImage = img
        } else {
            previewImage = NSImage(systemSymbolName: "film", accessibilityDescription: "Video")
                ?? NSImage(size: NSSize(width: 120, height: 120))
        }

        let contentView = NSHostingView(rootView: PreviewView(frame: previewImage, filePath: path))
        previewWindow.contentView = contentView
        previewWindow.setFrameOrigin(NSPoint(x: screen.frame.maxX - 284, y: screen.frame.minY + 24))
        previewWindow.orderFront(nil)
    }

    // MARK: - Timestamp Adjustment (Used for both Video and Audio after Pause/Resume)

    static func adjustTime(sample: CMSampleBuffer, by offset: CMTime) -> CMSampleBuffer? {
        guard offset.value > 0, CMSampleBufferGetFormatDescription(sample) != nil else { return sample }
        // One timing entry can describe an entire PCM packet, even with 480+ samples.
        var needed: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil,
                                                    entriesNeededOut: &needed) == noErr,
              needed > 0 else { return nil }
        var timingInfo = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: needed)
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: needed, arrayToFill: &timingInfo,
                                                    entriesNeededOut: nil) == noErr else { return nil }

        for i in 0..<timingInfo.count {
            if timingInfo[i].decodeTimeStamp.isValid {
                timingInfo[i].decodeTimeStamp = CMTimeSubtract(timingInfo[i].decodeTimeStamp, offset)
            }
            if timingInfo[i].presentationTimeStamp.isValid {
                timingInfo[i].presentationTimeStamp = CMTimeSubtract(timingInfo[i].presentationTimeStamp, offset)
            }
        }

        var outSampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: nil,
            sampleBuffer: sample,
            sampleTimingEntryCount: timingInfo.count,
            sampleTimingArray: &timingInfo,
            sampleBufferOut: &outSampleBuffer
        )
        return status == noErr ? outSampleBuffer : nil
    }
}
