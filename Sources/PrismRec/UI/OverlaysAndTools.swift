//
//  OverlaysAndTools.swift
//  PrismRec
//
//  Camera & iDevice Overlayers, Mouse Pointer Highlight, Screen Magnifier,
//  Floating Post-Recording Preview, and Native Passthrough Video Trimmer
//

import AppKit
import AVFoundation
import AVKit
import SwiftUI

// MARK: - Camera & iDevice Overlayers

extension AppDelegate {
    func startCameraOverlayer(size: NSSize? = nil) {
        guard let screen = SCContext.getScreenWithMouse() ?? NSScreen.main else { return }
        let shape = CameraPiPShape(rawValue: ud.string(forKey: "cameraPiPShape") ?? CameraPiPShape.circle.rawValue) ?? .circle
        let resolvedSize: NSSize
        if let size {
            resolvedSize = size
        } else {
            resolvedSize = (shape == .wideRect) ? NSSize(width: 280, height: 170) : NSSize(width: 220, height: 220)
        }
        camWindow.contentView = NSHostingView(rootView: SwiftCameraView(type: .camera))
        // Default snap to bottom-left corner with comfortable margin
        let frame = NSRect(
            x: screen.visibleFrame.minX + 28,
            y: screen.visibleFrame.minY + 28,
            width: resolvedSize.width,
            height: resolvedSize.height
        )
        camWindow.setFrame(frame, display: true)
        camWindow.isOpaque = false
        camWindow.backgroundColor = .clear
        camWindow.hasShadow = true
        camWindow.orderFront(nil)
    }

    func startDeviceOverlayer(size: NSSize = NSSize(width: 300, height: 500)) {
        guard let screen = SCContext.getScreenWithMouse() ?? NSScreen.main else { return }
        deviceWindow.contentView = NSHostingView(rootView: SwiftCameraView(type: .idevice))
        let frame = NSRect(
            x: (screen.visibleFrame.width - size.width) / 2 + screen.frame.minX,
            y: (screen.visibleFrame.height - size.height) / 2 + screen.frame.minY,
            width: size.width,
            height: size.height
        )
        deviceWindow.setFrame(frame, display: true)
        deviceWindow.contentView?.wantsLayer = true
        deviceWindow.contentView?.layer?.cornerRadius = 10
        deviceWindow.contentView?.layer?.masksToBounds = true
        deviceWindow.orderFront(nil)
    }
}

struct CameraPreviewRepresentable: NSViewRepresentable {
    let type: StreamType
    var isMirrored: Bool = true

    func makeNSView(context: Context) -> CameraNSView {
        let view = CameraNSView(frame: .zero, type: type)
        view.setMirrored(isMirrored)
        return view
    }

    func updateNSView(_ nsView: CameraNSView, context: Context) {
        nsView.setMirrored(isMirrored)
    }
}

