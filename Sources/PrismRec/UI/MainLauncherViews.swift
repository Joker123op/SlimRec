//
//  MainLauncherViews.swift
//  PrismRec
//
//  Floating launcher bar, Menu Bar popover launcher, Countdown panel, and upgraded OptionsView
//  with 6 Quality Presets, Custom Bitrate (Mbps), 13 Frame Rate tiers, and 7 Resolution tiers
//

import AVFoundation
import ScreenCaptureKit
import SwiftUI

// MARK: - Floating Main Launcher Bar

struct ContentView: View {
    @State private var xmarkGlowing = false
    @State private var isDevicePopoverShowing = false
    @State private var micList = SCContext.getMicrophone()
    @AppStorage("enableAEC")   private var enableAEC: Bool = false
    @AppStorage("recordMic")   private var recordMic: Bool = false
    @AppStorage("micDevice")   private var micDevice: String = "default"
    @AppStorage("showOnDock")  private var showOnDock: Bool = true
    @AppStorage("showMenubar") private var showMenubar: Bool = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            PrismGlassContainer(spacing: 8) {
                HStack(spacing: 4) {
                    Spacer()

                    // System Audio + Mic quick toggle
                    ZStack(alignment: .bottom) {
                        Button {
                            SCContext.updateAvailableContent {
                                DispatchQueue.main.async {
                                    if let display = SCContext.getSCDisplayWithMouse() {
                                        closeMainWindow()
                                        AppDelegate.shared.createCountdownPanel(screen: display) {
                                            AppDelegate.shared.prepRecord(type: "audio", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil)
                                        }
                                    }
                                }
                            }
                        } label: {
                            SelectorView(title: "System Audio".local, symbol: "waveform")
                        }
                        .buttonStyle(.plain)

                        MicQuickBar(recordMic: $recordMic, micDevice: $micDevice, micList: micList)
                            .padding(.bottom, 4)
                    }

                    Divider().frame(height: 68)

                    Button {
                        closeMainWindow()
                        AppDelegate.shared.createNewWindow(view: ScreenSelector(), title: "Screen Selector".local)
                    } label: {
                        SelectorView(title: "Screen".local, symbol: "tv.inset.filled")
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 68)

                    Button {
                        closeMainWindow()
                        launchAreaSelector()
                    } label: {
                        SelectorView(title: "Screen Area".local, symbol: "viewfinder")
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 68)

                    Button {
                        closeMainWindow()
                        AppDelegate.shared.createNewWindow(view: AppSelector(), title: "App Selector".local)
                    } label: {
                        SelectorView(title: "Application".local, symbol: "app", symbolSize: 36, overlayer: "App")
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 68)

                    Button {
                        closeMainWindow()
                        AppDelegate.shared.createNewWindow(view: WinSelector(), title: "Window Selector".local)
                    } label: {
                        SelectorView(title: "Window".local, symbol: "macwindow")
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 68)

                    Button {
                        isDevicePopoverShowing = true
                    } label: {
                        SelectorView(title: "Mobile Device".local, symbol: "apps.ipad")
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $isDevicePopoverShowing, arrowEdge: .bottom) {
                        iDevicePopoverView(closePopover: { isDevicePopoverShowing = false })
                    }

                    Divider().frame(height: 68)

                    Button {
                        closeMainWindow()
                        AppDelegate.shared.openSettingPanel()
                    } label: {
                        SelectorView(title: "Preferences".local, symbol: "gearshape")
                    }
                    .buttonStyle(.plain)

                    if !showOnDock && !showMenubar {
                        Divider().frame(height: 68)
                        Button {
                            NSApp.terminate(nil)
                        } label: {
                            SelectorView(title: "Quit".local, symbol: "xmark.circle")
                                .foregroundStyle(Color.prismRedDark)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 16)
            }
            .prismGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)

            Button {
                closeMainWindow()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .opacity(xmarkGlowing ? 1.0 : 0.45)
                    .foregroundStyle(.secondary)
                    .onHover { xmarkGlowing = $0 }
            }
            .buttonStyle(.plain)
            .padding([.leading, .top], 8)
        }
        .focusable(false)
    }
}

