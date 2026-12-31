//
//  GlobalHotkeys.swift
//  PrismRec
//
//  Zero-dependency Carbon global hotkey manager + SwiftUI recorder compatible with macOS 14–27
//

import AppKit
import Carbon
import SwiftUI

enum HotkeyAction: String, CaseIterable, Identifiable {
    case showPanel = "hk_showPanel"
    case stop = "hk_stop"
    case pauseResume = "hk_pauseResume"
    case startWithScreen = "hk_startWithScreen"
    case startWithArea = "hk_startWithArea"
    case startWithWindow = "hk_startWithWindow"
    case startWithAudio = "hk_startWithAudio"
    case saveFrame = "hk_saveFrame"
    case screenMagnifier = "hk_screenMagnifier"
    case zoomFocus = "hk_zoomFocus"
    case toggleCameraPiP = "hk_toggleCameraPiP"

    var id: String { rawValue }

    var numericID: UInt32 {
        UInt32(Self.allCases.firstIndex(of: self) ?? 0) + 1
    }

    var title: String {
        switch self {
        case .showPanel:       return "Open Main Panel".local
        case .stop:            return "Stop Recording".local
        case .pauseResume:     return "Pause / Resume".local
        case .startWithScreen: return "Record Current Screen".local
        case .startWithArea:   return "Select Area to Record".local
        case .startWithWindow: return "Record Topmost Window".local
        case .startWithAudio:  return "Record System Audio".local
        case .saveFrame:       return "Save Current Frame".local
        case .screenMagnifier: return "Toggle Screen Magnifier".local
        case .zoomFocus:       return "Smooth Zoom Focus".local
        case .toggleCameraPiP: return "Toggle Camera PiP".local
        }
    }
}

struct StoredShortcut: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    var displayString: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += Self.keyCodeToString(keyCode)
        return parts
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option)  { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift)   { mods |= UInt32(shiftKey) }
        return mods
    }

    static func keyCodeToString(_ keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
            45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋",
            96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
            109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
            123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        return map[keyCode] ?? "Key\(keyCode)"
    }
}

final class GlobalHotkeyManager: ObservableObject {
    static let shared = GlobalHotkeyManager()

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotkeyAction: EventHotKeyRef] = [:]
    private var keyDownHandlers: [HotkeyAction: @MainActor () -> Void] = [:]
    private var keyUpHandlers: [HotkeyAction: @MainActor () -> Void] = [:]
    private let signature: OSType = 0x5052534D // 'PRSM'

    @Published var shortcuts: [HotkeyAction: StoredShortcut] = [:]

    private init() {
        installEventHandler()
        loadAll()
    }

    private func installEventHandler() {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if err == noErr {
                    let kind = GetEventKind(event)
                    if kind == UInt32(kEventHotKeyPressed) {
                        GlobalHotkeyManager.shared.handleHotKeyDown(hotKeyID.id)
                    } else if kind == UInt32(kEventHotKeyReleased) {
                        GlobalHotkeyManager.shared.handleHotKeyUp(hotKeyID.id)
                    }
                }
                return noErr
            },
            eventTypes.count,
            &eventTypes,
            nil,
            &eventHandlerRef
        )
        if status != noErr {
            print("[GlobalHotkeyManager] Failed to install event handler: \(status)")
        }
    }

    func onKeyDown(for action: HotkeyAction, handler: @escaping @MainActor () -> Void) {
        keyDownHandlers[action] = handler
    }

    func onKeyUp(for action: HotkeyAction, handler: @escaping @MainActor () -> Void) {
        keyUpHandlers[action] = handler
    }

    @discardableResult
    func setShortcut(_ shortcut: StoredShortcut?, for action: HotkeyAction) -> Bool {
        // Check for duplicate binding within PrismRec itself
        if let shortcut,
           let conflictAction = shortcuts.first(where: { $0.key != action && $0.value == shortcut })?.key {
            _ = createAlert(
                title: "Shortcut Conflict",
                message: String(format: "This shortcut is already assigned to \"%@\". Please pick a different key combination.".local, conflictAction.title),
                button1: "OK"
            ).runModal()
            return false
        }

        let previous = shortcuts[action]
        unregister(action)
        if let shortcut {
            if register(action, shortcut: shortcut) {
                shortcuts[action] = shortcut
                if let data = try? JSONEncoder().encode(shortcut) {
                    ud.set(data, forKey: action.rawValue)
                }
                return true
            } else {
                // Restore previous working shortcut if macOS rejected registration (e.g. reserved system shortcut)
                if let previous {
                    _ = register(action, shortcut: previous)
                    shortcuts[action] = previous
                }
                _ = createAlert(
                    title: "Shortcut Occupied",
                    message: "This key combination is reserved by macOS or another running app (e.g. Screenshot or Spotlight). Please try another shortcut.",
                    button1: "OK"
                ).runModal()
                return false
            }
        } else {
            shortcuts.removeValue(forKey: action)
            ud.removeObject(forKey: action.rawValue)
            return true
        }
    }

    private func loadAll() {
        for action in HotkeyAction.allCases {
            if let data = ud.data(forKey: action.rawValue),
               let shortcut = try? JSONDecoder().decode(StoredShortcut.self, from: data) {
                if register(action, shortcut: shortcut) {
                    shortcuts[action] = shortcut
                }
            }
        }
    }

    @discardableResult
    private func register(_ action: HotkeyAction, shortcut: StoredShortcut) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: action.numericID)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[action] = ref
            return true
        }
        return false
    }

    private func unregister(_ action: HotkeyAction) {
        if let ref = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }
    }

    private func handleHotKeyDown(_ id: UInt32) {
        guard let action = HotkeyAction.allCases.first(where: { $0.numericID == id }) else { return }
        DispatchQueue.main.async {
            self.keyDownHandlers[action]?()
        }
    }

    private func handleHotKeyUp(_ id: UInt32) {
        guard let action = HotkeyAction.allCases.first(where: { $0.numericID == id }) else { return }
        DispatchQueue.main.async {
            self.keyUpHandlers[action]?()
        }
    }
}

struct HotkeyRecorderButton: View {
    let action: HotkeyAction
    @ObservedObject private var manager = GlobalHotkeyManager.shared
    @State private var isRecording = false
    @State private var localMonitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopListening()
                } else {
                    startListening()
                }
            } label: {
                Text(buttonLabel)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(isRecording ? .white : .primary)
                    .frame(minWidth: 110)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isRecording ? Color.accentColor : Color.primary.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isRecording ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            if manager.shortcuts[action] != nil {
                Button {
                    manager.setShortcut(nil, for: action)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Shortcut".local)
            }
        }
        .onDisappear { stopListening() }
    }

    private var buttonLabel: String {
        if isRecording { return "Press keys…".local }
        return manager.shortcuts[action]?.displayString ?? "Record Shortcut".local
    }

    private func startListening() {
        isRecording = true
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels
                stopListening()
                return nil
            }
            let mods = StoredShortcut.carbonModifiers(from: event.modifierFlags)
            guard mods != 0 else { return nil } // Require at least one modifier
            let shortcut = StoredShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            manager.setShortcut(shortcut, for: action)
            stopListening()
            return nil
        }
    }

    private func stopListening() {
        isRecording = false
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }
}
