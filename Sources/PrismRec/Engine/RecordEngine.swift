//
//  RecordEngine.swift
//  PrismRec
//
//  ScreenCaptureKit configuration and serialized media writing.

import AVFAudio
import AVFoundation
import Foundation
import ScreenCaptureKit
import UserNotifications
import VideoToolbox

extension AppDelegate {
    @MainActor @objc func prepRecord(
        type: String,
        screens: SCDisplay?,
        windows: [SCWindow]?,
        applications: [SCRunningApplication]?,
        fastStart: Bool = false
    ) {
        // Double-start race guard: ignore duplicate start triggers while already recording or stopping
        guard !SCContext.isQuitting, !SCContext.isStopping, !SCContext.isPreparingOrCountingDown,
              SCContext.stream == nil, SCContext.streamType == nil else {
            return
        }
        SCContext.isPreparingOrCountingDown = true
        let id = UUID()
        preparationID = id
        // The countdown can outlive a display, app or window. Resolve the target
        // again and reject a vanished selection instead of recording another one.
        Task { @MainActor in
            let content = await SCContext.fetchAvailableContent()
            guard !SCContext.isQuitting, SCContext.isPreparingOrCountingDown, self.preparationID == id else { return }
            self.preparationID = nil
            self.prepareTarget(type: type, screens: screens, windows: windows,
                               applications: applications, fastStart: fastStart, available: content)
        }
    }

