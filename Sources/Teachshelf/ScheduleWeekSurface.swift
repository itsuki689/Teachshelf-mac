import AppKit
import QuartzCore
import SwiftUI
import TeachshelfCore

/// SwiftUI prepares pixels only when content changes. Scroll events never enter
/// the view-update/layout pipeline: they translate one composited layer.
struct ScheduleWeekSurface: NSViewRepresentable {
    let slide: ScheduleWeekSlide
    let selection: ScheduleSelection
    let store: AppStore
    let theme: AppTheme
    let adjusting: Bool
    let date: Date
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> WeekMotionView { WeekMotionView() }
    func updateNSView(_ view: WeekMotionView, context: Context) {
        slide.surface = view
        view.slide = slide
        let key = WeekMotionView.Context(state: store.state, source: theme.source, ink: theme.inkRGB,
            dark: theme.isDark, contrast: contrast == .increased, adjusting: adjusting, reduceMotion: reduceMotion,
            minute: Int(date.timeIntervalSince1970 / 60))
        view.configure(context: key, selection: selection) { selection, size, scale in
            let content = ScheduleWeekView(selection: selection, adjusting: .constant(adjusting),
                onMeeting: { _ in }, onPlan: { _ in }, onCreate: { _, _ in }, staticPreview: true, previewDate: date)
                .frame(width: size.width, height: size.height)
                .background(Color(nsColor: .textBackgroundColor))
                .environmentObject(store).environment(\.appTheme, theme)
                .environment(\.colorScheme, theme.isDark ? .dark : .light)
                .environment(\.calendar, TimetableTerm.academicCalendar)
                .environment(\.timeZone, TimetableTerm.academicCalendar.timeZone)
            let renderer = ImageRenderer(content: content)
            renderer.proposedSize = ProposedViewSize(size); renderer.scale = scale; renderer.isOpaque = true
            return renderer.cgImage
        }
    }
    static func dismantleNSView(_ view: WeekMotionView, coordinator: ()) { view.detach() }
}

@MainActor final class WeekMotionView: NSView {
    struct Context: Equatable {
        let state: LibraryState
        let source: TeachshelfCore.RGBColor
        let ink: TeachshelfCore.RGBColor
        let dark: Bool
        let contrast: Bool
        let adjusting: Bool
        let reduceMotion: Bool
        let minute: Int