// MARK: - Menu Bar Popover Launcher (macOS 27 Native)

struct ContentViewNew: View {
    var onDismissPopover: () -> Void
    @State private var isDevicePopoverShowing = false
    @State private var micList = SCContext.getMicrophone()
    @AppStorage("recordMic") private var recordMic: Bool = false
    @AppStorage("micDevice") private var micDevice: String = "default"

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Button {
                    onDismissPopover()
                    closeMainWindow()
                    AppDelegate.shared.createNewWindow(view: ScreenSelector(), title: "Screen Selector".local)
                } label: {
                    SelectorView(title: "Screen".local, symbol: "tv.inset.filled")
                }
                .buttonStyle(.plain)

                Divider().frame(height: 64)

                Button {
                    onDismissPopover()
                    closeMainWindow()
                    launchAreaSelector()
                } label: {
                    SelectorView(title: "Screen Area".local, symbol: "viewfinder")
                }
                .buttonStyle(.plain)

                Divider().frame(height: 64)

                Button {
                    onDismissPopover()
                    closeMainWindow()
                    AppDelegate.shared.createNewWindow(view: AppSelector(), title: "App Selector".local)
                } label: {
                    SelectorView(title: "Application".local, symbol: "app", overlayer: "App")
                }
                .buttonStyle(.plain)

                Divider().frame(height: 64)

                Button {
                    onDismissPopover()
                    closeMainWindow()
                    AppDelegate.shared.createNewWindow(view: WinSelector(), title: "Window Selector".local)
                } label: {
                    SelectorView(title: "Window".local, symbol: "macwindow")
                }
                .buttonStyle(.plain)
            }

            Divider().padding(.horizontal, 10)

            HStack(spacing: 4) {
                ZStack(alignment: .bottom) {
                    Button {
                        onDismissPopover()
                        SCContext.updateAvailableContent {
                            DispatchQueue.main.async {
                                if let display = SCContext.getSCDisplayWithMouse() {
                                    closeMainWindow()
                                    AppDelegate.shared.createCountdownPanel(screen: display) {
                                        AppDelegate.shared.prepRecord(type: "audio", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil)
                                    }
                                }
                            }
                        }
                    } label: {
                        SelectorView(title: "System Audio".local, symbol: "waveform")
                    }
                    .buttonStyle(.plain)

                    MicQuickBar(recordMic: $recordMic, micDevice: $micDevice, micList: micList)
                        .padding(.bottom, 4)
                }

                Divider().frame(height: 64)

                Button {
                    isDevicePopoverShowing = true
                } label: {
                    SelectorView(title: "Mobile Device".local, symbol: "apps.ipad")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $isDevicePopoverShowing, arrowEdge: .bottom) {
                    iDevicePopoverView(closePopover: {
                        isDevicePopoverShowing = false
                        onDismissPopover()
                    })
                }

                Divider().frame(height: 64)

                Button {
                    onDismissPopover()
                    closeMainWindow()
                    AppDelegate.shared.openSettingPanel()
                } label: {
                    SelectorView(title: "Preferences".local, symbol: "gearshape")
                }
                .buttonStyle(.plain)

                Divider().frame(height: 64)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    SelectorView(title: "Quit".local, symbol: "xmark.circle")
                        .foregroundStyle(Color.prismRedDark)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
    }
}

var areaScreenSwitchMonitor: Any?

func removeAreaScreenSwitchMonitor() {
    if let m = areaScreenSwitchMonitor {
        NSEvent.removeMonitor(m)
        areaScreenSwitchMonitor = nil
    }
}

private func launchAreaSelector() {
    guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
    removeAreaScreenSwitchMonitor()
    SCContext.updateAvailableContent {
        DispatchQueue.main.async {
            AppDelegate.shared.showAreaSelector(size: NSSize(width: 600, height: 450))
            var currentDisplay = SCContext.getSCDisplayWithMouse()
            areaScreenSwitchMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .rightMouseDown, .leftMouseDown]) { _ in
                let display = SCContext.getSCDisplayWithMouse()
                if display?.displayID != currentDisplay?.displayID {
                    currentDisplay = display
                    for w in NSApp.windows where w.title == "Area Selector".local || w.title == "Start Recording".local {
                        w.close()
                    }
                    AppDelegate.shared.showAreaSelector(size: NSSize(width: 600, height: 450))
                }
            }
        }
    }
}

