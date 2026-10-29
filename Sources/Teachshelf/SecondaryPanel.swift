import SwiftUI

/// Shared chrome for secondary editing panels, presented by the parent window's sheet.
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
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 12, content: actions).padding(20)
        }
        .frame(width: width, height: height)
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
            Image(systemName: symbol).font(.title2).foregroundStyle(theme.ink)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 24).padding(.vertical, 19)
    }
}
