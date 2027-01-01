//
//  AudioCaptureEngine.swift
//  SlimRec
//
//  Microphone capture and host-clock audio routing.

import AppKit
import AVFAudio
import AVFoundation
import CoreAudio
import CoreMedia
import Foundation
import IOKit
import Security
import ScreenCaptureKit

// MARK: - Read-only signature information

enum SignatureInfo {
    struct SignatureStatus {
        let isAdhoc: Bool
        let signerName: String
    }

    /// Inspects the running app bundle's code signature via macOS Security.framework
    static func currentSignatureStatus() -> SignatureStatus {
        var staticCode: SecStaticCode?
        let bundleURL = Bundle.main.bundleURL as CFURL
        guard SecStaticCodeCreateWithPath(bundleURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            return SignatureStatus(isAdhoc: true, signerName: "Ad-hoc")
        }

        var infoCF: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any] else {
            return SignatureStatus(isAdhoc: true, signerName: "Ad-hoc")
        }

        let sigFlags = (info[kSecCodeInfoFlags as String] as? UInt32) ?? 0
        let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let isAdhoc = (sigFlags & SecCodeSignatureFlags.adhoc.rawValue) != 0 || (certs?.isEmpty ?? true)

        var signerName = isAdhoc ? "Ad-hoc" : "Certificate"
        if !isAdhoc, let leaf = certs?.first {
            var commonName: CFString?
            if SecCertificateCopyCommonName(leaf, &commonName) == errSecSuccess,
               let cn = commonName as String? {
                signerName = cn
            }
        }

        return SignatureStatus(isAdhoc: isAdhoc, signerName: signerName)
    }

}

// MARK: - Observable Live Audio Telemetry & Hardware/TCC Status

@MainActor
final class AudioMonitorState: ObservableObject {
    static let shared = AudioMonitorState()

    /// Normalized 0.0 ... 1.0 perceptual level (-52 dBFS -> 0, 0 dBFS -> 1)
    @Published var micLevel: Double = 0.0
    /// Normalized 0.0 ... 1.0 system audio level
    @Published var sysLevel: Double = 0.0
    /// True when MacBook lid is closed (Clamshell mode) while built-in MacBook mic is selected
    /// (Apple hardware physically disconnects the built-in mic when the lid is closed!)
    @Published var isClamshellBuiltInMuted: Bool = false
    /// Suggested real external / iPhone microphone name when clamshell disconnects built-in mic
    @Published var suggestedExternalMicName: String? = nil
    /// Silence alone never implies that the system denied permission.
    @Published var isMicBlockedByTCC: Bool = false
    /// True when macOS System Settings -> Sound -> Input volume is 0% or hardware-muted
    @Published var isSystemInputMuted: Bool = false
    /// Active microphone device name currently being captured
    @Published var activeMicName: String = ""
}

// MARK: - Microphone capture

