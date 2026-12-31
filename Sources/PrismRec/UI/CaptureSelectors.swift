//
//  CaptureSelectors.swift
//  PrismRec
//
//  High-speed Screen, Window, App, and Area selectors using macOS 14+ SCScreenshotManager
//  with parallel TaskGroup thumbnail capture (replaces slow multi-SCStream spawning!)
//

import Quartz
import ScreenCaptureKit
import SwiftUI

// MARK: - Fool-Proof Empty / Missing Permission Guide View

private struct SelectorEmptyGuideView: View {
    let isPermissionMissing: Bool
    let emptyMessage: String
    let onRefresh: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: isPermissionMissing ? "lock.shield" : "macwindow.badge.plus")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)

            Text(isPermissionMissing ? "Screen Recording Permission Required".local : emptyMessage)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            HStack(spacing: 10) {
                if isPermissionMissing {
                    Button("Open System Settings".local) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .prismGlassButton(prominent: true)
                }
                Button("Refresh".local) {
                    onRefresh()
                }
                .prismGlassButton()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

// MARK: - Screen Selector

struct ScreenSelector: View {
    @StateObject private var viewModel = ScreenSelectorViewModel()
    @State private var selected: SCDisplay?
    @State private var isTimerPopover = false
    @State private var autoStop = 0

    var body: some View {
        VStack(spacing: 14) {
            Text("Please select the screen to record".local)
                .font(.headline)
                .padding(.top, 10)

            ScrollView {
                if !viewModel.isLoading && viewModel.screenThumbnails.isEmpty {
                    SelectorEmptyGuideView(
                        isPermissionMissing: viewModel.permissionDenied,
                        emptyMessage: "No displays detected. Click Refresh to scan again.".local,
                        onRefresh: { viewModel.refresh() }
                    )
                } else {
                let columns = viewModel.screenThumbnails.count <= 1
                    ? [GridItem(.flexible())]
                    : [GridItem(.adaptive(minimum: 340), spacing: 20)]
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(viewModel.screenThumbnails) { item in
                        Button {
                            selected = item.screen
                        } label: {
                            VStack(spacing: 8) {
                                ZStack(alignment: .bottomTrailing) {
                                    Image(nsImage: item.image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(maxHeight: viewModel.screenThumbnails.count == 1 ? 348 : 190)
                                        .cornerRadius(8)
                                        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)

                                    if selected?.displayID == item.screen.displayID {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 28))
                                            .foregroundStyle(.white, .green)
                                            .padding(10)
                                    }
                                }
                                let name = item.screen.nsScreen?.localizedName ?? "Display \(item.screen.displayID)"
                                Text("\(name) (\(item.screen.width)×\(item.screen.height))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected?.displayID == item.screen.displayID ? Color.accentColor.opacity(0.16) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selected?.displayID == item.screen.displayID ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
                }
            }
            .frame(height: 410)

            Divider()

            HStack(spacing: 12) {
                Button {
                    viewModel.refresh()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 32)).foregroundStyle(.blue)
                        Text("Refresh".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
                OptionsView()
                Spacer()

                AutoStopTimerButton(autoStop: $autoStop, isPresented: $isTimerPopover)

                Button {
                    startRecording()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "record.circle.fill").font(.system(size: 34)).foregroundStyle(.red)
                        Text("Start".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(selected == nil)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(width: 820, height: 570)
        .onChange(of: viewModel.screenThumbnails.count) { _, _ in
            if selected == nil, let first = viewModel.screenThumbnails.first?.screen {
                selected = first
            }
        }
    }

    private func startRecording() {
        closeAllWindow()
        guard let screen = selected else { return }
        AppDelegate.shared.createCountdownPanel(screen: screen) {
            SCContext.autoStop = autoStop
            AppDelegate.shared.prepRecord(type: "display", screens: screen, windows: nil, applications: nil)
        }
    }
}

struct ScreenThumbnail: Identifiable {
    let id: CGDirectDisplayID
    let image: NSImage
    let screen: SCDisplay
}

@MainActor
final class ScreenSelectorViewModel: ObservableObject {
    @Published var screenThumbnails: [ScreenThumbnail] = []
    @Published var isLoading: Bool = true
    @Published var permissionDenied: Bool = false

    init() { refresh() }

    func refresh() {
        isLoading = true
        Task {
            guard let content = await SCContext.fetchAvailableContent() else {
                permissionDenied = true
                isLoading = false
                return
            }
            permissionDenied = false
            let selfApp = content.applications.first(where: { $0.bundleIdentifier == Bundle.main.bundleIdentifier })
            let displays = content.displays

            let results = await withTaskGroup(of: ScreenThumbnail?.self) { group -> [ScreenThumbnail] in
                for display in displays {
                    group.addTask {
                        let filter = SCContentFilter(
                            display: display,
                            excludingApplications: selfApp.map { [$0] } ?? [],
                            exceptingWindows: []
                        )
                        let conf = SCStreamConfiguration()
                        conf.width = min(1280, max(320, display.width))
                        conf.height = min(720, max(180, display.height))
                        conf.showsCursor = false
                        let image: NSImage
                        if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: conf) {
                            image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                        } else {
                            image = SCContext.getWallpaper(display) ?? (NSImage(systemSymbolName: "display", accessibilityDescription: nil) ?? NSImage())
                        }
                        return ScreenThumbnail(id: display.displayID, image: image, screen: display)
                    }
                }
                var items: [ScreenThumbnail] = []
                for await item in group {
                    if let item { items.append(item) }
                }
                return items.sorted { $0.id < $1.id }
            }
            screenThumbnails = results
            isLoading = false
        }
    }
}

// MARK: - Window Selector

struct WinSelector: View {
    @StateObject private var viewModel = WindowSelectorViewModel()
    @State private var selected: [SCWindow] = []
    @State private var selectedDisplay: SCDisplay?
    @State private var isTimerPopover = false
    @State private var isFilterPopover = false
    @State private var showNoTitle = false
    @State private var skipThumbnails = false
    @State private var autoStop = 0

    var body: some View {
        VStack(spacing: 12) {
            Text("Please select the window(s) to record".local)
                .font(.headline)
                .padding(.top, 10)

            ScrollView {
                if !viewModel.isLoading && viewModel.windowThumbnails.isEmpty {
                    SelectorEmptyGuideView(
                        isPermissionMissing: viewModel.permissionDenied,
                        emptyMessage: "No visible on-screen windows found (minimized windows cannot be captured; restore the target window and click Refresh).".local,
                        onRefresh: { viewModel.refresh(includeUntitled: showNoTitle, captureThumbnails: !skipThumbnails) }
                    )
                } else {
                let columns = [GridItem(.adaptive(minimum: 175), spacing: 14)]
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(viewModel.windowThumbnails) { item in
                        let isSel = selected.contains(where: { $0.windowID == item.window.windowID })
                        Button {
                            if isSel {
                                selected.removeAll { $0.windowID == item.window.windowID }
                            } else {
                                selected.append(item.window)
                                selectedDisplay = item.display
                            }
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .bottomTrailing) {
                                    Image(nsImage: item.image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 165, height: 96)
                                        .cornerRadius(6)
                                        .shadow(color: .black.opacity(0.2), radius: 3)

                                    if let app = item.window.owningApplication {
                                        Image(nsImage: SCContext.getAppIcon(app))
                                            .resizable()
                                            .frame(width: 28, height: 28)
                                            .padding(4)
                                    }

                                    if isSel {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 22))
                                            .foregroundStyle(.white, .green)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                            .padding(4)
                                    }
                                }
                                Text(item.window.title?.isEmpty == false ? item.window.title! : (item.window.owningApplication?.applicationName ?? "Window"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 165)
                            }
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isSel ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.03))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                }
            }
            .frame(height: 410)

            Divider()

            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    Button {
                        selected.removeAll()
                        viewModel.refresh(includeUntitled: showNoTitle, captureThumbnails: !skipThumbnails)
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 32)).foregroundStyle(.blue)
                            Text("Refresh".local).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        isFilterPopover = true
                    } label: {
                        Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $isFilterPopover, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Show Windows with No Title".local, isOn: $showNoTitle)
                            Toggle("Don't Create Thumbnails".local, isOn: $skipThumbnails)
                        }
                        .padding(12)
                        .onChange(of: showNoTitle) { _, _ in
                            viewModel.refresh(includeUntitled: showNoTitle, captureThumbnails: !skipThumbnails)
                        }
                        .onChange(of: skipThumbnails) { _, _ in
                            viewModel.refresh(includeUntitled: showNoTitle, captureThumbnails: !skipThumbnails)
                        }
                    }
                }

                Spacer()
                OptionsView()
                Spacer()

                AutoStopTimerButton(autoStop: $autoStop, isPresented: $isTimerPopover)

                Button {
                    startRecording()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "record.circle.fill").font(.system(size: 34)).foregroundStyle(.red)
                        Text("Start".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(width: 820, height: 570)
    }

    private func startRecording() {
        closeAllWindow()
        guard let display = selectedDisplay ?? SCContext.getSCDisplayWithMouse() else { return }
        AppDelegate.shared.createCountdownPanel(screen: display) {
            SCContext.autoStop = autoStop
            AppDelegate.shared.prepRecord(
                type: selected.count == 1 ? "window" : "windows",
                screens: display,
                windows: selected,
                applications: nil
            )
        }
    }
}

