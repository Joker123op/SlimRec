//
//  SettingsView.swift
//  SlimRec
//
//  Scheme 5C Studio Workbench Settings UI:
//  - Clean fixed 176pt sidebar (zero toolbar collapse-button clutter, SF Symbols only)
//  - Strict left-label / right-control rows (42pt min height) & fixed 192pt pickers across ALL 7 tabs
//  - 5C Asymmetric Bento Spec Card (Left solid-accent pure-text preset stack + Right live 10-min estimator)
//  - Direct-linked Video form + collapsible Advanced Pipeline section
//  - Native macOS 26/27 Liquid Glass buttons & surfaces via LiquidGlassUI
//

import AVFoundation
import ServiceManagement
import SwiftUI

// MARK: - Reusable Apple-HIG Form Primitives (100% Consistent Alignment)

private let kPickerWidth: CGFloat = 196

private struct SettingsSection<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.085), lineWidth: 0.75)
            )
            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    var showDivider: Bool = true
    @ViewBuilder let control: () -> Control

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                control()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, subtitle == nil ? 9 : 10)
            .frame(minHeight: 42)

            if showDivider {
                Divider()
                    .opacity(0.55)
                    .padding(.leading, 14)
            }
        }
    }
}

private struct SettingsToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var showDivider: Bool = true
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, showDivider: showDivider) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

// MARK: - Native AppKit Fixed-Width PopUp & Segmented Rows (Uses Shared FixedWidthPopUpButton)

private struct SettingsPopUpRow<Value: Hashable>: View {
    let title: String
    var subtitle: String? = nil
    var showDivider: Bool = true
    var disabled: Bool = false
    @Binding var selection: Value
    let options: [PopUpOption<Value>]

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, showDivider: showDivider) {
            FixedWidthPopUpButton(
                selection: $selection,
                options: options,
                width: kPickerWidth,
                disabled: disabled
            )
            .frame(width: kPickerWidth, height: 26)
        }
    }
}

private struct SettingsSegmentedRow<Value: Hashable>: View {
    let title: String
    var subtitle: String? = nil
    var showDivider: Bool = true
    var disabled: Bool = false
    @Binding var selection: Value
    let options: [(Value, String)]

    var body: some View {
        SettingsRow(title: title, subtitle: subtitle, showDivider: showDivider) {
            Picker("", selection: $selection) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, pair in
                    Text(pair.1).tag(pair.0)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: kPickerWidth)
            .disabled(disabled)
            .opacity(disabled ? 0.5 : 1.0)
        }
    }
}

// MARK: - Main Settings Window View