final class CameraNSView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let streamType: StreamType

    init(frame: NSRect, type: StreamType) {
        self.streamType = type
        super.init(frame: frame)
        wantsLayer = true
        let session = (type == .idevice) ? SCContext.previewSession : SCContext.captureSession
        guard let session else { return }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.frame = bounds
        if type == .idevice {
            layer.videoGravity = .resizeAspect
        } else {
            layer.videoGravity = .resizeAspectFill
            layer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        }
        self.layer?.addSublayer(layer)
        self.previewLayer = layer
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setMirrored(_ mirrored: Bool) {
        guard streamType != .idevice else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.setAffineTransform(CGAffineTransform(scaleX: mirrored ? -1 : 1, y: 1))
        previewLayer?.frame = bounds
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}

struct SwiftCameraView: View {
    let type: StreamType
    @State private var isHovering = false
    @State private var isFlipped = false
    @AppStorage("cameraPiPShape") private var pipShape: CameraPiPShape = .circle

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if type == .idevice {
                    ZStack {
                        Color.black
                        Text("Please unlock!".local).foregroundStyle(.white)
                        CameraPreviewRepresentable(type: type)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    cameraShapedContent
                }
            }

            if isHovering {
                HStack(spacing: 8) {
                    if type == .camera {
                        Button {
                            isFlipped.toggle()
                        } label: {
                            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .help("Mirror Flip".local)

                        Button {
                            cycleShape()
                        } label: {
                            Image(systemName: shapeIcon)
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .help("Switch PiP Shape".local)

                        Button {
                            snapToNextCorner()
                        } label: {
                            Image(systemName: "rectangle.inset.bottomleft.filled")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .help("Snap to Corner".local)
                    }

                    Button {
                        if type == .idevice {
                            AVOutputClass.shared.closePreview()
                        } else {
                            SCContext.recordCam = ""
                            AppDelegate.shared.closeCamera()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Close".local)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .prismGlass(in: Capsule(), tint: .black.opacity(0.35))
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
        .frame(minWidth: 120, minHeight: 120)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) { isHovering = hovering }
            hideMousePointer = hovering
            hideScreenMagnifier = hovering
        }
    }

    @ViewBuilder
    private var cameraShapedContent: some View {
        let preview = CameraPreviewRepresentable(type: type, isMirrored: !isFlipped)

        switch pipShape {
        case .circle:
            preview
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 2.5))
        case .roundedRect:
            preview
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.55), lineWidth: 2))
        case .wideRect:
            preview
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.55), lineWidth: 2))
        }
    }

    private var shapeIcon: String {
        switch pipShape {
        case .circle:      return "circle"
        case .roundedRect: return "square"
        case .wideRect:    return "rectangle"
        }
    }

    private func cycleShape() {
        let all = CameraPiPShape.allCases
        if let idx = all.firstIndex(of: pipShape) {
            pipShape = all[(idx + 1) % all.count]
            let newSize = (pipShape == .wideRect) ? NSSize(width: 280, height: 170) : NSSize(width: 220, height: 220)
            var f = camWindow.frame
            f.size = newSize
            camWindow.setFrame(f, display: true, animate: true)
        }
    }

    private func snapToNextCorner() {
        guard let screen = camWindow.screen ?? NSScreen.main else { return }
        let m: CGFloat = 28
        let f = camWindow.frame
        let vf = screen.visibleFrame
        let corners = [
            NSPoint(x: vf.minX + m, y: vf.minY + m),
            NSPoint(x: vf.maxX - f.width - m, y: vf.minY + m),
            NSPoint(x: vf.maxX - f.width - m, y: vf.maxY - f.height - m),
            NSPoint(x: vf.minX + m, y: vf.maxY - f.height - m)
        ]
        // Find current closest corner and move to next clockwise
        let nearestIdx = corners.enumerated().min(by: {
            hypot($0.element.x - f.minX, $0.element.y - f.minY) < hypot($1.element.x - f.minX, $1.element.y - f.minY)
        })?.offset ?? 0
        let next = corners[(nearestIdx + 1) % corners.count]
        camWindow.setFrame(NSRect(origin: next, size: f.size), display: true, animate: true)
    }
}

struct CameraPopoverView: View {
    var closePopover: () -> Void
    @State private var cameras = SCContext.getCameras()
    @State private var devices = SCContext.getiDevice()
    @AppStorage("cameraDualTrack") private var cameraDualTrack: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cameras & iPhone Continuity".local)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 4)

