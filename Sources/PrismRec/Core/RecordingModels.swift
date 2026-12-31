//
//  RecordingModels.swift
//  PrismRec
//
//  Enhanced fork of QuickRecorder — full macOS 27 adaptation & pro quality controls
//

import AppKit
import AVFoundation
import CoreMedia
import CoreVideo
import ScreenCaptureKit
import SwiftUI
import VideoToolbox

// MARK: - OS Version Detection

enum OSVersion {
    static let version = ProcessInfo.processInfo.operatingSystemVersion
    static var major: Int { version.majorVersion }
    static var minor: Int { version.minorVersion }
    static var patch: Int { version.patchVersion }

    static var isMacOS15OrLater: Bool { major >= 15 }
    static var isMacOS26OrLater: Bool { major >= 26 }
    static var isMacOS27OrLater: Bool { major >= 27 }

    static var displayString: String {
        "macOS \(major).\(minor).\(patch)"
    }
}

// MARK: - Scene Presets (Beginner-Friendly One-Click Modes)

enum RecordingScenePreset: String, CaseIterable, Identifiable {
    case quickShare = "quickShare"
    case tutorial = "tutorial"
    case gaming = "gaming"
    case cinema = "cinema"
    case custom = "custom"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .quickShare: return "paperplane.fill"
        case .tutorial:   return "graduationcap.fill"
        case .gaming:     return "gamecontroller.fill"
        case .cinema:     return "film.stack.fill"
        case .custom:     return "slider.horizontal.3"
        }
    }

    var title: String {
        switch self {
        case .quickShare: return "Quick Share".local
        case .tutorial:   return "Daily & Tutorial".local
        case .gaming:     return "High-FPS & Motion".local
        case .cinema:     return "Master / Editing".local
        case .custom:     return "Custom (Pro)".local
        }
    }

    var subtitle: String {
        switch self {
        case .quickShare: return "1080p · 30fps · H.264 · Tiny file for chat".local
        case .tutorial:   return "Native · 60fps · H.265 · Crisp & balanced".local
        case .gaming:     return "Native · 120fps · H.265 · Ultra smooth".local
        case .cinema:     return "Native · 60fps · Maximum quality · MOV".local
        case .custom:     return "Manual resolution, bitrate, codec & GOP".local
        }
    }

    var badgeText: String {
        switch self {
        case .quickShare: return "~15 MB/min"
        case .tutorial:   return "~45 MB/min"
        case .gaming:     return "~95 MB/min"
        case .cinema:     return "~180 MB/min"
        case .custom:     return "Pro"
        }
    }

    /// Applies preset values directly to UserDefaults so both Quick Options & Settings stay synced
    func applyToDefaults() {
        ud.set(rawValue, forKey: "scenePreset")
        if self != .custom {
            ud.set(false, forKey: "recordHDR")
            ud.set(false, forKey: "withAlpha")
            if ud.string(forKey: "background") == BackgroundType.clear.rawValue {
                ud.set(BackgroundType.wallpaper.rawValue, forKey: "background")
            }
            ud.set(KeyframeIntervalOption.auto.rawValue, forKey: "keyframeInterval")
            ud.set(6, forKey: "queueDepth")
        }
        switch self {
        case .quickShare:
            ud.set(ResolutionScale.fhd1080p.rawValue, forKey: "resolutionScale")
            ud.set(30, forKey: "frameRate")
            ud.set(QualityPreset.low.rawValue, forKey: "qualityPreset")
            ud.set(BitrateMode.auto.rawValue, forKey: "bitrateMode")
            ud.set(VideoEncoder.h264.rawValue, forKey: "encoder")
            ud.set(VideoFormat.mp4.rawValue, forKey: "videoFormat")
        case .tutorial:
            ud.set(ResolutionScale.native.rawValue, forKey: "resolutionScale")
            ud.set(60, forKey: "frameRate")
            ud.set(QualityPreset.high.rawValue, forKey: "qualityPreset")
            ud.set(BitrateMode.auto.rawValue, forKey: "bitrateMode")
            ud.set(VideoEncoder.h265.rawValue, forKey: "encoder")
            ud.set(VideoFormat.mp4.rawValue, forKey: "videoFormat")
        case .gaming:
            ud.set(ResolutionScale.native.rawValue, forKey: "resolutionScale")
            ud.set(120, forKey: "frameRate")
            ud.set(QualityPreset.ultraHigh.rawValue, forKey: "qualityPreset")
            ud.set(BitrateMode.auto.rawValue, forKey: "bitrateMode")
            ud.set(VideoEncoder.h265.rawValue, forKey: "encoder")
            ud.set(VideoFormat.mp4.rawValue, forKey: "videoFormat")
            ud.set(8, forKey: "queueDepth")
        case .cinema:
            ud.set(ResolutionScale.native.rawValue, forKey: "resolutionScale")
            ud.set(60, forKey: "frameRate")
            ud.set(QualityPreset.lossless.rawValue, forKey: "qualityPreset")
            ud.set(BitrateMode.auto.rawValue, forKey: "bitrateMode")
            ud.set(VideoEncoder.h265.rawValue, forKey: "encoder")
            ud.set(VideoFormat.mov.rawValue, forKey: "videoFormat")
            ud.set(KeyframeIntervalOption.oneSecond.rawValue, forKey: "keyframeInterval")
        case .custom:
            break
        }
    }
}