struct WindowThumbnail: Identifiable {
    let id: CGWindowID
    let image: NSImage
    let window: SCWindow
    let display: SCDisplay
}

@MainActor
final class WindowSelectorViewModel: ObservableObject {
    @Published var windowThumbnails: [WindowThumbnail] = []
    @Published var isLoading: Bool = true
    @Published var permissionDenied: Bool = false

    init() { refresh() }

    func refresh(includeUntitled: Bool = false, captureThumbnails: Bool = true) {
        isLoading = true
        Task {
            guard let content = await SCContext.fetchAvailableContent() else {
                permissionDenied = true
                isLoading = false
                return
            }
            permissionDenied = false
            let displays = content.displays
            guard let fallbackDisplay = displays.first else {
                isLoading = false
                return
            }

            var windows = SCContext.getWindows().filter {
                !($0.title == "" && $0.owningApplication?.bundleIdentifier == "com.apple.finder")
                    && $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier
                    && ($0.owningApplication?.applicationName.isEmpty == false)
            }
            if !includeUntitled {
                windows = windows.filter { !($0.title ?? "").isEmpty }
            }

            let results = await withTaskGroup(of: WindowThumbnail?.self) { group -> [WindowThumbnail] in
                for win in windows.prefix(36) {
                    let display = displays.first(where: { NSIntersectsRect(win.frame, $0.frame) }) ?? fallbackDisplay
                    group.addTask {
                        let image: NSImage
                        if captureThumbnails {
                            let filter = SCContentFilter(desktopIndependentWindow: win)
                            let conf = SCStreamConfiguration()
                            conf.width = max(120, min(480, Int(win.frame.width * 0.5)))
                            conf.height = max(80, min(320, Int(win.frame.height * 0.5)))
                            conf.showsCursor = false
                            conf.scalesToFit = true
                            if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: conf) {
                                image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                            } else {
                                image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage()
                            }
                        } else {
                            image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage()
                        }
                        return WindowThumbnail(id: win.windowID, image: image, window: win, display: display)
                    }
                }
                var items: [WindowThumbnail] = []
                for await item in group {
                    if let item { items.append(item) }
                }
                return items
            }
            windowThumbnails = results
            isLoading = false
        }
    }
}

