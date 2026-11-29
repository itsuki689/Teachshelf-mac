import SwiftUI
import UniformTypeIdentifiers

private let sidebarCourseType = UTType(exportedAs: "com.teachshelf.sidebar-course", conformingTo: .data)

struct SidebarCourseReordering: ViewModifier {
    @Environment(\.appTheme) private var theme
    @ViewState private var insertAfter: Bool?
    @Binding var draggedCourseID: UUID?
    let courseID: UUID
    let enabled: Bool
    let move: (UUID, Bool) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content
                .contentShape(Rectangle())
                .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 7))
                .onDrag {
                    draggedCourseID = courseID
                    let data = Data(courseID.uuidString.utf8)
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(forTypeIdentifier: sidebarCourseType.identifier, visibility: .ownProcess) { completion in
                        completion(data, nil)
                        return nil
                    }
                    return provider
                }
                .onDrop(of: [sidebarCourseType], delegate: SidebarCourseDrop(
                    courseID: courseID, draggedCourseID: $draggedCourseID, insertAfter: $insertAfter, move: move))
                .overlay(alignment: insertAfter == true ? .bottom : .top) {
                    if insertAfter != nil, let draggedCourseID, draggedCourseID != courseID {
                        Capsule().fill(theme.ink).frame(height: 2)
                            .offset(y: insertAfter == true ? 2 : -2)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            content
        }
    }
}

private struct SidebarCourseDrop: DropDelegate {
    let courseID: UUID
    @Binding var draggedCourseID: UUID?
    @Binding var insertAfter: Bool?
    let move: (UUID, Bool) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggedCourseID != nil && draggedCourseID != courseID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info) else { return DropProposal(operation: .cancel) }
        insertAfter = info.location.y >= CourseSidebarRow.height / 2
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { insertAfter = nil }

    func performDrop(info: DropInfo) -> Bool {
        insertAfter = nil
        guard let sourceID = draggedCourseID, sourceID != courseID else { return false }
        draggedCourseID = nil
        move(sourceID, info.location.y >= CourseSidebarRow.height / 2)
        return true
    }
}

struct LibraryShortcut: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hovered = false
    let title: String
    let symbol: String
    let selected: Bool
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? theme.ink : Color.primary.opacity(0.8))
                .scaleEffect(hovered && !reduceMotion ? 1.06 : 1)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? theme.selection : (hovered ? theme.ink.opacity(0.06) : .clear), in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? theme.ink.opacity(0.18) : .clear, lineWidth: 1) }
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
            .accessibilityLabel(title)
            .accessibilityValue(selected ? "当前视图" : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(hint)
    }
}

struct SidebarDestinationButton: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hovered = false
    let title: String
    let symbol: String
    let selected: Bool
    let count: Int?
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if compact {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 15, weight: selected ? .semibold : .regular))
                        Text(title).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1)
                    }.frame(maxWidth: .infinity)
                } else { HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 14 : 17, weight: selected ? .semibold : .regular))
                    .frame(width: compact ? 16 : 18)
                Text(title).lineLimit(1).layoutPriority(1)
                Spacer(minLength: compact ? 0 : 4)
                if let count, count > 0 { Text("\(count)").font(.caption).foregroundStyle(.secondary) }
                } }
            }.font(.system(size: 13, weight: selected ? .semibold : .regular))
                .padding(.horizontal, compact ? 2 : 10).frame(height: compact ? 48 : 36)
                .foregroundStyle(.primary)
                .background(selected ? theme.selection : (hovered ? theme.ink.opacity(0.06) : .clear), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
            .accessibilityLabel(title)
            .accessibilityValue(selected ? "当前页面" : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