// MARK: - Keystroke Overlay, Zoom Focus, Camera PiP, and Auto-Split Enums

enum KeystrokeDisplayMode: String, CaseIterable, Identifiable {
    case shortcutsOnly = "shortcutsOnly"
    case allKeys = "allKeys"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .shortcutsOnly: return "Shortcuts Only (e.g. ⌘C)".local
        case .allKeys:       return "All Keys (Typing Demo)".local
        }
    }
}

enum KeystrokePosition: String, CaseIterable, Identifiable {
    case bottomCenter = "bottomCenter"
    case bottomLeft = "bottomLeft"
    case bottomRight = "bottomRight"
    case topCenter = "topCenter"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .bottomCenter: return "Bottom Center".local
        case .bottomLeft:   return "Bottom Left".local
        case .bottomRight:  return "Bottom Right".local
        case .topCenter:    return "Top Center".local
        }
    }
}

enum ZoomTriggerMode: String, CaseIterable, Identifiable {
    case toggle = "toggle"
    case hold = "hold"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .toggle: return "Toggle (Press to Zoom / Reset)".local
        case .hold:   return "Hold (Zoom While Held)".local
        }
    }
}

enum CameraPiPShape: String, CaseIterable, Identifiable {
    case circle = "circle"
    case roundedRect = "roundedRect"
    case wideRect = "wideRect"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .circle:      return "Circle".local
        case .roundedRect: return "Square (Rounded)".local
        case .wideRect:    return "16:9 Rounded".local
        }
    }
}

enum AutoSplitMinutes: Int, CaseIterable, Identifiable {
    case off = 0
    case min15 = 15
    case min30 = 30
    case min60 = 60

    var id: Int { rawValue }
    var displayName: String {
        switch self {
        case .off:   return "Off (Single File)".local
        case .min15: return "Every 15 Minutes".local
        case .min30: return "Every 30 Minutes".local
        case .min60: return "Every 60 Minutes".local
        }
    }
}

// MARK: - Quality Presets (6 Tiers)