// MARK: - App Selector

struct AppSelector: View {
    @StateObject private var viewModel = AppSelectorViewModel()
    @State private var selected: [SCRunningApplication] = []
    @State private var selectedDisplay: SCDisplay?
    @State private var isTimerPopover = false
    @State private var autoStop = 0

    var body: some View {
        VStack(spacing: 12) {
            Text("Please select the App(s) to record".local)
                .font(.headline)
                .padding(.top, 10)

            ScrollView {
                if !viewModel.isLoading && viewModel.apps.isEmpty {
                    SelectorEmptyGuideView(
                        isPermissionMissing: viewModel.permissionDenied,
                        emptyMessage: "No running applications with visible windows found. Open the target app window and click Refresh.".local,
                        onRefresh: { viewModel.refresh() }
                    )
                } else {
                let columns = [GridItem(.adaptive(minimum: 124), spacing: 14)]
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(viewModel.apps, id: \.processID) { app in
                        let isSel = selected.contains(where: { $0.processID == app.processID })
                        Button {
                            if isSel {
                                selected.removeAll { $0.processID == app.processID }
                            } else {
                                selected.append(app)
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 6) {
                                    Image(nsImage: SCContext.getAppIcon(app))
                                        .resizable()
                                        .frame(width: 56, height: 56)
                                    Text(app.applicationName.isEmpty ? app.bundleIdentifier : app.applicationName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 112, height: 96)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(isSel ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.03))
                                )

                                if isSel {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(.white, .green)
                                        .padding(6)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                }
            }
            .frame(height: 410)

            Divider()

            HStack(spacing: 10) {
                Button {
                    viewModel.refresh()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "arrow.clockwise.circle.fill").font(.system(size: 32)).foregroundStyle(.blue)
                        Text("Refresh".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
                OptionsView()
                Spacer()

                AutoStopTimerButton(autoStop: $autoStop, isPresented: $isTimerPopover)

                Button {
                    startRecording()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "record.circle.fill").font(.system(size: 34)).foregroundStyle(.red)
                        Text("Start".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(width: 820, height: 570)
    }

    private func startRecording() {
        closeAllWindow()
        guard let display = selectedDisplay ?? SCContext.getSCDisplayWithMouse() else { return }
        AppDelegate.shared.createCountdownPanel(screen: display) {
            SCContext.autoStop = autoStop
            AppDelegate.shared.prepRecord(type: "application", screens: display, windows: nil, applications: selected)
        }
    }
}

@MainActor
final class AppSelectorViewModel: ObservableObject {
    @Published var apps: [SCRunningApplication] = []
    @Published var isLoading: Bool = true
    @Published var permissionDenied: Bool = false

    init() { refresh() }

    func refresh() {
        isLoading = true
        Task {
            guard await SCContext.fetchAvailableContent() != nil else {
                permissionDenied = true
                isLoading = false
                return
            }
            permissionDenied = false
            var unique: [SCRunningApplication] = []
            var seen = Set<pid_t>()
            for win in SCContext.getWindows() {
                if let app = win.owningApplication, !seen.contains(app.processID) {
                    if ud.bool(forKey: "hideSelf") && app.bundleIdentifier == Bundle.main.bundleIdentifier { continue }
                    seen.insert(app.processID)
                    unique.append(app)
                }
            }
            apps = unique
            isLoading = false
        }
    }
}

// MARK: - Auto-Stop Timer Popover Button

struct AutoStopTimerButton: View {
    @Binding var autoStop: Int
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            isPresented = true
        } label: {
            VStack(spacing: 2) {
                Image(systemName: autoStop > 0 ? "timer.circle.fill" : "timer")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(autoStop > 0 ? .orange : .blue)
                if autoStop > 0 {
                    Text("\(autoStop)m").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Auto-Stop Timer".local)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            HStack(spacing: 8) {
                Text("Stop after".local)
                TextField("", value: $autoStop, formatter: NumberFormatter())
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 48)
                Stepper("", value: $autoStop, in: 0...480)
                    .labelsHidden()
                Text("min (0 = off)".local)
            }
            .padding(12)
        }
    }
}

// MARK: - Area Selector & Overlay

struct DashWindow: View {
    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(2)
                    .foregroundStyle(Color.accentColor.opacity(0.75))
            )
    }
}

struct AreaSelector: View {
    @State private var isTimerPopover = false
    @State private var resizeSheet = false
    @State private var autoStop = 0
    @State private var nsWindow: NSWindow?
    @AppStorage("areaWidth")  private var areaWidth: Int = 600
    @AppStorage("areaHeight") private var areaHeight: Int = 450

    var screen: SCDisplay

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 10) {
                Button {
                    resizeSheet = true
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "viewfinder.circle.fill").font(.system(size: 32)).foregroundStyle(.blue)
                        Text("\(areaWidth)×\(areaHeight)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .popover(isPresented: $resizeSheet, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Area Size".local).font(.headline)
                        HStack {
                            TextField("W", value: $areaWidth, formatter: NumberFormatter()).frame(width: 64)
                            Text("×")
                            TextField("H", value: $areaHeight, formatter: NumberFormatter()).frame(width: 64)
                            Button("Apply".local) {
                                areaWidth = min(max(areaWidth, 64), screen.width)
                                areaHeight = min(max(areaHeight, 64), screen.height)
                                closeAllWindow(except: "Start Recording".local)
                                AppDelegate.shared.showAreaSelector(size: NSSize(width: areaWidth, height: areaHeight), noPanel: true)
                                resizeSheet = false
                            }
                        }
                    }
                    .padding(12)
                }

