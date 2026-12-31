//
//  Utilities.swift
//  PrismRec
//
//  Shared GPU CIContext, O(1) RingBuffer, SleepPreventer, WindowAccessor, Alerts & Notifications
//

import AppKit
import CoreImage
import IOKit.pwr_mgt
import Metal
import ScreenCaptureKit
import SwiftUI
import UserNotifications

let fd = FileManager.default
let ud = UserDefaults.standard

// MARK: - Shared Metal-Backed CIContext (Zero per-frame allocation)

enum SharedCIContext {
    static let shared: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [
                .cacheIntermediates: false,
                .useSoftwareRenderer: false
            ])
        }
        return CIContext(options: [.cacheIntermediates: false])
    }()
}

// MARK: - O(1) Ring Buffer

struct FixedRingBuffer<T> {
    private var storage: [T?]
    private var head: Int = 0
    private var count: Int = 0
    let capacity: Int

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.storage = Array(repeating: nil, count: self.capacity)
    }

    mutating func append(_ element: T) {
        let index = (head + count) % capacity
        storage[index] = element
        if count == capacity {
            head = (head + 1) % capacity
        } else {
            count += 1
        }
    }

    mutating func removeAll() {
        storage = Array(repeating: nil, count: capacity)
        head = 0
        count = 0
    }

    func contains(where predicate: (T) -> Bool) -> Bool {
        for i in 0..<count {
            if let item = storage[(head + i) % capacity], predicate(item) {
                return true
            }
        }
        return false
    }
}

// MARK: - Sleep Preventer (Safe Assertion Lifecycle)

final class SleepPreventer {
    static let shared = SleepPreventer()
    private var assertionID: IOPMAssertionID = 0
    private var isActive = false
    private let lock = NSLock()

    func preventSleep(reason: String) {
        lock.lock()
        defer { lock.unlock() }
        guard !isActive else { return }
        let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
        let result = IOPMAssertionCreateWithName(
            type,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &assertionID
        )
        if result == kIOReturnSuccess {
            isActive = true
        } else {
            print("[SleepPreventer] Failed to prevent sleep: \(result)")
        }
    }

    func allowSleep() {
        lock.lock()
        defer { lock.unlock() }
        guard isActive else { return }
        let result = IOPMAssertionRelease(assertionID)
        if result == kIOReturnSuccess {
            isActive = false
            assertionID = 0
        } else {
            print("[SleepPreventer] Failed to release sleep assertion: \(result)")
        }
    }
}

// MARK: - Window Accessor

struct WindowAccessor: NSViewRepresentable {
    var onWindowOpen: ((NSWindow?) -> Void)?
    var onWindowActive: ((NSWindow?) -> Void)?
    var onWindowDeactivate: ((NSWindow?) -> Void)?
    var onWindowClose: (() -> Void)?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.delegate = context.coordinator
                context.coordinator.window = window
                self.onWindowOpen?(window)
            } else {
                self.onWindowOpen?(nil)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onWindowOpen: onWindowOpen,
            onWindowActive: onWindowActive,
            onWindowDeactivate: onWindowDeactivate,
            onWindowClose: onWindowClose
        )
    }

    final class Coordinator: NSObject, NSWindowDelegate {
        weak var window: NSWindow?
        var onWindowOpen: ((NSWindow?) -> Void)?
        var onWindowActive: ((NSWindow?) -> Void)?
        var onWindowDeactivate: ((NSWindow?) -> Void)?
        var onWindowClose: (() -> Void)?

        init(
            onWindowOpen: ((NSWindow?) -> Void)? = nil,
            onWindowActive: ((NSWindow?) -> Void)? = nil,
            onWindowDeactivate: ((NSWindow?) -> Void)? = nil,
            onWindowClose: (() -> Void)? = nil
        ) {
            self.onWindowOpen = onWindowOpen
            self.onWindowActive = onWindowActive
            self.onWindowDeactivate = onWindowDeactivate
            self.onWindowClose = onWindowClose
        }

        func windowWillClose(_ notification: Notification) { onWindowClose?() }
        func windowDidBecomeKey(_ notification: Notification) { onWindowActive?(window) }
        func windowDidResignKey(_ notification: Notification) { onWindowDeactivate?(window) }
    }
}

// MARK: - Alerts & Notifications

func createAlert(
    level: NSAlert.Style = .warning,
    title: String,
    message: String,
    button1: String,
    button2: String = "",
    width: Int? = nil
) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = title.local
    alert.informativeText = message.local
    alert.addButton(withTitle: button1.local)
    if !button2.isEmpty { alert.addButton(withTitle: button2.local) }
    alert.alertStyle = level
    if let width {
        alert.accessoryView = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 0))
    }
    return alert
}

@MainActor
func showAlertOnMain(
    level: NSAlert.Style = .warning,
    title: String,
    message: String,
    button1: String,
    button2: String = ""
) -> NSApplication.ModalResponse {
    createAlert(level: level, title: title, message: message, button1: button1, button2: button2).runModal()
}

func showNotification(title: String, body: String, id: String = "prismrec.\(UUID().uuidString)") {
    guard Bundle.main.bundleURL.pathExtension == "app" else {
        print("[Notification] \(title): \(body)")
        return
    }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.5, repeats: false)
    let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    UNUserNotificationCenter.current().add(request) { error in
        if let error {
            print("[Notification] Failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Extensions

extension Bundle {
    var appName: String {
        (object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "PrismRec"
    }
    var appVersion: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? PrismRecMeta.version
    }
    var fileName: String { bundleURL.lastPathComponent }
}

extension String {
    var local: String { NSLocalizedString(self, comment: "") }
    var deletingPathExtension: String { (self as NSString).deletingPathExtension }
    var pathExtension: String { (self as NSString).pathExtension }
    var lastPathComponent: String { (self as NSString).lastPathComponent }
    var url: URL { URL(fileURLWithPath: self) }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
    var isMainScreen: Bool {
        guard let id = displayID else { return false }
        return CGDisplayIsMain(id) == 1
    }
}

extension SCDisplay {
    var nsScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.displayID == self.displayID })
    }
}

extension NSImage {
    func cropped(to rect: CGRect) -> NSImage {
        let clamped = rect.intersection(CGRect(origin: .zero, size: size))
        guard !clamped.isEmpty else { return self }
        let result = NSImage(size: clamped.size)
        result.lockFocus()
        draw(in: CGRect(origin: .zero, size: clamped.size), from: clamped, operation: .copy, fraction: 1.0)
        result.unlockFocus()
        return result
    }
}

extension UserDefaults {
    func setColor(_ color: Color?, forKey key: String) {
        guard let color else {
            removeObject(forKey: key)
            return
        }
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: NSColor(color), requiringSecureCoding: false) {
            set(data, forKey: key)
        }
    }

    func color(forKey key: String) -> Color? {
        guard let data = data(forKey: key),
              let nsColor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) else {
            return nil
        }
        return Color(nsColor)
    }

    func cgColor(forKey key: String) -> CGColor? {
        guard let data = data(forKey: key),
              let nsColor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) else {
            return nil
        }
        return nsColor.cgColor
    }
}

extension Color {
    static let prismPurple = Color(red: 0.45, green: 0.30, blue: 0.88)
    static let prismGreen = Color(red: 0.16, green: 0.72, blue: 0.45)
    static let prismBlue = Color(red: 0.15, green: 0.52, blue: 0.96)
    static let prismRed = Color(red: 0.92, green: 0.24, blue: 0.28)
    static let prismRedDark = Color(red: 0.72, green: 0.16, blue: 0.20)
}