struct SettingsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case video = "Video & Quality"
        case effects = "Effects & Camera"
        case recorder = "Recorder & Safety"
        case audio = "Audio & Output"
        case hotkeys = "Hotkeys"
        case blocklist = "Blocklist"
        case general = "General"

        var id: String { rawValue }
        var title: String { rawValue.local }
        var icon: String {
            switch self {
            case .video:     return "slider.horizontal.3"
            case .effects:   return "sparkles"
            case .recorder:  return "shield.checkered"
            case .audio:     return "waveform"
            case .hotkeys:   return "command"
            case .blocklist: return "eye.slash"
            case .general:   return "gearshape"
            }
        }
    }

    @State private var selectedTab: Tab = .video

    var body: some View {
        HStack(spacing: 0) {
            // Fixed 176pt Native Sidebar (Zero toolbar collapse clutter)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Tab.allCases) { tab in
                    let isSelected = (selectedTab == tab)
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 13.5, weight: .medium))
                                .frame(width: 18, alignment: .center)
                                .foregroundStyle(isSelected ? .white : .secondary)
                            Text(tab.title)
                                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.86)
                                .layoutPriority(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                HStack(spacing: 7) {
                    if let icon = Bundle.main.image(forResource: "AppIcon") {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 36, height: 36)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(SlimRecMeta.appName)
                            .font(.system(size: 13, weight: .semibold))
                        Text("v\(Bundle.main.appVersion)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            .padding(.horizontal, 10)
            .padding(.top, 42)
            .padding(.bottom, 10)
            .frame(width: 176)
            .background(.ultraThinMaterial)

            Divider()

            // Detail Scroll Area (Full-bleed seamless top — no separate system titlebar strip)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(selectedTab.title)
                        .font(.system(size: 18, weight: .bold))
                        .padding(.top, 2)

                    Group {
                        switch selectedTab {
                        case .video:     VideoQualitySettingsTab()
                        case .effects:   EffectsAndCameraTab()
                        case .recorder:  RecorderSettingsTab()
                        case .audio:     AudioOutputSettingsTab()
                        case .hotkeys:   HotkeySettingsTab()
                        case .blocklist: BlocklistSettingsTab()
                        case .general:   GeneralSettingsTab()
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea(.all, edges: .top)
        .frame(width: 720, height: 576)
    }
}

// MARK: - 1. Video & Quality Tab (Scheme 5C Split Bento + Direct Form + Collapsible Advanced)

struct VideoQualitySettingsTab: View {
    @AppStorage("scenePreset")       private var scenePreset: RecordingScenePreset = .tutorial
    @AppStorage("resolutionScale")   private var resolutionScale: ResolutionScale = .native
    @AppStorage("frameRate")         private var frameRate: Int = 60
    @AppStorage("qualityPreset")     private var qualityPreset: QualityPreset = .high
    @AppStorage("bitrateMode")       private var bitrateMode: BitrateMode = .auto
    @AppStorage("customBitrateMbps") private var customBitrateMbps: Double = 24.0
    @AppStorage("encoder")           private var encoder: VideoEncoder = .h265
    @AppStorage("videoFormat")       private var videoFormat: VideoFormat = .mp4
    @AppStorage("pixelFormat")       private var pixelFormat: PixelFormatOption = .auto
    @AppStorage("colorSpace")        private var colorSpace: ColorSpaceOption = .auto
    @AppStorage("keyframeInterval")  private var keyframeInterval: KeyframeIntervalOption = .auto
    @AppStorage("queueDepth")        private var queueDepth: Int = 6
    @AppStorage("recordHDR")         private var recordHDR: Bool = false
    @AppStorage("withAlpha")         private var withAlpha: Bool = false
    @AppStorage("background")        private var background: BackgroundType = .wallpaper
    @AppStorage("audioQuality")      private var audioQuality: AudioQuality = .high

    @State private var showAdvanced = false
    @State private var isApplyingPreset = false

    private let mainPresets: [RecordingScenePreset] = [.quickShare, .tutorial, .gaming, .cinema]

    private var referenceSize: (width: Int, height: Int) {
        switch resolutionScale {
        case .uhd4k:       return (3840, 2160)
        case .qhd2k:       return (2560, 1440)
        case .fhd1080p:    return (1920, 1080)
        case .hd720p:      return (1280, 720)
        case .standard1x:  return (1728, 1117)
        case .compactHalf: return (960, 600)
        case .native:
            if let s = NSScreen.main {
                return (Int(s.frame.width * s.backingScaleFactor), Int(s.frame.height * s.backingScaleFactor))
            }
            return (2560, 1440)
        }
    }

    private var estimatedBps: Int {
        BitrateCalculator.targetBitrateBps(
            width: referenceSize.width,
            height: referenceSize.height,
            fps: frameRate,
            encoder: encoder,
            quality: qualityPreset,
            bitrateMode: bitrateMode,
            customBitrateMbps: customBitrateMbps,
            isHDR: recordHDR
        )
    }

    private var estimatedMbps: Double { Double(estimatedBps) / 1_000_000.0 }
    private var estimatedMBPerMin: Double { BitrateCalculator.estimatedMBPerMinute(bps: estimatedBps, audioKbps: audioQuality.rawValue) }

    private var tenMinText: String {
        let mb10 = estimatedMBPerMin * 10.0
        if mb10 >= 1024 {
            return String(format: "%.1f GB", mb10 / 1024.0)
        }
        return String(format: "%.0f MB", mb10)
    }

    private var sizeProgressRatio: CGFloat {
        // Normalize 10-min estimate against 4 GB ceiling for visual gauge
        let ratio = (estimatedMBPerMin * 10.0) / 4096.0
        return CGFloat(min(1.0, max(0.08, ratio)))
    }

    private var presetTagLine: String {
        switch scenePreset {
        case .quickShare: return "Chat & Quick Send".local
        case .tutorial:   return "Recommended · Balanced".local
        case .gaming:     return "High-FPS & Motion".local
        case .cinema:     return "Master & Post-Editing".local
        case .custom:     return "Custom Configuration".local
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 5C Asymmetric Split Bento: Left Solid-Accent Preset Stack + Right Live 10-Min Estimator
            HStack(alignment: .top, spacing: 12) {
                // Left 40%: 4 Pure-Text Preset Rows with unmistakable high-contrast active highlight
                VStack(spacing: 4) {
                    ForEach(mainPresets) { preset in
                        let isSelected = (scenePreset == preset)
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                isApplyingPreset = true
                                scenePreset = preset
                                preset.applyToDefaults()
                                DispatchQueue.main.async { isApplyingPreset = false }
                            }
                        } label: {
                            HStack {
                                Text(preset.title)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? Color.accentColor : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .frame(width: 196)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.primary.opacity(0.085), lineWidth: 0.75)
                )

                // Right 60%: Tactile Spec & 10-Min Storage Estimator Card (Zero Gradient!)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(presetTagLine)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(scenePreset.title)
                                .font(.system(size: 16, weight: .bold))
                        }
                        Spacer()
                        Text(String(format: "%.1f Mbps", estimatedMbps))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }

                    Divider().opacity(0.55)

                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Resolution".local).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Text(String(format: "%d×%d", referenceSize.width, referenceSize.height))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Frame Rate".local).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Text(FrameRatePresets.label(for: frameRate))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Encoder".local).font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Text(shortEncoderName)
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Divider().opacity(0.55)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("10-Min Estimated Size".local)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(tenMinText)
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(Color.accentColor)
                                    .frame(width: max(12, geo.size.width * sizeProgressRatio))
                                    .animation(.easeInOut(duration: 0.25), value: sizeProgressRatio)
                            }
                        }
                        .frame(height: 6)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.primary.opacity(0.085), lineWidth: 0.75)
                )
            }

            // Direct-Linked Core Video Parameters (100% Native 196pt NSPopUpButton)
            SettingsSection {
                SettingsPopUpRow(
                    title: "Resolution".local,
                    selection: $resolutionScale,
                    options: ResolutionScale.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )
                SettingsPopUpRow(
                    title: "Frame Rate".local,
                    selection: $frameRate,
                    options: FrameRatePresets.all.map { PopUpOption(value: $0, title: FrameRatePresets.label(for: $0)) }
                )
                SettingsPopUpRow(
                    title: "Quality Preset".local,
                    disabled: bitrateMode == .custom,
                    selection: $qualityPreset,
                    options: QualityPreset.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )
                SettingsPopUpRow(
                    title: "Encoder".local,
                    showDivider: false,
                    disabled: recordHDR,
                    selection: $encoder,
                    options: VideoEncoder.allCases.filter { !withAlpha || $0 == .proRes4444 || $0 == .h265 }.map { PopUpOption(value: $0, title: $0.displayName) }
                )
            }

            // Collapsible Advanced Pipeline Section
            SettingsSection {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showAdvanced.toggle() }
                } label: {
                    HStack {
                        Text("Advanced Encoding & Color".local)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                        Spacer()
                        HStack(spacing: 4) {
                            Text(showAdvanced ? "Collapse".local : "Expand".local)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 42, maxHeight: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showAdvanced {
                    Divider().opacity(0.55).padding(.leading, 14)

                    SettingsSegmentedRow(
                        title: "Bitrate Mode".local,
                        selection: $bitrateMode,
                        options: [
                            (.auto, "Auto".local),
                            (.custom, "Custom Bitrate".local)
                        ]
                    )

                    if bitrateMode == .custom {
                        SettingsRow(title: "Target Bitrate".local, subtitle: "\(Int(customBitrateMbps)) Mbps") {
                            Slider(value: $customBitrateMbps, in: 2...300, step: 2)
                                .frame(width: kPickerWidth)
                        }
                    }

                    SettingsSegmentedRow(
                        title: "Container Format".local,
                        disabled: encoder.requiresMOV || withAlpha,
                        selection: $videoFormat,
                        options: [
                            (.mp4, "MP4"),
                            (.mov, "MOV")
                        ]
                    )

                    if #available(macOS 15.0, *) {
                        SettingsToggleRow(title: "Record HDR (10-bit Rec.2020 PQ)".local, isOn: Binding(get: { recordHDR }, set: { RecordingPlan.selectHDR($0) }))
                    }

                    SettingsToggleRow(title: "Recording with Alpha Channel".local, isOn: Binding(get: { withAlpha }, set: { RecordingPlan.selectAlpha($0) }))

                    SettingsPopUpRow(
                        title: "Pixel Format".local,
                        disabled: recordHDR || withAlpha,
                        selection: Binding(get: { recordHDR ? .yuv420p10v : (withAlpha ? .bgra32 : pixelFormat) },
                                           set: { pixelFormat = $0 }),
                        options: PixelFormatOption.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                    )

                    SettingsPopUpRow(
                        title: "Color Space".local,
                        disabled: recordHDR,
                        selection: Binding(get: { recordHDR ? .bt2020PQ : colorSpace }, set: { colorSpace = $0 }),
                        options: ColorSpaceOption.allCases.filter { recordHDR || $0 != .bt2020PQ }.map { PopUpOption(value: $0, title: $0.displayName) }
                    )

                    SettingsPopUpRow(
                        title: "Keyframe Interval (GOP)".local,
                        selection: $keyframeInterval,
                        options: KeyframeIntervalOption.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                    )

                    SettingsPopUpRow(
                        title: "Capture Frame Queue Depth".local,
                        showDivider: false,
                        selection: $queueDepth,
                        options: [
                            PopUpOption(value: 4, title: "4 (Low Latency)".local),
                            PopUpOption(value: 6, title: "6 (Balanced)".local),
                            PopUpOption(value: 8, title: "8 (4K / 120fps)".local)
                        ]
                    )
                }
            }
        }
        .onChange(of: resolutionScale) { _, _ in if !isApplyingPreset { scenePreset = .custom } }
        .onChange(of: frameRate) { _, _ in if !isApplyingPreset { scenePreset = .custom } }
        .onChange(of: qualityPreset) { _, _ in if !isApplyingPreset { scenePreset = .custom } }
        .onChange(of: encoder) { _, newEnc in
            if !isApplyingPreset { scenePreset = .custom }
            if newEnc.requiresMOV { videoFormat = .mov }
        }
        .onChange(of: withAlpha) { _, alpha in
            if alpha {
                if encoder != .proRes4444 { encoder = .h265 }
                videoFormat = .mov
            } else if background == .clear {
                background = .wallpaper
            }
        }
    }

    private var queueDepthLabel: String {
        switch queueDepth {
        case 4:  return "4 (Low Latency)".local
        case 8:  return "8 (4K / 120fps)".local
        default: return "6 (Balanced)".local
        }
    }

    private var shortEncoderName: String {
        switch encoder {
        case .h264:           return "H.264"
        case .h265:           return "H.265"
        case .proRes422Proxy: return "ProRes Proxy"
        case .proRes422:      return "ProRes 422"
        case .proRes4444:     return "ProRes 4444"
        }
    }
}