// MARK: - Mic Quick Selector

struct MicQuickBar: View {
    @Binding var recordMic: Bool
    @Binding var micDevice: String
    let micList: [AVCaptureDevice]

    private var shortMicTitle: String {
        if micDevice == "default" { return "Default".local }
        return micDevice
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recordMic.toggle()
            } label: {
                Image(systemName: recordMic ? "checkmark.square.fill" : "square")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(recordMic ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(micList.isEmpty)
            .onChange(of: recordMic) { _, _ in
                Task { await SCContext.performMicCheck() }
            }

            Menu {
                Button {
                    micDevice = "default"
                } label: {
                    if micDevice == "default" {
                        Label("Default".local, systemImage: "checkmark")
                    } else {
                        Text("Default".local)
                    }
                }
                Divider()
                ForEach(micList, id: \.uniqueID) { device in
                    Button {
                        micDevice = device.localizedName
                    } label: {
                        if micDevice == device.localizedName {
                            Label(device.localizedName, systemImage: "checkmark")
                        } else {
                            Text(device.localizedName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: recordMic ? "mic.fill" : "mic.slash")
                        .font(.system(size: 9.5))
                    Text(shortMicTitle)
                        .font(.system(size: 10))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(recordMic ? .primary : .secondary)
                .frame(maxWidth: 78, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 80, height: 16)
            .disabled(!recordMic)
            .opacity(recordMic ? 1.0 : 0.5)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(
            Capsule().fill(Color.primary.opacity(0.06))
        )
        .onAppear {
            if micList.isEmpty { recordMic = false }
            let names = micList.map(\.localizedName)
            if micDevice != "default" && !names.contains(micDevice) { micDevice = "default" }
        }
    }
}

// MARK: - Selector Tile

struct SelectorView: View {
    var title: String = "No Title".local
    var symbol: String = "app"
    var symbolSize: CGFloat = 34
    var overlayer: String = ""
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            ZStack {
                if title == "System Audio".local {
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .semibold))
                        .frame(height: 38)
                        .offset(y: -6)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: symbolSize))
                        .frame(height: 38)
                }
                if !overlayer.isEmpty {
                    Text(overlayer)
                        .font(.system(size: 11, weight: .bold))
                }
            }
        }
        .frame(width: 108, height: 80)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(isHovered ? 0.14 : 0.0001))
        )
        .onHover { isHovered = $0 }
    }
}

// MARK: - Upgraded Pro OptionsView (Resolution, FPS, Quality 6 Tiers, Bitrate, HDR, Audio)

struct OptionsView: View {
    @State private var micList = SCContext.getMicrophone()
    @State private var cameraList = SCContext.getCameras()
    @State private var showBitratePopover = false

    @AppStorage("scenePreset")           private var scenePreset: RecordingScenePreset = .tutorial
    @AppStorage("resolutionScale")       private var resolutionScale: ResolutionScale = .native
    @AppStorage("frameRate")             private var frameRate: Int = 60
    @AppStorage("qualityPreset")         private var qualityPreset: QualityPreset = .high
    @AppStorage("bitrateMode")           private var bitrateMode: BitrateMode = .auto
    @AppStorage("customBitrateMbps")     private var customBitrateMbps: Double = 24.0
    @AppStorage("encoder")               private var encoder: VideoEncoder = .h265
    @AppStorage("showMouse")             private var showMouse: Bool = true
    @AppStorage("recordMic")             private var recordMic: Bool = false
    @AppStorage("recordWinSound")        private var recordWinSound: Bool = true
    @AppStorage("background")            private var background: BackgroundType = .wallpaper
    @AppStorage("recordHDR")             private var recordHDR: Bool = false
    @AppStorage("micDevice")             private var micDevice: String = "default"
    @AppStorage("withAlpha")             private var withAlpha: Bool = false
    @AppStorage("enablePreRecordCamera") private var enablePreRecordCamera: Bool = false
    @AppStorage("preRecordCameraName")   private var preRecordCameraName: String = ""
    @AppStorage("enableKeystrokeOverlay") private var enableKeystrokeOverlay: Bool = false