            if cameras.isEmpty {
                Label("No Cameras Found!".local, systemImage: "video.slash.fill")
                    .padding(8)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(cameras, id: \.uniqueID) { cam in
                    Button {
                        closePopover()
                        if SCContext.recordCam == cam.localizedName {
                            SCContext.recordCam = ""
                            AppDelegate.shared.closeCamera()
                        } else {
                            SCContext.recordCam = cam.localizedName
                            AppDelegate.shared.closeCamera()
                            AppDelegate.shared.recordingCamera(with: cam)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: cam.cameraBadgeIcon)
                                .foregroundStyle(SCContext.recordCam == cam.localizedName ? .blue : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(cam.localizedName)
                                if cam.isContinuityCamera {
                                    Text("iPhone Continuity Camera".local)
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                }
                            }
                            Spacer()
                            if SCContext.recordCam == cam.localizedName {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().padding(.vertical, 2)

            Toggle("Dual-Track (Save Separate Camera File)".local, isOn: $cameraDualTrack)
                .toggleStyle(.checkbox)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)

            if SCContext.streamType != .window && !devices.isEmpty {
                Divider().padding(.vertical, 2)
                ForEach(devices, id: \.uniqueID) { dev in
                    Button {
                        closePopover()
                        if SCContext.recordDevice == dev.localizedName {
                            SCContext.recordDevice = ""
                            AVOutputClass.shared.closePreview()
                        } else {
                            SCContext.recordDevice = dev.localizedName
                            AVOutputClass.shared.closePreview()
                            AVOutputClass.shared.startRecording(with: dev, mute: true, didOutput: false)
                        }
                    } label: {
                        HStack {
                            Image(systemName: "apps.ipad")
                            Text(dev.localizedName)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(8)
        .frame(minWidth: 250)
    }
}

struct iDevicePopoverView: View {
    var closePopover: () -> Void
    @State private var devices = SCContext.getiDevice()
    @State private var mute = false
    @State private var preset = AVCaptureSession.Preset.high

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if devices.isEmpty {
                VStack(spacing: 6) {
                    Label("No Devices Found!".local, systemImage: "iphone.slash")
                    Text("Connect your device via USB".local)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
            } else {
                ForEach(devices, id: \.uniqueID) { dev in
                    Button {
                        closePopover()
                        closeAllWindow()
                        AVOutputClass.shared.startRecording(with: dev, mute: mute, preset: preset)
                    } label: {
                        HStack {
                            Image(systemName: "iphone")
                            Text(dev.localizedName)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
                Divider()
                HStack {
                    Toggle("Mute".local, isOn: $mute).toggleStyle(.checkbox).controlSize(.small)
                    Spacer()
                    Picker("Preset".local, selection: $preset) {
                        Text("Low".local).tag(AVCaptureSession.Preset.low)
                        Text("Medium".local).tag(AVCaptureSession.Preset.medium)
                        Text("High".local).tag(AVCaptureSession.Preset.high)
                    }
                    .controlSize(.small)
                    .frame(width: 110)
                }
                .padding(.horizontal, 6)
            }
        }
        .padding(8)
        .frame(minWidth: 230)
    }
}

// MARK: - Mouse Pointer Highlight & Screen Magnifier

struct MousePointerView: View {
    @AppStorage("showMouse") private var showMouse: Bool = true
    let event: NSEvent

    private var isPressed: Bool {
        [.rightMouseDown, .rightMouseDragged, .leftMouseDown, .leftMouseDragged, .otherMouseDown, .otherMouseDragged].contains(event.type)
    }

    private var ringColor: Color {
        switch event.type {
        case .rightMouseDown, .rightMouseDragged: return .purple
        case .leftMouseDown, .leftMouseDragged:   return .blue
        case .otherMouseDown, .otherMouseDragged: return .orange
        default:                                  return .gray
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(ringColor.opacity(isPressed ? 0.85 : 0.35), lineWidth: 4)
                .padding(8)
            if !showMouse {
                Circle().fill(ringColor.opacity(0.8)).frame(width: 8, height: 8)
            }
        }
    }
}

struct ScreenMagnifier: View {
    let screenShot: NSImage

    var body: some View {
        Image(nsImage: screenShot)
            .interpolation(.none)
            .resizable()
            .scaledToFill()
            .frame(width: 402, height: 348)
            .clipped()
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor.opacity(0.75), lineWidth: 2)
            )
    }
}

// MARK: - Floating Post-Recording Preview

struct PreviewView: View {
    let frame: NSImage
    let filePath: String
    @State private var isHovered = false
    @State private var opacity: Double = 0
    @State private var nsWindow: NSWindow?
    @State private var autoCloseWorkItem: DispatchWorkItem?
    @AppStorage("trimAfterRecord") private var trimAfterRecord: Bool = false

    private var canTrimVideo: Bool {
        !trimAfterRecord && ["mp4", "mov"].contains(filePath.pathExtension.lowercased())
    }

    var body: some View {
        ZStack {
            // Thumbnail card (supports direct drag-and-drop into WeChat / Feishu / Finder / Final Cut!)
            ZStack {
                Image(nsImage: frame)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .cornerRadius(8)
                    .shadow(color: .black.opacity(0.22), radius: 4)

                if isHovered {
                    Button {
                        if fd.fileExists(atPath: filePath) {
                            NSWorkspace.shared.open(filePath.url)
                            closeWindow()
                        }
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.white, .black.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .offset(y: -8)
                }
            }
            .padding(8)
            .prismGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onDrag {
                NSItemProvider(contentsOf: filePath.url) ?? NSItemProvider()
            }

            // Hover Quick-Action Bar (Bottom) + Close Button (Top-Left)
            if isHovered {
                VStack {
                    HStack {
                        Button {
                            closeWindow()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(.white, .red)
                        }
                        .buttonStyle(.plain)
                        .help("Close".local)
                        Spacer()
                    }
                    Spacer()
                    HStack(spacing: 12) {
                        Button {
                            if fd.fileExists(atPath: filePath) {
                                NSWorkspace.shared.activateFileViewerSelecting([filePath.url])
                            }
                            closeWindow()
                        } label: {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .help("Show in Finder".local)

                        Button {
                            if fd.fileExists(atPath: filePath) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.writeObjects([filePath.url as NSURL])
                            }
                            closeWindow()
                        } label: {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .help("Copy".local)

                        if canTrimVideo {
                            Button {
                                if fd.fileExists(atPath: filePath) {
                                    AppDelegate.shared.createNewWindow(
                                        view: VideoTrimmerView(videoURL: filePath.url),
                                        title: filePath.lastPathComponent,
                                        only: false
                                    )
                                }
                                closeWindow()
                            } label: {
                                Image(systemName: "scissors")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .buttonStyle(.plain)
                            .help("Trim".local)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.62)))
                    .padding(.bottom, 6)
                }
                .padding(6)
                .transition(.opacity)
            }
        }
        .frame(width: 268, height: 162)
        .opacity(opacity)
        .onHover { isHovered = $0 }
        .background(WindowAccessor(onWindowOpen: { nsWindow = $0 }))
        .onAppear {
            withAnimation(.easeIn(duration: 0.25)) { opacity = 1 }
            scheduleAutoClose()
        }
        .onDisappear {
            autoCloseWorkItem?.cancel()
            autoCloseWorkItem = nil
        }
        .onChange(of: isHovered) { _, hovered in
            if hovered {
                autoCloseWorkItem?.cancel()
                autoCloseWorkItem = nil
            } else {
                scheduleAutoClose()
            }
        }
        .contextMenu {
            Button("Show in Finder".local) {
                if fd.fileExists(atPath: filePath) {
                    NSWorkspace.shared.activateFileViewerSelecting([filePath.url])
                }
                closeWindow()
            }
            Button("Copy".local) {
                if fd.fileExists(atPath: filePath) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([filePath.url as NSURL])
                }
                closeWindow()
            }
            if !trimAfterRecord && ["mp4", "mov"].contains(filePath.pathExtension.lowercased()) {
                Button("Trim".local) {
                    if fd.fileExists(atPath: filePath) {
                        AppDelegate.shared.createNewWindow(
                            view: VideoTrimmerView(videoURL: filePath.url),
                            title: filePath.lastPathComponent,
                            only: false
                        )
                    }
                    closeWindow()
                }
            }
            Divider()
            Button("Move to Trash".local, role: .destructive) {
                do {
                    try fd.trashItem(at: filePath.url, resultingItemURL: nil)
                    closeWindow()
                } catch {
                    showNotification(title: "Could not move recording to Trash".local, body: error.localizedDescription)
                }
            }
            Button("Close".local) { closeWindow() }
        }
    }

    private func scheduleAutoClose() {
        autoCloseWorkItem?.cancel()
        let work = DispatchWorkItem {
            if !isHovered { closeWindow() }
        }
        autoCloseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func closeWindow() {
        autoCloseWorkItem?.cancel()
        autoCloseWorkItem = nil
        withAnimation(.easeOut(duration: 0.2)) { opacity = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            nsWindow?.close()
        }
    }
}

// MARK: - Passthrough Video Trimmer

final class RecorderPlayerModel: NSObject, ObservableObject {
    let playerView = AVPlayerView()
    private var asset: AVURLAsset?
    private var fileUrl: URL?
    private var statusObservation: NSKeyValueObservation?
    weak var nsWindow: NSWindow?

    override init() {
        super.init()
        playerView.player = AVPlayer()
        playerView.controlsStyle = .inline
    }

    func loadVideo(from url: URL) {
        fileUrl = url
        let asset = AVURLAsset(url: url)
        self.asset = asset
        let item = AVPlayerItem(asset: asset)
        playerView.player?.replaceCurrentItem(with: item)

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard let self else { return }
            if item.status == .failed {
                DispatchQueue.main.async {
                    self.statusObservation = nil
                    showNotification(
                        title: "Failed to Load Video".local,
                        body: item.error?.localizedDescription ?? "Unknown Error".local
                    )
                    self.nsWindow?.close()
                }
                return
            }
            guard item.status == .readyToPlay else { return }
            DispatchQueue.main.async {
                self.statusObservation = nil
                guard self.playerView.canBeginTrimming else { return }
                self.playerView.beginTrimming { result in
                    if result == .okButton {
                        self.exportTrimmed(item: item)
                    } else {
                        self.nsWindow?.close()
                    }
                }
            }
        }
    }

    private func exportTrimmed(item: AVPlayerItem) {
        guard let url = fileUrl, let asset else { return }
        let range = CMTimeRangeFromTimeToTime(start: item.reversePlaybackEndTime, end: item.forwardPlaybackEndTime)
        let ext = url.pathExtension.lowercased()
        let fileType: AVFileType = (ext == "mov") ? .mov : .mp4
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let baseOut = url.deletingPathExtension().path + " (Trimmed \(df.string(from: Date())))"
        let outPath = SCContext.uniqueOutputFilePath(basePath: baseOut, ext: ext)

        guard range.isValid, !range.isEmpty, range.duration.isNumeric,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough),
              session.supportedFileTypes.contains(fileType) else {
            showNotification(title: "Failed to save file".local, body: "The selected range cannot be exported.".local)
            return
        }
        session.outputURL = outPath.url
        session.outputFileType = fileType
        session.timeRange = range
        SCContext.pendingWrites.enter()
        Task {
            defer { SCContext.pendingWrites.leave() }
            await session.export()
            if session.status != .completed || SCContext.getRecordingFileSizeBytes(path: outPath) == 0 {
                showNotification(title: "Failed to save file".local,
                                 body: session.error?.localizedDescription ?? "Unknown Error".local)
            } else {
                showNotification(title: "Clip Saved".local, body: String(format: "File saved to: %@".local, outPath))
            }
        }
        nsWindow?.close()
    }

    func cleanup() {
        statusObservation = nil
        playerView.player?.pause()
        playerView.player?.replaceCurrentItem(with: nil)
    }
}

struct AVPlayerViewRepresentable: NSViewRepresentable {
    let playerView: AVPlayerView
    func makeNSView(context: Context) -> AVPlayerView { playerView }
    func updateNSView(_ nsView: AVPlayerView, context: Context) {}
}

struct VideoTrimmerView: View {
    let videoURL: URL
    @StateObject private var model = RecorderPlayerModel()

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "timeline.selection").font(.system(size: 13, weight: .bold))
                Text(videoURL.lastPathComponent).font(.system(size: 13, weight: .bold))
            }
            .padding(.top, 8)

            AVPlayerViewRepresentable(playerView: model.playerView)
                .onAppear { model.loadVideo(from: videoURL) }
                .padding(6)
                .background(Color.black.cornerRadius(6))
                .padding([.horizontal, .bottom], 12)
        }
        .frame(width: 820, height: 570)
        .background(WindowAccessor(onWindowOpen: { w in
            w?.styleMask.insert(.resizable)
            model.nsWindow = w
            if !SCContext.trimingList.contains(videoURL) {
                SCContext.trimingList.append(videoURL)
            }
        }, onWindowClose: {
            model.cleanup()
            SCContext.trimingList.removeAll { $0 == videoURL }
        }))
    }
}