enum QualityPreset: String, CaseIterable, Identifiable {
    case ultraLow = "ultraLow"
    case low = "low"
    case medium = "medium"
    case high = "high"
    case ultraHigh = "ultraHigh"
    case lossless = "lossless"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ultraLow:  return "Ultra Low (Draft)".local
        case .low:       return "Low (Compact)".local
        case .medium:    return "Medium (Balanced)".local
        case .high:      return "High (Standard)".local
        case .ultraHigh: return "Ultra High (Master)".local
        case .lossless:  return "Maximum Quality".local
        }
    }

    var shortName: String {
        switch self {
        case .ultraLow:  return "Ultra Low".local
        case .low:       return "Low".local
        case .medium:    return "Medium".local
        case .high:      return "High".local
        case .ultraHigh: return "Ultra".local
        case .lossless:  return "Max".local
        }
    }

    /// Bits-per-pixel-per-frame baseline multiplier for adaptive bitrate calculation
    var bppFactor: Double {
        switch self {
        case .ultraLow:  return 0.035
        case .low:       return 0.065
        case .medium:    return 0.11
        case .high:      return 0.18
        case .ultraHigh: return 0.30
        case .lossless:  return 0.55
        }
    }

    /// VideoToolbox quality hint (0.0...1.0)
    var vtQuality: Float {
        switch self {
        case .ultraLow:  return 0.35
        case .low:       return 0.50
        case .medium:    return 0.65
        case .high:      return 0.80
        case .ultraHigh: return 0.92
        case .lossless:  return 1.00
        }
    }
}

// MARK: - Bitrate Mode

enum BitrateMode: String, CaseIterable, Identifiable {
    case auto = "auto"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto:   return "Auto (Adaptive)".local
        case .custom: return "Custom (Mbps)".local
        }
    }

    static let commonPresetsMbps: [Int] = [2, 4, 6, 8, 12, 16, 24, 35, 50, 80, 100, 150, 200]
}

// MARK: - Resolution Scale (7 Tiers)

enum ResolutionScale: String, CaseIterable, Identifiable {
    case native = "native"
    case uhd4k = "4k"
    case qhd2k = "2k"
    case fhd1080p = "1080p"
    case hd720p = "720p"
    case standard1x = "1x"
    case compactHalf = "0.5x"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .native:      return "Native Retina (Auto)".local
        case .uhd4k:       return "4K UHD (3840×2160)".local
        case .qhd2k:       return "2K QHD (2560×1440)".local
        case .fhd1080p:    return "1080p Full HD".local
        case .hd720p:      return "720p HD".local
        case .standard1x:  return "Standard (1x)".local
        case .compactHalf: return "Compact (0.5x)".local
        }
    }

    /// Compute hardware-encoder-safe even dimensions preserving aspect ratio
    func outputSize(sourcePoints: CGSize, scaleFactor: CGFloat) -> (width: Int, height: Int) {
        let nativeW = sourcePoints.width * scaleFactor
        let nativeH = sourcePoints.height * scaleFactor
        let aspect = max(0.1, sourcePoints.width / max(1.0, sourcePoints.height))

        let rawW: CGFloat
        let rawH: CGFloat

        switch self {
        case .native:
            rawW = nativeW
            rawH = nativeH
        case .standard1x:
            rawW = sourcePoints.width
            rawH = sourcePoints.height
        case .compactHalf:
            rawW = sourcePoints.width * 0.5
            rawH = sourcePoints.height * 0.5
        case .uhd4k:
            (rawW, rawH) = Self.fitInside(maxW: 3840, maxH: 2160, aspect: aspect)
        case .qhd2k:
            (rawW, rawH) = Self.fitInside(maxW: 2560, maxH: 1440, aspect: aspect)
        case .fhd1080p:
            (rawW, rawH) = Self.fitInside(maxW: 1920, maxH: 1080, aspect: aspect)
        case .hd720p:
            (rawW, rawH) = Self.fitInside(maxW: 1280, maxH: 720, aspect: aspect)
        }

        // VideoToolbox hardware encoders require even dimensions >= 16
        let evenW = max(16, (Int(rawW.rounded()) / 2) * 2)
        let evenH = max(16, (Int(rawH.rounded()) / 2) * 2)
        return (evenW, evenH)
    }

    private static func fitInside(maxW: CGFloat, maxH: CGFloat, aspect: CGFloat) -> (CGFloat, CGFloat) {
        if maxW / maxH > aspect {
            return (maxH * aspect, maxH)
        } else {
            return (maxW, maxW / aspect)
        }
    }
}

// MARK: - Frame Rate Options

