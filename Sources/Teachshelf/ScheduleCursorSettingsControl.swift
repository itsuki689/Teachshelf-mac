import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers
import TeachshelfCore

struct ScheduleCursorSettingsControl: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft = ScheduleCursorSettings.default
    @ViewState private var hexInput = ScheduleCursorSettings.default.colorHex
    @ViewState private var editingRoot: URL?

    var body: some View {
        SecondaryPanel(title: "当前时间游标", subtitle: "自定义计划中的时间标记", symbol: "clock",
                       width: 520, height: 600) {
            Form {
                Section("样式与预览") { styleControls }
                Section("颜色与头像") {
                    colorControls.disabled(draft.style == .hidden)
                    avatarControls.disabled(draft.style != .avatar)
                }
                Section("更新时间") { refreshControls.disabled(draft.style == .hidden) }
            }.formStyle(.grouped).disabled(store.isBusy)
        } actions: {
            Text("保存后生效；取消会放弃更改。").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("保存", action: finish)
                .appPrimaryButton().keyboardShortcut(.defaultAction)
                .disabled(store.isBusy || RGBColor(hex: hexInput) == nil || !draft.isValid)
                .accessibilityIdentifier("schedule.cursor.done")
        }
        .accessibilityIdentifier("schedule.cursor.panel")
        .dismissColorPanelAutomatically()
        .secondaryPanelDismissDisabled(store.isBusy)
        .onAppear(perform: synchronize)
        .onChange(of: store.repository.root) { _, _ in synchronize() }
        .onChange(of: store.state.scheduleCursor) { _, _ in synchronize() }
    }

    private var styleControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("样式", selection: Binding(get: { draft.style }, set: { applyHex(); draft.style = $0 })) {
                ForEach(ScheduleCursorStyle.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("schedule.cursor.style")
            // Keep every row in place so the panel and its controls do not move
            // when changing styles, refresh options, or avatar availability.
            ZStack {
                if draft.style == .hidden {
                    Text("游标已隐藏").font(.caption).foregroundStyle(.secondary)
                } else {
                    ScheduleTimeCursor(settings: draft, date: Date())
                }
            }
            .frame(maxWidth: .infinity).frame(height: 24)
            .padding(.horizontal, 8).padding(.vertical, 10)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
        }
    }

    private var colorControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                ColorPicker("颜色", selection: Binding(get: { Color(hex: draft.colorHex) }, set: {
                    draft.colorHex = $0.hexString; hexInput = draft.colorHex
                }), supportsOpacity: false).accessibilityIdentifier("schedule.cursor.color")
                TextField("#D95763", text: $hexInput).font(.system(.callout, design: .monospaced))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 100)
                    .onChange(of: hexInput) { _, value in
                        if let color = RGBColor(hex: value) { draft.colorHex = color.hex }
                    }
                    .onSubmit { applyHex() }
                    .accessibilityLabel("游标颜色 HEX").accessibilityIdentifier("schedule.cursor.hex")
            }
            Text("请输入六位 HEX 颜色。").font(.caption).foregroundStyle(.red)
                .opacity(RGBColor(hex: hexInput) == nil ? 1 : 0)
                .accessibilityHidden(RGBColor(hex: hexInput) != nil)
        }
    }

    private var avatarControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("选择头像…", action: chooseAvatar).accessibilityIdentifier("schedule.cursor.avatar")
                Button("移除头像") { draft.avatarPNG = nil }
                    .disabled(draft.avatarPNG == nil)
                    .accessibilityIdentifier("schedule.cursor.remove-avatar")
            }
            Text("头像用于头像圆框线；未选择时显示空心圆框。头像随资料库保存。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var refreshControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChoiceMenu("更新时间", selection: Binding(get: { draft.refresh }, set: { applyHex(); draft.refresh = $0 }),
                       options: ScheduleCursorRefresh.allCases.map { ChoiceOption(value: $0, title: $0.title) })
                .accessibilityIdentifier("schedule.cursor.refresh")
            Text(draft.refresh == .everyMinute ? "启动时读取当前时间，此后每到整分钟刷新；按北京时间显示。" : "固定显示本次启动时的时间，下次启动时更新。")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finish() {
        guard !store.isBusy, editingRoot == store.repository.root, RGBColor(hex: hexInput) != nil else { return }
        applyHex()
        guard draft.isValid else { return }
        do {
            if draft != store.state.scheduleCursor {
                try store.repository.saveScheduleCursor(draft)
                store.reload()
            }
            dismiss()
        } catch { store.report(error) }
    }

    private func synchronize() {
        editingRoot = store.repository.root
        draft = store.state.scheduleCursor; hexInput = draft.colorHex
    }
    private func applyHex() {
        if let color = RGBColor(hex: hexInput) { draft.colorHex = color.hex; hexInput = color.hex }
    }
    private func chooseAvatar() {
        let root = store.repository.root
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]; panel.allowsMultipleSelection = false
        panel.message = "选择时间游标头像，图片会缩小后保存在当前资料库中。"
        guard panel.runModal() == .OK, let url = panel.url, root == store.repository.root else { return }
        do { draft.avatarPNG = try ScheduleCursorAvatar.thumbnail(at: url) }
        catch { store.report(error) }
    }
}

enum ScheduleCursorAvatar {
    static func thumbnail(at url: URL) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { throw LibraryError.invalidInput("无法读取这张图片，请选择另一张图片。") }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw LibraryError.invalidInput("无法保存头像。")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), data.length <= ScheduleCursorSettings.maximumAvatarBytes else {
            throw LibraryError.invalidInput("头像处理失败，请选择另一张图片。")
        }
        return data as Data
    }
}