    @MainActor
    private func prepareTarget(type: String, screens: SCDisplay?, windows: [SCWindow]?,
                               applications: [SCRunningApplication]?, fastStart: Bool,
                               available: SCShareableContent?) {
        let cleanupAbort: () -> Void = {
            SCContext.streamType = nil
            SCContext.filter = nil
            SCContext.screen = nil
            SCContext.window = nil
            SCContext.application = nil
            SCContext.autoStop = 0
            SCContext.isPreparingOrCountingDown = false
            for w in NSApp.windows where w.title == "Area Overlayer".local { w.close() }
        }

        switch type {
        case "window":      SCContext.streamType = .window
        case "windows":     SCContext.streamType = .windows
        case "display":     SCContext.streamType = .screen
        case "application": SCContext.streamType = .application
        case "area":        SCContext.streamType = .screenarea
        case "audio":       SCContext.streamType = .systemaudio
        default:
            cleanupAbort()
            return
        }

        // Fail a quick start if the configured drive has disappeared.
        guard SCContext.ensureWritableOutputFolder(preferred: saveDirectory, allowInteractiveFallback: !fastStart) != nil else {
            cleanupAbort()
            return
        }

        guard let available else {
            cleanupAbort()
            return
        }

        if let screens {
            SCContext.screen = available.displays.first(where: { $0.displayID == screens.displayID })
        } else {
            cleanupAbort()
            return
        }

        if let windows {
            let matched = available.windows.filter { fresh in
                windows.contains {
                    $0.windowID == fresh.windowID &&
                    $0.owningApplication?.processID == fresh.owningApplication?.processID
                }
            }
            guard !matched.isEmpty, matched.count == windows.count else {
                cleanupAbort()
                showNotification(
                    title: "Target Window Closed".local,
                    body: "The selected window was closed before recording started.".local
                )
                return
            }
            SCContext.window = matched
        } else if SCContext.streamType == .window || SCContext.streamType == .windows {
            cleanupAbort()
            return
        }

        if let applications {
            let matched = available.applications.filter { fresh in
                applications.contains { $0.processID == fresh.processID && $0.bundleIdentifier == fresh.bundleIdentifier }
            }
            guard !matched.isEmpty, matched.count == applications.count else {
                showNotification(title: "Failed to Record".local, body: "The selected application is no longer running.".local)
                cleanupAbort()
                return
            }
            SCContext.application = matched
        } else if SCContext.streamType == .application {
            cleanupAbort()
            return
        }

        guard let screen = SCContext.screen,
              SCContext.streamType != .screenarea || SCContext.screenArea != nil else {
            showNotification(title: "Failed to Record".local, body: "The selected display is unavailable.".local)
            cleanupAbort()
            return
        }

        let qrSelf = SCContext.getSelf()
        let qrWindows = SCContext.getSelfWindows()
        let dockApp = available.applications.first(where: { $0.bundleIdentifier == "com.apple.dock" })
        let wallpaper = available.windows.filter {
            guard let title = $0.title else { return false }
            return $0.owningApplication?.bundleIdentifier == "com.apple.dock" && title != "LPSpringboard" && title != "Dock"
        }
        let desktop = available.windows.filter {
            guard let title = $0.title else { return false }
            return $0.owningApplication?.bundleIdentifier == "" && title == "Desktop"
        }
        let dockWindow = available.windows.filter {
            guard let title = $0.title else { return true }
            return $0.owningApplication?.bundleIdentifier == "com.apple.dock" && title == "Dock"
        }
        let desktopFiles = available.windows.filter {
            $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.title == "" && $0.frame == screen.frame
        }
        let controlCenterApps = available.applications.filter { $0.bundleIdentifier == "com.apple.controlcenter" }
        let mouseWindow = available.windows.filter {
            $0.title == "Mouse Pointer".local && $0.owningApplication?.bundleIdentifier == Bundle.main.bundleIdentifier
        }
        let camLayer = available.windows.filter {
            $0.title == "Camera Overlayer".local && $0.owningApplication?.bundleIdentifier == Bundle.main.bundleIdentifier
        }

        var appBlackList = Set<String>()
        if let savedData = ud.data(forKey: "hiddenApps"),
           let decodedApps = try? JSONDecoder().decode([AppInfo].self, from: savedData) {
            appBlackList = Set(decodedApps.map(\.bundleID))
        }
        let excludedApps = available.applications.filter { appBlackList.contains($0.bundleIdentifier) }

        switch SCContext.streamType {
        case .window, .windows:
            if var included = SCContext.window, !included.isEmpty {
                if included.count > 1 {
                    if highlightMouse { included += mouseWindow }
                    if background == .wallpaper, dockApp != nil { included += wallpaper }
                    SCContext.filter = SCContentFilter(display: screen, including: included + camLayer)
                    if #available(macOS 14.2, *) { SCContext.filter?.includeMenuBar = includeMenuBar }
                } else {
                    SCContext.streamType = .window
                    SCContext.filter = SCContentFilter(desktopIndependentWindow: included[0])
                }
            }
        case .screen, .screenarea:
            if SCContext.streamType == .screenarea,
               let area = SCContext.screenArea,
               let name = screen.nsScreen?.localizedName {
                var saved = (ud.object(forKey: "savedArea") as? [String: [String: CGFloat]]) ?? [:]
                saved[name] = ["x": area.origin.x, "y": area.origin.y, "width": area.width, "height": area.height]
                ud.set(saved, forKey: "savedArea")
            }
            var excluded = excludedApps
            var except = [SCWindow]()
            if hideCCenter { excluded += controlCenterApps }
            if hideSelf { except += qrWindows }
            if background != .wallpaper, dockApp != nil {
                except += wallpaper
                except += desktop
            }
            if hideDesktopFiles { except += desktopFiles }
            SCContext.filter = SCContentFilter(display: screen, excludingApplications: excluded, exceptingWindows: except)
            if #available(macOS 14.2, *) { SCContext.filter?.includeMenuBar = includeMenuBar }
        case .application:
            var included = SCContext.application ?? []
            var except = [SCWindow]()
            if let qrSelf { included.append(qrSelf) }
            let withFinder = included.contains(where: { $0.bundleIdentifier == "com.apple.finder" })
            if withFinder && hideDesktopFiles { except += desktopFiles }
            if hideSelf { except += qrWindows }
            if background == .wallpaper, let dock = dockApp {
                included.append(dock)
                except += dockWindow
            }
            SCContext.filter = SCContentFilter(display: screen, including: included, exceptingWindows: except)
            if #available(macOS 14.2, *) { SCContext.filter?.includeMenuBar = includeMenuBar }
        case .systemaudio:
            SCContext.filter = SCContentFilter(display: screen, excludingApplications: [], exceptingWindows: [])
        default:
            cleanupAbort()
            return
        }

        guard let filter = SCContext.filter else {
            cleanupAbort()
            return
        }
        Task { await record(filter: filter) }
    }

