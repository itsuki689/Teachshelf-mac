import AppKit
import SwiftUI
import TeachshelfCore

/// Render the displayed week at its current size, without transient selection or
/// editing decorations. The live view and selection are never changed.
@MainActor final class ScheduleSnapshot: ObservableObject {
    weak var canvas: NSView?

    @discardableResult
    func copy(store: AppStore, selection: ScheduleSelection, theme: AppTheme,
              at date: Date = Date(), to pasteboard: NSPasteboard = .general) throws -> CGSize {
        guard let canvas, let window = canvas.window, let root = window.contentView else {
            throw LibraryError.invalidInput("课表尚未显示，请切换到周视图后重试。")
        }
        root.layoutSubtreeIfNeeded()
        let rect = canvas.convert(canvas.bounds, to: root)
        guard rect.width > 1, rect.height > 1, root.bounds.contains(rect) else {
            throw LibraryError.invalidInput("暂时无法拍摄课表，请稍后重试。")
        }
        let photo = ScheduleWeekView(selection: selection, adjusting: .constant(false),
            onMeeting: { _ in }, onPlan: { _ in }, onCreate: { _, _ in }, snapshotDate: date)
            .frame(width: rect.width, height: rect.height)
            .background(Color(nsColor: .textBackgroundColor))
            .environmentObject(store)
            .environment(\.appTheme, theme)
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
            .environment(\.calendar, TimetableTerm.academicCalendar)
            .environment(\.timeZone, TimetableTerm.academicCalendar.timeZone)
        let renderer = ImageRenderer(content: photo)
        renderer.proposedSize = ProposedViewSize(rect.size)
        renderer.scale = window.backingScaleFactor
        renderer.isOpaque = true
        var rendered: CGImage?
        window.effectiveAppearance.performAsCurrentDrawingAppearance { rendered = renderer.cgImage }
        guard let rendered else { throw LibraryError.invalidInput("无法生成课表图片，请重试。") }
        let bitmap = NSBitmapImageRep(cgImage: rendered)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw LibraryError.invalidInput("无法生成课表图片，请重试。")
        }
        // Finish rendering before replacing the clipboard; failed captures leave it intact.
        pasteboard.clearContents()
        guard pasteboard.setData(png, forType: .png) else {
            throw LibraryError.invalidInput("无法将课表图片复制到剪贴板，请重试。")
        }
        return CGSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
    }
}

struct ScheduleSnapshotAnchor: NSViewRepresentable {
    let snapshot: ScheduleSnapshot

    func makeNSView(context: Context) -> CanvasView { CanvasView() }
    func updateNSView(_ view: CanvasView, context: Context) { snapshot.canvas = view }

    final class CanvasView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
