import AppKit
import SwiftUI

private struct SecondaryPanelDismissEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var secondaryPanelDismissEnabled: Bool {
        get { self[SecondaryPanelDismissEnabledKey.self] }
        set { self[SecondaryPanelDismissEnabledKey.self] = newValue }
    }
}

struct SecondaryPanelOutsideDismissal: NSViewRepresentable {
    let isEnabled: Bool
    let dismiss: () -> Void

    func makeNSView(context: Context) -> SecondaryPanelDismissalView { SecondaryPanelDismissalView() }
    func updateNSView(_ view: SecondaryPanelDismissalView, context: Context) {
        view.isEnabled = isEnabled
        view.onDismiss = dismiss
    }
    static func dismantleNSView(_ view: SecondaryPanelDismissalView, coordinator: ()) { view.stopMonitoring() }
}

/// Native sheets intercept their parent's clicks. Observe them before dispatch,
/// cancel the innermost sheet, and consume the click so it cannot activate a control underneath.
final class SecondaryPanelDismissalView: NSView {
    var isEnabled = true
    var onDismiss: (() -> Void)?
    private var mouseMonitor: Any?
    private var dismissalPending = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self else { return event }
            return self.handleMouseDown(event)
        }
    }

    func handleMouseDown(_ event: NSEvent) -> NSEvent? {
        guard event.type == .leftMouseDown, isEnabled, !dismissalPending,
              let sheet = window, sheet.isVisible, let parent = sheet.sheetParent,
              sheet.attachedSheet == nil, NSApp.modalWindow == nil || NSApp.modalWindow === sheet,
              let target = event.window else { return event }
        var ancestors = [sheet, parent]
        while let next = ancestors.last?.sheetParent { ancestors.append(next) }
        // Ignore other application windows, dropdowns, and the system color/file panels.
        guard ancestors.contains(where: { $0 === target }), let root = ancestors.last else { return event }
        let point = target.convertPoint(toScreen: event.locationInWindow)
        guard root.convertToScreen(root.contentLayoutRect).contains(point), !sheet.frame.contains(point),
              !(sheet.childWindows ?? []).contains(where: { $0.isVisible && $0.frame.contains(point) }) else { return event }
        dismissalPending = true
        DispatchQueue.main.async { [weak self, weak sheet] in
            guard let self, let sheet, self.window === sheet, sheet.sheetParent != nil else { return }
            if self.isEnabled { self.onDismiss?() }
            self.dismissalPending = false
        }
        return nil
    }

    func stopMonitoring() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        dismissalPending = false
    }

    deinit { if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) } }
}