enum FrameRatePresets {
    /// 0 means Display Native (VFR / unthrottled)
    static let all: [Int] = [0, 240, 144, 120, 90, 60, 50, 48, 30, 25, 24, 15, 10]

    static func label(for fps: Int) -> String {
        if fps == 0 { return "Auto (Native)".local }
        return "\(fps) FPS"
    }
}

// MARK: - Video Encoder (5 Codecs)

enum VideoEncoder: String, CaseIterable, Identifiable {
    case h264 = "h264"
    case h265 = "h265"
    case proRes422Proxy = "prores422proxy"
    case proRes422 = "prores422"
    case proRes4444 = "prores4444"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .h264:           return "H.264 (AVC Hardware)".local
        case .h265:           return "H.265 / HEVC (Hardware)".local
        case .proRes422Proxy: return "Apple ProRes 422 Proxy"
        case .proRes422:      return "Apple ProRes 422"
        case .proRes4444:     return "Apple ProRes 4444"
        }
    }

    var isProRes: Bool {
        switch self {
        case .proRes422Proxy, .proRes422, .proRes4444: return true
        default: return false
        }
    }

    var requiresMOV: Bool {
        isProRes
    }

    var efficiencyMultiplier: Double {
        switch self {
        case .h264:           return 1.0
        case .h265:           return 0.62
        case .proRes422Proxy: return 2.2
        case .proRes422:      return 4.5
        case .proRes4444:     return 7.0
        }
    }

    func avCodecType(withAlpha: Bool, isHDR: Bool) -> AVVideoCodecType {
        switch self {
        case .h264:
            return isHDR ? .hevc : .h264
        case .h265:
            return (withAlpha && !isHDR) ? .hevcWithAlpha : .hevc
        case .proRes422Proxy:
            return .proRes422Proxy
        case .proRes422:
            return .proRes422
        case .proRes4444:
            return .proRes4444
        }
    }
}

// MARK: - Video Format

enum VideoFormat: String, CaseIterable, Identifiable {
    case mp4 = "mp4"
    case mov = "mov"

    var id: String { rawValue }
    var displayName: String { rawValue.uppercased() }
    var avFileType: AVFileType { self == .mov ? .mov : .mp4 }
}

// MARK: - Pixel Format

enum PixelFormatOption: String, CaseIterable, Identifiable {
    case auto = "auto"
    case bgra32 = "bgra32"
    case yuv420p8v = "yuv420p8v"
    case yuv420p8f = "yuv420p8f"
    case yuv420p10v = "yuv420p10v"
    case yuv420p10f = "yuv420p10f"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto:       return "Auto (Recommended)".local
        case .bgra32:     return "BGRA 32-bit (Sharpest Text)".local
        case .yuv420p8v:  return "YUV 4:2:0 8-bit (Video Range)".local
        case .yuv420p8f:  return "YUV 4:2:0 8-bit (Full Range)".local
        case .yuv420p10v: return "YUV 4:2:0 10-bit (HDR / Video)".local
        case .yuv420p10f: return "YUV 4:2:0 10-bit (Full Range)".local
        }
    }

    func cvPixelFormat(isHDR: Bool, withAlpha: Bool) -> OSType {
        if isHDR { return kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange }
        if withAlpha { return kCVPixelFormatType_32BGRA }
        switch self {
        case .auto:       return kCVPixelFormatType_32BGRA
        case .bgra32:     return kCVPixelFormatType_32BGRA
        case .yuv420p8v:  return kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        case .yuv420p8f:  return kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        case .yuv420p10v: return kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        case .yuv420p10f: return kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
        }
    }
}

// MARK: - Color Space