// MARK: - 2. Effects & Camera Tab (Laser-Aligned 192pt Pickers, Zero Emojis)

struct EffectsAndCameraTab: View {
    @State private var cameras = SCContext.getCameras()
    @AppStorage("enableKeystrokeOverlay") private var enableKeystrokeOverlay: Bool = false
    @AppStorage("keystrokeMode")          private var keystrokeMode: KeystrokeDisplayMode = .shortcutsOnly
    @AppStorage("keystrokePosition")      private var keystrokePosition: KeystrokePosition = .bottomCenter
    @AppStorage("highlightMouse")         private var highlightMouse: Bool = false
    @AppStorage("zoomTriggerMode")        private var zoomTriggerMode: ZoomTriggerMode = .toggle
    @AppStorage("zoomFocusScale")         private var zoomFocusScale: Double = 2.0
    @AppStorage("enablePreRecordCamera")  private var enablePreRecordCamera: Bool = false
    @AppStorage("preRecordCameraName")    private var preRecordCameraName: String = ""
    @AppStorage("cameraPiPShape")         private var cameraPiPShape: CameraPiPShape = .circle
    @AppStorage("cameraDualTrack")        private var cameraDualTrack: Bool = false

    private var cameraOptions: [PopUpOption<String>] {
        var list = [PopUpOption(value: "", title: "Auto (First Available)".local)]
        for cam in cameras {
            let suffix = cam.isContinuityCamera ? " (iPhone)" : ""
            list.append(PopUpOption(value: cam.localizedName, title: cam.localizedName + suffix))
        }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSection(title: "Front & iPhone Continuity Camera PiP".local) {
                SettingsToggleRow(title: "Auto-Enable Camera PiP When Recording".local, isOn: $enablePreRecordCamera)

                SettingsPopUpRow(
                    title: "Camera Device".local,
                    selection: $preRecordCameraName,
                    options: cameraOptions
                )

                SettingsPopUpRow(
                    title: "PiP Frame Shape".local,
                    selection: $cameraPiPShape,
                    options: CameraPiPShape.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )

                SettingsToggleRow(
                    title: "Dual-Track Recording (Save Separate Camera Video)".local,
                    subtitle: "Composite PiP is enabled by default. Turn on Dual-Track to also save an independent camera video file for post-editing.".local,
                    showDivider: false,
                    isOn: $cameraDualTrack
                )
            }

            SettingsSection(
                title: "Keystroke Overlay & Cursor Focus".local,
                footer: "Set a global shortcut for \"Smooth Zoom Focus\" in the Hotkeys tab (or click Zoom in the menu bar popover) to smoothly zoom into the cursor directly inside the recorded video.".local
            ) {
                SettingsToggleRow(title: "Show Keystrokes on Screen".local, isOn: $enableKeystrokeOverlay)

                SettingsSegmentedRow(
                    title: "Display Mode".local,
                    subtitle: "Shortcuts Only hides normal typing to protect privacy".local,
                    disabled: !enableKeystrokeOverlay,
                    selection: $keystrokeMode,
                    options: [
                        (.shortcutsOnly, "Shortcuts".local),
                        (.allKeys, "All Keys".local)
                    ]
                )

                SettingsPopUpRow(
                    title: "Overlay Position".local,
                    disabled: !enableKeystrokeOverlay,
                    selection: $keystrokePosition,
                    options: KeystrokePosition.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )

                SettingsToggleRow(title: "Cursor Halo & Animated Click Ripples".local, isOn: $highlightMouse)

                SettingsSegmentedRow(
                    title: "Zoom Trigger Mode".local,
                    subtitle: "Toggle switches zoom per press; Hold zooms while holding the hotkey".local,
                    selection: $zoomTriggerMode,
                    options: [
                        (.toggle, "Toggle Zoom".local),
                        (.hold, "Hold Zoom".local)
                    ]
                )

                SettingsPopUpRow(
                    title: "Zoom Magnification".local,
                    showDivider: false,
                    selection: $zoomFocusScale,
                    options: [
                        PopUpOption(value: 1.5, title: "1.5x"),
                        PopUpOption(value: 2.0, title: "2.0x (Recommended)".local),
                        PopUpOption(value: 2.5, title: "2.5x"),
                        PopUpOption(value: 3.0, title: "3.0x")
                    ]
                )
            }
        }
        .onAppear { cameras = SCContext.getCameras() }
        .onChange(of: enablePreRecordCamera) { _, enabled in
            if enabled { SCContext.requestCameraPermission() }
        }
        .onChange(of: enableKeystrokeOverlay) { _, enabled in
            if enabled { SCContext.ensureAccessibilityPermission(prompt: true) }
        }
    }
}

