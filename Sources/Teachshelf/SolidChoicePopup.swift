import AppKit
import SwiftUI
import QuartzCore

/// A child window keeps dropdown choices opaque and inside the presenting window.
struct SolidChoicePopup<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let title: String
    let size: CGSize
    let surface: NSColor
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { AnchorView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onDismiss = { isPresented = false }
        if isPresented {
            context.coordinator.show(from: view, title: title, size: size, surface: surface, content: content, reduceMotion: reduceMotion)
        } else {
            context.coordinator.close()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.close() }

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class PopupPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    final class Coordinator {
        var onDismiss: (() -> Void)?
        private var panel: PopupPanel?
        private var hosting: NSHostingView<Content>?
        private var mouseMonitor: Any?
        private var inactiveObserver: NSObjectProtocol?
        private var windowObservers: [NSObjectProtocol] = []
        private weak var anchor: NSView?

        func show(from anchor: NSView, title: String, size: CGSize, surface: NSColor, content: Content, reduceMotion: Bool) {
            guard let parent = anchor.window else { return }
            self.anchor = anchor
            if let panel, let hosting {
                hosting.rootView = content
                place(panel, from: anchor, size: size)
                return
            }

            let panel = PopupPanel(contentRect: CGRect(origin: .zero, size: size),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = title
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .popUpMenu
            panel.animationBehavior = .none
            panel.becomesKeyOnlyIfNeeded = false
            let hosting = NSHostingView(rootView: content)
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = surface.cgColor
            hosting.layer?.cornerRadius = 8
            hosting.layer?.masksToBounds = true
            hosting.layer?.borderWidth = 1
            hosting.layer?.borderColor = NSColor.separatorColor.cgColor
            panel.contentView = hosting
            self.panel = panel
            self.hosting = hosting
            place(panel, from: anchor, size: size)
            parent.addChildWindow(panel, ordered: .above)
            hosting.layoutSubtreeIfNeeded()
            if !reduceMotion, let layer = hosting.layer {
                let trigger = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
                ChoicePopupReveal.animate(layer, openingBelow: panel.frame.midY < trigger.midY)
            }
            panel.makeKeyAndOrderFront(nil)

            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let panel = self.panel else { return event }
                let point = NSEvent.mouseLocation
                guard !panel.frame.contains(point) else { return event }
                let clickedAnchor = self.anchor.map { view in
                    view.window?.convertToScreen(view.convert(view.bounds, to: nil)).contains(point) ?? false
                } ?? false
                self.dismiss()
                // The trigger's second click closes the list without immediately reopening it.
                return clickedAnchor ? nil : event
            }
            for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.willCloseNotification] {
                windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: parent, queue: .main) { [weak self] _ in self?.dismiss() })
            }
            inactiveObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                                      object: nil, queue: .main) { [weak self] _ in
                self?.dismiss()
            }
        }

        private func place(_ panel: NSPanel, from anchor: NSView, size: CGSize) {
            guard let parent = anchor.window else { return }
            let rect = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            let screen = parent.screen?.visibleFrame ?? rect.insetBy(dx: -size.width, dy: -size.height)
            let bounds = parent.convertToScreen(parent.contentLayoutRect).intersection(screen)
            panel.setFrame(ChoicePopupPlacement.frame(anchor: rect, preferred: size, bounds: bounds), display: true)
        }

        private func dismiss() {
            close()
            onDismiss?()
        }

        func close() {
            windowObservers.forEach(NotificationCenter.default.removeObserver)
            windowObservers = []
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            mouseMonitor = nil
            if let inactiveObserver { NotificationCenter.default.removeObserver(inactiveObserver) }
            inactiveObserver = nil
            if let panel {
                hosting?.layer?.mask?.removeAllAnimations()
                hosting?.layer?.mask = nil
                hosting?.layer?.removeAllAnimations()
                panel.parent?.removeChildWindow(panel)
                panel.orderOut(nil)
                panel.contentView = nil
            }
            hosting = nil
            panel = nil
            anchor = nil
        }
    }
}

enum ChoicePopupReveal {
    static let animationKey = "choiceMenuReveal"
    static let duration: CFTimeInterval = 0.34

    static func animate(_ layer: CALayer, openingBelow: Bool) {
        // Reveal downward from a fixed top edge; text and click targets keep their size.
        let bounds = layer.bounds
        let fixedMaxY = openingBelow != layer.isGeometryFlipped
        func path(height: CGFloat) -> CGPath {
            let rect = CGRect(x: bounds.minX, y: fixedMaxY ? bounds.maxY - height : bounds.minY,
                              width: bounds.width, height: height)
            return CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        }
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path(height: bounds.height)
        mask.fillColor = NSColor.black.cgColor
        let unfold = CAKeyframeAnimation(keyPath: "path")
        // A short downward sweep, gentle recoil, then settle without leaving the window.
        unfold.values = [path(height: min(10, bounds.height)), path(height: bounds.height),
                         path(height: max(1, bounds.height - 4)), path(height: bounds.height)]
        unfold.keyTimes = [0, 0.70, 0.85, 1]
        unfold.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1),
                                  CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeOut)]
        unfold.duration = duration
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.5
        fade.toValue = 1
        fade.duration = 0.10
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak layer, weak mask] in
            if let layer, let mask, layer.mask === mask { layer.mask = nil }
        }
        layer.mask = mask
        mask.add(unfold, forKey: animationKey)
        layer.add(fade, forKey: animationKey)
        CATransaction.commit()
    }
}

/// AppKit coordinates grow upwards. Prefer below, flip above, then clamp to the window.
enum ChoicePopupPlacement {
    static func frame(anchor: CGRect, preferred: CGSize, bounds: CGRect) -> CGRect {
        let safe = bounds.insetBy(dx: 6, dy: 6)
        let size = CGSize(width: min(preferred.width, max(1, safe.width)), height: min(preferred.height, max(1, safe.height)))
        let x = min(max(anchor.minX, safe.minX), safe.maxX - size.width)
        let below = anchor.minY - size.height - 5
        let y = below >= safe.minY ? below : min(anchor.maxY + 5, safe.maxY - size.height)
        return CGRect(x: x, y: max(safe.minY, y), width: size.width, height: size.height)
    }
}
