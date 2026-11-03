import SwiftUI
import TeachshelfCore

struct PlanColorControl: View {
    @Binding var colorHex: String?
    let inheritedHex: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ColorPicker("计划颜色", selection: Binding(get: { Color(hex: colorHex ?? inheritedHex) }, set: { colorHex = $0.hexString }), supportsOpacity: false)
                Spacer()
                ChoiceMenu("预设颜色", selection: Binding(get: { colorHex ?? inheritedHex }, set: { colorHex = $0 }),
                           options: ColorPalette.themes.map { ChoiceOption(value: $0.hex, title: $0.name) }).iconOnly("paintpalette")
                TextField("HEX", text: Binding(get: { colorHex ?? inheritedHex }, set: { colorHex = $0 }))
                    .font(.system(.body, design: .monospaced)).frame(width: 100).accessibilityLabel("计划颜色 HEX")
            }
            if let hex = colorHex, RGBColor(hex: hex) == nil {
                Text("请输入六位 HEX 颜色，例如 #8058A1。").font(.caption).foregroundStyle(.red)
            }
        }
    }
}