// MARK: - 3. Recorder & Safety Tab

struct RecorderSettingsTab: View {
    @AppStorage("countdown")        private var countdown: Int = 0
    @AppStorage("poSafeDelay")      private var poSafeDelay: Int = 1
    @AppStorage("includeMenuBar")   private var includeMenuBar: Bool = true
    @AppStorage("hideDesktopFiles") private var hideDesktopFiles: Bool = false
    @AppStorage("trimAfterRecord")  private var trimAfterRecord: Bool = false
    @AppStorage("miniStatusBar")    private var miniStatusBar: Bool = false
    @AppStorage("hideSelf")         private var hideSelf: Bool = true
    @AppStorage("preventSleep")     private var preventSleep: Bool = true
    @AppStorage("showPreview")      private var showPreview: Bool = true
    @AppStorage("hideCCenter")      private var hideCCenter: Bool = false
    @AppStorage("crashSafeFMP4")    private var crashSafeFMP4: Bool = true
    @AppStorage("autoSplitMinutes") private var autoSplitMinutes: Int = 0
    @State private var userColor: Color = .black

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSection(title: "Crash Recovery & Auto-Split".local) {
                SettingsToggleRow(
                    title: "Fragmented MP4 / MOV".local,
                    subtitle: "Writes an index every 5 seconds. An interrupted recording may be partially recoverable.".local,
                    isOn: $crashSafeFMP4
                )
                SettingsPopUpRow(
                    title: "Auto-Split Long Recordings".local,
                    showDivider: false,
                    selection: $autoSplitMinutes,
                    options: AutoSplitMinutes.allCases.map { PopUpOption(value: $0.rawValue, title: $0.displayName) }
                )
            }

