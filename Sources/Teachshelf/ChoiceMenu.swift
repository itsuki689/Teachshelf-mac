import SwiftUI
import AppKit
import TeachshelfCore

struct CourseMenu: View {
    @Binding var selection: UUID?
    let courses: [Course]
    var emptyTitle = "所有课程"
    var title = "课程"

    var body: some View {
        ChoiceMenu(title, selection: $selection, options:
            [ChoiceOption(value: nil as UUID?, title: emptyTitle)] + courses.map {
                ChoiceOption(value: Optional($0.id), title: $0.name + ($0.isArchived ? "（已归档）" : ""))
            })
    }
}

struct ChoiceOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }
}

enum DropdownMenuMetrics {
    static let regularFontSize: CGFloat = 13
    static let compactFontSize: CGFloat = 12

    static func contentWidth(titles: [String], fontSize: CGFloat, leadingWidth: CGFloat = 12) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize)
        let textWidth = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        // Both HStack gaps count: icon → text and text → trailing spacer.
        return ceil(textWidth + 12 + 18 + leadingWidth + 16)
    }
}

/// Shared opaque dropdown with checked choices, hover feedback and keyboard navigation.
struct ChoiceMenu<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [ChoiceOption<Value>]
    let compact: Bool
    var symbol: String?
    var isActive = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @ViewState private var isPresented = false

    init(_ title: String, selection: Binding<Value>, options: [ChoiceOption<Value>], compact: Bool = false) {
        self.title = title
        self._selection = selection
        self.options = options
        self.compact = compact
    }

    func iconOnly(_ symbol: String, active: Bool = false) -> Self {
        var copy = self
        copy.symbol = symbol
        copy.isActive = active
        return copy
    }

    private var selectedTitle: String { options.first { $0.value == selection }?.title ?? title }
    private var surface: Color { Color(nsColor: .controlBackgroundColor) }
    private var fontSize: CGFloat { compact ? DropdownMenuMetrics.compactFontSize : DropdownMenuMetrics.regularFontSize }

    var body: some View {
        Button { isPresented.toggle() } label: {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 15))
                        .foregroundStyle(isActive ? theme.ink : Color.primary)
                } else {
                    Text(selectedTitle).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .font(.system(size: fontSize))
            .padding(.horizontal, 10)
            .frame(maxWidth: symbol == nil ? .infinity : nil, minHeight: compact ? 28 : 32)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(WorkspaceControlStyle())
        .disabled(options.isEmpty)
        .background {
            SolidChoicePopup(isPresented: $isPresented, title: title,
                             size: CGSize(width: DropdownMenuMetrics.contentWidth(titles: options.map(\.title), fontSize: fontSize),
                                          height: min(CGFloat(options.count) * 32 + 10, 330)),
                             surface: NSColor(surface),
                             content: SolidChoiceList(title: title, selection: $selection, options: options, fontSize: fontSize) { isPresented = false }
                                .background(surface)
                                .environment(\.appTheme, theme)
                                .environment(\.colorScheme, colorScheme))
        }
        .onKeyPress(.downArrow) { isPresented = true; return .handled }
        .onKeyPress(.upArrow) { isPresented = true; return .handled }
        .accessibilityLabel(title)
        .accessibilityValue(selectedTitle)
        .accessibilityHint("展开选项，使用上下方向键和回车选择")
        .help("\(title)：\(selectedTitle)")
    }
}

struct SolidChoiceList<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [ChoiceOption<Value>]
    let fontSize: CGFloat
    let dismiss: () -> Void

    @Environment(\.appTheme) private var theme
    @ViewState private var highlighted = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                        Button { choose(option) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .opacity(selection == option.value ? 1 : 0)
                                    .frame(width: 12)
                                Text(option.title).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: fontSize))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .frame(height: 30)
                            .background(highlighted == index ? theme.selection : .clear, in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in if hovering { highlighted = index } }
                        .accessibilityLabel(option.title)
                        .accessibilityValue(selection == option.value ? "已选中" : "")
                        .accessibilityAddTraits(selection == option.value ? .isSelected : [])
                        .help(option.title)
                        .id(option.id)
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: .infinity)
            .onChange(of: highlighted) { _, index in
                if options.indices.contains(index) { proxy.scrollTo(options[index].id) }
            }
            .onAppear {
                highlighted = options.firstIndex { $0.value == selection } ?? 0
                if options.indices.contains(highlighted) { proxy.scrollTo(options[highlighted].id) }
            }
        }
        .background(ChoiceListKeyboardTarget(handleKey: handleKey))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func choose(_ option: ChoiceOption<Value>) {
        selection = option.value
        dismiss()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.keyCode {
        case 125: highlighted = min(highlighted + 1, options.count - 1)
        case 126: highlighted = max(highlighted - 1, 0)
        case 36, 76, 49:
            if options.indices.contains(highlighted) { choose(options[highlighted]) }
        case 53: dismiss()
        default: return false
        }
        return true
    }
}

/// Give the choice window its own responder instead of the sidebar's arrow handler.
struct ChoiceListKeyboardTarget: NSViewRepresentable {
    let handleKey: (NSEvent) -> Bool

    func makeNSView(context: Context) -> ChoiceKeyView {
        let view = ChoiceKeyView()
        view.handleKey = handleKey
        return view
    }

    func updateNSView(_ view: ChoiceKeyView, context: Context) { view.handleKey = handleKey }

    final class ChoiceKeyView: NSView {
        var handleKey: ((NSEvent) -> Bool)?
        private var keyMonitor: Any?
        override var acceptsFirstResponder: Bool { true }
        override var needsPanelToBecomeKey: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
            guard window != nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.window?.isVisible == true else { return event }
                return self.handleKey?(event) == true ? nil : event
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeKey()
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            if handleKey?(event) != true { super.keyDown(with: event) }
        }

        deinit {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }
    }
}