    private var cameraOptions: [PopUpOption<String>] {
        var list = [PopUpOption(value: "", title: "Auto Camera".local)]
        for cam in cameraList {
            let suffix = cam.isContinuityCamera ? " (iPhone)" : ""
            list.append(PopUpOption(value: cam.localizedName, title: cam.localizedName + suffix))
        }
        return list
    }

    private var micOptions: [PopUpOption<String>] {
        var list = [PopUpOption(value: "default", title: "Default".local)]
        for dev in micList {
            list.append(PopUpOption(value: dev.localizedName, title: dev.localizedName))
        }
        return list
    }

    private var backgroundOptions: [PopUpOption<BackgroundType>] {
        BackgroundType.allCases
            .filter { $0 != .clear || withAlpha }
            .map { PopUpOption(value: $0, title: $0.displayName) }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Column 1: Scene & Frame Rate (Exact 122pt control column)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Scene".local)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .leading)
                    FixedWidthPopUpButton(
                        selection: Binding(get: { scenePreset }, set: { $0.applyToDefaults() }),
                        options: RecordingScenePreset.allCases.map { PopUpOption(value: $0, title: $0.title) },
                        width: 122,
                        height: 22,
                        controlSize: .small,
                        fontSize: 11.5
                    )
                    .frame(width: 122, height: 22)
                }
                HStack(spacing: 6) {
                    Text("Frame Rate".local)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .leading)
                    HStack(spacing: 4) {
                        FixedWidthPopUpButton(
                            selection: Binding(get: { frameRate }, set: { frameRate = $0; scenePreset = .custom }),
                            options: FrameRatePresets.all.map { PopUpOption(value: $0, title: FrameRatePresets.label(for: $0)) },
                            width: 78,
                            height: 22,
                            controlSize: .small,
                            fontSize: 11.5
                        )
                        .frame(width: 78, height: 22)

                        Button {
                            showBitratePopover = true
                        } label: {
                            Text(bitrateMode == .custom ? "\(Int(customBitrateMbps))M" : qualityPreset.shortName)
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 40, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color.primary.opacity(0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Bitrate & Codec Settings".local)
                        .popover(isPresented: $showBitratePopover, arrowEdge: .bottom) {
                            QuickBitratePopover(
                                bitrateMode: $bitrateMode,
                                customBitrateMbps: $customBitrateMbps,
                                qualityPreset: $qualityPreset,
                                encoder: $encoder,
                                resolutionScale: $resolutionScale,
                                frameRate: frameRate
                            )
                        }
                    }
                }
            }

            Divider().frame(height: 50)

