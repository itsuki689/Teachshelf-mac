import AppKit
import SwiftUI
import TeachshelfCore

/// Capture the displayed week canvas directly, keeping its current filters,
/// layout and appearance without requiring screen-recording permission.
@MainActor final class ScheduleSnapshot: ObservableObject {
    weak var canvas: NSView?

    @discardableResult
    func copy(to pasteboard: NSPasteboard = .general) throws -> CGSize {
        guard let canvas, let root = canvas.window?.contentView else {
            throw LibraryError.invalidInput("课表尚未显示，请切换到周视图后重试。")
        }
        root.layoutSubtreeIfNeeded()
        let rect = canvas.convert(canvas.bounds, to: root)
        guard rect.width > 1, rect.height > 1, root.bounds.contains(rect),
              let bitmap = root.bitmapImageRepForCachingDisplay(in: rect) else {
            throw LibraryError.invalidInput("暂时无法拍摄课表，请稍后重试。")
        }
        root.cacheDisplay(in: rect, to: bitmap)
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