            SettingsSection(title: "Timing & Appearance".local) {
                SettingsRow(title: "Delay Before Recording".local) {
                    Stepper("\(countdown) \("s".local)", value: $countdown, in: 0...30)
                        .monospacedDigit()
                }
                SettingsRow(title: "Presenter Overlay Delay".local) {
                    Stepper("\(poSafeDelay) \("s".local)", value: $poSafeDelay, in: 0...10)
                        .monospacedDigit()
                }
                SettingsRow(title: "Custom Background Color".local, showDivider: false) {
                    ColorPicker("", selection: $userColor)
                        .labelsHidden()
                        .onChange(of: userColor) { _, newColor in
                            ud.setColor(newColor, forKey: "userColor")
                        }
                }
            }

            SettingsSection(title: "Workflow & Capture Filters".local) {
                SettingsToggleRow(title: "Mini size Menu Bar controller".local, isOn: $miniStatusBar)
                SettingsToggleRow(title: "Prevent Mac from sleeping while recording".local, isOn: $preventSleep)
                SettingsToggleRow(title: "Show floating preview after recording".local, isOn: $showPreview)
                SettingsToggleRow(title: "Open video trimmer after recording".local, isOn: $trimAfterRecord)
                SettingsToggleRow(title: "Exclude SlimRec itself".local, isOn: $hideSelf)
                SettingsToggleRow(title: "Include Menu Bar in Recording".local, isOn: $includeMenuBar)
                SettingsToggleRow(title: "Hide Control Center Icons".local, isOn: $hideCCenter)
                SettingsToggleRow(title: "Exclude Files on Desktop".local, showDivider: false, isOn: $hideDesktopFiles)
            }
        }
        .onAppear { userColor = ud.color(forKey: "userColor") ?? .black }
        .onChange(of: miniStatusBar) { _, _ in
            StatusBarController.shared.updateForCurrentState()
        }
    }
}