                Spacer()
                OptionsView()
                Spacer()

                AutoStopTimerButton(autoStop: $autoStop, isPresented: $isTimerPopover)

                Button {
                    startRecording()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "record.circle.fill").font(.system(size: 34)).foregroundStyle(.red)
                        Text("Start".local).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Button {
                nsWindow?.close()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(6)
            .keyboardShortcut(.cancelAction)
        }
        .frame(width: 820, height: 92)
        .prismGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
        .background(WindowAccessor(onWindowOpen: { nsWindow = $0 }, onWindowClose: {
            let closingWindowScreen = nsWindow?.screen?.localizedName
            DispatchQueue.main.async {
                for w in NSApp.windows where w.title == "Area Selector".local {
                    if closingWindowScreen == nil || w.screen?.localizedName == closingWindowScreen {
                        w.close()
                    }
                }
                let stillHasAreaPanel = NSApp.windows.contains(where: { $0.title == "Start Recording".local && $0.isVisible })
                if !stillHasAreaPanel {
                    if let monitor = keyMonitor { NSEvent.removeMonitor(monitor); keyMonitor = nil }
                    removeAreaScreenSwitchMonitor()
                }
            }
        }))
    }

    private func startRecording() {
        removeAreaScreenSwitchMonitor()
        if let monitor = keyMonitor { NSEvent.removeMonitor(monitor); keyMonitor = nil }
        closeAllWindow()
        AppDelegate.shared.stopGlobalMouseMonitor()
        guard var area = SCContext.screenArea, let nsScreen = screen.nsScreen else { return }
        area.size.width = max(64, min(area.size.width, nsScreen.frame.width))
        area.size.height = max(64, min(area.size.height, nsScreen.frame.height))
        SCContext.screenArea = area
        let frame = NSRect(
            x: Int(area.origin.x + nsScreen.frame.minX - 4),
            y: Int(area.origin.y + nsScreen.frame.minY - 4),
            width: Int(area.width + 8),
            height: Int(area.height + 8)
        )
        let dash = NSWindow(contentRect: frame, styleMask: [.fullSizeContentView], backing: .buffered, defer: false)
        dash.hasShadow = false
        dash.level = .screenSaver
        dash.ignoresMouseEvents = true
        dash.isReleasedWhenClosed = false
        dash.title = "Area Overlayer".local
        dash.backgroundColor = .clear
        dash.contentView = NSHostingView(rootView: DashWindow())
        dash.orderFront(nil)

        AppDelegate.shared.createCountdownPanel(screen: screen) {
            SCContext.autoStop = autoStop
            AppDelegate.shared.prepRecord(type: "area", screens: screen, windows: nil, applications: nil)
        }
    }
}

