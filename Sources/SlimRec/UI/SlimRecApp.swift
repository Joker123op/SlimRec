//
//  SlimRecApp.swift
//  SlimRec
//
//  Main entry point & AppDelegate for SlimRec (macOS 14–27)
//

import AppKit
import AVFAudio
import AVFoundation
import CoreMediaIO
import ScreenCaptureKit
import ServiceManagement
import SwiftUI
import UserNotifications

var mouseMonitor: Any?
var keyMonitor: Any?
var hideMousePointer = false
var hideScreenMagnifier = false

let mousePointer = NSWindow(contentRect: NSRect(x: -80, y: -80, width: 80, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
let cursorRippleView = CursorRippleView(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
let screenMagnifier = NSWindow(contentRect: NSRect(x: -402, y: -402, width: 402, height: 348), styleMask: [.borderless], backing: .buffered, defer: false)
let camWindow = NSPanel(contentRect: NSRect(x: 200, y: 200, width: 220, height: 220), styleMask: [.fullSizeContentView, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
let deviceWindow = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 500), styleMask: [.fullSizeContentView, .resizable], backing: .buffered, defer: false)
let controlPanel = NSPanel(contentRect: NSRect(origin: .zero, size: FloatingRecordingControllerView.panelSize), styleMask: [.fullSizeContentView, .nonactivatingPanel, .borderless], backing: .buffered, defer: false)
let countdownPanel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 120), styleMask: [.fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
let previewWindow = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 268, height: 162), styleMask: [.fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)

#if !SLIMREC_TEST
@main
#endif
struct SlimRecApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("Settings…".local) {
                    AppDelegate.shared.openSettingPanel()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, SCStreamDelegate, SCStreamOutput {
    static var shared: AppDelegate!

    var presenterReadyAt: TimeInterval = 0
    var isPresenterON = false
    var isResizing = false
    var preparationID: UUID?
    var presenterType = "OFF"
    var frameQueue = FixedRingBuffer<CMTime>(capacity: 24)
    private var settingsWindow: NSWindow?

    // MARK: - AppStorage Preferences

    @AppStorage("showOnDock")        var showOnDock: Bool = true
    @AppStorage("showMenubar")       var showMenubar: Bool = true
    @AppStorage("enableAEC")         var enableAEC: Bool = false
    @AppStorage("recordMic")         var recordMic: Bool = false
    @AppStorage("micDevice")         var micDevice: String = "default"
    @AppStorage("remuxAudio")        var remuxAudio: Bool = true
    @AppStorage("recordWinSound")    var recordWinSound: Bool = true
    @AppStorage("recordHDR")         var recordHDR: Bool = false
    @AppStorage("encoder")           var encoder: VideoEncoder = .h265
    @AppStorage("resolutionScale")   var resolutionScale: ResolutionScale = .native
    @AppStorage("AECLevel")          var AECLevel: String = "mid"
    @AppStorage("withAlpha")         var withAlpha: Bool = false
    @AppStorage("saveDirectory")     var saveDirectory: String?
    @AppStorage("countdown")         var countdown: Int = 0
    @AppStorage("poSafeDelay")       var poSafeDelay: Int = 1
    @AppStorage("highlightMouse")    var highlightMouse: Bool = false
    @AppStorage("includeMenuBar")    var includeMenuBar: Bool = true
    @AppStorage("hideDesktopFiles")  var hideDesktopFiles: Bool = false
    @AppStorage("trimAfterRecord")   var trimAfterRecord: Bool = false
    @AppStorage("miniStatusBar")     var miniStatusBar: Bool = false
    @AppStorage("hideSelf")          var hideSelf: Bool = true
    @AppStorage("preventSleep")      var preventSleep: Bool = true
    @AppStorage("showPreview")       var showPreview: Bool = true
    @AppStorage("background")        var background: BackgroundType = .wallpaper
    @AppStorage("showMouse")         var showMouse: Bool = true
    @AppStorage("frameRate")         var frameRate: Int = 60
    @AppStorage("qualityPreset")     var qualityPreset: QualityPreset = .high
    @AppStorage("bitrateMode")       var bitrateMode: BitrateMode = .auto
    @AppStorage("customBitrateMbps") var customBitrateMbps: Double = 24.0
    @AppStorage("videoFormat")       var videoFormat: VideoFormat = .mp4
    @AppStorage("audioFormat")       var audioFormat: AudioFormat = .aac
    @AppStorage("audioQuality")      var audioQuality: AudioQuality = .high
    @AppStorage("audioSampleRate")   var audioSampleRate: Int = 48000
    @AppStorage("pixelFormat")       var pixelFormat: PixelFormatOption = .auto
    @AppStorage("colorSpace")        var colorSpace: ColorSpaceOption = .auto
    @AppStorage("keyframeInterval")  var keyframeInterval: KeyframeIntervalOption = .auto
    @AppStorage("queueDepth")        var queueDepth: Int = 6
    @AppStorage("hideCCenter")       var hideCCenter: Bool = false

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    // MARK: - App Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Single-instance check using actual bundle identifier
        if let bid = Bundle.main.bundleIdentifier {
            let running = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == bid }
            if running.count > 1 {
                DispatchQueue.main.async {
                    let btn = createAlert(
                        title: "SlimRec is Running",
                        message: "Please do not run multiple instances!",
                        button1: "Quit"
                    ).runModal()
                    if btn == .alertFirstButtonReturn { NSApp.terminate(self) }
                }
            }
        }

        let userDesktop = NSSearchPathForDirectoriesInDomains(.desktopDirectory, .userDomainMask, true).first ?? NSHomeDirectory()

        ud.register(defaults: [
            "audioFormat": AudioFormat.aac.rawValue,
            "audioQuality": AudioQuality.high.rawValue,
            "audioSampleRate": 48000,
            "background": BackgroundType.wallpaper.rawValue,
            "frameRate": 60,
            "resolutionScale": ResolutionScale.native.rawValue,
            "qualityPreset": QualityPreset.high.rawValue,
            "bitrateMode": BitrateMode.auto.rawValue,
            "customBitrateMbps": 24.0,
            "keyframeInterval": KeyframeIntervalOption.auto.rawValue,
            "queueDepth": 6,
            "hideSelf": true,
            "highlightMouse": false,
            "hideDesktopFiles": false,
            "includeMenuBar": true,
            "countdown": 0,
            "videoFormat": VideoFormat.mp4.rawValue,
            "pixelFormat": PixelFormatOption.auto.rawValue,
            "colorSpace": ColorSpaceOption.auto.rawValue,
            "encoder": VideoEncoder.h265.rawValue,
            "poSafeDelay": 1,
            "saveDirectory": userDesktop,
            "showMouse": true,
            "recordMic": false,
            "remuxAudio": true,
            "recordWinSound": true,
            "trimAfterRecord": false,
            "showOnDock": true,
            "showMenubar": true,
            "enableAEC": false,
            "recordHDR": false,
            "preventSleep": true,
            "showPreview": true,
            "savedArea": [String: [String: CGFloat]](),
            "scenePreset": RecordingScenePreset.tutorial.rawValue,
            "proSettingsMode": false,
            "enableKeystrokeOverlay": false,
            "keystrokeMode": KeystrokeDisplayMode.shortcutsOnly.rawValue,
            "keystrokePosition": KeystrokePosition.bottomCenter.rawValue,
            "zoomTriggerMode": ZoomTriggerMode.toggle.rawValue,
            "zoomFocusScale": 2.0,
            "enablePreRecordCamera": false,
            "preRecordCameraName": "",
            "cameraPiPShape": CameraPiPShape.circle.rawValue,
            "cameraDualTrack": false,
            "crashSafeFMP4": true,
            "autoSplitMinutes": AutoSplitMinutes.off.rawValue
        ])

        RecordingPlan.normalize()
        // Recover an accessible launcher when both entries were hidden by an older version.
        if !showOnDock && !showMenubar { showOnDock = true }
        NSApp.setActivationPolicy(showOnDock ? .regular : .accessory)

        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }

        // Enable iOS/iPadOS USB screen capture devices via CoreMediaIO
        var allow: UInt32 = 1
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow)

        configureOverlayWindows()
        registerGlobalHotkeys()

        Task { @MainActor in
            StatusBarController.shared.setup()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        closeAllWindow()
        if showOnDock {
            _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !SCContext.isQuitting else { return .terminateLater }
        SCContext.isQuitting = true
        let reply = {
            SleepPreventer.shared.allowSleep()
            sender.reply(toApplicationShouldTerminate: true)
        }

        if SCContext.streamType == .idevice {
            AVOutputClass.shared.stopRecording()
            SCContext.pendingWrites.notify(queue: .main, execute: reply)
        } else if SCContext.streamType != nil || SCContext.stream != nil || SCContext.isStopping {
            SCContext.stopRecording(onCompleted: reply)
        } else {
            guard SCContext.pendingWrites.wait(timeout: .now()) != .success else {
                SleepPreventer.shared.allowSleep()
                return .terminateNow
            }
            SCContext.pendingWrites.notify(queue: .main, execute: reply)
        }
        // A slow disk is not a reason to exit in the middle of a file write.
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        SleepPreventer.shared.allowSleep()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard !SCContext.trimingList.contains(url) else { continue }
            createNewWindow(view: VideoTrimmerView(videoURL: url), title: url.lastPathComponent, random: true, only: false)
            closeMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if SCContext.stream == nil && SCContext.streamType == nil {
            let visibleMain = NSApp.windows.filter { $0.title == SlimRecMeta.appName && $0.isVisible }
            if visibleMain.isEmpty {
                let extraWidth: CGFloat = (!showOnDock && !showMenubar) ? 120 : 0
                let width: CGFloat = 928 + extraWidth
                let mainPanel = MainEscPanel(
                    contentRect: NSRect(x: 0, y: 0, width: width, height: 104),
                    styleMask: [.fullSizeContentView, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                mainPanel.contentView = NSHostingView(rootView: ContentView())
                mainPanel.title = SlimRecMeta.appName
                mainPanel.isOpaque = false
                mainPanel.level = .floating
                mainPanel.isRestorable = false
                mainPanel.backgroundColor = .clear
                mainPanel.isReleasedWhenClosed = false
                mainPanel.isMovableByWindowBackground = true
                mainPanel.collectionBehavior = [.canJoinAllSpaces]
                if let screen = SCContext.getScreenWithMouse() ?? NSScreen.main {
                    let x = (screen.frame.width - width) / 2 + screen.frame.minX
                    let y = (screen.frame.height - 104) / 2 + screen.frame.minY
                    mainPanel.setFrameOrigin(NSPoint(x: x, y: y))
                } else {
                    mainPanel.center()
                }
                mainPanel.makeKeyAndOrderFront(self)
                StatusBarController.shared.closeAllPopovers()
            }
        }
        return false
    }

    // MARK: - Dedicated Settings Window (Reliable on macOS 27 in Dock & MenuBar-only modes)

    @MainActor
    func openSettingPanel() {
        StatusBarController.shared.closeAllPopovers()
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 576),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "SlimRec Settings".local
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView())
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    // MARK: - Overlay Windows Configuration

    private func configureOverlayWindows() {
        mousePointer.title = "Mouse Pointer".local
        mousePointer.level = .screenSaver
        mousePointer.ignoresMouseEvents = true
        mousePointer.isReleasedWhenClosed = false
        mousePointer.backgroundColor = .clear
        mousePointer.isOpaque = false
        mousePointer.hasShadow = false
        mousePointer.contentView = cursorRippleView

        screenMagnifier.title = "Screen Magnifier".local
        screenMagnifier.level = .floating
        screenMagnifier.ignoresMouseEvents = true
        screenMagnifier.isReleasedWhenClosed = false
        screenMagnifier.backgroundColor = .clear
        screenMagnifier.isOpaque = false

        camWindow.title = "Camera Overlayer".local
        camWindow.level = .floating
        camWindow.isReleasedWhenClosed = false
        camWindow.isMovableByWindowBackground = true
        camWindow.backgroundColor = .clear
        camWindow.collectionBehavior = [.canJoinAllSpaces]

        countdownPanel.title = "Countdown Panel".local
        countdownPanel.level = .floating
        countdownPanel.isReleasedWhenClosed = false
        countdownPanel.isMovableByWindowBackground = false
        countdownPanel.backgroundColor = .clear
        countdownPanel.isOpaque = false

        deviceWindow.title = "iDevice Overlayer".local
        deviceWindow.level = .floating
        deviceWindow.isReleasedWhenClosed = false
        deviceWindow.isMovableByWindowBackground = true
        deviceWindow.backgroundColor = .clear

        controlPanel.title = "Recording Controller".local
        controlPanel.level = .statusBar
        controlPanel.backgroundColor = .clear
        controlPanel.isOpaque = false
        controlPanel.hasShadow = false
        controlPanel.isReleasedWhenClosed = false
        controlPanel.isMovableByWindowBackground = true
        controlPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        previewWindow.level = .statusBar
        previewWindow.titlebarAppearsTransparent = true
        previewWindow.titleVisibility = .hidden
        previewWindow.isReleasedWhenClosed = false
        previewWindow.backgroundColor = .clear
        previewWindow.isOpaque = false
    }

    // MARK: - Global Hotkeys

    private func registerGlobalHotkeys() {
        let hk = GlobalHotkeyManager.shared
        hk.onKeyDown(for: .showPanel) { [weak self] in
            guard let self else { return }
            _ = self.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
            if SCContext.stream == nil { NSApp.activate(ignoringOtherApps: true) }
        }
        hk.onKeyDown(for: .saveFrame) {
            SCContext.requestSnapshot()
        }
        hk.onKeyDown(for: .screenMagnifier) {
            if SCContext.stream != nil { SCContext.isMagnifierEnabled.toggle() }
        }
        hk.onKeyDown(for: .zoomFocus) {
            guard SCContext.stream != nil else { return }
            let mode = ZoomTriggerMode(rawValue: ud.string(forKey: "zoomTriggerMode") ?? ZoomTriggerMode.toggle.rawValue) ?? .toggle
            if mode == .hold {
                SCContext.setZoomActive(true)
            } else {
                SCContext.toggleZoom()
            }
        }
        hk.onKeyUp(for: .zoomFocus) {
            guard SCContext.stream != nil else { return }
            let mode = ZoomTriggerMode(rawValue: ud.string(forKey: "zoomTriggerMode") ?? ZoomTriggerMode.toggle.rawValue) ?? .toggle
            if mode == .hold {
                SCContext.setZoomActive(false)
            }
        }
        hk.onKeyDown(for: .toggleCameraPiP) { [weak self] in
            if SCContext.stream != nil {
                self?.toggleCameraPiPVisibility()
            }
        }
        hk.onKeyDown(for: .stop) {
            if SCContext.streamType == .idevice {
                AVOutputClass.shared.stopRecording()
            } else if SCContext.streamType != nil || SCContext.stream != nil {
                SCContext.stopRecording()
            } else if SCContext.isPreparingOrCountingDown {
                AppDelegate.shared.preparationID = nil
                SCContext.isPreparingOrCountingDown = false
                SCContext.autoStop = 0
                countdownPanel.close()
                for w in NSApp.windows where w.title == "Area Overlayer".local { w.close() }
            }
        }
        hk.onKeyDown(for: .pauseResume) {
            if SCContext.stream != nil { SCContext.pauseRecording() }
        }
        hk.onKeyDown(for: .startWithAudio) { [weak self] in
            guard SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
            closeAllWindow()
            SCContext.updateAvailableContent {
                DispatchQueue.main.async {
                    self?.prepRecord(type: "audio", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil, fastStart: true)
                }
            }
        }
        hk.onKeyDown(for: .startWithScreen) { [weak self] in
            guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
            closeAllWindow()
            SCContext.updateAvailableContent {
                DispatchQueue.main.async {
                    self?.prepRecord(type: "display", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil, fastStart: true)
                }
            }
        }
        hk.onKeyDown(for: .startWithArea) { [weak self] in
            guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
            closeAllWindow()
            SCContext.updateAvailableContent {
                DispatchQueue.main.async {
                    self?.showAreaSelector(size: NSSize(width: 600, height: 450))
                }
            }
        }
        hk.onKeyDown(for: .startWithWindow) { [weak self] in
            guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
            closeAllWindow()
            SCContext.updateAvailableContent {
                DispatchQueue.main.async {
                    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                          pid != ProcessInfo.processInfo.processIdentifier,
                          let win = SCContext.getWindows().first(where: { $0.owningApplication?.processID == pid && $0.title != "" && $0.isOnScreen }) else {
                        showNotification(
                            title: "No Active Target Window".local,
                            body: "Click to focus the window you want to record first, then press the shortcut.".local
                        )
                        return
                    }
                    self?.prepRecord(type: "window", screens: SCContext.getSCDisplayWithMouse(), windows: [win], applications: nil, fastStart: true)
                }
            }
        }
    }

    // MARK: - Global Mouse Monitor (Pointer Highlight & Modern Magnifier)

    func registerGlobalMouseMonitor() {
        stopGlobalMouseMonitor()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .rightMouseUp, .rightMouseDown, .rightMouseDragged, .leftMouseUp, .leftMouseDown, .leftMouseDragged, .otherMouseUp, .otherMouseDown, .otherMouseDragged]
        ) { [weak self] event in
            self?.mousePointerReLocation(event: event)
            self?.screenMagnifierReLocation(event: event)
        }
    }

    func stopGlobalMouseMonitor() {
        mousePointer.orderOut(nil)
        screenMagnifier.orderOut(nil)
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    private func mousePointerReLocation(event: NSEvent) {
        let loc = NSEvent.mouseLocation
        // Feed cursor position into GPU Smooth Zoom Focus engine
        if SCContext.stream != nil {
            SCContext.updateCursorPositionForZoom(screenPoint: loc)
        }

        guard highlightMouse, !hideMousePointer, SCContext.stream != nil, SCContext.streamType != .window else {
            mousePointer.orderOut(nil)
            return
        }
        let origin = NSPoint(x: loc.x - mousePointer.frame.width / 2, y: loc.y - mousePointer.frame.height / 2)
        mousePointer.setFrameOrigin(origin)
        mousePointer.orderFront(nil)

        switch event.type {
        case .leftMouseDown:
            cursorRippleView.spawnRipple(color: .systemBlue)
        case .rightMouseDown:
            cursorRippleView.spawnRipple(color: .systemPurple)
        case .otherMouseDown:
            cursorRippleView.spawnRipple(color: .systemOrange)
        default:
            break
        }
    }

    private func screenMagnifierReLocation(event: NSEvent) {
        guard SCContext.isMagnifierEnabled, !hideScreenMagnifier,
              let image = SCContext.latestFrameImage,
              let screen = SCContext.getScreenWithMouse() else {
            screenMagnifier.orderOut(nil)
            return
        }
        let loc = NSEvent.mouseLocation
        let origin = NSPoint(x: loc.x - screenMagnifier.frame.width / 2, y: loc.y - screenMagnifier.frame.height / 2)
        let relX = (loc.x - screen.frame.minX) * (image.size.width / max(1, screen.frame.width))
        let relY = (loc.y - screen.frame.minY) * (image.size.height / max(1, screen.frame.height))
        let cropW = 134.0 * (image.size.width / max(1, screen.frame.width))
        let cropH = 116.0 * (image.size.height / max(1, screen.frame.height))
        let rect = NSRect(x: relX - cropW / 2, y: relY - cropH / 2, width: cropW, height: cropH)
        let cropped = image.cropped(to: rect)
        screenMagnifier.contentView = NSHostingView(rootView: ScreenMagnifier(screenShot: cropped))
        screenMagnifier.setFrameOrigin(origin)
        screenMagnifier.orderFront(nil)
    }

    final class MainEscPanel: NSPanel {
        override func cancelOperation(_ sender: Any?) { close() }
        override var canBecomeKey: Bool { true }
    }
}

// MARK: - Window Helpers

func closeMainWindow() {
    for w in NSApp.windows where w.title == SlimRecMeta.appName {
        w.close()
    }
}

func closeAllWindow(except: String = "") {
    for w in NSApp.windows where w.title != "Item-0" && !w.title.isEmpty && w.title != "SlimRec Settings".local {
        if !except.isEmpty && w.title.contains(except) { continue }
        w.close()
    }
}
