import SwiftUI
import TeachshelfCore

/// Folders occupy the same grid cell as file covers, at every folder depth.
struct MaterialFolderCoverCard: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hovered = false
    let folder: MaterialFolder
    let count: Int
    let color: Color
    let selected: Bool
    let editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            RoundedRectangle(cornerRadius: 10)
                .fill(color.opacity(theme.isDark ? 0.16 : 0.08))
                .overlay {
                    Image(systemName: "folder.fill").font(.system(size: 76, weight: .light)).foregroundStyle(color)
                        .offset(y: hovered && !reduceMotion ? -3 : 0)
                }
                .frame(height: 205)
                .overlay(alignment: .topLeading) {
                    if editing {
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16)).foregroundStyle(selected ? color : .secondary).padding(8)
                    }
                }
            Text(folder.name).font(.system(size: 13, weight: .medium)).lineLimit(2)
                .frame(height: 34, alignment: .topLeading)
            Text("\(folder.isMissing == true ? "位置丢失 · " : "")\(count) 份资料")
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }.padding(10)
            .background(selected ? color.opacity(theme.isDark ? 0.22 : 0.12) : (hovered ? theme.ink.opacity(0.035) : .clear), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? color.opacity(0.65) : (hovered ? theme.ink.opacity(0.2) : .clear), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
    }
}
