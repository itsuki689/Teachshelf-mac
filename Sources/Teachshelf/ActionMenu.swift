import AppKit
import SwiftUI

struct ActionMenuItem {
    let title: String
    var symbol: String = ""
    var checked = false
    var destructive = false
    var separatorBefore = false
    let action: () -> Void
}

/// Command menus share the choice menu's surface, row sizing and dismissal behavior.
struct ActionMenu: View {
    let title: String
    let symbol: String
    var iconOnly = true
    let items: [ActionMenuItem]
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15))
                if !iconOnly { Text(title).font(.system(size: DropdownMenuMetrics.regularFontSize)) }
            }.padding(.horizontal, 10).frame(height: 32)
        }
        .buttonStyle(WorkspaceControlStyle())
        .accessibilityLabel(title).help(title)
        .onKeyPress(.downArrow) { presented = true; return .handled }
        .background {
            SolidChoicePopup(isPresented: $presented, title: title,
                             size: CGSize(width: DropdownMenuMetrics.contentWidth(titles: items.map(\.title), fontSize: DropdownMenuMetrics.regularFontSize, leadingWidth: items.contains { !$0.symbol.isEmpty } ? 16 : 0),
                                          height: min(330, CGFloat(items.count * 32 + items.filter(\.separatorBefore).count * 9 + 12))),
                             surface: .controlBackgroundColor,
                             content: ActionMenuList(items: items) { presented = false }
                                .environment(\.appTheme, theme).environment(\.colorScheme, colorScheme))
        }
    }
}

struct ActionMenuList: View {
    let items: [ActionMenuItem]
    let dismiss: () -> Void
    @Environment(\.appTheme) private var theme
    @ViewState private var highlighted = 0
    private var hasSymbols: Bool { items.contains { !$0.symbol.isEmpty } }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(items.indices, id: \.self) { index in
                        let item = items[index]
                        if item.separatorBefore { Divider().padding(.vertical, 4) }
                        Button { choose(index) } label: {
                            HStack(spacing: 8) {
                                if hasSymbols {
                                    Image(systemName: item.symbol.isEmpty ? "circle" : item.symbol)
                                        .font(.system(size: 12)).frame(width: 16)
                                        .opacity(item.symbol.isEmpty ? 0 : 1)
                                }
                                Text(item.title).font(.system(size: DropdownMenuMetrics.regularFontSize)).lineLimit(1)
                                Spacer(minLength: 0)
                            }.foregroundStyle(item.destructive ? Color.red : (item.checked ? theme.ink : .primary))
                                .padding(.horizontal, 9).frame(height: 30)
                                .background(highlighted == index || item.checked ? theme.selection : .clear, in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).onHover { if $0 { highlighted = index } }
                            .accessibilityLabel(item.title).accessibilityValue(item.checked ? "已选中" : "").id(index)
                            .accessibilityAddTraits(item.checked ? .isSelected : [])
                    }
                }.padding(6)
            }.onChange(of: highlighted) { _, index in proxy.scrollTo(index) }
        }.background(Color(nsColor: .controlBackgroundColor))
            .background(ChoiceListKeyboardTarget { event in
                guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
                switch event.keyCode {
                case 125: highlighted = min(highlighted + 1, items.count - 1)
                case 126: highlighted = max(0, highlighted - 1)
                case 36, 76, 49: choose(highlighted)
                case 53: dismiss()
                default: return false
                }
                return true
            })
    }
    private func choose(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let action = items[index].action
        dismiss()
        DispatchQueue.main.async(execute: action)
    }
}
