import SwiftUI

struct WorkspaceCommandBar<Actions: View, Controls: View>: View {
    let title: String
    let subtitle: String
    var countLabel: String?
    var titleAction: (() -> Void)? = nil
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var controls: () -> Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Text(title).font(.system(size: 28, weight: .bold, design: .rounded))
                            .lineLimit(1).truncationMode(.tail).help(title)
                        if let titleAction {
                            Button(action: titleAction) { Image(systemName: "ellipsis.circle").font(.system(size: 18)) }
                                .buttonStyle(.borderless).accessibilityLabel("编辑课程").help("编辑课程")
                        }
                        if let countLabel {
                            Text(countLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                actions()
            }
            controls().frame(minHeight: 32)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 14)
    }
}