    @MainActor
    func record(filter: SCContentFilter) async {
        guard !SCContext.isQuitting, SCContext.filter === filter, !SCContext.isStopping else { return }
        let audioOnly = SCContext.streamType == .systemaudio
        let granted = recordMic ? await AVCaptureDevice.requestAccess(for: .audio) : false
        guard !SCContext.isQuitting, SCContext.filter === filter, !SCContext.isStopping else { return }
        if recordMic && !granted {
            showNotification(title: "Permission Required".local, body: "Recording without microphone audio.".local)
        }
        var plan = RecordingPlan(audioOnly: audioOnly, micGranted: granted)
        SCContext.writerQueue.sync {
            SCContext.timeOffset = .zero
            SCContext.isPaused = false
            SCContext.isResume = false
            SCContext.sessionStarted = false
            SCContext.sessionStartPTS = .invalid
            SCContext.lastAudioPTS = .invalid
            SCContext.clock = ActiveRecordingClock()
            SCContext.lastPTS = nil
            SCContext.droppedFrameCount = 0
            SCContext.recentFrameTimestamps.removeAll()
            self.frameQueue.removeAll()
            self.isPresenterON = false
            self.presenterType = "OFF"
            self.presenterReadyAt = 0
        }

        let isHDR = plan.hdr

        let conf: SCStreamConfiguration
        if isHDR {
            if #available(macOS 15.0, *) {
                conf = SCStreamConfiguration(preset: .captureHDRStreamLocalDisplay)
            } else {
                conf = SCStreamConfiguration()
            }
        } else {
            conf = SCStreamConfiguration()
        }

        conf.width = 16
        conf.height = 16

        if !audioOnly {
            let scaleFactor = CGFloat(filter.pointPixelScale)
            var sourcePoints = filter.contentRect.size

            if SCContext.streamType == .screenarea,
               let nsRect = SCContext.screenArea,
               let scScreen = SCContext.screen {
                // Fool-proof clamp: ensure area rect stays inside display bounds with >= 64×64 dimensions
                let clampedW = max(64, min(nsRect.size.width, scScreen.frame.width))
                let clampedH = max(64, min(nsRect.size.height, scScreen.frame.height))
                let clampedX = max(0, min(nsRect.origin.x, scScreen.frame.width - clampedW))
                let rawNewY = scScreen.frame.height - clampedH - nsRect.origin.y
                let clampedY = max(0, min(rawNewY, scScreen.frame.height - clampedH))
                conf.sourceRect = CGRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
                sourcePoints = conf.sourceRect.size
            }

            let outSize = resolutionScale.outputSize(sourcePoints: sourcePoints, scaleFactor: scaleFactor)
            conf.width = outSize.width
            conf.height = outSize.height

            conf.showsCursor = showMouse
            if background != .wallpaper {
                conf.backgroundColor = SCContext.getBackgroundColor()
            }

            conf.pixelFormat = pixelFormat.cvPixelFormat(isHDR: isHDR, withAlpha: plan.alpha)
            conf.colorSpaceName = plan.color.cgColorSpaceName(isHDR: isHDR)
            conf.queueDepth = max(4, min(8, queueDepth))
        }

        conf.capturesAudio = plan.system
        conf.sampleRate = 48000
        conf.channelCount = 2

        if audioOnly {
            conf.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        } else {
            conf.minimumFrameInterval = plan.fps > 0 ? CMTime(value: 1, timescale: CMTimeScale(plan.fps)) : .zero
        }

