import AppKit
import QuartzCore
import SwiftUI

/// A toolbar click must submit its motion before AppKit takes over for the file panel.
struct ToolbarImportButton: NSViewRepresentable {
    var reduceMotion: Bool
    var activate: () -> Void

    func makeNSView(context: Context) -> ToolbarImportButtonView { ToolbarImportButtonView() }
    func updateNSView(_ button: ToolbarImportButtonView, context: Context) {
        button.activate = activate
        button.configure(animates: !reduceMotion, enabled: context.environment.isEnabled)
    }
    static func dismantleNSView(_ button: ToolbarImportButtonView, coordinator: ()) {
        button.activate = nil
        button.stop()
    }
}

@MainActor final class ToolbarImportButtonView: NSButton {
    static let animationKey = "import.arrow"
    private let canvas = CALayer()
    private let tray = CAShapeLayer()
    private let clip = CALayer()
    let arrows = CALayer()
    private let arrow = CAShapeLayer()
    private var animates = true
    var activate: (() -> Void)?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 36))
        title = ""; isBordered = false
        setButtonType(.momentaryChange)
        target = self; action = #selector(importFiles)
        _ = sendAction(on: [.leftMouseUp])
        let root = CALayer()
        root.isGeometryFlipped = true
        layer = root; wantsLayer = true
        canvas.frame = CGRect(x: 9, y: 9, width: 18, height: 18)
        root.addSublayer(canvas)
        let trayPath = CGMutablePath()
        trayPath.move(to: CGPoint(x: 1, y: 6))
        trayPath.addLine(to: CGPoint(x: 1, y: 15))
        trayPath.addQuadCurve(to: CGPoint(x: 3, y: 17), control: CGPoint(x: 1, y: 17))
        trayPath.addLine(to: CGPoint(x: 15, y: 17))
        trayPath.addQuadCurve(to: CGPoint(x: 17, y: 15), control: CGPoint(x: 17, y: 17))
        trayPath.addLine(to: CGPoint(x: 17, y: 6))
        tray.path = trayPath; canvas.addSublayer(tray)
        clip.frame = CGRect(x: 2, y: -2, width: 14, height: 16)
        clip.masksToBounds = true; canvas.addSublayer(clip)
        arrows.frame = clip.bounds; clip.addSublayer(arrows)
        let arrowPath = CGMutablePath()
        for offset in [0.0, -16.0] {
            arrowPath.move(to: CGPoint(x: 7, y: 1 + offset))
            arrowPath.addLine(to: CGPoint(x: 7, y: 11 + offset))
            arrowPath.move(to: CGPoint(x: 3.5, y: 7.5 + offset))
            arrowPath.addLine(to: CGPoint(x: 7, y: 11 + offset))
            arrowPath.addLine(to: CGPoint(x: 10.5, y: 7.5 + offset))
        }
        arrow.path = arrowPath; arrows.addSublayer(arrow)
        for shape in [tray, arrow] {
            shape.fillColor = nil; shape.lineWidth = 1.5
            shape.lineCap = .round; shape.lineJoin = .round
        }
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityIdentifier("workspace.import")
        setAccessibilityLabel("导入资料")
        toolTip = "导入文件或文件夹 · ⌘O"
        setAccessibilityHelp(toolTip)
        refreshColor()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 36, height: 36) }

    func configure(animates: Bool, enabled: Bool) {
        self.animates = animates; isEnabled = enabled
        if !animates || !enabled { stop() }
        refreshColor()
    }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        canvas.frame = CGRect(x: (bounds.width - 18) / 2, y: (bounds.height - 18) / 2, width: 18, height: 18)
        CATransaction.commit()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColor() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { stop() } }
    override func viewDidHide() { super.viewDidHide(); stop() }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, activate != nil else { return false }
        importFiles(); return true
    }

    @objc private func importFiles() {
        guard isEnabled, let activate else { return }
        if animates {
            let motion = CABasicAnimation(keyPath: "transform.translation.y")
            motion.fromValue = 0; motion.toValue = 16
            motion.duration = 0.4
            motion.beginTime = arrows.convertTime(CACurrentMediaTime(), from: nil)
            motion.timingFunction = CAMediaTimingFunction(name: .linear)
            arrows.add(motion, forKey: Self.animationKey)
            // Explicit compositor animation survives the native panel's focus/transaction changes.
            CATransaction.flush()
        }
        activate()
    }

    func stop() { arrows.removeAnimation(forKey: Self.animationKey) }
    private func refreshColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let color = (isEnabled ? NSColor.labelColor : .disabledControlTextColor).cgColor
            tray.strokeColor = color; arrow.strokeColor = color
            CATransaction.commit()
        }
    }
}
