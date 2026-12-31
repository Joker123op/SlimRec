//
//  KeystrokeAndRipple.swift
//  PrismRec
//
//  Feature 1: Liquid Glass Keystroke Overlay (Shortcuts-Only default + All-Keys mode)
//  Feature 3: CoreAnimation GPU Cursor Click Ripple (Zero-allocation per mouse event)
//

import AppKit
import QuartzCore
import SwiftUI

// MARK: - Feature 1: Keystroke Overlay Controller

@MainActor
final class KeystrokeOverlayState: ObservableObject {
    @Published var tokens: [String] = []
    @Published var isVisible: Bool = false
    @Published var triggerID: UUID = UUID()
}

@MainActor
final class KeystrokeOverlayController {
    static let shared = KeystrokeOverlayController()

    private let state = KeystrokeOverlayState()
    private var panel: NSPanel?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var hideWorkItem: DispatchWorkItem?

    private init() {}

    func start() {
        stop()
        setupPanelIfNeeded()

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyEvent(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyEvent(event)
            }
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        hideWorkItem?.cancel()
        hideWorkItem = nil
        state.isVisible = false
        panel?.orderOut(nil)
    }

    private func setupPanelIfNeeded() {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 68),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.title = "Keystroke Overlay".local
            p.level = .screenSaver
            p.isOpaque = false
            p.hasShadow = false
            p.backgroundColor = .clear
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: KeystrokeOverlayView(state: state))
            panel = p
        }
        repositionPanel()
    }

    private func repositionPanel() {
        guard let panel, let screen = SCContext.screen?.nsScreen ?? SCContext.getScreenWithMouse() ?? NSScreen.main else { return }
        let pos = KeystrokePosition(rawValue: ud.string(forKey: "keystrokePosition") ?? KeystrokePosition.bottomCenter.rawValue) ?? .bottomCenter
        let w: CGFloat = 420
        let h: CGFloat = 68
        let margin: CGFloat = 44
        let origin: NSPoint
        switch pos {
        case .bottomCenter:
            origin = NSPoint(x: screen.frame.midX - w / 2, y: screen.visibleFrame.minY + margin)
        case .bottomLeft:
            origin = NSPoint(x: screen.visibleFrame.minX + margin, y: screen.visibleFrame.minY + margin)
        case .bottomRight:
            origin = NSPoint(x: screen.visibleFrame.maxX - w - margin, y: screen.visibleFrame.minY + margin)
        case .topCenter:
            origin = NSPoint(x: screen.frame.midX - w / 2, y: screen.visibleFrame.maxY - h - margin)
        }
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: w, height: h)), display: true)
    }

    private func handleKeyEvent(_ event: NSEvent) {
        guard SCContext.stream != nil, !SCContext.isPaused else { return }
        let mode = KeystrokeDisplayMode(rawValue: ud.string(forKey: "keystrokeMode") ?? KeystrokeDisplayMode.shortcutsOnly.rawValue) ?? .shortcutsOnly

        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let hasPrimaryModifier = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)
        let specialKeys: Set<UInt16> = [36, 48, 51, 53, 96, 97, 98, 99, 100, 101, 103, 109, 111, 118, 120, 122, 123, 124, 125, 126]

        if mode == .shortcutsOnly {
            guard hasPrimaryModifier || specialKeys.contains(event.keyCode) else { return }
        }

        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option)  { parts.append("⌥") }
        if flags.contains(.shift)   { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }

        let keyLabel = formatKey(event)
        if !keyLabel.isEmpty { parts.append(keyLabel) }
        guard !parts.isEmpty else { return }

        repositionPanel()
        state.tokens = parts
        state.triggerID = UUID()
        state.isVisible = true
        panel?.orderFrontRegardless()

        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.state.isVisible = false
                }
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func formatKey(_ event: NSEvent) -> String {
        switch event.keyCode {
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 53: return "Esc"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            let mapped = StoredShortcut.keyCodeToString(UInt32(event.keyCode))
            if !mapped.hasPrefix("Key") { return mapped }
            return (event.charactersIgnoringModifiers ?? "").uppercased()
        }
    }
}

struct KeystrokeOverlayView: View {
    @ObservedObject var state: KeystrokeOverlayState

    var body: some View {
        HStack(spacing: 6) {
            if state.isVisible && !state.tokens.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(state.tokens.enumerated()), id: \.offset) { _, token in
                        Text(token)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.1))
                            )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .prismGlass(in: Capsule())
                .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                .id(state.triggerID)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: state.triggerID)
        .animation(.easeOut(duration: 0.2), value: state.isVisible)
    }
}

// MARK: - Feature 3: GPU CoreAnimation Cursor Ripple & Halo

final class CursorRippleView: NSView {
    private let haloLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        haloLayer.path = CGPath(ellipseIn: NSRect(x: 24, y: 24, width: 32, height: 32), transform: nil)
        haloLayer.fillColor = NSColor.systemYellow.withAlphaComponent(0.16).cgColor
        haloLayer.strokeColor = NSColor.systemYellow.withAlphaComponent(0.55).cgColor
        haloLayer.lineWidth = 2.0
        layer?.addSublayer(haloLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func spawnRipple(color: NSColor) {
        let ripple = CAShapeLayer()
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let startRect = CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20)
        ripple.frame = bounds
        ripple.path = CGPath(ellipseIn: startRect, transform: nil)
        ripple.fillColor = color.withAlphaComponent(0.22).cgColor
        ripple.strokeColor = color.withAlphaComponent(0.9).cgColor
        ripple.lineWidth = 3.0
        ripple.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        ripple.position = center
        layer?.addSublayer(ripple)

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.6
        scale.toValue = 2.8

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 1.0
        opacity.toValue = 0.0

        let group = CAAnimationGroup()
        group.animations = [scale, opacity]
        group.duration = 0.42
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setCompletionBlock { ripple.removeFromSuperlayer() }
        ripple.add(group, forKey: "clickRipple")
        CATransaction.commit()
    }
}