        if !audioOnly && plan.encoder == .h264 {
            var session: VTCompressionSession?
            let status = VTCompressionSessionCreate(
                allocator: nil,
                width: Int32(conf.width),
                height: Int32(conf.height),
                codecType: kCMVideoCodecType_H264,
                encoderSpecification: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true] as CFDictionary,
                imageBufferAttributes: nil,
                compressedDataAllocator: nil,
                outputCallback: nil,
                refcon: nil,
                compressionSessionOut: &session
            )
            if let session { VTCompressionSessionInvalidate(session) }
            if status != noErr {
                let response = await MainActor.run {
                    showAlertOnMain(
                        level: .critical,
                        title: "Encoder Warning",
                        message: String(format: "H.264 hardware encoding is unavailable at %d × %d. Switch to H.265 for this recording?".local, conf.width, conf.height),
                        button1: "Use H.265",
                        button2: "Continue with H.264"
                    )
                }
                if response == .alertFirstButtonReturn {
                    plan = RecordingPlan(audioOnly: false, micGranted: granted, forceHEVC: true)
                }
            }
        }

        guard SCContext.filter === filter, !SCContext.isStopping, !SCContext.isQuitting else { return }
        let stream = SCStream(filter: filter, configuration: conf, delegate: self)
        SCContext.writerQueue.sync {
            SCContext.plan = plan
            SCContext.stream = stream
        }

        do {
            if !audioOnly {
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: SCContext.videoSampleQueue)
            }
            if plan.system {
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: SCContext.audioSampleQueue)
            }
            if audioOnly {
                guard prepareAudioRecording() else { throw CocoaError(.fileWriteUnknown) }
            } else {
                SCContext.currentStreamConfig = conf
                SCContext.segmentBasePath = SCContext.getFilePath()
                SCContext.segmentIndex = 1
                SCContext.segmentStartActiveDuration = 0
                try createSegmentWriter(conf: conf, segmentIndex: 1)
            }
            if plan.microphone {
                AudioCaptureEngine.shared.startRecording(deviceName: micDevice, stream: stream)
            }
            SCContext.pendingWrites.enter()
            defer { SCContext.pendingWrites.leave() }
            try await stream.startCapture()
            guard SCContext.stream === stream, !SCContext.isStopping, !SCContext.isQuitting else {
                try? await stream.stopCapture()
                return
            }
            SCContext.isPreparingOrCountingDown = false
        } catch {
            guard SCContext.stream === stream, !SCContext.isStopping else { return }
            // Use the same finalization path for failed starts and regular stops.
            SCContext.stopRecording()
            _ = createAlert(title: "Failed to Record", message: error.localizedDescription, button1: "OK").runModal()
            return
        }

        await MainActor.run {
            guard SCContext.stream === stream, !SCContext.isStopping, !SCContext.isQuitting else { return }
            if !audioOnly {
                self.registerGlobalMouseMonitor()
                if ud.bool(forKey: "enableKeystrokeOverlay") {
                    SCContext.ensureAccessibilityPermission(prompt: true)
                    KeystrokeOverlayController.shared.start()
                }
                if ud.bool(forKey: "enablePreRecordCamera") {
                    self.startConfiguredCameraForRecording()
                }
            }
            RecordingTelemetry.shared.isRecording = true
            RecordingTelemetry.shared.isPaused = false
            RecordingTelemetry.shared.streamType = SCContext.streamType
            RecordingTelemetry.shared.currentSegmentIndex = 1
            StatusBarController.shared.updateForCurrentState()
            if self.preventSleep {
                SleepPreventer.shared.preventSleep(reason: "PrismRec screen recording in progress")
            }
        }
    }

    // MARK: - Audio-Only Setup

    @discardableResult
    func prepareAudioRecording() -> Bool {
        let plan = SCContext.plan ?? RecordingPlan(audioOnly: true)
        let format = plan.audio
        var ext = "m4a"
        switch format {
        case .aac, .alac: ext = "m4a"
        case .flac:       ext = "flac"
        case .opus:       ext = "caf"
        case .wav:        ext = "wav"
        }

        let basePath = SCContext.getFilePath()
        let path = SCContext.uniqueOutputFilePath(basePath: basePath, ext: ext)

        do {
            SCContext.plan = plan
            SCContext.audioFile = try AudioFileSink(
                url: path.url,
                settings: SCContext.updateAudioSettings(format: format.rawValue, channels: 2, isAudioOnlyFile: true, plan: plan)
            )
            SCContext.filePath = path
            return true
        } catch {
            print("[RecordEngine] Audio file init error: \(error.localizedDescription)")
            SCContext.audioFile = nil
            return false
        }
    }

    // MARK: - Video writer

    func createSegmentWriter(conf: SCStreamConfiguration, segmentIndex: Int) throws {
        let plan = SCContext.plan ?? RecordingPlan()
        let isHDR = plan.hdr
        let withAlpha = plan.alpha
        let effectiveEncoder = plan.encoder
        let effectiveFormat = plan.container
        let frameRate = plan.fps
        let qualityPreset = plan.quality
        let keyframeInterval = plan.keyframe
        let ext = effectiveFormat.rawValue
        let basePath = SCContext.segmentBasePath.isEmpty ? SCContext.getFilePath() : SCContext.segmentBasePath
        let partSuffix = (segmentIndex > 1) ? "_Part\(segmentIndex)" : ""

        // Collision-safe clean filename
        let outputPath = SCContext.uniqueOutputFilePath(basePath: "\(basePath)\(partSuffix)", ext: ext)
        let writer = try AVAssetWriter(outputURL: outputPath.url, fileType: effectiveFormat.avFileType)
        func setupError() -> Error {
            writer.error ?? NSError(domain: "PrismRec.Writer", code: 1,
                                    userInfo: [NSLocalizedDescriptionKey: "Failed to Record".local])
        }

        // Shorter fragments limit the amount of media waiting for a new index.
        if plan.fragment {
            writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
        }

        let targetBitrate = BitrateCalculator.targetBitrateBps(
            width: conf.width,
            height: conf.height,
            fps: frameRate,
            encoder: effectiveEncoder,
            quality: qualityPreset,
            bitrateMode: plan.bitrate,
            customBitrateMbps: plan.customMbps,
            isHDR: isHDR
        )

        let expectedFPS = frameRate > 0 ? frameRate : 60
        let codecType = effectiveEncoder.avCodecType(withAlpha: withAlpha, isHDR: isHDR)

        var videoSettings: [String: Any] = [
            AVVideoCodecKey: codecType,
            AVVideoWidthKey: conf.width,
            AVVideoHeightKey: conf.height
        ]

        if !effectiveEncoder.isProRes {
            var compressionProps: [String: Any] = [
                AVVideoAverageBitRateKey: targetBitrate,
                AVVideoExpectedSourceFrameRateKey: expectedFPS,
                AVVideoQualityKey: qualityPreset.vtQuality
            ]

            if effectiveEncoder == .h265 && !withAlpha {
                compressionProps[AVVideoProfileLevelKey] = isHDR
                    ? kVTProfileLevel_HEVC_Main10_AutoLevel
                    : kVTProfileLevel_HEVC_Main_AutoLevel
            } else if effectiveEncoder == .h264 {
                compressionProps[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
            }

            if keyframeInterval != .auto {
                compressionProps[AVVideoMaxKeyFrameIntervalKey] = expectedFPS * keyframeInterval.rawValue
                compressionProps[AVVideoMaxKeyFrameIntervalDurationKey] = Double(keyframeInterval.rawValue)
            }

            videoSettings[AVVideoCompressionPropertiesKey] = compressionProps
        }

        if isHDR {
            videoSettings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_SMPTE_ST_2084_PQ,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020
            ]
        } else {
            switch plan.color {
            case .displayP3:
                videoSettings[AVVideoColorPropertiesKey] = [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ]
            default:
                videoSettings[AVVideoColorPropertiesKey] = [
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ]
            }
        }

        print("[PrismRec] Segment \(segmentIndex) | \(conf.width)×\(conf.height) @ \(frameRate == 0 ? "Native" : "\(frameRate)")fps | \(effectiveEncoder.displayName) | fMP4=\(plan.fragment) | \(String(format: "%.1f", Double(targetBitrate) / 1_000_000.0)) Mbps")

        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else { throw setupError() }
        let vwInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vwInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(vwInput) else { throw setupError() }
        writer.add(vwInput)

        // Attach GPU PixelBufferAdaptor for zero-stutter Smooth Zoom Focus compositing
        let adaptorAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: conf.width,
            kCVPixelBufferHeightKey as String: conf.height,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vwInput,
            sourcePixelBufferAttributes: adaptorAttrs
        )

        func makeAudioInput() throws -> AVAssetWriterInput {
            let settings = SCContext.updateAudioSettings(format: plan.audio.rawValue, channels: 2, plan: plan)
            let fallback = SCContext.updateAudioSettings(format: AudioFormat.aac.rawValue, channels: 2, plan: plan)
            for candidate in [settings, fallback] where writer.canApply(outputSettings: candidate, forMediaType: .audio) {
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: candidate)
                input.expectsMediaDataInRealTime = true
                guard writer.canAdd(input) else { continue }
                writer.add(input)
                return input
            }
            throw setupError()
        }
        let awInput = plan.system || plan.microphone ? try makeAudioInput() : nil
        let micInput = plan.microphone && plan.system && !plan.mixed ? try makeAudioInput() : nil

        // Publish only after the replacement writer really started.
        guard writer.startWriting() else { throw setupError() }
        SCContext.plan = plan
        SCContext.filePath = outputPath
        SCContext.vW = writer
        SCContext.vwInput = vwInput
        SCContext.pixelBufferAdaptor = adaptor
        SCContext.awInput = awInput
        SCContext.micInput = micInput
    }

    // MARK: - Presenter Overlay Callbacks

    func outputVideoEffectDidStart(for stream: SCStream) {
        SCContext.writerQueue.async {
            guard SCContext.stream === stream else { return }
            self.isPresenterON = true
            self.deferPresenterFrames()
            DispatchQueue.main.async {
                if SCContext.stream === stream { camWindow.orderOut(nil) }
            }
        }
    }

    private func deferPresenterFrames() {
        let delay = max(0, min(10, ud.integer(forKey: "poSafeDelay")))
        presenterReadyAt = ProcessInfo.processInfo.systemUptime + TimeInterval(delay)
    }

    func outputVideoEffectDidStop(for stream: SCStream) {
        SCContext.writerQueue.async {
            guard SCContext.stream === stream else { return }
            self.presenterType = "OFF"
            self.isPresenterON = false
            self.presenterReadyAt = 0
            DispatchQueue.main.async {
                if SCContext.stream === stream && SCContext.captureSession != nil { camWindow.orderFront(nil) }
            }
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        processSample(sampleBuffer, of: outputType, source: stream)
    }

    func processSample(_ sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType, source: SCStream?) {
        guard sampleBuffer.isValid, sampleBuffer.dataReadiness == .ready,
              sampleBuffer.presentationTimeStamp.isNumeric else { return }
        SCContext.writerQueue.async {
            guard source === SCContext.stream, !SCContext.isStopping, !SCContext.isPaused else { return }
            var buffer = sampleBuffer

            if SCContext.isResume {
                // Wait for a complete frame. Idle notifications do not define a new timeline.
                if SCContext.streamType == .systemaudio {
                    guard outputType == .audio else { return }
                    SCContext.isResume = false
                } else if outputType == .screen {
                    guard let frames = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                          let status = frames.first?[.status] as? Int,
                          status == SCFrameStatus.complete.rawValue,
                          buffer.presentationTimeStamp.isNumeric else { return }
                    SCContext.isResume = false
                    var pts = CMSampleBufferGetPresentationTimeStamp(buffer)
                    if let last = SCContext.lastPTS, last.isValid {
                        if SCContext.timeOffset.isValid && SCContext.timeOffset.value > 0 {
                            pts = CMTimeSubtract(pts, SCContext.timeOffset)
                        }
                        let delta = CMTimeSubtract(pts, last)
                        if delta.isValid && delta.value > 0 {
                            SCContext.timeOffset = (SCContext.timeOffset.value == 0)
                                ? delta
                                : CMTimeAdd(SCContext.timeOffset, delta)
                        }
                    }
                    SCContext.lastPTS = nil
                } else {
                    return
                }
            }

            switch outputType {
            case .screen:
                guard SCContext.streamType != .systemaudio, let imageBuffer = buffer.imageBuffer else { return }

                guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                      let attachments = attachmentsArray.first,
                      let statusRaw = attachments[.status] as? Int,
                      let status = SCFrameStatus(rawValue: statusRaw),
                      status == .complete else { return }

                if SCContext.saveFrame {
                    SCContext.saveFrame = false
                    self.saveSnapshot(imageBuffer: imageBuffer)
                }

                // Cache latest frame for ScreenMagnifier (replaces deprecated CGWindowListCreateImage!)
                if SCContext.isMagnifierEnabled {
                    SCContext.latestFrameImage = buffer.nsImage
                }

                // Use one timeline for the segment session and all appended tracks.
                if SCContext.timeOffset.value > 0 {
                    guard let shifted = SCContext.adjustTime(sample: buffer, by: SCContext.timeOffset) else { return }
                    buffer = shifted
                }
                if let writer = SCContext.vW, writer.status == .writing, !SCContext.sessionStarted {
                    let startPTS = CMSampleBufferGetPresentationTimeStamp(buffer)
                    writer.startSession(atSourceTime: startPTS)
                    SCContext.sessionStartPTS = startPTS
                    SCContext.lastAudioPTS = .invalid
                    SCContext.sessionStarted = true
                    // Rollover creates a new writer, not a new user-visible recording.
                    SCContext.clock.start()
                }

                var pts = CMSampleBufferGetPresentationTimeStamp(buffer)
                let dur = CMSampleBufferGetDuration(buffer)
                if dur.isNumeric && dur.value > 0 {
                    pts = CMTimeAdd(pts, dur)
                } else {
                    let fps = SCContext.plan?.fps ?? 60
                    pts = CMTimeAdd(pts, CMTime(value: 1, timescale: Int32(fps > 0 ? fps : 60)))
                }

                if self.frameQueue.contains(where: { $0 >= pts }) {
                    return
                }
                self.frameQueue.append(pts)
                SCContext.lastPTS = pts

                // Presenter Overlay transition guard
                if #available(macOS 14.2, *),
                   let rect = attachments[.presenterOverlayContentRect] as? [String: Any],
                   let xVal = rect["X"] as? CGFloat {
                    let type: String = (xVal == .infinity) ? "OFF" : (xVal == 0.0 ? "Small" : "Big")
                    if type != self.presenterType {
                        self.presenterType = type
                        self.deferPresenterFrames()
                    }
                }
                if self.isPresenterON && ProcessInfo.processInfo.systemUptime < self.presenterReadyAt { return }

                // Emergency writer failure check (e.g. sudden disk I/O error) — stop immediately instead of running a dead timer
                if let writer = SCContext.vW, writer.status == .failed {
                    let errMsg = writer.error?.localizedDescription ?? "Disk write error".local
                    SCContext.stopRecording(stopReasonNotice: errMsg)
                    return
                }

                guard let vwInput = SCContext.vwInput else { return }
                if vwInput.isReadyForMoreMediaData {

                    // Smooth Zoom Focus: zero GPU overhead when unzoomed (scale <= 1.005)
                    let targetZoom: CGFloat = SCContext.isZoomTargetActive ? max(1.5, CGFloat(ud.double(forKey: "zoomFocusScale"))) : 1.0
                    let smoothFactor: CGFloat = 0.16
                    SCContext.currentZoomScale += (targetZoom - SCContext.currentZoomScale) * smoothFactor
                    if !SCContext.isZoomTargetActive && SCContext.currentZoomScale < 1.005 {
                        SCContext.currentZoomScale = 1.0
                    }
                    SCContext.currentZoomCenter.x += (SCContext.liveCursorNormalized.x - SCContext.currentZoomCenter.x) * 0.22
                    SCContext.currentZoomCenter.y += (SCContext.liveCursorNormalized.y - SCContext.currentZoomCenter.y) * 0.22

                    var appended = false
                    if SCContext.plan?.hdr != true, SCContext.currentZoomScale > 1.005,
                       let adaptor = SCContext.pixelBufferAdaptor,
                       let srcBuffer = CMSampleBufferGetImageBuffer(buffer),
                       let zoomedBuffer = self.renderZoomedPixelBuffer(
                            source: srcBuffer,
                            adaptor: adaptor,
                            scale: SCContext.currentZoomScale,
                            normalizedCenter: SCContext.currentZoomCenter
                       ) {
                        appended = adaptor.append(zoomedBuffer, withPresentationTime: CMSampleBufferGetPresentationTimeStamp(buffer))
                    } else {
                        appended = vwInput.append(buffer)
                    }

                    if appended {
                        if SCContext.firstFrame == nil { SCContext.firstFrame = buffer }
                        let now = CACurrentMediaTime()
                        SCContext.recentFrameTimestamps.append(now)
                        SCContext.recentFrameTimestamps.removeAll { now - $0 > 1.0 }
                    } else {
                        SCContext.droppedFrameCount += 1
                        if SCContext.vW?.status == .failed { SCContext.stopRecording() }
                    }
                } else {
                    SCContext.droppedFrameCount += 1
                }

            case .audio:
                AudioCaptureEngine.shared.writeSystemAudio(buffer)

            case .microphone:
                break

            @unknown default:
                break
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("[RecordEngine] Stream stopped with error: \(error.localizedDescription)")
        SCContext.writerQueue.async {
            guard SCContext.stream === stream else { return }
            SCContext.stopRecording(
                stopReasonNotice: "Target display or window closed/disconnected. Recording has been safely saved.".local
            )
        }
    }

    // MARK: - GPU Smooth Zoom Compositor (Zero-Stutter Metal CIContext)

    private func renderZoomedPixelBuffer(
        source: CVPixelBuffer,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        scale: CGFloat,
        normalizedCenter: CGPoint
    ) -> CVPixelBuffer? {
        guard let pool = adaptor.pixelBufferPool else { return nil }
        var outputBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outputBuffer) == kCVReturnSuccess,
              let dst = outputBuffer else { return nil }

        let srcImage = CIImage(cvPixelBuffer: source)
        let extent = srcImage.extent
        let outW = CGFloat(CVPixelBufferGetWidth(dst))
        let outH = CGFloat(CVPixelBufferGetHeight(dst))

        let cropW = extent.width / scale
        let cropH = extent.height / scale
        let centerX = extent.minX + normalizedCenter.x * extent.width
        let centerY = extent.minY + normalizedCenter.y * extent.height

        let clampedX = max(extent.minX, min(extent.maxX - cropW, centerX - cropW / 2))
        let clampedY = max(extent.minY, min(extent.maxY - cropH, centerY - cropH / 2))
        let cropRect = CGRect(x: clampedX, y: clampedY, width: cropW, height: cropH)

        let cropped = srcImage
            .cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
            .transformed(by: CGAffineTransform(scaleX: outW / cropW, y: outH / cropH))

        SharedCIContext.shared.render(cropped, to: dst, bounds: CGRect(x: 0, y: 0, width: outW, height: outH), colorSpace: CGColorSpaceCreateDeviceRGB())
        return dst
    }

    // MARK: - Snapshot Saver (GPU-Accelerated Metal CIContext)

    private func saveSnapshot(imageBuffer: CVImageBuffer) {
        let isHDR = SCContext.plan?.hdr == true
        let url = SCContext.uniqueOutputFilePath(basePath: SCContext.getFilePath(capture: true), ext: "png").url
        SCContext.pendingWrites.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { SCContext.pendingWrites.leave() }
            autoreleasepool {
                let ciImage = CIImage(cvPixelBuffer: imageBuffer)
                let cs = CGColorSpace(name: isHDR ? CGColorSpace.itur_2100_PQ : CGColorSpace.sRGB)
                    ?? CGColorSpaceCreateDeviceRGB()
                do {
                    guard let png = SharedCIContext.shared.pngRepresentation(of: ciImage,
                        format: isHDR ? .RGB10 : .RGBA8, colorSpace: cs) else { throw CocoaError(.fileWriteUnknown) }
                    try png.write(to: url, options: .withoutOverwriting)
                    showNotification(title: "Frame Saved".local, body: String(format: "File saved to: %@".local, url.path))
                } catch {
                    showNotification(title: "Failed to save file".local, body: error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - Buffer Conversions (Using Shared Metal CIContext)

extension CMSampleBuffer {
    var asPCMBuffer: AVAudioPCMBuffer? {
        let numFrames = AVAudioFrameCount(CMSampleBufferGetNumSamples(self))
        guard numFrames > 0,
              let asbd = formatDescription?.audioStreamBasicDescription,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mBitsPerChannel == 32,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              (1...2).contains(asbd.mChannelsPerFrame) else { return nil }
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: asbd.mSampleRate,
            channels: asbd.mChannelsPerFrame,
            interleaved: !isNonInterleaved
        ),
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: numFrames) else { return nil }
        pcm.frameLength = numFrames

        let ok = (try? withAudioBufferList { abl, _ -> Bool in
            let dstList = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)
            guard abl.count == dstList.count else { return false }
            for i in 0..<abl.count {
                guard let src = abl[i].mData, let dst = dstList[i].mData,
                      abl[i].mDataByteSize >= dstList[i].mDataByteSize else { return false }
                let bytes = Int(dstList[i].mDataByteSize)
                memcpy(dst, src, bytes)
            }
            return true
        }) ?? false
        return ok ? pcm : nil
    }

    var nsImage: NSImage? {
        autoreleasepool {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(self) else { return nil }
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            guard let cgImage = SharedCIContext.shared.createCGImage(ciImage, from: ciImage.extent) else { return nil }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
    }
}
