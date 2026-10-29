import AppKit
import QuartzCore
import SwiftUI

struct DayNightButton: NSViewRepresentable {
    let isDark: Bool
    let selectedMode: String
    let animates: Bool
    let selectMode: (String) -> Void

    func makeNSView(context: Context) -> DayNightButtonView { DayNightButtonView() }
    func updateNSView(_ button: DayNightButtonView, context: Context) {
        button.selectMode = selectMode
        button.configure(isDark: isDark, selectedMode: selectedMode,
                         animates: animates, enabled: context.environment.isEnabled)
    }
    static func dismantleNSView(_ button: DayNightButtonView, coordinator: ()) {
        button.selectMode = nil
        button.artwork.stop()
    }
}

/// Handle activation and submit the first animation frame in the same event, before
/// publishing preferences can trigger SwiftUI/toolbar work. No gesture arbitration or
/// representable update is needed to start moving the orb.
@MainActor final class DayNightButtonView: NSButton {
    let artwork = DayNightArtworkView()
    var selectMode: ((String) -> Void)?
    private var isDark = false
    private var animates = false

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(toggleAppearance)
        // Keep normal mouse-up activation, including drag-out cancellation.
        _ = sendAction(on: [.leftMouseUp])
        artwork.frame = bounds
        artwork.autoresizingMask = [.width, .height]
        addSubview(artwork)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityIdentifier("workspace.appearance")
        setAccessibilityLabel("日夜外观切换")
        setAccessibilityHelp("按下以切换浅色和深色模式；右键选择跟随系统")
        let choices = NSMenu()
        choices.autoenablesItems = false
        for (index, choice) in [("跟随系统", "system"), ("浅色", "light"), ("深色", "dark")].enumerated() {
            if index == 1 { choices.addItem(.separator()) }
            let item = NSMenuItem(title: choice.0, action: #selector(chooseAppearance(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = choice.1
            choices.addItem(item)
        }
        menu = choices
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func configure(isDark: Bool, selectedMode: String, animates: Bool, enabled: Bool) {
        self.animates = animates
        isEnabled = enabled
        display(isDark: isDark)
        updateMenu(mode: selectedMode)
    }

    override func accessibilityValue() -> Any? { isDark ? "深色" : "浅色" }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, selectMode != nil else { return false }
        toggleAppearance()
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? { isEnabled ? menu : nil }
    override func accessibilityPerformShowMenu() -> Bool {
        guard isEnabled, let menu else { return false }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isEnabled else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: self.bounds.midX, y: self.bounds.minY), in: self)
        }
        return true
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menu(for: event) else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event) }
        else { super.mouseDown(with: event) }
    }
    @objc private func chooseAppearance(_ item: NSMenuItem) {
        guard isEnabled, let mode = item.representedObject as? String, let selectMode else { return }
        if mode != "system" { display(isDark: mode == "dark") }
        updateMenu(mode: mode)
        CATransaction.flush()
        selectMode(mode)
    }
    private func updateMenu(mode: String) {
        for item in menu?.items ?? [] where !item.isSeparatorItem {
            item.state = item.representedObject as? String == mode ? .on : .off
            item.isEnabled = isEnabled
        }
    }

    @objc private func toggleAppearance() {
        guard isEnabled, let selectMode else { return }
        let next = !isDark
        display(isDark: next)
        updateMenu(mode: next ? "dark" : "light")
        CATransaction.flush()
        selectMode(next ? "dark" : "light")
    }

    private func display(isDark: Bool) {
        self.isDark = isDark
        artwork.update(isDark: isDark, animates: animates)
        toolTip = isDark ? "切换到浅色模式" : "切换到深色模式"
    }
}