// MARK: - 4. Audio & Output Tab

struct AudioOutputSettingsTab: View {
    @AppStorage("audioFormat")     private var audioFormat: AudioFormat = .aac
    @AppStorage("audioQuality")    private var audioQuality: AudioQuality = .high
    @AppStorage("audioSampleRate") private var audioSampleRate: Int = 48000
    @AppStorage("remuxAudio")      private var remuxAudio: Bool = true
    @AppStorage("enableAEC")       private var enableAEC: Bool = false
    @AppStorage("AECLevel")        private var AECLevel: String = "mid"
    @AppStorage("saveDirectory")   private var saveDirectory: String = NSSearchPathForDirectoriesInDomains(.desktopDirectory, .userDomainMask, true).first ?? NSHomeDirectory()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSection(title: "Audio Encoding".local) {
                SettingsPopUpRow(
                    title: "Format".local,
                    selection: $audioFormat,
                    options: AudioFormat.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )
                SettingsPopUpRow(
                    title: "Quality".local,
                    disabled: audioFormat.isLossless,
                    selection: $audioQuality,
                    options: AudioQuality.allCases.map { PopUpOption(value: $0, title: $0.displayName) }
                )
                SettingsSegmentedRow(
                    title: "Sample Rate".local,
                    subtitle: audioFormat == .opus ? "Opus always uses 48 kHz. This setting applies to the AAC fallback in MP4.".local : nil,
                    selection: $audioSampleRate,
                    options: [
                        (44100, "44.1 kHz"),
                        (48000, "48.0 kHz")
                    ]
                )
                SettingsToggleRow(title: "Record Microphone to Main Track".local, isOn: $remuxAudio)
                SettingsToggleRow(
                    title: "Auto-Duck System Audio When Speaking".local,
                    subtitle: "Lower system audio while you speak when mixing microphone and system audio.".local,
                    isOn: $enableAEC
                )
                SettingsSegmentedRow(
                    title: "Audio Ducking Level".local,
                    showDivider: false,
                    disabled: !enableAEC,
                    selection: $AECLevel,
                    options: [
                        ("min", "Min".local),
                        ("mid", "Mid".local),
                        ("max", "Max".local)
                    ]
                )
            }