extension AppDelegate {
    func showAreaSelector(size: NSSize, noPanel: Bool = false) {
        guard let scDisplay = SCContext.getSCDisplayWithMouse(),
              let screen = scDisplay.nsScreen else { return }
        let overlay = ScreenshotWindow(contentRect: screen.frame, backing: .buffered, defer: false, size: size, force: noPanel)
        overlay.title = "Area Selector".local
        overlay.orderFrontRegardless()

        if !noPanel {
            let panelW: CGFloat = 820
            let panelH: CGFloat = 92
            let x = (screen.frame.width - panelW) / 2 + screen.frame.minX
            let y = screen.visibleFrame.minY + 72
            let frame = NSRect(x: x, y: y, width: panelW, height: panelH)
            let panel = NSPanel(contentRect: frame, styleMask: [.fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.collectionBehavior = [.canJoinAllSpaces]
            panel.level = .screenSaver
            panel.title = "Start Recording".local
            panel.contentView = NSHostingView(rootView: AreaSelector(screen: scDisplay))
            panel.backgroundColor = .clear
            panel.titleVisibility = .hidden
            panel.isReleasedWhenClosed = false
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.orderFront(nil)
        }
    }
}

enum ResizeHandle: CaseIterable {
    case none, topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

final class ScreenshotOverlayView: NSView {
    @AppStorage("areaWidth")  private var areaWidth: Int = 600
    @AppStorage("areaHeight") private var areaHeight: Int = 450

    var selectionRect: NSRect? {
        didSet { updateLayers() }
    }
    private var initialLocation: NSPoint?
    private var lastMouseLocation: NSPoint?
    private var isDragging = false
    private var activeHandle: ResizeHandle = .none
    private let controlPointSize: CGFloat = 10.0
    private let size: NSSize
    private let force: Bool
    private var maskLayer: CAShapeLayer?
    private var selectionLayer: CAShapeLayer?
    private var controlLayers: [CAShapeLayer] = []

    init(frame: CGRect, size: NSSize, force: Bool) {
        self.size = size
        self.force = force
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let safeW = min(max(64, size.width), max(64, frame.width))
        let safeH = min(max(64, size.height), max(64, frame.height))
        var rect = NSRect(x: (frame.width - safeW) / 2, y: (frame.height - safeH) / 2, width: safeW, height: safeH)
        if !force,
           let saved = ud.object(forKey: "savedArea") as? [String: [String: CGFloat]],
           let name = window?.screen?.localizedName,
           let area = saved[name],
           let x = area["x"], let y = area["y"], let w = area["width"], let h = area["height"] {
            let candidate = NSRect(x: x, y: y, width: w, height: h).intersection(bounds)
            if candidate.width >= 64 && candidate.height >= 64 {
                rect = candidate
            }
        }
        selectionRect = rect
        areaWidth = Int(rect.width)
        areaHeight = Int(rect.height)
        SCContext.screenArea = rect
    }

    private func updateLayers() {
        maskLayer?.removeFromSuperlayer()
        selectionLayer?.removeFromSuperlayer()
        controlLayers.forEach { $0.removeFromSuperlayer() }
        controlLayers.removeAll()

        guard let rect = selectionRect else { return }

        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        maskPath.addRect(rect)
        let mask = CAShapeLayer()
        mask.path = maskPath
        mask.fillRule = .evenOdd
        mask.fillColor = NSColor.black.withAlphaComponent(0.45).cgColor
        layer?.addSublayer(mask)
        maskLayer = mask

        let sel = CAShapeLayer()
        sel.path = CGPath(rect: rect, transform: nil)
        sel.fillColor = NSColor.white.withAlphaComponent(0.01).cgColor
        sel.strokeColor = NSColor.white.cgColor
        sel.lineWidth = 3.0
        sel.lineDashPattern = [5, 4]
        layer?.addSublayer(sel)
        selectionLayer = sel

        for handle in ResizeHandle.allCases {
            guard let pt = pointForHandle(handle, in: rect) else { continue }
            let dot = CAShapeLayer()
            dot.path = CGPath(ellipseIn: NSRect(origin: pt, size: NSSize(width: controlPointSize, height: controlPointSize)), transform: nil)
            dot.fillColor = NSColor.systemYellow.cgColor
            layer?.addSublayer(dot)
            controlLayers.append(dot)
        }
    }

    private func pointForHandle(_ handle: ResizeHandle, in rect: NSRect) -> NSPoint? {
        let half = controlPointSize / 2
        switch handle {
        case .topLeft:     return NSPoint(x: rect.minX - half, y: rect.maxY - half)
        case .top:         return NSPoint(x: rect.midX - half, y: rect.maxY - half)
        case .topRight:    return NSPoint(x: rect.maxX - half, y: rect.maxY - half)
        case .right:       return NSPoint(x: rect.maxX - half, y: rect.midY - half)
        case .bottomRight: return NSPoint(x: rect.maxX - half, y: rect.minY - half)
        case .bottom:      return NSPoint(x: rect.midX - half, y: rect.minY - half)
        case .bottomLeft:  return NSPoint(x: rect.minX - half, y: rect.minY - half)
        case .left:        return NSPoint(x: rect.minX - half, y: rect.midY - half)
        case .none:        return nil
        }
    }

    private func handleAt(_ pt: NSPoint) -> ResizeHandle {
        guard let rect = selectionRect else { return .none }
        for h in ResizeHandle.allCases {
            if let origin = pointForHandle(h, in: rect),
               NSRect(origin: origin, size: NSSize(width: controlPointSize, height: controlPointSize)).insetBy(dx: -4, dy: -4).contains(pt) {
                return h
            }
        }
        return .none
    }

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        initialLocation = loc
        lastMouseLocation = loc
        activeHandle = handleAt(loc)
        isDragging = (activeHandle == .none) && (selectionRect?.contains(loc) ?? false)
        AppDelegate.shared.isResizing = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let initLoc = initialLocation else { return }
        let cur = convert(event.locationInWindow, from: nil)
        let last = lastMouseLocation ?? cur
        let dx = cur.x - last.x
        let dy = cur.y - last.y

        if activeHandle != .none, var rect = selectionRect {
            let minDim: CGFloat = 64
            switch activeHandle {
            case .topLeft:
                rect.origin.x = min(rect.maxX - minDim, rect.origin.x + dx)
                rect.size.width = max(minDim, rect.size.width - dx)
                rect.size.height = max(minDim, rect.size.height + dy)
            case .top:
                rect.size.height = max(minDim, rect.size.height + dy)
            case .topRight:
                rect.size.width = max(minDim, rect.size.width + dx)
                rect.size.height = max(minDim, rect.size.height + dy)
            case .right:
                rect.size.width = max(minDim, rect.size.width + dx)
            case .bottomRight:
                rect.origin.y = min(rect.maxY - minDim, rect.origin.y + dy)
                rect.size.width = max(minDim, rect.size.width + dx)
                rect.size.height = max(minDim, rect.size.height - dy)
            case .bottom:
                rect.origin.y = min(rect.maxY - minDim, rect.origin.y + dy)
                rect.size.height = max(minDim, rect.size.height - dy)
            case .bottomLeft:
                rect.origin.x = min(rect.maxX - minDim, rect.origin.x + dx)
                rect.origin.y = min(rect.maxY - minDim, rect.origin.y + dy)
                rect.size.width = max(minDim, rect.size.width - dx)
                rect.size.height = max(minDim, rect.size.height - dy)
            case .left:
                rect.origin.x = min(rect.maxX - minDim, rect.origin.x + dx)
                rect.size.width = max(minDim, rect.size.width - dx)
            case .none: break
            }
            let clamped = rect.intersection(bounds)
            if clamped.width >= minDim && clamped.height >= minDim {
                selectionRect = clamped
            }
        } else if isDragging, var rect = selectionRect {
            rect.origin.x = min(max(0, rect.origin.x + dx), max(0, bounds.width - rect.width))
            rect.origin.y = min(max(0, rect.origin.y + dy), max(0, bounds.height - rect.height))
            selectionRect = rect
        } else {
            // Fool-proof guard: ignore accidental tiny clicks (< 24pt) outside the box so selection NEVER collapses to 0×0!
            let dragW = abs(cur.x - initLoc.x)
            let dragH = abs(cur.y - initLoc.y)
            if dragW >= 24 && dragH >= 24 {
                let origin = NSPoint(x: min(initLoc.x, cur.x), y: min(initLoc.y, cur.y))
                var newRect = NSRect(origin: origin, size: NSSize(width: max(64, dragW), height: max(64, dragH)))
                newRect = newRect.intersection(bounds)
                if newRect.width >= 64 && newRect.height >= 64 {
                    selectionRect = newRect
                }
            }
        }

        if let r = selectionRect {
            areaWidth = Int(r.width)
            areaHeight = Int(r.height)
        }
        lastMouseLocation = cur
    }

    override func mouseUp(with event: NSEvent) {
        initialLocation = nil
        lastMouseLocation = nil
        activeHandle = .none
        isDragging = false
        AppDelegate.shared.isResizing = false
        if let rect = selectionRect { SCContext.screenArea = rect }
    }
}

final class ScreenshotWindow: NSPanel {
    init(contentRect: NSRect, backing: NSWindow.BackingStoreType, defer flag: Bool, size: NSSize, force: Bool = false) {
        let overlayView = ScreenshotOverlayView(frame: NSRect(origin: .zero, size: contentRect.size), size: size, force: force)
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: backing, defer: flag)
        isOpaque = false
        hasShadow = false
        level = .statusBar
        backgroundColor = .clear
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentView = overlayView

        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 && !event.isARepeat {
                    removeAreaScreenSwitchMonitor()
                    self?.close()
                    for w in NSApp.windows where w.title == "Start Recording".local || w.title == "Area Selector".local { w.close() }
                    if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
                    return nil
                }
                return event
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
