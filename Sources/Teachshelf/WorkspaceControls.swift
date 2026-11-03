import SwiftUI

/// One control surface for page actions and choice-menu triggers.
struct WorkspaceControlStyle: ButtonStyle {
    var primary = false
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(primary ? Color.white : Color.primary)
            .background(primary ? theme.controlAccent : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(primary ? .clear : Color.primary.opacity(0.12), lineWidth: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
            }
            .opacity(enabled ? 1 : 0.4)
    }
}

struct WorkspaceIconButton: View {
    let title: String
    let symbol: String
    var primary = false
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15))
                .frame(width: 34, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceControlStyle(primary: primary || selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(title).help(title)
    }
}
