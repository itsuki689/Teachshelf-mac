import AppKit
import SwiftUI

/// Shared title, scrollable body and pinned actions for window-local secondary panels.
struct SecondaryPanel<Content: View, Actions: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            SecondaryPanelHeader(title: title, subtitle: subtitle, symbol: symbol)
            Divider()
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            SecondaryPanelFooter(content: actions)
        }
        .secondaryPanelSize(width: width, height: height)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
    }
}

struct SecondaryPanelHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(theme.ink).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 24).padding(.vertical, 18)
    }
}

struct SecondaryPanelFooter<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12, content: content)
                .buttonStyle(.bordered).controlSize(.regular)
                .padding(.horizontal, 24).padding(.vertical, 16)
        }
    }
}

struct SecondaryPanelBody<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18, content: content)
                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
        }
    }
}

enum SecondaryPanelSizing {
    static func fitted(_ preferred: CGSize, inside available: CGSize) -> CGSize {
        CGSize(width: min(preferred.width, max(1, available.width - 48)),
               height: min(preferred.height, max(1, available.height - 48)))
    }
}

extension View {
    func secondaryPanelSize(width: CGFloat, height: CGFloat) -> some View {
        modifier(SecondaryPanelSize(preferred: CGSize(width: width, height: height)))
    }

    func secondaryPanelDismissDisabled(_ disabled: Bool) -> some View {
        environment(\.secondaryPanelDismissEnabled, !disabled)
    }
}

private struct SecondaryPanelSize: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.secondaryPanelDismissEnabled) private var canDismiss
    let preferred: CGSize
    @ViewState private var available: CGSize?
    func body(content: Content) -> some View {
        let size = available.map { SecondaryPanelSizing.fitted(preferred, inside: $0) } ?? preferred
        content.frame(width: size.width, height: size.height)
            .background(SecondaryPanelBoundsReader { available = $0 })
            .background(SecondaryPanelOutsideDismissal(isEnabled: canDismiss) { dismiss() })
    }
}

/// Observe the presenting window, not the sheet itself: resizing a sheet must not shrink it repeatedly.
private struct SecondaryPanelBoundsReader: NSViewRepresentable {
    let update: (CGSize) -> Void
    func makeNSView(context: Context) -> BoundsView { BoundsView() }
    func updateNSView(_ view: BoundsView, context: Context) { view.update = update; view.measure() }

    final class BoundsView: NSView {
        var update: ((CGSize) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var lastSize: CGSize?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            for name in [NSWindow.didResizeNotification, NSWindow.willBeginSheetNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.async { self?.measure() } })
            }
            measure()
        }
        func measure() {
            guard let window else { return }
            var parent = window
            while let next = parent.sheetParent { parent = next }
            let size = parent === window ? (window.screen?.visibleFrame.size ?? CGSize(width: 1440, height: 900)) : parent.contentLayoutRect.size
            guard size != lastSize else { return }
            lastSize = size
            DispatchQueue.main.async { [weak self] in self?.update?(size) }
        }
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
