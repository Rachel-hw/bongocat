import AppKit
import QuartzCore

final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Passive decoration only: no activation, key status, event taps, mouse moves,
/// or click handlers. The original application keeps every input event.
final class ChestOverlay {
    private var panels: [ReminderPanel] = []
    private var closing: DispatchWorkItem?
    private var activeKinds: Set<ChestKind> = []

    func show(_ kinds: [ChestKind], allScreens: Bool, sound: Bool, strength: ReminderStrength) {
        let combined = Set(kinds).union(activeKinds)
        close()
        activeKinds = combined
        let screens = NSScreen.screens
        let selected = screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        for screen in allScreens ? screens : selected.map({ [$0] }) ?? [] {
            let panel = ReminderPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
            panel.title = "Bongo Tap 宝箱提醒"
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            panel.animationBehavior = .none
            let view = ReminderEffectView(frame: NSRect(origin: .zero, size: screen.frame.size),
                                          kinds: combined, strength: strength)
            panel.contentView = view
            panels.append(panel)
            panel.orderFrontRegardless()
            view.animate()
        }
        if sound { NSSound(named: "Pop")?.play() }
        let task = DispatchWorkItem { [weak self] in self?.close() }
        closing = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: task)
    }

    func close() {
        closing?.cancel()
        closing = nil
        for panel in panels { panel.orderOut(nil); panel.close() }
        panels.removeAll()
        activeKinds.removeAll()
    }
}

private final class ReminderEffectView: NSView {
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var rings: [CAShapeLayer] = []

    init(frame: NSRect, kinds: Set<ChestKind>, strength: ReminderStrength) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
        // Abstract edge light keeps meetings free of game imagery or text.
        // Translucent light enters the central field of view without a card.
        let teal = NSColor(calibratedRed: 0.15, green: 0.76, blue: 0.75, alpha: 1)
        let purple = NSColor(calibratedRed: 0.66, green: 0.49, blue: 0.91, alpha: 1)
        let first = kinds == [.emote] ? purple : teal
        let second = kinds.contains(.emote) ? purple : teal
        let w = bounds.width, h = bounds.height, band = strength.band
        if strength.wash > 0 {
            let wash = CAGradientLayer()
            wash.frame = bounds
            wash.colors = [first.withAlphaComponent(strength.wash).cgColor,
                           second.withAlphaComponent(strength.wash * 0.5).cgColor]
            wash.startPoint = CGPoint(x: 0, y: 0); wash.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(wash)
        }
        let edges: [(CGRect, CGPoint, CGPoint, NSColor)] = [
            (CGRect(x: 0, y: 0, width: band, height: h), CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5), first),
            (CGRect(x: w - band, y: 0, width: band, height: h), CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5), second),
            (CGRect(x: 0, y: 0, width: w, height: band), CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), first),
            (CGRect(x: 0, y: h - band, width: w, height: band), CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0), second)
        ]
        for (frame, start, end, color) in edges {
            let glow = CAGradientLayer()
            glow.frame = frame
            glow.colors = [color.withAlphaComponent(strength.opacity).cgColor,
                           color.withAlphaComponent(strength.opacity * 0.4).cgColor,
                           color.withAlphaComponent(0).cgColor]
            glow.locations = [0, 0.4, 1]
            glow.startPoint = start; glow.endPoint = end
            layer?.addSublayer(glow)
        }
        let rim = CAShapeLayer()
        rim.path = CGPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerWidth: 16, cornerHeight: 16, transform: nil)
        rim.fillColor = nil
        rim.strokeColor = first.withAlphaComponent(0.8).cgColor
        rim.lineWidth = 4
        rim.shadowColor = first.cgColor; rim.shadowOpacity = 0.8; rim.shadowRadius = 12
        rim.shadowOffset = .zero
        layer?.addSublayer(rim)
        addCenterLight(first, second, strength: strength)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func addCenterLight(_ first: NSColor, _ second: NSColor, strength: ReminderStrength) {
        let size: CGFloat = strength == .strong ? 360 : 290
        let frame = CGRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size)
        let light = CAGradientLayer()
        light.frame = frame
        light.type = .radial
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        light.colors = [first.withAlphaComponent(0.01).cgColor,
                        first.withAlphaComponent(strength.opacity * 0.28).cgColor,
                        second.withAlphaComponent(strength.opacity * 0.18).cgColor,
                        second.withAlphaComponent(0).cgColor]
        light.locations = [0, 0.3, 0.55, 1]
        layer?.addSublayer(light)
        for index in 0..<2 {
            let ring = CAShapeLayer()
            ring.frame = frame
            ring.path = CGPath(ellipseIn: CGRect(origin: .zero, size: frame.size).insetBy(dx: 64, dy: 64), transform: nil)
            ring.fillColor = nil
            ring.strokeColor = (index == 0 ? first : second).withAlphaComponent(strength.opacity * 0.8).cgColor
            ring.lineWidth = index == 0 ? 2.5 : 1.5
            ring.shadowColor = first.cgColor; ring.shadowOpacity = 0.8; ring.shadowRadius = 16
            ring.shadowOffset = .zero
            if index == 1 { ring.transform = CATransform3DMakeScale(0.8, 0.8, 1) }
            layer?.addSublayer(ring)
            rings.append(ring)
        }
    }

    func animate() {
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = reduceMotion ? [0, 0.8, 0.8, 0] : [0, 1, 0.35, 0.95, 0]
        opacity.keyTimes = reduceMotion ? [0, 0.15, 0.8, 1] : [0, 0.2, 0.45, 0.7, 1]
        opacity.duration = 4
        opacity.calculationMode = .linear
        layer?.opacity = 0
        layer?.add(opacity, forKey: "appearance")
        guard !reduceMotion else { return }
        for (index, ring) in rings.enumerated() {
            let expand = CABasicAnimation(keyPath: "transform.scale")
            expand.fromValue = index == 0 ? 0.7 : 0.4
            expand.toValue = index == 0 ? 1.2 : 1.05
            expand.duration = 4
            expand.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.add(expand, forKey: "expand")
        }
    }
}
