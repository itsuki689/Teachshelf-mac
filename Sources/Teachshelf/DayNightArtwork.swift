import AppKit
import QuartzCore
import SwiftUI
import TeachshelfCore

/// SwiftUI owns the button and preference; the compositor owns every animation frame.
struct DayNightArtwork: NSViewRepresentable {
    let isDark: Bool
    let animates: Bool

    func makeNSView(context: Context) -> DayNightArtworkView { DayNightArtworkView() }
    func updateNSView(_ view: DayNightArtworkView, context: Context) {
        view.update(isDark: isDark, animates: animates)
    }
    static func dismantleNSView(_ view: DayNightArtworkView, coordinator: ()) { view.stop() }
}

@MainActor final class DayNightArtworkView: NSView {
    private let canvas = CALayer()
    private let sky = CALayer()
    private let backClouds = CALayer()
    private let frontClouds = CALayer()
    private let stars = CALayer()
    private let halo = CALayer()
    private let orb = CALayer()
    private let moon = CALayer()
    private let lowerShadow = CALayer()
    private var target: Bool?
    private var animates = false
    private var running = true
    private var transitions: [(CALayer, String)] = []

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 40))
        let root = CALayer()
        root.isGeometryFlipped = true
        layer = root
        wantsLayer = true
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        withoutActions {
            canvas.bounds = CGRect(x: 0, y: 0, width: 250, height: 100)
            canvas.anchorPoint = .zero
            root.addSublayer(canvas)
            buildArtwork()
            setRunning(false)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        withoutActions {
            canvas.position = .zero
            canvas.setAffineTransform(CGAffineTransform(scaleX: bounds.width / 250, y: bounds.height / 100))
        }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshActivity()
    }
    override func viewDidHide() { super.viewDidHide(); refreshActivity() }
    override func viewDidUnhide() { super.viewDidUnhide(); refreshActivity() }

    func update(isDark: Bool, animates: Bool) {
        self.animates = animates
        refreshActivity()
        guard target != isDark else { return }
        let animated = target != nil && running
        target = isDark
        withoutActions {
            change(sky, "backgroundColor", color(isDark ? "#1C202C" : "#397AB0"), animated)
            change(backClouds, "position.y", isDark ? 180.0 : 50.0, animated)
            change(backClouds, "opacity", isDark ? 0.0 : 1.0, animated)
            change(frontClouds, "position.y", isDark ? 150.0 : 50.0, animated)
            change(frontClouds, "opacity", isDark ? 0.0 : 1.0, animated)
            change(stars, "position.y", isDark ? 50.0 : -100.0, animated)
            change(stars, "opacity", isDark ? 1.0 : 0.0, animated)
            change(halo, "position.x", isDark ? 200.0 : 50.0, animated)
            change(orb, "position.x", isDark ? 200.0 : 50.0, animated)
            change(moon, "position.x", isDark ? 40.0 : 124.0, animated)
            change(moon, "transform.rotation.z", isDark ? 0.0 : 50 * Double.pi / 180, animated)
            change(lowerShadow, "shadowOpacity", isDark ? 0.18 : 0.95, animated)
        }
    }

    func stop() { animates = false; refreshActivity() }

    private func refreshActivity() {
        withoutActions {
            setRunning(animates && window != nil && !isHiddenOrHasHiddenAncestor)
            if !running {
                // Reduced motion/inactive controls show the latest target immediately.
                for (layer, key) in transitions { layer.removeAnimation(forKey: key) }
            }
        }
    }

    private func setRunning(_ value: Bool) {
        guard value != running else { return }
        if value {
            let paused = canvas.timeOffset
            canvas.speed = 1; canvas.timeOffset = 0; canvas.beginTime = 0
            canvas.beginTime = canvas.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else {
            let paused = canvas.convertTime(CACurrentMediaTime(), from: nil)
            canvas.speed = 0; canvas.timeOffset = paused
        }
        running = value
    }

    private func change(_ layer: CALayer, _ keyPath: String, _ value: Any, _ animated: Bool) {
        let key = "appearance.\(keyPath)"
        // Reversals begin at the visible position, not the previous destination.
        let from = layer.presentation()?.value(forKeyPath: keyPath)
            ?? (layer.animation(forKey: key) as? CABasicAnimation)?.fromValue
            ?? layer.value(forKeyPath: keyPath)
        layer.setValue(value, forKeyPath: keyPath)
        if animated {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from; animation.toValue = value
            animation.duration = 0.65
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.8, 0.35, 1.08)
            layer.add(animation, forKey: key)
        } else { layer.removeAnimation(forKey: key) }
        if !transitions.contains(where: { $0.0 === layer && $0.1 == key }) { transitions.append((layer, key)) }
    }

    private func buildArtwork() {
        let bounds = canvas.bounds
        let capsule = CGPath(roundedRect: bounds, cornerWidth: 50, cornerHeight: 50, transform: nil)
        for (shadow, white, y) in [(CALayer(), false, -3.0), (lowerShadow, true, 3.0)] {
            shadow.frame = bounds
            shadow.shadowPath = capsule
            shadow.shadowColor = (white ? NSColor.white : .black).cgColor
            shadow.shadowOpacity = white ? 0.95 : 0.2
            shadow.shadowRadius = 2
            shadow.shadowOffset = CGSize(width: 0, height: y)
            canvas.addSublayer(shadow)
        }
        sky.frame = bounds; sky.cornerRadius = 50; sky.masksToBounds = true
        canvas.addSublayer(sky)
        addClouds(backClouds, back: true)
        stars.frame = bounds; stars.name = "stars"; sky.addSublayer(stars)
        addStars([(45, 15), (127, 30)], size: 13.5, period: 7)
        addStars([(115, 73)], size: 10, period: 9.1, delay: 2.8)
        addStars([(32, 34), (59, 46), (111, 29), (133, 61), (59, 86)], size: 6, period: 5.6, delay: 7)
        addStars([(34, 80), (40, 72), (101, 52)], size: 4, period: 11.2, delay: 1.4)
        halo.position = CGPoint(x: 50, y: 50); sky.addSublayer(halo)
        for diameter in [280.0, 210.0, 140.0] {
            let circle = CALayer()
            circle.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            circle.cornerRadius = diameter / 2
            circle.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor
            halo.addSublayer(circle)
        }
        orb.name = "orb"; orb.bounds = CGRect(x: 0, y: 0, width: 80, height: 80)
        orb.position = CGPoint(x: 50, y: 50)
        orb.shadowColor = NSColor.black.cgColor; orb.shadowOpacity = 0.3
        orb.shadowRadius = 5; orb.shadowOffset = CGSize(width: 4, height: 4)
        orb.shadowPath = CGPath(ellipseIn: orb.bounds, transform: nil)
        sky.addSublayer(orb)
        let surface = imageLayer(DayNightTextures.sun, frame: orb.bounds)
        surface.cornerRadius = 40; surface.masksToBounds = true; orb.addSublayer(surface)
        moon.name = "moon"; moon.frame = orb.bounds
        moon.contents = DayNightTextures.moon; moon.contentsScale = 2
        moon.cornerRadius = 40; moon.masksToBounds = true; surface.addSublayer(moon)
        let craters = CALayer(); craters.frame = orb.bounds; craters.name = "craters"; moon.addSublayer(craters)
        for tile in -1...1 {
            for (size, x, y) in [(28.0, 28.0, 47.0), (16.0, 40.0, 20.0), (16.0, 60.0, 54.0)] {
                let image = size == 28 ? DayNightTextures.largeCrater : DayNightTextures.smallCrater
                craters.addSublayer(imageLayer(image, frame: CGRect(x: x + Double(tile) * 80 - size / 2,
                                                                  y: y - size / 2, width: size, height: size)))
            }
        }
        let drift = CABasicAnimation(keyPath: "transform.translation.x")
        drift.fromValue = 0; drift.toValue = 80; drift.duration = 25; drift.repeatCount = .infinity
        drift.beginTime = craters.convertTime(CACurrentMediaTime(), from: nil)
        craters.add(drift, forKey: "ambient.drift")
        addClouds(frontClouds, back: false)
        sky.addSublayer(imageLayer(DayNightTextures.rim, frame: bounds))
    }

    private func addClouds(_ group: CALayer, back: Bool) {
        group.frame = canvas.bounds; group.name = back ? "backClouds" : "frontClouds"; sky.addSublayer(group)
        let circles: [(Double, Double, Double)] = back
            ? [(247, 37, 90), (202, 59, 50), (177, 77, 70), (147, 105, 90), (107, 101, 90), (67, 117, 90), (37, 124, 90)]
            : [(252, 59, 90), (225, 84, 70), (187, 117, 90), (152, 116, 70), (117, 109, 66), (72, 114, 70), (42, 134, 90)]
        for (x, y, size) in circles {
            let circle = CALayer()
            circle.frame = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
            circle.cornerRadius = size / 2
            circle.backgroundColor = back ? color("#A5C5DC") : NSColor.white.cgColor
            group.addSublayer(circle)
        }
        cycle(group, keyPath: "transform.scale", period: back ? 8 : 10, delay: back ? 5 : 0) { 1 + 0.025 * (1 - cos($0)) }
    }

    private func addStars(_ positions: [(Double, Double)], size: Double, period: Double, delay: Double = 0) {
        let path = CGMutablePath(), half = size / 2
        let center = CGPoint(x: half, y: half)
        path.move(to: CGPoint(x: half, y: 0))
        for point in [CGPoint(x: size, y: half), CGPoint(x: half, y: size), CGPoint(x: 0, y: half), CGPoint(x: half, y: 0)] {
            path.addQuadCurve(to: point, control: center)
        }
        path.closeSubpath()
        for (x, y) in positions {
            let star = CAShapeLayer()
            star.frame = CGRect(x: x - half, y: y - half, width: size, height: size)
            star.path = path; star.fillColor = NSColor.white.cgColor; stars.addSublayer(star)
            cycle(star, keyPath: "opacity", period: period, delay: delay) { 0.65 + 0.35 * cos($0) }
        }
    }

    private func cycle(_ layer: CALayer, keyPath: String, period: Double, delay: Double, value: (Double) -> Double) {
        // One small keyframe table is interpolated by Core Animation, with no UI timer.
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = (0...80).map { value((Double($0) / 80 + delay / period) * 2 * .pi) }
        animation.duration = period; animation.repeatCount = .infinity
        animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.setValue(animation.values?.first, forKeyPath: keyPath)
        layer.add(animation, forKey: "ambient.\(keyPath)")
    }

    private func imageLayer(_ image: CGImage?, frame: CGRect) -> CALayer {
        let result = CALayer(); result.frame = frame; result.contents = image; result.contentsScale = 2
        return result
    }
    private func color(_ hex: String) -> CGColor {
        let rgb = RGBColor(hex: hex)!
        return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1).cgColor
    }
    private func withoutActions(_ changes: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}