enum ColorSpaceOption: String, CaseIterable, Identifiable {
    case auto = "auto"
    case srgb = "srgb"
    case displayP3 = "p3"
    case bt709 = "bt709"
    case bt2020PQ = "bt2020"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto:      return "Auto (Rec.709 / sRGB)".local
        case .srgb:      return "sRGB"
        case .displayP3: return "Display P3 (Wide Gamut)".local
        case .bt709:     return "Rec. 709 (HDTV)"
        case .bt2020PQ:  return "Rec. 2020 PQ (HDR10)"
        }
    }

    func cgColorSpaceName(isHDR: Bool) -> CFString {
        if isHDR { return CGColorSpace.itur_2100_PQ }
        switch self {
        case .auto, .srgb: return CGColorSpace.sRGB
        case .displayP3:   return CGColorSpace.displayP3
        case .bt709:       return CGColorSpace.itur_709
        case .bt2020PQ:    return CGColorSpace.itur_2100_PQ
        }
    }
}

// MARK: - Keyframe Interval (GOP)

enum KeyframeIntervalOption: Int, CaseIterable, Identifiable {
    case auto = 0
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .auto:        return "Auto".local
        case .oneSecond:   return "1s (Best for Editing)".local
        case .twoSeconds:  return "2s (Balanced)".local
        case .fiveSeconds: return "5s (Smaller File)".local
        }
    }
}

// MARK: - Audio Models

enum AudioQuality: Int, CaseIterable, Identifiable {
    case low = 96
    case normal = 128
    case good = 192
    case high = 256
    case extreme = 320

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .low:     return "Compact - 96 Kbps".local
        case .normal:  return "Normal - 128 Kbps".local
        case .good:    return "Good - 192 Kbps".local
        case .high:    return "High - 256 Kbps".local
        case .extreme: return "Extreme - 320 Kbps".local
        }
    }
}

enum AudioFormat: String, CaseIterable, Identifiable {
    case aac = "aac"
    case alac = "alac"
    case flac = "flac"
    case opus = "opus"
    case wav = "wav"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .aac:  return "AAC (M4A)"
        case .alac: return "ALAC (Lossless M4A)".local
        case .flac: return "FLAC (Lossless)".local
        case .opus: return "Opus"
        case .wav:  return "WAV (Uncompressed PCM)".local
        }
    }

    var isLossless: Bool {
        self == .alac || self == .flac || self == .wav
    }
}

enum AudioSampleRate: Int, CaseIterable, Identifiable {
    case rate44100 = 44100
    case rate48000 = 48000

    var id: Int { rawValue }
    var displayName: String { self == .rate44100 ? "44.1 kHz" : "48.0 kHz" }
}

// MARK: - Stream & Background Types

enum StreamType: Int {
    case screen, window, windows, application, screenarea, systemaudio, idevice, camera
}

enum BackgroundType: String, CaseIterable, Identifiable {
    case wallpaper, clear, black, white, red, green, yellow, orange, gray, blue, custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wallpaper: return "Wallpaper".local
        case .clear:     return "Transparent".local
        case .black:     return "Black".local
        case .white:     return "White".local
        case .gray:      return "Gray".local
        case .yellow:    return "Yellow".local
        case .orange:    return "Orange".local
        case .green:     return "Green".local
        case .blue:      return "Blue".local
        case .red:       return "Red".local
        case .custom:    return "Custom".local
        }
    }
}

struct AppInfo: Hashable, Codable, Identifiable {
    var id: String { bundleID }
    let bundleID: String
    let displayName: String
}

// MARK: - Bitrate Calculation Engine

enum BitrateCalculator {
    /// Calculates target bitrate in bits per second (bps)
    static func targetBitrateBps(
        width: Int,
        height: Int,
        fps: Int,
        encoder: VideoEncoder,
        quality: QualityPreset,
        bitrateMode: BitrateMode,
        customBitrateMbps: Double,
        isHDR: Bool
    ) -> Int {
        if bitrateMode == .custom {
            let clampedMbps = customBitrateMbps.isFinite ? max(2.0, min(300.0, customBitrateMbps)) : 24
            return Int(clampedMbps * 1_000_000.0)
        }

        let effectiveFPS = Double(fps == 0 ? 60 : max(10, fps))
        let pixels = Double(max(320, width)) * Double(max(240, height))
        // Sublinear FPS scaling: 60fps doesn't need 2x the bits of 30fps due to temporal compression
        let fpsFactor = pow(effectiveFPS / 30.0, 0.72) * 30.0
        let hdrMultiplier = isHDR ? 1.35 : 1.0
        let rawBps = pixels * fpsFactor * quality.bppFactor * encoder.efficiencyMultiplier * hdrMultiplier

        // Clamp between 500 Kbps and 250 Mbps
        return Int(max(500_000, min(250_000_000, rawBps)))
    }