            // Column 2: Camera PiP & Background (Exact 36pt label + 122pt control column)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Toggle(isOn: $enablePreRecordCamera) {
                        Image(systemName: "web.camera.fill").font(.system(size: 11.5))
                    }
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .frame(width: 36, alignment: .leading)
                    .disabled(cameraList.isEmpty)
                    .help("Record with Front / iPhone Camera PiP".local)
                    .onChange(of: enablePreRecordCamera) { _, enabled in
                        if enabled { SCContext.requestCameraPermission() }
                    }

                    FixedWidthPopUpButton(
                        selection: $preRecordCameraName,
                        options: cameraOptions,
                        width: 122,
                        height: 22,
                        controlSize: .small,
                        fontSize: 11.5,
                        disabled: !enablePreRecordCamera
                    )
                    .frame(width: 122, height: 22)
                }
                HStack(spacing: 6) {
                    Text("Background".local)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .leading)

                    FixedWidthPopUpButton(
                        selection: $background,
                        options: backgroundOptions,
                        width: 122,
                        height: 22,
                        controlSize: .small,
                        fontSize: 11.5
                    )
                    .frame(width: 122, height: 22)
                }
            }

            Divider().frame(height: 50)

            // Column 3: Toggles & Mic (All labels fixedSize so text NEVER collapses!)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    if #available(macOS 15.0, *) {
                        Toggle(isOn: Binding(get: { recordHDR }, set: { RecordingPlan.selectHDR($0) })) {
                            Text("HDR").font(.system(size: 11.5))
                        }
                        .toggleStyle(.checkbox)
                        .fixedSize()
                    }
                    Toggle(isOn: $showMouse) {
                        Text("Cursor".local).font(.system(size: 11.5))
                    }
                    .toggleStyle(.checkbox)
                    .fixedSize()

                    Toggle(isOn: $enableKeystrokeOverlay) {
                        Text("Keys".local).font(.system(size: 11.5))
                    }
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .help("Show Keystroke Overlay".local)
                    .onChange(of: enableKeystrokeOverlay) { _, enabled in
                        if enabled { SCContext.ensureAccessibilityPermission(prompt: true) }
                    }
                }

                Toggle(isOn: $recordWinSound) {
                    Label(
                        "App's Audio".local,
                        systemImage: recordWinSound ? "speaker.wave.2.fill" : "speaker.slash"
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(recordWinSound ? .primary : .secondary)
                }
                .toggleStyle(.checkbox)
                .fixedSize()

                HStack(spacing: 6) {
                    Toggle(isOn: $recordMic) {
                        Image(systemName: recordMic ? "mic.fill" : "mic.slash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(recordMic ? .primary : .secondary)
                    }
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .disabled(micList.isEmpty)
                    .onChange(of: recordMic) { _, enabled in
                        if enabled {
                            Task {
                                await SCContext.performMicCheck()
                                AudioCaptureEngine.shared.startPreviewMonitor(deviceName: micDevice)
                            }
                        } else {
                            AudioCaptureEngine.shared.stopPreviewMonitor()
                        }
                    }

                    FixedWidthPopUpButton(
                        selection: $micDevice,
                        options: micOptions,
                        width: 114,
                        height: 22,
                        controlSize: .small,
                        fontSize: 11.5,
                        disabled: !recordMic
                    )
                    .frame(width: 114, height: 22)
                    .onChange(of: micDevice) { _, newMic in
                        if recordMic {
                            AudioCaptureEngine.shared.startPreviewMonitor(deviceName: newMic)
                        }
                    }

                    if recordMic {
                        LiveMicStatusBadge(selectedMicName: $micDevice)
                            .fixedSize()
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .onAppear {
            micList = SCContext.getMicrophone()
            cameraList = SCContext.getCameras()
            if micList.isEmpty { recordMic = false }
            let micNames = micList.map(\.localizedName)
            if micDevice != "default" && !micNames.contains(micDevice) { micDevice = "default" }
            if recordMic {
                AudioCaptureEngine.shared.startPreviewMonitor(deviceName: micDevice)
            }
        }
        .onDisappear {
            AudioCaptureEngine.shared.stopPreviewMonitor()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            micList = SCContext.getMicrophone()
            cameraList = SCContext.getCameras()
            if recordMic {
                AudioCaptureEngine.shared.startPreviewMonitor(deviceName: micDevice)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            micList = SCContext.getMicrophone()
            cameraList = SCContext.getCameras()
            let micNames = micList.map(\.localizedName)
            if micDevice != "default" && !micNames.contains(micDevice) {
                micDevice = "default"
            }
            if recordMic {
                AudioCaptureEngine.shared.startPreviewMonitor(deviceName: micDevice)
            }
        }
    }
}

struct LiveMicStatusBadge: View {
    @Binding var selectedMicName: String
    @ObservedObject private var monitor = AudioMonitorState.shared

    var body: some View {
        if monitor.isClamshellBuiltInMuted {
            Button {
                if let extName = monitor.suggestedExternalMicName ?? AudioCaptureEngine.bestExternalMicrophone()?.localizedName {
                    selectedMicName = extName
                    AudioCaptureEngine.shared.startPreviewMonitor(deviceName: extName)
                } else {
                    _ = createAlert(
                        title: "MacBook Lid Closed (Mic Muted)".local,
                        message: "Apple hardware disconnects the built-in mic when the lid is closed. Open the lid or connect an external/iPhone mic.".local,
                        button1: "OK"
                    ).runModal()
                }
            } label: {
                Text(monitor.suggestedExternalMicName != nil ? "Clamshell·Switch".local : "Lid Closed".local)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Color.orange))
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("MacBook lid is closed: Apple hardware physically disconnects the built-in mic. Click to switch to an external/iPhone microphone.".local)
        } else if monitor.isMicBlockedByTCC {
            Button {
                AudioCaptureEngine.shared.openMicrophoneSettings()
            } label: {
                Text("Authorize".local)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Color.orange))
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Microphone audio is blocked by macOS permissions. Click to re-authorize.".local)
        } else if monitor.isSystemInputMuted {
            Button {
                AudioCaptureEngine.shared.restoreCurrentMicInputVolume(selectedMicName: selectedMicName)
            } label: {
                Text("Unmute to 85%".local)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Color.orange))
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("macOS System Input Volume is set to 0% or muted. Click to restore to 85%.".local)
        } else {
            // Live 3-bar mini equalizer meter (clearer & more intuitive than a thin single line!)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { bar in
                    let scale: CGFloat = (bar == 1) ? 1.0 : (bar == 0 ? 0.68 : 0.82)
                    let activeH = max(3, min(16, 16 * CGFloat(monitor.micLevel) * scale))
                    Capsule()
                        .fill(monitor.micLevel > 0.85 ? Color.red : (monitor.micLevel > 0.65 ? Color.yellow : Color.green))
                        .frame(width: 3, height: activeH)
                        .animation(.linear(duration: 0.06), value: monitor.micLevel)
                }
            }
            .frame(width: 15, height: 18, alignment: .bottom)
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .help("Live Microphone Input Level".local)
        }
    }
}

