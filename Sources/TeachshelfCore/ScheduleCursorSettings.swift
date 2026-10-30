import Foundation

public enum ScheduleCursorStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case hidden, line, avatar
    public var id: Self { self }
    public var title: String {
        switch self {
        case .hidden: return "不显示"
        case .line: return "细圆角线"
        case .avatar: return "头像圆框线"
        }
    }
}

public enum ScheduleCursorRefresh: String, Codable, CaseIterable, Identifiable, Sendable {
    // Preserve the stored value so existing libraries and rollback builds remain readable.
    case everyMinute = "tenMinutes", onLaunch
    public var id: Self { self }
    public var title: String { self == .everyMinute ? "每分钟" : "仅应用启动时" }
}

/// Small, embedded thumbnails travel with the library and its backups, without
/// depending on the original image's location or an external file permission.
public struct ScheduleCursorSettings: Codable, Hashable, Sendable {
    public var style: ScheduleCursorStyle
    public var colorHex: String
    public var refresh: ScheduleCursorRefresh
    public var avatarPNG: Data?
    public static let maximumAvatarBytes = 128 * 1024
    public static let `default` = ScheduleCursorSettings()

    public init(style: ScheduleCursorStyle = .line, colorHex: String = "#D95763",
                refresh: ScheduleCursorRefresh = .everyMinute, avatarPNG: Data? = nil) {
        self.style = style; self.colorHex = colorHex; self.refresh = refresh; self.avatarPNG = avatarPNG
    }

    public var isValid: Bool {
        guard RGBColor(hex: colorHex) != nil else { return false }
        guard let avatarPNG else { return true }
        return avatarPNG.count > 8 && avatarPNG.count <= Self.maximumAvatarBytes
            && avatarPNG.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
    }
}