final class AudioCaptureEngine: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    static let shared = AudioCaptureEngine()

    private let captureQueue = DispatchQueue(label: "io.github.joker123op.slimrec.audioCaptureEngine", qos: .userInteractive)
    private var captureSession: AVCaptureSession?
    private var currentDeviceID: String = ""
    // These two properties are accessed only on writerQueue.
    private var mixer = StereoMixer()
    private var systemLevelUpdate: CFTimeInterval = 0

    // Active recording flags (guarded by captureQueue)
    private var isActivelyRecording: Bool = false
    private weak var activeStream: SCStream?
    private weak var micOutput: AVCaptureAudioDataOutput?
    private var lastUILevelUpdate: CFTimeInterval = 0
    private var disconnectObserver: NSObjectProtocol?

    // Cached 48kHz stereo Float32 format description for self-owned CMSampleBuffer output
    private var stereo48kFormatDesc: CMAudioFormatDescription?

    private static let virtualSilentDriverKeywords: [String] = [
        "wemeet", "wmaudio", "zoomaudiodevice", "blackhole", "soundflower",
        "microsoft teams audio", "loopback audio", "vb-cable"
    ]

    private override init() {
        super.init()
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48000.0,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = kAudioChannelLayoutTag_Stereo
        CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: MemoryLayout<AudioChannelLayout>.size,
            layout: &layout,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &stereo48kFormatDesc
        )

        // Live mid-recording hot-failover if active USB / Bluetooth headset disconnects!
        disconnectObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard let self,
                  let disconnected = note.object as? AVCaptureDevice else { return }
            self.captureQueue.async {
                guard self.isActivelyRecording,
                      disconnected.uniqueID == self.currentDeviceID else { return }
                self.teardownSession()
                showNotification(title: "Microphone disconnected".local, body: "Checking for another input device.".local)
                self.configureAndStartSession(deviceName: "default", forRecording: true)
            }
        }
    }

    // MARK: - Hardware Clamshell & Device Classification Helpers

    /// Reads `AppleClamshellState` directly from IOKit `IOPMrootDomain` (~10 microseconds).
    /// On all Apple Silicon & T2 MacBooks, closing the lid physically cuts power to `BuiltInMicrophoneDevice`.
    static func isMacBookClamshellClosed() -> Bool {
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(rootDomain) }
        if let prop = IORegistryEntryCreateCFProperty(
            rootDomain,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? Bool {
            return prop
        }
        return false
    }

    static func isBuiltInMicrophone(_ device: AVCaptureDevice) -> Bool {
        device.uniqueID.contains("BuiltInMicrophone") || device.uniqueID == "BuiltInMicrophoneDevice"
    }

    static func isVirtualAudioDriver(_ device: AVCaptureDevice) -> Bool {
        let hay = (device.localizedName + " " + device.uniqueID).lowercased()
        return virtualSilentDriverKeywords.contains(where: { hay.contains($0) })
    }

    static func isContinuityIphoneMic(_ device: AVCaptureDevice) -> Bool {
        let name = device.localizedName.lowercased()
        return name.contains("iphone") || name.contains("ipad")
    }

    /// Picks the best real physical/wireless microphone when MacBook built-in mic is hardware-disconnected in clamshell mode.
    /// Priority: 1. System default if external non-virtual (e.g. Bluetooth/USB headset) -> 2. Any USB/Bluetooth headset -> 3. iPhone Continuity Mic
    static func bestExternalMicrophone(from allMics: [AVCaptureDevice] = SCContext.getMicrophone()) -> AVCaptureDevice? {
        let realExternals = allMics.filter { !isBuiltInMicrophone($0) && !isVirtualAudioDriver($0) }
        guard !realExternals.isEmpty else { return nil }

        if let sysDef = AVCaptureDevice.default(for: .audio),
           let matchedDef = realExternals.first(where: { $0.uniqueID == sysDef.uniqueID }) {
            return matchedDef
        }
        if let nonContinuity = realExternals.first(where: { !isContinuityIphoneMic($0) }) {
            return nonContinuity
        }
        return realExternals.first
    }

    // MARK: - CoreAudio HAL Mute & Zero Input Volume Check / Auto-Restore

    static func findCoreAudioDeviceID(for uniqueID: String) -> AudioObjectID? {
        var propSize: UInt32 = 0
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &propSize) == noErr,
              propSize > 0 else { return nil }
        let count = Int(propSize) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &propSize, &ids) == noErr else {
            return nil
        }
        for id in ids {
            var uidCF: Unmanaged<CFString>?
            var uSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var uAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(id, &uAddr, 0, nil, &uSize, &uidCF) == noErr,
               let uid = uidCF?.takeUnretainedValue() as String?,
               uid == uniqueID {
                return id
            }
        }
        return nil
    }

    static func checkAndOptionallyRestoreHALInputGain(uniqueID: String, autoRestore: Bool) -> Bool {
        guard let devID = findCoreAudioDeviceID(for: uniqueID) else { return false }
        var isMutedOrZero = false

        var mute: UInt32 = 0
        var mSize = UInt32(MemoryLayout<UInt32>.size)
        var mAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(devID, &mAddr, 0, nil, &mSize, &mute) == noErr, mute != 0 {
            if autoRestore {
                var unmute: UInt32 = 0
                if AudioObjectSetPropertyData(devID, &mAddr, 0, nil, mSize, &unmute) != noErr {
                    isMutedOrZero = true
                }
            } else {
                isMutedOrZero = true
            }
        }

        for element: UInt32 in [0, 1] {
            var vol: Float32 = 1.0
            var vSize = UInt32(MemoryLayout<Float32>.size)
            var vAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: element
            )
            if AudioObjectGetPropertyData(devID, &vAddr, 0, nil, &vSize, &vol) == noErr {
                if vol < 0.015 {
                    if autoRestore {
                        var targetVol: Float32 = 0.85
                        if AudioObjectSetPropertyData(devID, &vAddr, 0, nil, vSize, &targetVol) != noErr {
                            isMutedOrZero = true
                        }
                    } else {
                        isMutedOrZero = true
                    }
                }
                break
            }
        }
        return isMutedOrZero
    }

    @MainActor
    func restoreCurrentMicInputVolume(selectedMicName: String) {
        if let dev = resolveMicrophone(named: selectedMicName, forRecording: false).device {
            _ = Self.checkAndOptionallyRestoreHALInputGain(uniqueID: dev.uniqueID, autoRestore: true)
            AudioMonitorState.shared.isSystemInputMuted = Self.checkAndOptionallyRestoreHALInputGain(uniqueID: dev.uniqueID, autoRestore: false)
        }
    }

    // MARK: - Smart Microphone Resolution

    func resolveMicrophone(named preferredName: String, forRecording: Bool) -> (device: AVCaptureDevice?, autoSwitchedFromClamshell: Bool) {
        let allMics = SCContext.getMicrophone()
        let clamshellClosed = Self.isMacBookClamshellClosed()

        var candidate: AVCaptureDevice?
        if preferredName != "default", !preferredName.isEmpty {
            candidate = allMics.first(where: { $0.localizedName == preferredName })
        }

        if candidate == nil {
            // Resolving "default" or missing device: avoid virtual drivers & clamshell-disconnected built-in mic!
            if let sysDef = AVCaptureDevice.default(for: .audio),
               !Self.isVirtualAudioDriver(sysDef),
               !(clamshellClosed && Self.isBuiltInMicrophone(sysDef)) {
                candidate = sysDef
            } else if clamshellClosed, let ext = Self.bestExternalMicrophone(from: allMics) {
                candidate = ext
            } else {
                candidate = allMics.first(where: { !Self.isVirtualAudioDriver($0) }) ?? allMics.first
            }
        }

        // If user explicitly picked "MacBook Pro麦克风" while MacBook lid is closed:
        if let chosen = candidate, clamshellClosed && Self.isBuiltInMicrophone(chosen) {
            let fallback = Self.bestExternalMicrophone(from: allMics)
            if forRecording, let fallback {
                // During actual recording, NEVER let clamshell hardware disconnect ruin the user's video with silence!
                return (fallback, true)
            }
            return (chosen, false)
        }

        return (candidate, false)
    }

    // MARK: - Preview Monitor (Runs in OptionsView before recording so user sees live voice meter!)

    func startPreviewMonitor(deviceName: String) {
        captureQueue.async {
            guard !self.isActivelyRecording else { return }
            self.configureAndStartSession(deviceName: deviceName, forRecording: false)
        }
    }

    func stopPreviewMonitor() {
        captureQueue.async {
            guard !self.isActivelyRecording else { return }
            self.teardownSession()
        }
    }

    // MARK: - Active Recording Start / Stop

    func startRecording(deviceName: String, stream: SCStream) {
        captureQueue.async {
            self.isActivelyRecording = true
            self.activeStream = stream
            self.configureAndStartSession(deviceName: deviceName, forRecording: true)
        }
    }

    func stopRecording() {
        captureQueue.async {
            self.isActivelyRecording = false
            self.activeStream = nil
            self.teardownSession()
        }
        DispatchQueue.main.async {
            AudioMonitorState.shared.micLevel = 0
            AudioMonitorState.shared.sysLevel = 0
        }
    }

    // MARK: - Internal Session Configuration

    private func configureAndStartSession(deviceName: String, forRecording: Bool) {
        let clamshellClosed = Self.isMacBookClamshellClosed()
        let fallbackExtName = Self.bestExternalMicrophone()?.localizedName
        let resolved = resolveMicrophone(named: deviceName, forRecording: forRecording)

        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        DispatchQueue.main.async {
            AudioMonitorState.shared.isMicBlockedByTCC = status == .denied || status == .restricted
        }
        guard let device = resolved.device, status == .authorized, device.isConnected else {
            teardownSession()
            if forRecording { notifyMicUnavailable() }
            return
        }

        // Respect system mute and input gain. Only the explicit Unmute button changes them.
        let stillSystemMuted = Self.checkAndOptionallyRestoreHALInputGain(uniqueID: device.uniqueID, autoRestore: false)
        DispatchQueue.main.async {
            AudioMonitorState.shared.isSystemInputMuted = stillSystemMuted
        }

        let isBuiltInDisconnected = clamshellClosed && Self.isBuiltInMicrophone(device)

        let resolvedName = device.localizedName
        let didAutoSwitch = resolved.autoSwitchedFromClamshell

        DispatchQueue.main.async {
            AudioMonitorState.shared.activeMicName = resolvedName
            AudioMonitorState.shared.isClamshellBuiltInMuted = isBuiltInDisconnected
            AudioMonitorState.shared.suggestedExternalMicName = fallbackExtName
            if isBuiltInDisconnected {
                AudioMonitorState.shared.isMicBlockedByTCC = false
            }
            if didAutoSwitch {
                showNotification(
                    title: "Clamshell Mic Auto-Switched".local,
                    body: String(format: "MacBook lid is closed (built-in mic disconnected by hardware). Switched to: %@".local, resolvedName)
                )
            } else if forRecording && isBuiltInDisconnected && fallbackExtName == nil {
                showNotification(
                    title: "MacBook Lid Closed (Mic Muted)".local,
                    body: "Apple hardware disconnects the built-in mic when the lid is closed. Open the lid or connect an external/iPhone mic.".local
                )
            }
        }

        // Reuse warm running session if already capturing the exact same device
        if let existing = captureSession, existing.isRunning, currentDeviceID == device.uniqueID {
            return
        }

        teardownSession()

        let session = AVCaptureSession()
        defer {
            if forRecording && captureSession == nil { notifyMicUnavailable() }
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                print("[AudioCaptureEngine] Cannot add mic input")
                return
            }
            session.addInput(input)

            let output = AVCaptureAudioDataOutput()
            // Force CoreAudio inside AVCaptureAudioDataOutput to resample & upmix ANY device
            // (16kHz Bluetooth, 44.1kHz mono MacBook mic, 48kHz iPhone Continuity Mic) to 48kHz Stereo Float32!
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 48000.0,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            output.setSampleBufferDelegate(self, queue: captureQueue)

            guard session.canAddOutput(output) else {
                print("[AudioCaptureEngine] Cannot add audio data output")
                return
            }
            session.addOutput(output)

            session.startRunning()
            guard session.isRunning else { return }
            captureSession = session
            micOutput = output
            currentDeviceID = device.uniqueID
        } catch {
            print("[AudioCaptureEngine] Failed to start microphone session")
        }
    }

    private func notifyMicUnavailable() {
        showNotification(title: "Microphone unavailable".local, body: "Recording without microphone audio.".local)
    }

    private func teardownSession() {
        micOutput?.setSampleBufferDelegate(nil, queue: nil)
        micOutput = nil
        if let session = captureSession, session.isRunning { session.stopRunning() }
        captureSession = nil
        currentDeviceID = ""
        DispatchQueue.main.async {
            AudioMonitorState.shared.micLevel = 0
        }
    }

    // MARK: - AVCaptureAudioDataOutputSampleBufferDelegate

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard output === micOutput, let pcm = sampleBuffer.asPCMBuffer else { return }
        var host = sampleBuffer.presentationTimeStamp
        if let clock = captureSession?.synchronizationClock {
            let converted = CMSyncConvertTime(host, from: clock, to: CMClockGetHostTimeClock())
            guard converted.isNumeric else { return }
            host = converted
        }
        guard let packet = StereoPacket(pts: host, pcm: pcm) else { return }
        let now = CACurrentMediaTime()
        if now - lastUILevelUpdate >= 0.05 {
            lastUILevelUpdate = now
            let level = Self.perceptualLevel(fromPeak: packet.peak)
            let lidClosed = currentDeviceID.contains("BuiltInMicrophone") && Self.isMacBookClamshellClosed()
            DispatchQueue.main.async {
                AudioMonitorState.shared.micLevel = level
                AudioMonitorState.shared.isClamshellBuiltInMuted = lidClosed
            }
        }
        guard isActivelyRecording, let source = activeStream else { return }
        SCContext.writerQueue.async {
            guard source === SCContext.stream, !SCContext.isPaused, !SCContext.isStopping,
                  !SCContext.isResume, let plan = SCContext.plan, plan.microphone,
                  SCContext.sessionStarted || SCContext.streamType == .systemaudio else { return }
            self.writeMicrophone(packet, plan: plan)
        }
    }

    // MARK: - Audio routing (writerQueue)

    func writeMicrophone(_ packet: StereoPacket, plan: RecordingPlan) {
        if plan.mixed {
            mix(packet, from: .microphone, plan: plan)
        } else {
            let samples = packet.samples.map { StereoMixer.softClip($0 * 1.25) }
            guard let processed = StereoPacket(pts: packet.pts, samples: samples) else { return }
            write(processed, input: plan.system ? SCContext.micInput : SCContext.awInput)
        }
    }

    func writeSystemAudio(_ buffer: CMSampleBuffer) {
        guard let plan = SCContext.plan, plan.system,
              SCContext.streamType == .systemaudio || SCContext.sessionStarted,
              let pcm = buffer.asPCMBuffer,
              let packet = StereoPacket(pts: buffer.presentationTimeStamp, pcm: pcm) else { return }
        let now = CACurrentMediaTime()
        if now - systemLevelUpdate >= 0.05 {
            systemLevelUpdate = now
            let level = Self.perceptualLevel(fromPeak: packet.peak)
            DispatchQueue.main.async { AudioMonitorState.shared.sysLevel = level }
        }
        if plan.mixed {
            mix(packet, from: .system, plan: plan)
        } else if SCContext.streamType == .systemaudio {
            SCContext.clock.start()
            SCContext.audioFile?.append(pcm)
        } else {
            guard let input = SCContext.awInput, input.isReadyForMoreMediaData,
                  let sample = SCContext.adjustTime(sample: buffer, by: SCContext.timeOffset),
                  sample.presentationTimeStamp >= SCContext.sessionStartPTS else { return }
            if !input.append(sample), SCContext.vW?.status == .failed { SCContext.stopRecording() }
        }
    }

    private func mix(_ packet: StereoPacket, from source: StereoMixer.Source, plan: RecordingPlan) {
        if SCContext.streamType == .systemaudio { SCContext.clock.start() }
        for output in mixer.push(packet, from: source, duckingGain: plan.duckingGain) {
            write(output, input: SCContext.awInput)
        }
    }

    func flushMix() {
        for output in mixer.finish() { write(output, input: SCContext.awInput) }
    }

    private func write(_ packet: StereoPacket, input: AVAssetWriterInput?) {
        if SCContext.streamType == .systemaudio {
            writeMixedFramesToAudioFile(packet.samples, frames: packet.frames)
            return
        }
        guard let input, input.isReadyForMoreMediaData,
              let time = AudioPacketTime(host: packet.pts, frames: packet.frames, offset: SCContext.timeOffset,
                                         sessionStart: SCContext.sessionStartPTS, previousEnd: SCContext.lastAudioPTS),
              let buffer = makeStereo48kSampleBuffer(interleavedFloats: packet.samples,
                                                     frames: packet.frames, pts: time.start) else { return }
        if input.append(buffer) {
            SCContext.lastAudioPTS = time.end
        } else if SCContext.vW?.status == .failed {
            SCContext.stopRecording()
        }
    }

    // MARK: - Self-Owned SampleBuffer & AudioFile Builders

    func makeStereo48kSampleBuffer(interleavedFloats: [Float], frames: Int, pts: CMTime) -> CMSampleBuffer? {
        guard frames > 0, frames <= interleavedFloats.count / 2, let formatDesc = stereo48kFormatDesc else { return nil }
        let byteLength = frames * 2 * MemoryLayout<Float>.size

        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteLength,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        ) == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        let copyStatus = interleavedFloats.withUnsafeBytes { rawBuf -> OSStatus in
            guard let base = rawBuf.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: byteLength
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 48000),
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: frames,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )
        return status == noErr ? sampleBuffer : nil
    }

    private func writeMixedFramesToAudioFile(_ interleaved: [Float], frames: Int) {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let chData = pcm.floatChannelData else { return }
        pcm.frameLength = AVAudioFrameCount(frames)
        let left = chData[0]
        let right = chData[1]
        for i in 0..<frames {
            left[i] = interleaved[i * 2]
            right[i] = interleaved[i * 2 + 1]
        }
        SCContext.audioFile?.append(pcm)
    }

    @MainActor
    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Perceptual Level Mapping (-52 dBFS .. 0 dBFS -> 0.0 .. 1.0)

    private static func perceptualLevel(fromPeak peak: Float) -> Double {
        guard peak > 0.00002 else { return 0.0 }
        let db = 20.0 * log10(Double(peak))
        let minDB = -52.0
        if db <= minDB { return 0.02 }
        return min(1.0, max(0.02, (db - minDB) / (-minDB)))
    }
}