struct QuickBitratePopover: View {
    @AppStorage("recordHDR") private var recordHDR = false
    @AppStorage("withAlpha") private var withAlpha = false
    @AppStorage("scenePreset") private var scene: RecordingScenePreset = .tutorial
    @Binding var bitrateMode: BitrateMode
    @Binding var customBitrateMbps: Double
    @Binding var qualityPreset: QualityPreset
    @Binding var encoder: VideoEncoder
    @Binding var resolutionScale: ResolutionScale
    let frameRate: Int

    private let controlWidth: CGFloat = 176

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bitrate & Encoder".local)
                .font(.system(size: 13, weight: .semibold))

            HStack {
                Text("Resolution".local).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                FixedWidthPopUpButton(
                    selection: $resolutionScale,
                    options: ResolutionScale.allCases.map { PopUpOption(value: $0, title: $0.displayName) },
                    width: controlWidth,
                    height: 24,
                    controlSize: .small,
                    fontSize: 12
                )
                .frame(width: controlWidth, height: 24)
            }

            HStack {
                Text("Mode".local).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $bitrateMode) {
                    Text("Auto".local).tag(BitrateMode.auto)
                    Text("Custom Bitrate".local).tag(BitrateMode.custom)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: controlWidth)
            }

            if bitrateMode == .custom {
                HStack {
                    Text("Target Bitrate".local).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(customBitrateMbps)) Mbps")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                Slider(value: $customBitrateMbps, in: 2...300, step: 2)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 5) {
                    ForEach(BitrateMode.commonPresetsMbps, id: \.self) { mbps in
                        Button("\(mbps)M") {
                            customBitrateMbps = Double(mbps)
                        }
                        .prismGlassButton(prominent: Int(customBitrateMbps) == mbps)
                        .controlSize(.mini)
                    }
                }
            } else {
                HStack {
                    Text("Quality".local).font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    FixedWidthPopUpButton(
                        selection: $qualityPreset,
                        options: QualityPreset.allCases.map { PopUpOption(value: $0, title: $0.displayName) },
                        width: controlWidth,
                        height: 24,
                        controlSize: .small,
                        fontSize: 12
                    )
                    .frame(width: controlWidth, height: 24)
                }
            }

            Divider()

            HStack {
                Text("Encoder".local).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                FixedWidthPopUpButton(
                    selection: $encoder,
                    options: VideoEncoder.allCases.filter { !withAlpha || $0 == .h265 || $0 == .proRes4444 }.map { PopUpOption(value: $0, title: $0.displayName) },
                    width: controlWidth,
                    height: 24,
                    controlSize: .small,
                    fontSize: 12
                )
                .frame(width: controlWidth, height: 24)
                .disabled(recordHDR)
            }

            let estBps = BitrateCalculator.targetBitrateBps(
                width: 2560, height: 1440, fps: frameRate,
                encoder: encoder, quality: qualityPreset,
                bitrateMode: bitrateMode, customBitrateMbps: customBitrateMbps,
                isHDR: recordHDR
            )
            let mbPerMin = BitrateCalculator.estimatedMBPerMinute(bps: estBps)
            Text(String(format: "Est. ~%.0f MB/min (at 2K)".local, mbPerMin))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 288)
        .onChange(of: encoder) { _, _ in
            RecordingPlan.normalize()
            scene = .custom
        }
        .onChange(of: resolutionScale) { _, _ in scene = .custom }
        .onChange(of: qualityPreset) { _, _ in scene = .custom }
        .onChange(of: bitrateMode) { _, _ in scene = .custom }
        .onChange(of: customBitrateMbps) { _, _ in scene = .custom }
    }
}