            SettingsSection(title: "Save Location".local) {
                SettingsRow(title: "Output Folder".local, subtitle: saveDirectory, showDivider: false) {
                    Button("Select…".local) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        if panel.runModal() == .OK, let path = panel.urls.first?.path {
                            saveDirectory = path
                        }
                    }
                    .slimGlassButton()
                }
            }
        }
    }
}

// MARK: - 5. Hotkeys Tab

struct HotkeySettingsTab: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsSection(
                title: "Global Shortcuts".local,
                footer: "Click a shortcut button and press a key combination with ⌘, ⌥, ⌃, or ⇧. Press Esc to cancel.".local
            ) {
                ForEach(Array(HotkeyAction.allCases.enumerated()), id: \.element.id) { idx, action in
                    SettingsRow(title: action.title, showDivider: idx < HotkeyAction.allCases.count - 1) {
                        HotkeyRecorderButton(action: action)
                    }
                }
            }
        }
    }
}

// MARK: - 6. Blocklist Tab

struct BlocklistSettingsTab: View {
    @State private var bundles: [AppInfo] = []
    @State private var isShowingPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsSection(
                title: "Excluded Applications".local,
                footer: "These apps will be excluded when recording \"Screen\" or \"Screen Area\".".local
            ) {
                if bundles.isEmpty {
                    Text("No applications excluded.".local)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    ForEach(Array(bundles.enumerated()), id: \.element.id) { idx, item in
                        SettingsRow(title: item.displayName, subtitle: item.bundleID, showDivider: idx < bundles.count - 1) {
                            Button {
                                bundles.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().opacity(0.55)

                HStack {
                    Spacer()
                    Button {
                        isShowingPicker = true
                    } label: {
                        Label("Add Application…".local, systemImage: "plus")
                    }
                    .slimGlassButton()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            if let data = ud.data(forKey: "hiddenApps"),
               let decoded = try? JSONDecoder().decode([AppInfo].self, from: data) {
                bundles = decoded
            }
        }
        .onChange(of: bundles) { _, newValue in
            if let data = try? JSONEncoder().encode(newValue) {
                ud.set(data, forKey: "hiddenApps")
            }
        }
        .fileImporter(isPresented: $isShowingPicker, allowedContentTypes: [.application]) { result in
            if let url = try? result.get(),
               let bundle = Bundle(url: url),
               let bid = bundle.bundleIdentifier {
                let info = AppInfo(bundleID: bid, displayName: bundle.fileName)
                if !bundles.contains(info) { bundles.append(info) }
            }
        }
    }
}

// MARK: - 7. General Tab

struct GeneralSettingsTab: View {
    @AppStorage("showOnDock")  private var showOnDock: Bool = true
    @AppStorage("showMenubar") private var showMenubar: Bool = true
    @State private var launchAtLogin = false
    @State private var sigStatus = SignatureInfo.currentSignatureStatus()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSection(
                title: "Startup & Appearance".local,
                footer: "At least one of Dock or Menu Bar icon is always kept visible so SlimRec never becomes unreachable.".local
            ) {
                SettingsToggleRow(title: "Launch at Login".local, isOn: $launchAtLogin)
                SettingsToggleRow(title: "Show SlimRec on Dock".local, isOn: $showOnDock)
                SettingsToggleRow(title: "Show SlimRec on Menu Bar".local, showDivider: false, isOn: $showMenubar)
            }

            SettingsSection(title: "Permissions & Update Signature".local) {
                SettingsRow(
                    title: "Code Signature Mode".local,
                    subtitle: sigStatus.isAdhoc
                        ? "Ad-hoc build. macOS may ask for permission again after an update.".local
                        : String(format: "Signed with %@".local, sigStatus.signerName)
                ) {
                    Text(sigStatus.isAdhoc ? "Ad-hoc".local : "Certificate".local)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(sigStatus.isAdhoc ? .orange : .green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill((sigStatus.isAdhoc ? Color.orange : Color.green).opacity(0.14))
                        )
                }
                SettingsRow(
                    title: "Privacy & Security".local,
                    subtitle: "Review screen, microphone, camera and accessibility access in System Settings.".local,
                    showDivider: false
                ) {
                    Button("Open Settings".local) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .slimGlassButton()
                }
            }

            SettingsSection(title: "About SlimRec".local) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("SlimRec v\(Bundle.main.appVersion)")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text(OSVersion.displayString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    HStack(spacing: 14) {
                        Link("GitHub", destination: URL(string: "https://github.com/Joker123op/SlimRec")!)
                        Link("QuickRecorder", destination: URL(string: "https://github.com/lihaoyun6/QuickRecorder")!)
                        Link("GNU AGPL v3", destination: URL(string: "https://github.com/Joker123op/SlimRec/blob/main/LICENSE")!)
                    }
                    .font(.system(size: 12))
                    Text("SlimRec About Description".local)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
        }
        .onAppear { launchAtLogin = (SMAppService.mainApp.status == .enabled) }
        .onChange(of: launchAtLogin) { _, newValue in
            do {
                guard newValue != (SMAppService.mainApp.status == .enabled) else { return }
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                launchAtLogin = SMAppService.mainApp.status == .enabled
                showNotification(title: "Launch at Login".local, body: error.localizedDescription)
            }
        }
        .onChange(of: showMenubar) { _, newValue in
            // Fool-proof guard: never allow hiding BOTH Dock and Menu Bar simultaneously!
            if !newValue && !showOnDock {
                showOnDock = true
            }
            StatusBarController.shared.updateForCurrentState()
        }
        .onChange(of: showOnDock) { _, newValue in
            if !newValue && !showMenubar {
                showMenubar = true
            }
            NSApp.setActivationPolicy(newValue ? .regular : .accessory)
            if !newValue { NSApp.activate(ignoringOtherApps: true) }
        }
    }
}