    static func estimatedMBPerMinute(bps: Int, audioKbps: Int = 256) -> Double {
        let totalBps = Double(bps) + Double(audioKbps * 1000)
        return (totalBps / 8.0) * 60.0 / 1_048_576.0
    }
}

// MARK: - Live Recording Telemetry

@MainActor
final class RecordingTelemetry: ObservableObject {
    static let shared = RecordingTelemetry()

    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var streamType: StreamType? = nil
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var formattedDuration: String = "00:00"
    @Published var currentFPS: Double = 0
    @Published var fileSizeBytes: Int64 = 0
    @Published var formattedFileSize: String = "0 MB"
    @Published var currentBitrateMbps: Double = 0
    @Published var droppedFrames: Int = 0
    @Published var isCameraRunning: Bool = false
    @Published var isDeviceWindowVisible: Bool = false
    @Published var isFinalizing: Bool = false
    @Published var isZoomActive: Bool = false
    @Published var currentSegmentIndex: Int = 1

    func reset() {
        isRecording = false
        isPaused = false
        streamType = nil
        elapsedSeconds = 0
        formattedDuration = "00:00"
        currentFPS = 0
        fileSizeBytes = 0
        formattedFileSize = "0 MB"
        currentBitrateMbps = 0
        droppedFrames = 0
        isCameraRunning = false
        isDeviceWindowVisible = false
        isFinalizing = false
        isZoomActive = false
        currentSegmentIndex = 1
    }

    func updateDuration(_ seconds: TimeInterval) {
        elapsedSeconds = max(0, seconds)
        let total = Int(elapsedSeconds)
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            formattedDuration = String(format: "%02d:%02d:%02d", hours, mins, secs)
        } else {
            formattedDuration = String(format: "%02d:%02d", mins, secs)
        }
    }

    func updateFileSize(_ bytes: Int64) {
        fileSizeBytes = bytes
        if bytes < 1_048_576 {
            formattedFileSize = String(format: "%.0f KB", Double(bytes) / 1024.0)
        } else if bytes < 1_073_741_824 {
            formattedFileSize = String(format: "%.1f MB", Double(bytes) / 1_048_576.0)
        } else {
            formattedFileSize = String(format: "%.2f GB", Double(bytes) / 1_073_741_824.0)
        }
    }
}

/// Snapshot output choices once. Every segment of a recording keeps this format.
struct RecordingPlan {
    let hdr: Bool
    let alpha: Bool
    let encoder: VideoEncoder
    let container: VideoFormat
    let fps: Int
    let quality: QualityPreset
    let bitrate: BitrateMode
    let customMbps: Double
    let keyframe: KeyframeIntervalOption
    let color: ColorSpaceOption
    let fragment: Bool
    let splitMinutes: Int
    let system: Bool
    let microphone: Bool
    let mixed: Bool
    let audio: AudioFormat
    let sampleRate: Int
    let audioKbps: Int
    let duckingGain: Float

    static var supportsHDR: Bool {
        #if arch(arm64)
        if #available(macOS 15.0, *) { return true }
        #endif
        return false
    }