// MARK: - Countdown Panel

struct CountdownView: View {
    @State var countdownValue: Int
    @State private var timer: Timer?
    @State private var didFinishNormally = false
    var atEnd: () -> Void

    var body: some View {
        ZStack {
            Text("\(countdownValue)")
                .font(.system(size: 68, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .offset(y: -10)
            Button {
                cancelCountdown()
            } label: {
                ZStack {
                    Color.white.opacity(0.22)
                    Text("Cancel".local).foregroundStyle(.white).font(.caption.bold())
                }
                .frame(width: 120, height: 24)
            }
            .buttonStyle(.plain)
            .padding(.top, 96)
        }
        .frame(width: 120, height: 120)
        .prismGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), tint: Color.prismPurple.opacity(0.75))
        .onAppear {
            timer?.invalidate()
            didFinishNormally = false
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { t in
                if countdownValue > 1 {
                    countdownValue -= 1
                } else {
                    t.invalidate()
                    timer = nil
                    didFinishNormally = true
                    countdownPanel.close()
                    SCContext.isPreparingOrCountingDown = false
                    atEnd()
                }
            }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
            if !didFinishNormally {
                SCContext.isPreparingOrCountingDown = false
                for w in NSApp.windows where w.title == "Area Overlayer".local { w.close() }
            }
        }
    }

    private func cancelCountdown() {
        timer?.invalidate()
        timer = nil
        didFinishNormally = false
        SCContext.isPreparingOrCountingDown = false
        for w in NSApp.windows where w.title == "Countdown Panel".local || w.title == "Area Overlayer".local {
            w.close()
        }
    }
}

extension AppDelegate {
    func createCountdownPanel(screen: SCDisplay, action: @escaping () -> Void) {
        guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else {
            return
        }
        guard let nsScreen = screen.nsScreen else {
            action()
            return
        }
        let cd = ud.integer(forKey: "countdown")
        if cd <= 0 {
            action()
            return
        }
        SCContext.isPreparingOrCountingDown = true
        let x = (nsScreen.frame.width - 120) / 2 + nsScreen.frame.minX
        let y = (nsScreen.frame.height - 120) / 2 + nsScreen.frame.minY
        let frame = NSRect(x: x, y: y, width: 120, height: 120)
        countdownPanel.contentView = NSHostingView(rootView: CountdownView(countdownValue: cd, atEnd: action))
        countdownPanel.setFrame(frame, display: true)
        countdownPanel.orderFrontRegardless()
    }

    func createNewWindow<V: View>(view: V, title: String, random: Bool = false, only: Bool = true) {
        guard let screen = SCContext.getScreenWithMouse() ?? NSScreen.main else { return }
        if only { closeAllWindow() }
        let seed: CGFloat = random ? CGFloat(Int.random(in: -140...140)) : 0
        let width: CGFloat = 820
        let height: CGFloat = 570
        let x = (screen.frame.width - width) / 2 + seed + screen.frame.minX
        let y = (screen.frame.height - height) / 2 + 40 + seed + screen.frame.minY
        let frame = NSRect(x: x, y: y, width: width, height: height)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.contentView = NSHostingView(rootView: view)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