/// Bake the original gradients/inner shadows once, never during a theme switch.
@MainActor private enum DayNightTextures {
    static let sun = surface("#F2C426")
    static let moon = surface("#C5C8CF")
    static let largeCrater = crater(28)
    static let smallCrater = crater(16)
    static let rim = render(Color.clear.frame(width: 250, height: 100)
        .overlay {
            Capsule().stroke(.black.opacity(0.5), lineWidth: 8)
                .blur(radius: 5).offset(y: 5).clipShape(Capsule())
        }
        .overlay {
            Capsule().stroke(.black.opacity(0.3), lineWidth: 8)
                .blur(radius: 9).offset(y: -5).clipShape(Capsule())
        })

    private static func surface(_ hex: String) -> CGImage? {
        render(Circle().fill(Color(hex: hex)
            .shadow(.inner(color: .black.opacity(0.4), radius: 5, x: -2, y: -2))
            .shadow(.inner(color: .white.opacity(0.9), radius: 5, x: 2, y: 2)))
            .frame(width: 80, height: 80))
    }
    private static func crater(_ size: CGFloat) -> CGImage? {
        render(Circle().fill(RadialGradient(stops: [
            .init(color: Color(hex: "#969DB0"), location: 0),
            .init(color: Color(hex: "#969DB0"), location: 0.72),
            .init(color: Color(hex: "#798090"), location: 0.9),
            .init(color: Color(hex: "#818899").opacity(0), location: 1)
        ], center: .center, startRadius: 0, endRadius: size / 2)).frame(width: size, height: size))
    }
    private static func render(_ view: some View) -> CGImage? {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 2
        return renderer.cgImage
    }
}
