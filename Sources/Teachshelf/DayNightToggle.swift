// Native interpretation of Teftelkin's MEGASWITCHER-3000:
// https://codepen.io/lgmus/pen/gOBoZyd
// Appearance preferences remain owned by AppStore.

import SwiftUI

struct DayNightToggle: View {
    @Binding private var isDark: Bool
    private let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.scenePhase) private var scenePhase
    @ViewState private var isVisible = false

    init(isDark: Binding<Bool>, width: CGFloat = 100) {
        self._isDark = isDark
        self.width = width
    }

    private var shouldAnimate: Bool {
        isVisible && !reduceMotion && scenePhase == .active && controlActiveState != .inactive
    }

    var body: some View {
        Button { isDark.toggle() } label: {
            DayNightArtwork(isDark: isDark, animates: shouldAnimate)
                .frame(width: width, height: width * 0.4)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(AppearanceLiveRegion())
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .help(isDark ? "切换到浅色模式" : "切换到深色模式")
        .accessibilityLabel("日夜外观切换")
        .accessibilityValue(isDark ? "深色" : "浅色")
        .accessibilityHint("按下以切换浅色和深色模式")
    }
}