        func hasSameContent(as other: Context) -> Bool {
            state == other.state && source == other.source && ink == other.ink && dark == other.dark
                && contrast == other.contrast && adjusting == other.adjusting && reduceMotion == other.reduceMotion
        }
    }
    struct PageKey: Hashable {
        let date: Date
        let week: Int
        let term: UUID?
        let course: UUID?
        let courses: Bool
        let tasks: Bool
        let filter: String
        let selected: String?
        let previewStart: Int?
        let previewEnd: Int?
        @MainActor init(_ selection: ScheduleSelection) {
            date = selection.selectedDate; week = selection.floatingWeek; term = selection.termID
            course = selection.courseID; courses = selection.showsCourses; tasks = selection.showsTasks
            filter = selection.planFilter.rawValue; selected = selection.selectedEventID
            previewStart = selection.timePreview?.start; previewEnd = selection.timePreview?.end
        }
    }
    weak var slide: ScheduleWeekSlide?
    let strip = CALayer()
    private let tiles = [CALayer(), CALayer(), CALayer()]
    private var context: Context?
    private var desired: [ScheduleSelection] = []
    private var desiredKeys: [PageKey] = []
    private var cache: [PageKey: CGImage] = [:]
    private var staleClockKeys: Set<PageKey> = []
    private var shown: [PageKey?] = [nil, nil, nil]
    private var render: ((ScheduleSelection, CGSize, CGFloat) -> CGImage?)?
    private var preparation: Task<Void, Never>?
    private struct PendingMotion {
        let pages: [ScheduleSelection]
        let ready: @MainActor () -> Void
    }
    private var pendingMotion: PendingMotion?
    private var generation = UUID()
    private var animationID = UUID()
    private var completionDelegate: WeekMotionCompletion?
    private var preparedSize = CGSize.zero
    private var preparedScale: CGFloat = 0
    private var invalidateAfterMotion = false
    private(set) var rasterizationCount = 0
    private(set) var moving = false
    private var tracking = false
    var isPrepared: Bool { desiredKeys.prefix(3).allSatisfy { cache[$0] != nil } && !desiredKeys.isEmpty }
    var cachedPageCount: Int { cache.count }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { moving && bounds.contains(point) ? self : nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer(); root.isGeometryFlipped = true; root.masksToBounds = true
        layer = root; wantsLayer = true
        // AppKit owns the backing layer's clipping. Its macOS 14+ default is
        // false and can overwrite masksToBounds when the view joins a window.
        clipsToBounds = true
        strip.isHidden = true; root.addSublayer(strip)
        for tile in tiles { tile.contentsGravity = .resize; strip.addSublayer(tile) }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func configure(context: Context, selection: ScheduleSelection,
                   render: @escaping (ScheduleSelection, CGSize, CGFloat) -> CGImage?) {
        self.render = render
        let changed = self.context != context
        let onlyClockChanged = changed && self.context?.hasSameContent(as: context) == true
        self.context = context
        let copies = [0, -1, 1, -2, 2].map { offset in
            let copy = selection.copyForWeekTransition()
            if offset != 0 { copy.shift(offset, in: context.state) }
            return copy
        }
        let keys = copies.map(PageKey.init)
        if onlyClockChanged {
            // A minute tick must not turn a warm cache into a cold gesture.
            // Keep the previous frame usable until its replacement is ready.
            preparation?.cancel(); preparation = nil; generation = UUID()
            staleClockKeys.formUnion(cache.keys)
        } else if changed {
            if pendingMotion != nil { slide?.finish(); invalidate() }
            else if moving { invalidateAfterMotion = true }
            else { invalidate() }
        }
        if keys != desiredKeys {
            preparation?.cancel(); preparation = nil; generation = UUID()
            desired = copies; desiredKeys = keys
            cache = cache.filter { keys.contains($0.key) || shown.contains($0.key) }
        }
        prepareWhenIdle()
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        if bounds.size != preparedSize || scale != preparedScale {
            slide?.finish(); invalidate()
            preparedSize = bounds.size; preparedScale = scale
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // Assigning frame while transformed would counteract the translation
        // when the committed live week lays out underneath the overlay.
        strip.bounds = CGRect(origin: .zero, size: bounds.size)
        strip.position = CGPoint(x: bounds.midX, y: bounds.midY)
        for (index, tile) in tiles.enumerated() {
            tile.frame = CGRect(x: CGFloat(index - 1) * bounds.width, y: 0, width: bounds.width, height: bounds.height)
            tile.contentsScale = scale
        }
        CATransaction.commit()
        prepareWhenIdle()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            // SwiftUI can temporarily detach and reattach the same native view
            // without another updateNSView. Only dismantling releases render.
            preparation?.cancel(); preparation = nil; generation = UUID()
            slide?.finish(); stop(prepare: false)
        } else { needsLayout = true; prepareWhenIdle() }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties(); needsLayout = true
    }

    private func invalidate() {
        preparation?.cancel(); preparation = nil; generation = UUID()
        cache.removeAll(); staleClockKeys.removeAll(); stop(prepare: false)
    }
    private func prepareWhenIdle() {
        guard (!tracking || pendingMotion != nil), !invalidateAfterMotion, preparation == nil, window != nil, preparedSize.width > 1,
              preparedSize.height > 1, let render, !desired.isEmpty,
              context?.state.animateWeekNavigation == true, context?.reduceMotion == false else { return }
        // A gesture can arrive before updateNSView catches up with the logical
        // week. Prepare its explicit pages, not the previous SwiftUI selection.
        let requested = pendingMotion?.pages ?? desired
        guard pendingMotion != nil || requested.contains(where: { cache[PageKey($0)] == nil || staleClockKeys.contains(PageKey($0)) }) else { return }
        // Populate newly exposed weeks before refreshing minute-old frames.
        let pages = requested.filter { cache[PageKey($0)] == nil }
            + (pendingMotion == nil ? requested.filter { cache[PageKey($0)] != nil && staleClockKeys.contains(PageKey($0)) } : [])
        let token = generation, size = preparedSize, scale = preparedScale
        preparation = Task { @MainActor [weak self] in
            // Let the live canvas draw first, then pre-render one page per turn.
            await Task.yield()
            for page in pages {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                guard !self.tracking || self.pendingMotion != nil else { self.preparation = nil; return }
                let key = PageKey(page)
                if self.cache[key] == nil || self.staleClockKeys.contains(key) {
                    var pixels: CGImage?
                    self.effectiveAppearance.performAsCurrentDrawingAppearance { pixels = render(page, size, scale) }
                    if let pixels {
                        self.cache[key] = pixels; self.staleClockKeys.remove(key); self.rasterizationCount += 1
                    }
                }
                if self.resumePreparedMotion() { return }
                try? await Task.sleep(for: .milliseconds(12))
            }
            guard let self, self.generation == token else { return }
            self.preparation = nil
            _ = self.resumePreparedMotion()
        }
    }

    /// Missing pages never turn an animated gesture into an immediate date
    /// change. Render outside the input callback, then replay its latest input.
    func prepareForMotion(origin: ScheduleSelection, before: ScheduleSelection?, after: ScheduleSelection?,
                          ready: @escaping @MainActor () -> Void) {
        pendingMotion = PendingMotion(pages: [origin, before, after].compactMap { $0 }, ready: ready)
        prepareWhenIdle()
    }

    private func resumePreparedMotion() -> Bool {
        guard let pending = pendingMotion, pending.pages.allSatisfy({ cache[PageKey($0)] != nil }) else { return false }
        pendingMotion = nil; preparation = nil
        pending.ready()
        return true
    }

    /// Return a presentation-layer offset rebased onto the new logical week,
    /// so grabbing a settling page does not snap it to an endpoint.
    func begin(origin: ScheduleSelection, before: ScheduleSelection?, after: ScheduleSelection?) -> CGFloat? {
        let keys = [before.map(PageKey.init), PageKey(origin), after.map(PageKey.init)]
        preparation?.cancel(); preparation = nil; generation = UUID(); pendingMotion = nil
        let presented = strip.presentation()?.transform.m41 ?? strip.transform.m41
        var offset: CGFloat = 0
        if moving, let index = shown.firstIndex(where: { $0 == keys[1] }) {
            offset = presented + CGFloat(index - 1) * bounds.width
        }
        animationID = UUID(); completionDelegate = nil; tracking = true
        // Freeze the presented pixels even when a neighbor is missing. Hiding
        // the strip here exposes the already-committed live week as a jump.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.removeAllAnimations(); strip.transform = CATransform3DMakeTranslation(presented, 0, 0)
        CATransaction.commit()
        CATransaction.flush()
        guard keys.compactMap({ $0 }).allSatisfy({ cache[$0] != nil }) else { return nil }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.transform = CATransform3DMakeTranslation(offset, 0, 0)
        for (index, key) in keys.enumerated() { tiles[index].contents = key.flatMap { cache[$0] } }
        strip.isHidden = false
        CATransaction.commit()
        shown = keys; moving = true; tracking = true
        return offset
    }

    func move(to offset: CGFloat) {
        guard moving else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.transform = CATransform3DMakeTranslation(offset, 0, 0)
        CATransaction.commit()
    }

    func settle(to target: CGFloat, velocity: Double, duration: Double, completion: @escaping @MainActor () -> Void) {
        guard moving else { completion(); return }
        let token = UUID(); animationID = token
        // begin/move may have rebased the tiles in this same input turn. While
        // tracking, the model is the latest finger position; presentation can
        // still describe the previous coordinate system for one display frame.
        let from = tracking ? strip.transform.m41 : (strip.presentation()?.transform.m41 ?? strip.transform.m41)
        let distance = Double(target - from)
        let tangent = distance == 0 ? 0 : min(3, max(0, velocity * duration / distance))
        let motion = CABasicAnimation(keyPath: "transform.translation.x")
        motion.fromValue = from; motion.toValue = target; motion.duration = duration
        motion.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, Float(tangent * 0.2), 0.65, 1)
        let delegate = WeekMotionCompletion { [weak self] in
            guard let self, self.animationID == token else { return }
            completion()
        }
        completionDelegate = delegate; motion.delegate = delegate
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.transform = CATransform3DMakeTranslation(target, 0, 0)
        strip.add(motion, forKey: "week.settle")
        CATransaction.commit()
        // Submit before the committed date makes SwiftUI rebuild the live week.
        CATransaction.flush()
        // Fingers are up: the compositor owns this animation. Prepare the next
        // neighbor now so another swipe can interrupt it without losing motion.
        tracking = false
        prepareWhenIdle()
    }

