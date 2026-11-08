import Foundation

extension LibraryRepository {
    public func saveAppearance(_ value: String) throws {
        guard ["system", "light", "dark"].contains(value) else { throw LibraryError.invalidInput("未知的外观设置。") }
        try commit { $0.appearance = value }
    }

    public func saveAppearanceTransition(_ value: AppearanceTransitionSettings) throws {
        guard let color = RGBColor(hex: value.colorHex) else {
            throw LibraryError.invalidInput("请输入六位 HEX 过渡颜色，例如 #808080。")
        }
        var value = value
        value.colorHex = color.hex
        guard value.isValid else { throw LibraryError.invalidInput("过渡速度须在 0.5× 至 2× 之间。") }
        try commit { $0.appearanceTransition = value }
    }

    public func saveToolbarSettings(_ value: ToolbarSettings) throws {
        guard value.isValid else { throw LibraryError.invalidInput("顶栏最多放置 6 个不重复的快捷操作。") }
        try commit { $0.toolbarSettings = value }
    }

    public func saveScheduleCursor(_ value: ScheduleCursorSettings) throws {
        guard let color = RGBColor(hex: value.colorHex), value.isValid else {
            throw LibraryError.invalidInput("请使用六位 HEX 颜色与不超过 128 KB 的 PNG 头像。")
        }
        var value = value
        value.colorHex = color.hex
        try commit { $0.scheduleCursor = value }
    }

    public func saveAccentColor(_ value: String) throws {
        guard let color = RGBColor(hex: value) else { throw LibraryError.invalidInput("请输入六位 HEX 颜色，例如 #39786B。") }
        try commit { $0.accentColor = color.hex }
    }

    public func saveCourseBorders(_ enabled: Bool) throws {
        try commit { $0.showCourseBorders = enabled }
    }

    public func saveCourseSelectionEffect(_ enabled: Bool) throws {
        try commit { $0.showCourseSelectionEffect = enabled }
    }

    public func saveWeekNavigationAnimation(_ enabled: Bool) throws {
        try commit { $0.animateWeekNavigation = enabled }
    }

    public func saveQuickPlanCreation(_ enabled: Bool) throws {
        try commit { $0.allowQuickPlans = enabled }
    }
}