    init(_ defaults: UserDefaults = ud, audioOnly: Bool = false,
         micGranted: Bool = true, forceHEVC: Bool = false, hdrSupported: Bool = Self.supportsHDR) {
        let video = VideoEncoder(rawValue: defaults.string(forKey: "encoder") ?? "") ?? .h265
        hdr = !audioOnly && hdrSupported && defaults.bool(forKey: "recordHDR")
        alpha = !audioOnly && !hdr && defaults.bool(forKey: "withAlpha")
        encoder = hdr || forceHEVC || (alpha && video != .proRes4444) ? .h265 : video
        container = encoder.requiresMOV || alpha ? .mov :
            (VideoFormat(rawValue: defaults.string(forKey: "videoFormat") ?? "") ?? .mp4)
        let rate = defaults.object(forKey: "frameRate") as? Int ?? 60
        fps = (0...240).contains(rate) ? rate : 60
        quality = QualityPreset(rawValue: defaults.string(forKey: "qualityPreset") ?? "") ?? .high
        bitrate = BitrateMode(rawValue: defaults.string(forKey: "bitrateMode") ?? "") ?? .auto
        let custom = defaults.double(forKey: "customBitrateMbps")
        customMbps = custom.isFinite ? min(300, max(2, custom)) : 24
        keyframe = KeyframeIntervalOption(rawValue: defaults.integer(forKey: "keyframeInterval")) ?? .auto
        let requestedColor = ColorSpaceOption(rawValue: defaults.string(forKey: "colorSpace") ?? "") ?? .auto
        color = hdr ? .bt2020PQ : (requestedColor == .bt2020PQ ? .auto : requestedColor)
        fragment = defaults.bool(forKey: "crashSafeFMP4")
        splitMinutes = max(0, defaults.integer(forKey: "autoSplitMinutes"))
        system = audioOnly || defaults.bool(forKey: "recordWinSound")
        microphone = micGranted && defaults.bool(forKey: "recordMic")
        mixed = microphone && system && (audioOnly || defaults.bool(forKey: "remuxAudio"))
        let selected = AudioFormat(rawValue: defaults.string(forKey: "audioFormat") ?? "") ?? .aac
        audio = !audioOnly && container == .mp4 && [.flac, .wav, .opus].contains(selected) ? .aac : selected
        sampleRate = audio != .opus && defaults.integer(forKey: "audioSampleRate") == 44100 ? 44100 : 48000
        audioKbps = min(320, max(96, defaults.integer(forKey: "audioQuality")))
        let gain: Float
        switch defaults.string(forKey: "AECLevel") {
        case "min": gain = 0.65
        case "max": gain = 0.18
        default: gain = 0.38
        }
        duckingGain = defaults.bool(forKey: "enableAEC") ? gain : 1
    }
}

extension RecordingPlan {
    /// Reconcile preferences saved by older versions and both settings surfaces.
    static func normalize(_ defaults: UserDefaults = ud) {
        let resolved = RecordingPlan(defaults)
        defaults.set(resolved.hdr, forKey: "recordHDR")
        defaults.set(resolved.alpha, forKey: "withAlpha")
        defaults.set(resolved.encoder.rawValue, forKey: "encoder")
        defaults.set(resolved.container.rawValue, forKey: "videoFormat")
        defaults.set(resolved.fps, forKey: "frameRate")
        defaults.set(resolved.customMbps, forKey: "customBitrateMbps")
        if !resolved.alpha && defaults.string(forKey: "background") == BackgroundType.clear.rawValue {
            defaults.set(BackgroundType.wallpaper.rawValue, forKey: "background")
        }
        if !resolved.hdr && defaults.string(forKey: "colorSpace") == ColorSpaceOption.bt2020PQ.rawValue {
            defaults.set(ColorSpaceOption.auto.rawValue, forKey: "colorSpace")
        }
    }

    static func selectHDR(_ enabled: Bool) {
        ud.set(enabled, forKey: "recordHDR")
        if enabled { ud.set(false, forKey: "withAlpha") }
        normalize()
        ud.set(RecordingScenePreset.custom.rawValue, forKey: "scenePreset")
    }

    static func selectAlpha(_ enabled: Bool) {
        ud.set(enabled, forKey: "withAlpha")
        if enabled { ud.set(false, forKey: "recordHDR") }
        normalize()
        ud.set(RecordingScenePreset.custom.rawValue, forKey: "scenePreset")
    }
}