    func stop(prepare: Bool = true) {
        if pendingMotion != nil {
            preparation?.cancel(); preparation = nil; generation = UUID(); pendingMotion = nil
        }
        animationID = UUID(); completionDelegate = nil
        CATransaction.begin(); CATransaction.setDisableActions(true)
        strip.removeAllAnimations(); strip.isHidden = true; strip.transform = CATransform3DIdentity
        CATransaction.commit()
        moving = false; tracking = false; shown = [nil, nil, nil]
        if invalidateAfterMotion { cache.removeAll(); staleClockKeys.removeAll(); invalidateAfterMotion = false }
        cache = cache.filter { desiredKeys.contains($0.key) }
        staleClockKeys.formIntersection(desiredKeys)
        if prepare { prepareWhenIdle() }
    }
    func detach() {
        preparation?.cancel(); preparation = nil; generation = UUID()
        slide?.finish(); stop(prepare: false); preparation?.cancel(); preparation = nil
        cache.removeAll(); staleClockKeys.removeAll(); render = nil
    }
}

@MainActor private final class WeekMotionCompletion: NSObject, CAAnimationDelegate {
    private let completion: @MainActor () -> Void
    init(_ completion: @escaping @MainActor () -> Void) { self.completion = completion }
    nonisolated func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        guard flag else { return }
        Task { @MainActor in self.completion() }
    }
}
