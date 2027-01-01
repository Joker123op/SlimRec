//
//  StatusBarController.swift
//  SlimRec
//
//  Native AppKit NSStatusItem controller fully adapted for macOS 26/27 Liquid Glass menu bar:
//  - Explicitly updates statusItem.length when switching idle <-> recording
//  - Uses native AppKit FirstMouseButton (NSButton) so Stop & Pause/Resume ALWAYS respond
//    on the first click even when recording was started from the menu bar popover
//  - Provides live telemetry popover (FPS, Bitrate, File Size, Dropped Frames) + right-click menu
//  - Automatically falls back to a floating non-activating NSPanel in fullscreen apps
//

import AppKit
import SwiftUI

// MARK: - First-Mouse AppKit Button (Works immediately on macOS 27 even in background)

final class FirstMouseButton: NSButton {
    var onClick: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        alphaValue = 0.7
        // Track until mouseUp inside bounds for crisp visual feedback
        if let nextEvent = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            alphaValue = 1.0
            if nextEvent.type == .leftMouseUp {
                let loc = convert(nextEvent.locationInWindow, from: nil)
                if bounds.insetBy(dx: -4, dy: -4).contains(loc) {
                    onClick?()
                }
            } else {
                // Keep tracking until mouseUp
                while let e = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
                    if e.type == .leftMouseUp {
                        let loc = convert(e.locationInWindow, from: nil)
                        if bounds.insetBy(dx: -4, dy: -4).contains(loc) {
                            onClick?()
                        }
                        break
                    }
                }
            }
        } else {
            alphaValue = 1.0
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

// MARK: - Native AppKit Recording Control Bar inside NSStatusBarButton

final class StatusBarRecordingView: NSView {
    private let pillView = NSView()
    private let stopButton = FirstMouseButton()
    private let pauseButton = FirstMouseButton()
    private let timeLabel = NSTextField(labelWithString: "00:00")
    private let cameraButton = FirstMouseButton()
    private let telemetryButton = FirstMouseButton()

    private var isMini: Bool = false
    private var streamType: StreamType = .screen
    private var isHovering: Bool = false
    private var trackingArea: NSTrackingArea?

    var onStop: (() -> Void)?
    var onPauseResume: (() -> Void)?
    var onCamera: ((NSView) -> Void)?
    var onTelemetry: ((NSView) -> Void)?
    var onRightClick: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame: NSRect, streamType: StreamType, isMini: Bool) {
        self.streamType = streamType
        self.isMini = isMini
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        wantsLayer = true

        // Recording and paused timer backgrounds
        pillView.wantsLayer = true
        pillView.layer?.cornerRadius = 5
        pillView.layer?.backgroundColor = NSColor(Color.slimAccent).cgColor
        addSubview(pillView)

        configureSymbolButton(stopButton, symbol: "stop.circle.fill", tint: .systemRed, tooltip: "Stop Recording".local)
        stopButton.onClick = { [weak self] in self?.onStop?() }
        stopButton.onRightClick = { [weak self] e in self?.onRightClick?(e) }

        configureSymbolButton(pauseButton, symbol: "pause.circle.fill", tint: .white, tooltip: "Pause / Resume".local)
        pauseButton.onClick = { [weak self] in self?.onPauseResume?() }
        pauseButton.onRightClick = { [weak self] e in self?.onRightClick?(e) }

        timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        timeLabel.textColor = .white
        timeLabel.alignment = .center
        timeLabel.lineBreakMode = .byClipping

        // Invisible click target over timer to show live telemetry popover
        telemetryButton.isBordered = false
        telemetryButton.title = ""
        telemetryButton.toolTip = "Recording Stats & Quick Actions".local
        telemetryButton.onClick = { [weak self] in
            guard let self else { return }
            self.onTelemetry?(self.pillView)
        }
        telemetryButton.onRightClick = { [weak self] e in self?.onRightClick?(e) }

        pillView.addSubview(stopButton)
        if streamType != .idevice {
            pillView.addSubview(pauseButton)
        }
        pillView.addSubview(timeLabel)
        pillView.addSubview(telemetryButton)

        // Optional Camera / iDevice toggle pill
        if !isMini && streamType != .systemaudio {
            cameraButton.wantsLayer = true
            cameraButton.layer?.cornerRadius = 5
            cameraButton.layer?.backgroundColor = NSColor.systemGray.withAlphaComponent(0.85).cgColor
            let camSym = (streamType == .idevice) ? "apps.ipad" : "video.fill"
            configureSymbolButton(cameraButton, symbol: camSym, tint: .white, tooltip: "Camera / Device Overlay".local)
            cameraButton.onClick = { [weak self] in
                guard let self else { return }
                self.onCamera?(self.cameraButton)
            }
            cameraButton.onRightClick = { [weak self] e in self?.onRightClick?(e) }
            addSubview(cameraButton)
        }

        layoutControls()
    }

    private func configureSymbolButton(_ btn: FirstMouseButton, symbol: String, tint: NSColor, tooltip: String) {
        btn.isBordered = false
        btn.bezelStyle = .inline
        btn.imagePosition = .imageOnly
        btn.toolTip = tooltip
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?.withSymbolConfiguration(config)
        img?.isTemplate = true
        btn.image = img
        btn.contentTintColor = tint
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        hideMousePointer = true
        hideScreenMagnifier = true
        if isMini { layoutControls() }
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        hideMousePointer = false
        hideScreenMagnifier = false
        if isMini { layoutControls() }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func layout() {
        super.layout()
        layoutControls()
    }

    func updateState(duration: String, isPaused: Bool, isCameraRunning: Bool, isFinalizing: Bool) {
        timeLabel.stringValue = isFinalizing ? "Saving…".local : duration

        pillView.layer?.backgroundColor = isPaused
            ? NSColor.systemOrange.withAlphaComponent(0.92).cgColor
            : NSColor(Color.slimAccent).cgColor

        let pauseSym = isPaused ? "play.circle.fill" : "pause.circle.fill"
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
        let img = NSImage(systemSymbolName: pauseSym, accessibilityDescription: "Pause / Resume")?.withSymbolConfiguration(config)
        img?.isTemplate = true
        pauseButton.image = img
        pauseButton.contentTintColor = .white

        if !isMini && streamType != .systemaudio {
            if streamType == .idevice {
                cameraButton.layer?.backgroundColor = deviceWindow.isVisible
                    ? NSColor(Color.slimBlue).cgColor
                    : NSColor.systemGray.withAlphaComponent(0.75).cgColor
            } else {
                cameraButton.layer?.backgroundColor = isCameraRunning
                    ? NSColor(Color.slimGreen).cgColor
                    : NSColor.systemGray.withAlphaComponent(0.75).cgColor
            }
        }
    }

    private func layoutControls() {
        let h = bounds.height
        let pillY: CGFloat = max(1, (h - 20) / 2)
        let pillH: CGFloat = 20

        if isMini {
            pillView.frame = NSRect(x: 2, y: pillY, width: bounds.width - 4, height: pillH)
            if isHovering {
                timeLabel.isHidden = true
                telemetryButton.isHidden = true
                stopButton.isHidden = false
                pauseButton.isHidden = (streamType == .idevice)

                if streamType == .idevice {
                    stopButton.frame = NSRect(x: (pillView.bounds.width - 20) / 2, y: 0, width: 20, height: pillH)
                } else {
                    let startX = (pillView.bounds.width - 44) / 2
                    stopButton.frame = NSRect(x: startX, y: 0, width: 20, height: pillH)
                    pauseButton.frame = NSRect(x: startX + 24, y: 0, width: 20, height: pillH)
                }
            } else {
                stopButton.isHidden = true
                pauseButton.isHidden = true
                timeLabel.isHidden = false
                telemetryButton.isHidden = false
                timeLabel.frame = NSRect(x: 2, y: 1, width: pillView.bounds.width - 4, height: pillH - 2)
                telemetryButton.frame = pillView.bounds
            }
        } else {
            let showCam = (streamType != .systemaudio)
            let camWidth: CGFloat = showCam ? 28 : 0
            let gap: CGFloat = showCam ? 4 : 0
            let pillW = bounds.width - camWidth - gap - 4

            pillView.frame = NSRect(x: 2, y: pillY, width: pillW, height: pillH)
            stopButton.isHidden = false
            pauseButton.isHidden = (streamType == .idevice)
            timeLabel.isHidden = false
            telemetryButton.isHidden = false

            var cursorX: CGFloat = 4
            stopButton.frame = NSRect(x: cursorX, y: 0, width: 20, height: pillH)
            cursorX += 20

            if streamType != .idevice {
                pauseButton.frame = NSRect(x: cursorX, y: 0, width: 20, height: pillH)
                cursorX += 22
            } else {
                cursorX += 2
            }

            let labelW = max(44, pillW - cursorX - 4)
            timeLabel.frame = NSRect(x: cursorX, y: 1, width: labelW, height: pillH - 2)
            telemetryButton.frame = NSRect(x: cursorX, y: 0, width: labelW, height: pillH)

            if showCam {
                cameraButton.frame = NSRect(x: pillView.frame.maxX + gap, y: pillY, width: camWidth, height: pillH)
            }
        }
    }
}

// MARK: - StatusBarController Singleton

@MainActor
final class StatusBarController: NSObject {
    static let shared = StatusBarController()

    // Use the camera silhouette without the Dock tile. AppKit supplies the
    // foreground colour for light, dark and highlighted menu bars.
    static let idleIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }

            // Keep these paths in the same 1024-point coordinates as AppIcon.svg.
            let scale = bounds.width / 570
            context.translateBy(x: bounds.midX, y: bounds.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -512, y: -512)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            let body = CGRect(x: 227, y: 335, width: 411, height: 354)
            context.saveGState()
            context.addPath(CGPath(roundedRect: body, cornerWidth: 82, cornerHeight: 82, transform: nil))
            context.clip()
            context.addRect(body)
            context.move(to: CGPoint(x: 357, y: 322))
            context.addLine(to: CGPoint(x: 403, y: 322))
            context.addLine(to: CGPoint(x: 193, y: 637))
            context.addLine(to: CGPoint(x: 147, y: 637))
            context.closePath()
            context.fillPath(using: .evenOdd)
            context.restoreGState()

            context.move(to: CGPoint(x: 675, y: 458))
            context.addQuadCurve(to: CGPoint(x: 692, y: 426), control: CGPoint(x: 675, y: 438))
            context.addLine(to: CGPoint(x: 767, y: 375))
            context.addQuadCurve(to: CGPoint(x: 797, y: 392), control: CGPoint(x: 797, y: 355))
            context.addLine(to: CGPoint(x: 797, y: 632))
            context.addQuadCurve(to: CGPoint(x: 767, y: 649), control: CGPoint(x: 797, y: 669))
            context.addLine(to: CGPoint(x: 692, y: 598))
            context.addQuadCurve(to: CGPoint(x: 675, y: 566), control: CGPoint(x: 675, y: 586))
            context.closePath()
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = SlimRecMeta.appName
        return image
    }()

    private var statusItem: NSStatusItem!
    private var recordingView: StatusBarRecordingView?
    private let mainPopover = NSPopover()
    private let secondaryPopover = NSPopover()
    private var telemetryTimer: Timer?

    private override init() {
        super.init()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        mainPopover.behavior = .transient
        mainPopover.animates = true
        secondaryPopover.behavior = .transient
        secondaryPopover.animates = true
    }

    func setup() {
        updateForCurrentState()
    }

    func closeAllPopovers() {
        if mainPopover.isShown { mainPopover.performClose(nil) }
        if secondaryPopover.isShown { secondaryPopover.performClose(nil) }
    }

    func updateForCurrentState() {
        closeAllPopovers()
        guard let button = statusItem.button else { return }

        // Clear any highlighted state from previous popover interaction (critical on macOS 27!)
        button.isHighlighted = false

        if let activeType = SCContext.streamType {
            // RECORDING MODE
            button.image = nil
            button.title = ""
            button.target = nil
            button.action = nil
            button.subviews.forEach { $0.removeFromSuperview() }

            let isMini = ud.bool(forKey: "miniStatusBar")
            let width = recordingBarWidth(for: activeType, isMini: isMini)

            // CRITICAL macOS 27 FIX: explicitly set statusItem.length so AppKit allocates full hit-test rect!
            statusItem.length = width
            statusItem.isVisible = true

            let barFrame = NSRect(x: 0, y: 0, width: width, height: button.bounds.height > 0 ? button.bounds.height : 22)
            let barView = StatusBarRecordingView(frame: barFrame, streamType: activeType, isMini: isMini)
            barView.autoresizingMask = [.width, .height]

            barView.onStop = { [weak self] in
                self?.closeAllPopovers()
                if SCContext.streamType == .idevice {
                    AVOutputClass.shared.stopRecording()
                } else {
                    SCContext.stopRecording()
                }
            }
            barView.onPauseResume = {
                SCContext.pauseRecording()
            }
            barView.onCamera = { [weak self] anchorView in
                guard let self else { return }
                if activeType == .idevice {
                    if deviceWindow.isVisible { deviceWindow.close() } else { deviceWindow.orderFront(nil) }
                    RecordingTelemetry.shared.isDeviceWindowVisible = deviceWindow.isVisible
                    self.refreshRecordingControls()
                } else {
                    self.toggleSecondaryPopover(
                        relativeTo: anchorView,
                        content: CameraPopoverView(closePopover: { [weak self] in self?.secondaryPopover.performClose(nil) })
                    )
                }
            }
            barView.onTelemetry = { [weak self] anchorView in
                guard let self else { return }
                self.toggleSecondaryPopover(
                    relativeTo: anchorView,
                    content: RecordingTelemetryPopoverView(closePopover: { [weak self] in self?.secondaryPopover.performClose(nil) })
                )
            }
            barView.onRightClick = { [weak self, weak barView] event in
                guard let barView else { return }
                self?.showRecordingContextMenu(from: barView, event: event)
            }

            button.addSubview(barView)
            recordingView = barView
            refreshRecordingControls()
            startTelemetryTimer()
        } else {
            // IDLE MODE
            stopTelemetryTimer()
            recordingView?.removeFromSuperview()
            recordingView = nil
            controlPanel.close()

            guard ud.bool(forKey: "showMenubar") else {
                statusItem.isVisible = false
                return
            }

            button.subviews.forEach { $0.removeFromSuperview() }
            statusItem.length = NSStatusItem.squareLength
            button.image = Self.idleIcon
            button.title = ""
            button.toolTip = SlimRecMeta.appName
            button.target = self
            button.action = #selector(handleIdleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusItem.isVisible = true
        }
    }

    func refreshRecordingControls() {
        let t = RecordingTelemetry.shared
        recordingView?.updateState(
            duration: t.formattedDuration,
            isPaused: t.isPaused,
            isCameraRunning: t.isCameraRunning,
            isFinalizing: t.isFinalizing
        )
    }

    private func recordingBarWidth(for type: StreamType, isMini: Bool) -> CGFloat {
        if isMini { return 66 }
        switch type {
        case .systemaudio: return 104
        case .idevice:     return 118
        default:           return 140
        }
    }

    // MARK: - Idle Menu Bar Click

    @objc private func handleIdleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleMainPopover(sender)
            return
        }
        if event.type == .rightMouseUp {
            showIdleContextMenu(from: sender)
        } else {
            toggleMainPopover(sender)
        }
    }

    private func toggleMainPopover(_ anchor: NSView) {
        if mainPopover.isShown {
            mainPopover.performClose(nil)
            return
        }
        closeAllWindow()
        let contentView = ContentViewNew(onDismissPopover: { [weak self] in
            self?.mainPopover.performClose(nil)
        })
        let hosting = NSHostingController(rootView: contentView)
        mainPopover.contentViewController = hosting
        mainPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        mainPopover.contentViewController?.view.window?.makeKey()
    }

    private func toggleSecondaryPopover<V: View>(relativeTo anchor: NSView, content: V) {
        if secondaryPopover.isShown {
            secondaryPopover.performClose(nil)
            return
        }
        secondaryPopover.contentViewController = NSHostingController(rootView: content)
        secondaryPopover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        secondaryPopover.contentViewController?.view.window?.makeKey()
    }

    // MARK: - Native Right-Click Context Menus

    private func showIdleContextMenu(from view: NSView) {
        let menu = NSMenu()
        menu.addItem(makeMenuItem("Open Main Panel".local, action: #selector(menuOpenMainPanel)))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Record Current Screen".local, action: #selector(menuQuickRecordScreen)))
        menu.addItem(makeMenuItem("Select Area to Record".local, action: #selector(menuQuickRecordArea)))
        menu.addItem(makeMenuItem("Record System Audio".local, action: #selector(menuQuickRecordAudio)))
        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Preferences…".local, action: #selector(menuOpenSettings)))
        menu.addItem(makeMenuItem("Quit SlimRec".local, action: #selector(menuQuit)))
        NSMenu.popUpContextMenu(menu, with: NSApp.currentEvent!, for: view)
    }

    private func showRecordingContextMenu(from view: NSView, event: NSEvent) {
        let menu = NSMenu()
        let isPaused = RecordingTelemetry.shared.isPaused
        if SCContext.streamType != .idevice {
            menu.addItem(makeMenuItem(isPaused ? "Resume Recording".local : "Pause Recording".local, action: #selector(menuTogglePause)))
        }
        menu.addItem(makeMenuItem("Stop Recording".local, action: #selector(menuStopRecording)))
        menu.addItem(.separator())
        if SCContext.streamType != .systemaudio && SCContext.streamType != .idevice {
            let zoomLabel = RecordingTelemetry.shared.isZoomActive ? "Reset Zoom Focus".local : "Smooth Zoom Focus".local
            menu.addItem(makeMenuItem(zoomLabel, action: #selector(menuToggleZoom)))
            menu.addItem(makeMenuItem("Save Current Frame".local, action: #selector(menuSaveFrame)))
            menu.addItem(makeMenuItem("Toggle Screen Magnifier".local, action: #selector(menuToggleMagnifier)))
        }
        menu.addItem(makeMenuItem("Show Floating Controller".local, action: #selector(menuShowFloatingController)))
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func makeMenuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func menuOpenMainPanel() {
        _ = AppDelegate.shared.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
    }

    @objc private func menuQuickRecordScreen() {
        guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
        closeAllWindow()
        SCContext.updateAvailableContent {
            DispatchQueue.main.async {
                AppDelegate.shared.prepRecord(type: "display", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil)
            }
        }
    }

    @objc private func menuQuickRecordArea() {
        guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
        closeAllWindow()
        SCContext.updateAvailableContent {
            DispatchQueue.main.async {
                AppDelegate.shared.showAreaSelector(size: NSSize(width: 600, height: 450))
            }
        }
    }

    @objc private func menuQuickRecordAudio() {
        guard SCContext.stream == nil, SCContext.streamType == nil, !SCContext.isPreparingOrCountingDown else { return }
        closeAllWindow()
        SCContext.updateAvailableContent {
            DispatchQueue.main.async {
                AppDelegate.shared.prepRecord(type: "audio", screens: SCContext.getSCDisplayWithMouse(), windows: nil, applications: nil)
            }
        }
    }

    @objc private func menuOpenSettings() { AppDelegate.shared.openSettingPanel() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func menuTogglePause() { SCContext.pauseRecording() }
    @objc private func menuStopRecording() {
        if SCContext.streamType == .idevice {
            AVOutputClass.shared.stopRecording()
        } else {
            SCContext.stopRecording()
        }
    }
    @objc private func menuToggleZoom() { SCContext.toggleZoom() }
    @objc private func menuSaveFrame() { SCContext.requestSnapshot() }
    @objc private func menuToggleMagnifier() { SCContext.isMagnifierEnabled.toggle() }
    @objc private func menuShowFloatingController() { showFloatingControlPanel() }

    // MARK: - Telemetry Timer & Fullscreen Floating Panel Fallback

    private func startTelemetryTimer() {
        stopTelemetryTimer()
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickTelemetry()
            }
        }
        if let timer = telemetryTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func stopTelemetryTimer() {
        telemetryTimer?.invalidate()
        telemetryTimer = nil
    }

    private func tickTelemetry() {
        guard SCContext.streamType != nil else {
            stopTelemetryTimer()
            return
        }

        let path = SCContext.writerQueue.sync { SCContext.filePath }
        let bytes = SCContext.getRecordingFileSizeBytes(path: path)
        let now = CACurrentMediaTime()

        let (elapsed, fps, dropped, mbps): (TimeInterval, Double, Int, Double) = SCContext.writerQueue.sync {
            SCContext.recentFrameTimestamps.removeAll { now - $0 > 1.0 }
            let currentFPS = Double(SCContext.recentFrameTimestamps.count)
            let droppedCount = SCContext.droppedFrameCount
            var rateMbps = 0.0
            if SCContext.lastMeasuredTime > 0 && now > SCContext.lastMeasuredTime && bytes >= SCContext.lastMeasuredBytes {
                let deltaBytes = Double(bytes - SCContext.lastMeasuredBytes)
                let deltaT = now - SCContext.lastMeasuredTime
                rateMbps = (deltaBytes * 8.0) / deltaT / 1_000_000.0
            }
            SCContext.lastMeasuredBytes = bytes
            SCContext.lastMeasuredTime = now
            return (SCContext.currentActiveDuration(), currentFPS, droppedCount, rateMbps)
        }

        let telemetry = RecordingTelemetry.shared
        telemetry.updateDuration(elapsed)
        telemetry.updateFileSize(bytes)
        telemetry.currentFPS = fps
        telemetry.droppedFrames = dropped
        telemetry.currentBitrateMbps = mbps
        refreshRecordingControls()

        // Use the same capacity threshold at startup and during capture.
        if !path.isEmpty {
            let dir = (path as NSString).deletingLastPathComponent
            if RecordingPolicy.lowSpace(SCContext.availableDiskBytes(at: dir)) {
                if SCContext.streamType == .idevice {
                    AVOutputClass.shared.stopRecording()
                } else {
                    SCContext.stopRecording(
                        stopReasonNotice: "Disk space fell below 120 MiB. Recording stopped early.".local
                    )
                }
                return
            }
        }

        // Auto-stop timer check
        if RecordingPolicy.shouldStop(elapsed: elapsed, minutes: SCContext.autoStop) {
            if SCContext.streamType == .idevice {
                AVOutputClass.shared.stopRecording()
            } else {
                SCContext.stopRecording()
            }
            return
        }

        // A stop request takes priority over starting an empty segment.
        SCContext.checkAndRolloverSegmentIfNeeded()

        // If menu bar is hidden (e.g. fullscreen app), auto-show floating controller
        if let isVisible = statusItem.button?.window?.occlusionState.contains(.visible) {
            if isVisible && controlPanel.isVisible && !controlPanel.isKeyWindow {
                // Keep manual floating controller if user explicitly opened it; only auto-hide if needed
            } else if !isVisible && !controlPanel.isVisible {
                showFloatingControlPanel()
            }
        }
    }

    func showFloatingControlPanel() {
        guard let screen = SCContext.getScreenWithMouse() else { return }
        let width = FloatingRecordingControllerView.panelSize.width
        let height = FloatingRecordingControllerView.panelSize.height
        let x = (screen.frame.width - width) / 2 + screen.frame.minX
        let y = screen.visibleFrame.maxY - height - 10
        controlPanel.contentView = NSHostingView(rootView: FloatingRecordingControllerView())
        controlPanel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        controlPanel.orderFrontRegardless()
    }
}

// MARK: - Live Telemetry Popover View

struct RecordingTelemetryPopoverView: View {
    var closePopover: () -> Void
    @ObservedObject private var telemetry = RecordingTelemetry.shared
    @ObservedObject private var audioMonitor = AudioMonitorState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(telemetry.isPaused ? Color.orange : Color.red)
                    .frame(width: 8, height: 8)
                Text(telemetry.isPaused ? "Paused".local : "Recording Live".local)
                    .font(.headline)
                Spacer()
                Text(telemetry.formattedDuration)
                    .font(.system(.body, design: .monospaced).bold())
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("Live FPS".local).foregroundStyle(.secondary)
                    Text(String(format: "%.0f fps", telemetry.currentFPS))
                        .font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("File Size".local).foregroundStyle(.secondary)
                    Text(telemetry.formattedFileSize)
                        .font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("Write Speed".local).foregroundStyle(.secondary)
                    Text(String(format: "%.1f Mbps", telemetry.currentBitrateMbps))
                        .font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("Dropped Frames".local).foregroundStyle(.secondary)
                    Text("\(telemetry.droppedFrames)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(telemetry.droppedFrames > 0 ? .orange : .green)
                }
                if ud.bool(forKey: "recordMic") {
                    GridRow {
                        Text("Mic Level".local).foregroundStyle(.secondary)
                        if audioMonitor.isClamshellBuiltInMuted {
                            Text("Lid Closed".local)
                                .font(.caption2.bold())
                                .foregroundStyle(.orange)
                        } else if audioMonitor.isMicBlockedByTCC {
                            Button("Authorize".local) {
                                AudioCaptureEngine.shared.openMicrophoneSettings()
                            }
                            .controlSize(.mini)
                            .tint(.orange)
                        } else {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.12))
                                    Capsule()
                                        .fill(Color.green)
                                        .frame(width: max(4, geo.size.width * CGFloat(audioMonitor.micLevel)))
                                }
                            }
                            .frame(width: 80, height: 8)
                        }
                    }
                }
            }
            .font(.subheadline)

            Divider()

            HStack(spacing: 8) {
                if SCContext.streamType != .idevice {
                    Button {
                        SCContext.pauseRecording()
                    } label: {
                        Label(telemetry.isPaused ? "Resume".local : "Pause".local,
                              systemImage: telemetry.isPaused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button(role: .destructive) {
                    closePopover()
                    if SCContext.streamType == .idevice {
                        AVOutputClass.shared.stopRecording()
                    } else {
                        SCContext.stopRecording()
                    }
                } label: {
                    Label("Stop".local, systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }

            if SCContext.streamType != .systemaudio && SCContext.streamType != .idevice {
                HStack(spacing: 8) {
                    Button {
                        SCContext.toggleZoom()
                    } label: {
                        Label(telemetry.isZoomActive ? "Zoomed".local : "Zoom".local, systemImage: "plus.magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .slimGlassButton(prominent: telemetry.isZoomActive)

                    Button {
                        SCContext.requestSnapshot()
                        closePopover()
                    } label: {
                        Label("Snapshot".local, systemImage: "camera")
                            .frame(maxWidth: .infinity)
                    }
                    .slimGlassButton()
                }
            }

            if telemetry.currentSegmentIndex > 1 {
                Text(String(format: "Auto-Split Segment: Part %d".local, telemetry.currentSegmentIndex))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 248)
    }
}

// MARK: - Floating Non-Activating Recording Controller (Fullscreen Fallback)

struct FloatingRecordingControllerView: View {
    // Reserve space for HH:MM:SS, three-digit FPS, file size and the zoom button.
    nonisolated static let panelSize = NSSize(width: 340, height: 36)
    @ObservedObject private var telemetry = RecordingTelemetry.shared

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if SCContext.streamType == .idevice {
                    AVOutputClass.shared.stopRecording()
                } else {
                    SCContext.stopRecording()
                }
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help("Stop Recording".local)

            if SCContext.streamType != .idevice {
                Button {
                    SCContext.pauseRecording()
                } label: {
                    Image(systemName: telemetry.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help("Pause / Resume".local)
            }

            Text(telemetry.formattedDuration)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)

            Divider()
                .frame(height: 14)
                .background(.white.opacity(0.3))

            Text("\(Int(telemetry.currentFPS))fps")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))

            Text(telemetry.formattedFileSize)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))

            if telemetry.isZoomActive {
                Button {
                    SCContext.setZoomActive(false)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
                .help("Reset Zoom Focus".local)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .slimGlass(
            in: Capsule(),
            tint: telemetry.isPaused ? Color.orange.opacity(0.65) : Color.slimAccent.opacity(0.65),
            interactive: true
        )
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }
}
