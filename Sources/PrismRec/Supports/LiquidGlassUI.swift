//
//  LiquidGlassUI.swift
//  PrismRec
//
//  Native macOS 26/27 Liquid Glass UI primitives (.glassEffect, GlassEffectContainer,
//  .buttonStyle(.glass) / .glassProminent, NSGlassEffectView) with graceful material
//  fallback on macOS 14–15.
//

import AppKit
import SwiftUI

// MARK: - View Modifiers for Native Liquid Glass

struct PrismGlassSurfaceModifier<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(resolvedGlass, in: shape)
        } else {
            content
                .background(
                    ZStack {
                        if let tint {
                            shape.fill(tint.opacity(0.28))
                        }
                        shape.fill(.ultraThinMaterial)
                    }
                )
                .overlay(shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.8))
        }
    }

    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        var g: Glass = .regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

extension View {
    func prismGlass<S: Shape>(
        in shape: S = RoundedRectangle(cornerRadius: 14, style: .continuous),
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(PrismGlassSurfaceModifier(shape: shape, interactive: interactive, tint: tint))
    }

    @ViewBuilder
    func prismGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

struct PrismGlassContainer<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - Shared Native Fixed-Width NSPopUpButton (Pixel-Exact Width + Native Bezel + Left-Aligned Text)

struct PopUpOption<Value: Hashable>: Identifiable {
    let id = UUID()
    let value: Value
    let title: String
}

final class ExactWidthPopUpButton: NSPopUpButton {
    var fixedWidth: CGFloat = 196
    var fixedHeight: CGFloat = 26
    override var intrinsicContentSize: NSSize {
        NSSize(width: fixedWidth, height: fixedHeight)
    }
}

struct FixedWidthPopUpButton<Value: Hashable>: NSViewRepresentable {
    @Binding var selection: Value
    let options: [PopUpOption<Value>]
    let width: CGFloat
    var height: CGFloat = 26
    var controlSize: NSControl.ControlSize = .regular
    var fontSize: CGFloat = 12.5
    var disabled: Bool = false

    func makeNSView(context: Context) -> ExactWidthPopUpButton {
        let popup = ExactWidthPopUpButton(frame: NSRect(x: 0, y: 0, width: width, height: height), pullsDown: false)
        popup.fixedWidth = width
        popup.fixedHeight = height
        popup.controlSize = controlSize
        popup.font = NSFont.systemFont(ofSize: fontSize)
        popup.lineBreakMode = .byTruncatingTail
        popup.target = context.coordinator
        popup.action = #selector(Coordinator.selectionChanged(_:))
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.widthAnchor.constraint(equalToConstant: width).isActive = true
        popup.heightAnchor.constraint(equalToConstant: height).isActive = true
        rebuildMenu(popup)
        return popup
    }

    func updateNSView(_ nsView: ExactWidthPopUpButton, context: Context) {
        context.coordinator.parent = self
        nsView.fixedWidth = width
        nsView.fixedHeight = height
        nsView.isEnabled = !disabled
        nsView.alphaValue = disabled ? 0.45 : 1.0
        let existingTitles = nsView.itemTitles
        let newTitles = options.map(\.title)
        if existingTitles != newTitles {
            rebuildMenu(nsView)
        }
        if let idx = options.firstIndex(where: { $0.value == selection }), nsView.indexOfSelectedItem != idx {
            nsView.selectItem(at: idx)
        }
    }

    private func rebuildMenu(_ popup: NSPopUpButton) {
        popup.removeAllItems()
        for opt in options {
            popup.addItem(withTitle: opt.title)
        }
        if let idx = options.firstIndex(where: { $0.value == selection }) {
            popup.selectItem(at: idx)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: FixedWidthPopUpButton
        init(parent: FixedWidthPopUpButton) { self.parent = parent }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            let idx = sender.indexOfSelectedItem
            guard idx >= 0 && idx < parent.options.count else { return }
            parent.selection = parent.options[idx].value
        }
    }
}
