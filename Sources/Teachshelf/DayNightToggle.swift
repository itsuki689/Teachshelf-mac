// Native interpretation of Teftelkin's MEGASWITCHER-3000:
// https://codepen.io/lgmus/pen/gOBoZyd
// Appearance preferences remain owned by AppStore.

import SwiftUI

struct DayNightToggle: View {
    let isDark: Bool
    let selectedMode: String
    let selectMode: (String) -> Void
    var width: CGFloat = 100
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.scenePhase) private var scenePhase
    @ViewState private var isVisible = false

    private var shouldAnimate: Bool {
        isVisible && !reduceMotion && scenePhase == .active && controlActiveState != .inactive
    }

    var body: some View {
        DayNightButton(isDark: isDark, selectedMode: selectedMode, animates: shouldAnimate, selectMode: selectMode)
            .frame(width: width, height: width * 0.4)
            .background(AppearanceLiveRegion())
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
    }
}
