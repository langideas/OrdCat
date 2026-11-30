// OrdCat — design system (UI polish, 2026-11-30).
//
// One place for the numbers and small helpers every window uses:
//   • DS.Space / DS.Radius / DS.Layout — the 4 pt grid, corner radii, shared insets.
//   • DS.Font — the type scale (title / headline / section / body / secondary / caption).
//   • DSHitButton + NSView.dsRingContains — clickable area one ring larger than what you see,
//     the nearest button wins where two rings meet (no dead gaps, no stolen clicks).
//   • DSHoverIntent — "safe triangle" for hover popovers: moving diagonally toward an open card keeps it open.
//   • DSProgressiveBlur + NSScrollView.dsEdgeBlur — blur that fades in at scroll edges instead of a hard cut.
//   • DSSpring + DS.spring(...) — damped-spring motion that follows the pointer and can be interrupted.
//   • DSDisclosure — "高级设置" section: basics first, rarely used options folded away.
// Everything respects 减弱动态效果 (NSWorkspace.accessibilityDisplayShouldReduceMotion).

import AppKit
import QuartzCore

enum DS {
    /// Spacing tokens: a 4 pt grid.
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    /// Corner radii: chips < controls < groups/cards < the floating bubble.
    enum Radius {
        static let chip: CGFloat = 6
        static let control: CGFloat = 8
        static let group: CGFloat = 12
        static let card: CGFloat = 12
        static let bubble: CGFloat = 20
    }

    /// Shared insets and columns (settings pages, grouped rows).
    enum Layout {
        /// Left / right margin of a settings page.
        static let pageInset: CGFloat = 28
        /// Content inset inside a grouped row (label column and trailing control line up on it).
        static let rowInset: CGFloat = 16
        /// Minimum height of a grouped row.
        static let rowHeight: CGFloat = 40
        /// Width of the label column in 「标题 …… 控件」 rows.
        static let labelColumn: CGFloat = 96
    }

    /// Type scale. Secondary and caption text should also use NSColor.secondaryLabelColor.
    enum Font {
        static let titleSize: CGFloat = 22
        static let headlineSize: CGFloat = 17
        static let sectionSize: CGFloat = 13
        static let bodySize: CGFloat = 13
        static let secondarySize: CGFloat = 11.5
        static let captionSize: CGFloat = 11
        static var title: NSFont { .systemFont(ofSize: titleSize, weight: .bold) }
        static var headline: NSFont { .systemFont(ofSize: headlineSize, weight: .semibold) }
        static var section: NSFont { .systemFont(ofSize: sectionSize, weight: .semibold) }
        static var body: NSFont { .systemFont(ofSize: bodySize) }
        static var control: NSFont { .systemFont(ofSize: bodySize, weight: .medium) }
        static var secondary: NSFont { .systemFont(ofSize: secondarySize) }
        static var caption: NSFont { .systemFont(ofSize: captionSize) }
        static var captionEmphasis: NSFont { .systemFont(ofSize: captionSize, weight: .medium) }
    }

    /// Hit targets: the clickable area reaches one ring past the visible element.
    enum Hit {
        /// Extra clickable margin on each side.
        static let ring: CGFloat = 5
        /// Small icon buttons are clickable over at least this square.
        static let minSide: CGFloat = 28
    }

    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Ring to add around an element of this size: at least `ring`, more when it is smaller than `minSide`.
    static func hitOutset(for size: NSSize, ring: CGFloat = Hit.ring) -> NSSize {
        NSSize(width: max(ring, ceil((Hit.minSide - size.width) / 2)),
               height: max(ring, ceil((Hit.minSide - size.height) / 2)))
    }

    /// Distance from a point to a rectangle (0 inside).
    static func distance(_ p: NSPoint, _ r: NSRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    /// A click that started in a button's ring (outside its bounds): track it like a normal click and fire it
    /// when the mouse goes up inside the ring. Returns false when the click was inside the bounds (use super).
    @discardableResult
    static func trackRingClick(_ b: NSButton, outset: NSSize, event: NSEvent) -> Bool {
        let p0 = b.convert(event.locationInWindow, from: nil)
        guard !b.bounds.contains(p0), let w = b.window else { return false }
        let zone = b.bounds.insetBy(dx: -outset.width, dy: -outset.height)
        var inside = zone.contains(p0)
        b.highlight(inside)
        while true {
            guard let e = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { break }
            inside = zone.contains(b.convert(e.locationInWindow, from: nil))
            b.highlight(inside)
            if e.type == .leftMouseUp { break }
        }
        b.highlight(false)
        if inside { b.performClick(nil) }
        return true
    }

    // MARK: Core Animation springs

    /// A settled CASpringAnimation (duration = settlingDuration).
    static func spring(_ keyPath: String, from: Any?, to: Any?, stiffness: CGFloat = 300, damping: CGFloat = 22,
                       mass: CGFloat = 1, velocity: CGFloat = 0) -> CASpringAnimation {
        let a = CASpringAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.stiffness = stiffness
        a.damping = damping
        a.mass = mass
        a.initialVelocity = velocity
        a.duration = a.settlingDuration
        return a
    }

    /// Transform that scales a view's layer about its centre (AppKit view layers anchor at the origin).
    static func scaleAboutCenter(_ layer: CALayer, _ s: CGFloat) -> CATransform3D {
        let w = layer.bounds.width / 2, h = layer.bounds.height / 2
        var t = CATransform3DMakeTranslation(w, h, 0)
        t = CATransform3DScale(t, s, s, 1)
        return CATransform3DTranslate(t, -w, -h, 0)
    }

    /// Transform that rotates a view's layer about its centre.
    static func rotateAboutCenter(_ layer: CALayer, _ angle: CGFloat) -> CATransform3D {
        let w = layer.bounds.width / 2, h = layer.bounds.height / 2
        var t = CATransform3DMakeTranslation(w, h, 0)
        t = CATransform3DRotate(t, angle, 0, 0, 1)
        return CATransform3DTranslate(t, -w, -h, 0)
    }

    /// Springs a layer's transform from wherever it is now (presentation value) to `to`. Interruptible:
    /// a new call starts from the on-screen value, so motion never jumps.
    static func springTransform(_ layer: CALayer, to: CATransform3D, key: String,
                                stiffness: CGFloat = 300, damping: CGFloat = 22) {
        let from = layer.presentation()?.transform ?? layer.transform
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.transform = to
        CATransaction.commit()
        guard !reduceMotion else { layer.removeAnimation(forKey: key); return }
        layer.add(spring("transform", from: NSValue(caTransform3D: from), to: NSValue(caTransform3D: to),
                         stiffness: stiffness, damping: damping), forKey: key)
    }

    /// Appear: a small spring "settle" from `scale` to 1 (model value stays identity, so AppKit layout is untouched).
    static func popIn(_ layer: CALayer?, from scale: CGFloat = 0.96) {
        guard let layer = layer, !reduceMotion else { return }
        let a = spring("transform", from: NSValue(caTransform3D: scaleAboutCenter(layer, scale)),
                       to: NSValue(caTransform3D: CATransform3DIdentity), stiffness: 380, damping: 24)
        layer.add(a, forKey: "ds.pop")
    }
}

// MARK: - Hit areas

/// A view whose click area reaches past its frame by `dsHitOutset`.
protocol DSHitExpandable: AnyObject {
    var dsHitOutset: NSSize { get }
}

extension NSView {
    /// For hitTest(_:) overrides. True when `point` (in the superview's coordinates) falls in the ring around
    /// this view's frame, no control or text under that point belongs to a sibling, and no expandable sibling
    /// is nearer. Where two rings meet, each side gets the half nearer to it, so there is no dead gap.
    func dsRingContains(_ point: NSPoint, outset: NSSize) -> Bool {
        guard let sv = superview, !isHidden, alphaValue > 0.01 else { return false }
        guard outset.width > 0 || outset.height > 0 else { return false }
        let zone = frame.insetBy(dx: -outset.width, dy: -outset.height)
        guard zone.contains(point), !frame.contains(point) else { return false }
        let mine = DS.distance(point, frame)
        for s in sv.subviews where s !== self && !s.isHidden {
            if s.frame.contains(point) {
                // A scroll view (so the wheel still scrolls it), a real control or text under the pointer keeps the event.
                if s is NSScrollView { return false }
                if let hit = s.hitTest(point), hit is NSControl || hit is NSText || hit is DSHitExpandable { return false }
                continue
            }
            if let e = s as? DSHitExpandable {
                let o = e.dsHitOutset
                if s.frame.insetBy(dx: -o.width, dy: -o.height).contains(point), DS.distance(point, s.frame) < mine {
                    return false
                }
            }
        }
        return true
    }
}

/// Drop-in NSButton whose clickable area is one ring larger than the visible button
/// (at least DS.Hit.minSide square for small icon buttons). Same inits, targets and actions as NSButton.
class DSHitButton: NSButton, DSHitExpandable {
    /// Extra clickable margin on each side (before the minimum-size rule).
    var hitRing: CGFloat = DS.Hit.ring
    var dsHitOutset: NSSize { DS.hitOutset(for: frame.size, ring: hitRing) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let v = super.hitTest(point) { return v }
        guard isEnabled, dsRingContains(point, outset: dsHitOutset) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { super.mouseDown(with: event); return }
        if DS.trackRingClick(self, outset: dsHitOutset, event: event) { return }
        super.mouseDown(with: event)
    }
}

// MARK: - Safe triangle for hover popovers

/// Keeps a hover popover open while the pointer travels from its anchor toward it.
/// NSMenu does this by itself; custom hover cards need it so a diagonal move does not close them.
///
/// Call `anchorExited(anchor:target:close:)` from the anchor's mouseExited instead of closing right away.
/// The card stays while the pointer is inside the triangle (exit point → the card's corners) and still moving,
/// or inside the card; it closes once the pointer leaves both, stops short, or goes elsewhere.
final class DSHoverIntent {
    private var timer: Timer?
    private var exitPoint = NSPoint.zero
    private var lastPoint = NSPoint.zero
    private var lastMove: TimeInterval = 0
    private var reachedTarget = false
    private var anchorRect: () -> NSRect = { .zero }
    private var targetRect: () -> NSRect? = { nil }
    private var close: () -> Void = {}
    /// How long the pointer may rest inside the triangle before the card closes.
    var restDelay: TimeInterval = 0.25

    var isTracking: Bool { timer != nil }

    /// anchor / target: screen rectangles, read fresh on every tick.
    func anchorExited(anchor: @escaping () -> NSRect, target: @escaping () -> NSRect?, close: @escaping () -> Void) {
        cancel()
        anchorRect = anchor
        targetRect = target
        self.close = close
        exitPoint = NSEvent.mouseLocation
        lastPoint = exitPoint
        lastMove = ProcessInfo.processInfo.systemUptime
        reachedTarget = false
        guard target() != nil else { finish(); return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The pointer came back onto the anchor (or something else took over): stop tracking, keep the card.
    func cancel() { timer?.invalidate(); timer = nil }

    private func finish() { cancel(); close() }

    private func tick() {
        let p = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        if hypot(p.x - lastPoint.x, p.y - lastPoint.y) > 0.5 { lastMove = now; lastPoint = p }
        if anchorRect().contains(p) { cancel(); return }      // back on the anchor; its mouseEntered takes over
        guard let target = targetRect() else { finish(); return }
        if target.insetBy(dx: -2, dy: -2).contains(p) { reachedTarget = true; return }
        if reachedTarget { finish(); return }                 // left the card itself
        if now - lastMove > restDelay { finish(); return }    // stopped short of the card
        if !DSHoverIntent.inHull(p, exitPoint, target) { finish(); return }
    }

    /// Inside the convex hull of the exit point and the card's rectangle.
    static func inHull(_ p: NSPoint, _ e: NSPoint, _ r: NSRect) -> Bool {
        if r.contains(p) { return true }
        let c = [NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.minY),
                 NSPoint(x: r.maxX, y: r.maxY), NSPoint(x: r.minX, y: r.maxY)]
        for i in 0..<4 where inTriangle(p, e, c[i], c[(i + 1) % 4]) { return true }
        return false
    }

    static func inTriangle(_ p: NSPoint, _ a: NSPoint, _ b: NSPoint, _ c: NSPoint) -> Bool {
        func cross(_ o: NSPoint, _ u: NSPoint, _ v: NSPoint) -> CGFloat { (u.x - o.x) * (v.y - o.y) - (u.y - o.y) * (v.x - o.x) }
        let d1 = cross(p, a, b), d2 = cross(p, b, c), d3 = cross(p, c, a)
        let neg = d1 < 0 || d2 < 0 || d3 < 0
        let pos = d1 > 0 || d2 > 0 || d3 > 0
        return !(neg && pos)
    }

    deinit { timer?.invalidate() }
}

// MARK: - Progressive blur

/// Blur that fades in toward one edge (strong at the edge, clear toward the content).
/// Never takes clicks or scroll events: they go to whatever is underneath.
class DSProgressiveBlur: NSVisualEffectView {
    enum Edge { case top, bottom }
    let edge: Edge

    init(edge: Edge, material: NSVisualEffectView.Material = .windowBackground,
         blending: NSVisualEffectView.BlendingMode = .withinWindow) {
        self.edge = edge
        super.init(frame: .zero)
        self.material = material
        blendingMode = blending
        state = .active
        maskImage = DSProgressiveBlur.mask(edge)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Vertical alpha ramp, stretched to whatever size the view has.
    static func mask(_ edge: Edge) -> NSImage {
        let img = NSImage(size: NSSize(width: 4, height: 64), flipped: false) { r in
            let g = NSGradient(colorsAndLocations: (NSColor.black, 0.0), (NSColor.black.withAlphaComponent(0.75), 0.3),
                               (NSColor.black.withAlphaComponent(0.0), 1.0))
            // angle 90: the first colour sits at the bottom of the image; -90: at the top.
            g?.draw(in: r, angle: edge == .bottom ? 90 : -90)
            return true
        }
        img.resizingMode = .stretch
        img.capInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        return img
    }
}

/// A DSProgressiveBlur pinned to a scroll view's edge. It only shows while there is more content past that edge,
/// so the first and last lines are never blurred when nothing is hidden.
final class DSScrollEdgeBlur: DSProgressiveBlur {
    private var tokens: [NSObjectProtocol] = []
    private weak var watchedDoc: NSView?

    func start() {
        guard let sv = superview as? NSScrollView else { return }
        sv.contentView.postsBoundsChangedNotifications = true
        tokens.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                             object: sv.contentView, queue: .main) { [weak self] _ in
            self?.update()
        })
        tokens.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                             object: sv.contentView, queue: .main) { [weak self] _ in
            self?.update()
        })
        watchDocument()
        update(animated: false)
    }

    private func watchDocument() {
        guard let sv = superview as? NSScrollView, let doc = sv.documentView, doc !== watchedDoc else { return }
        watchedDoc = doc
        doc.postsFrameChangedNotifications = true
        tokens.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                             object: doc, queue: .main) { [weak self] _ in
            self?.update()
        })
    }

    override func layout() {
        super.layout()
        update(animated: false)
    }

    private var shown = false

    func update(animated: Bool = true) {
        guard let sv = superview as? NSScrollView, let doc = sv.documentView else { setShown(false, animated: false); return }
        watchDocument()
        let vis = sv.documentVisibleRect
        let b = doc.bounds
        let moreAbove = doc.isFlipped ? vis.minY > b.minY + 1 : vis.maxY < b.maxY - 1
        let moreBelow = doc.isFlipped ? vis.maxY < b.maxY - 1 : vis.minY > b.minY + 1
        setShown(edge == .top ? moreAbove : moreBelow, animated: animated)
    }

    private func setShown(_ on: Bool, animated: Bool) {
        guard on != shown else { return }
        shown = on
        // Hidden when off (not just transparent): behind-window blur may ignore alphaValue.
        if !animated || DS.reduceMotion || window == nil {
            alphaValue = on ? 1 : 0
            isHidden = !on
            return
        }
        if on { isHidden = false; alphaValue = 0 }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            self.animator().alphaValue = on ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self = self, !self.shown else { return }
            self.isHidden = true
        })
    }

    deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
}

extension NSScrollView {
    /// Adds a progressive blur at the top and bottom edges that appears only while content is hidden past them.
    /// Skipped for bordered (text-input) scroll views; a table with a header row only gets the bottom edge.
    /// Use the material of what is behind the scroll view (.hudWindow + .behindWindow inside the bubble).
    func dsEdgeBlur(material: NSVisualEffectView.Material = .windowBackground,
                    blending: NSVisualEffectView.BlendingMode = .withinWindow, height: CGFloat = 20) {
        guard borderType == .noBorder, !subviews.contains(where: { $0 is DSScrollEdgeBlur }) else { return }
        var edges: [DSProgressiveBlur.Edge] = [.bottom]
        if (documentView as? NSTableView)?.headerView == nil { edges.append(.top) }
        for e in edges {
            let v = DSScrollEdgeBlur(edge: e, material: material, blending: blending)
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isHidden = true
            v.alphaValue = 0
            if let s = verticalScroller, s.superview === self { addSubview(v, positioned: .below, relativeTo: s) }
            else { addSubview(v) }
            let pin = e == .top ? v.topAnchor.constraint(equalTo: topAnchor) : v.bottomAnchor.constraint(equalTo: bottomAnchor)
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: leadingAnchor),
                v.trailingAnchor.constraint(equalTo: trailingAnchor),
                v.heightAnchor.constraint(equalToConstant: height),
                pin])
            v.start()
        }
    }
}

// MARK: - Spring (pointer-following motion)

/// A damped spring for a 2-D value (a window origin, an offset). Driven at 120 Hz on the main run loop
/// (also while the mouse is tracking). `animate(to:)` can be called on every mouse move: the spring keeps its
/// velocity, so motion follows the pointer smoothly and is interruptible at any moment.
/// With 减弱动态效果 on it jumps straight to the target.
final class DSSpring {
    var stiffness: CGFloat
    var damping: CGFloat
    var mass: CGFloat = 1
    private(set) var value: CGPoint
    private(set) var velocity: CGPoint = .zero
    private(set) var target: CGPoint
    var onChange: ((CGPoint) -> Void)?
    var onRest: (() -> Void)?
    private var timer: Timer?
    private var last: TimeInterval = 0
    var isAnimating: Bool { timer != nil }

    /// Defaults: quick and slightly under-damped (a small, calm overshoot).
    init(_ value: CGPoint = .zero, stiffness: CGFloat = 340, damping: CGFloat = 32) {
        self.value = value
        self.target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    /// Move toward `t`. `from` resets the current value (e.g. where a window really is now);
    /// `velocity` hands over a fling speed in points per second.
    func animate(to t: CGPoint, from: CGPoint? = nil, velocity v: CGPoint? = nil) {
        target = t
        if let f = from { value = f }
        if let v = v { velocity = v }
        if DS.reduceMotion { snap(to: t); return }
        guard timer == nil else { return }
        last = ProcessInfo.processInfo.systemUptime
        let tm = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }

    /// Jump to `t` with no motion.
    func snap(to t: CGPoint) {
        stop()
        target = t; value = t; velocity = .zero
        onChange?(t)
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func step() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(CGFloat(now - last), 1.0 / 30.0)
        last = now
        let n = 4
        let h = dt / CGFloat(n)
        for _ in 0..<n {
            let ax = (-stiffness * (value.x - target.x) - damping * velocity.x) / mass
            let ay = (-stiffness * (value.y - target.y) - damping * velocity.y) / mass
            velocity.x += ax * h
            velocity.y += ay * h
            value.x += velocity.x * h
            value.y += velocity.y * h
        }
        if hypot(value.x - target.x, value.y - target.y) < 0.3 && hypot(velocity.x, velocity.y) < 3 {
            stop()
            value = target; velocity = .zero
            onChange?(value)
            onRest?()
            return
        }
        onChange?(value)
    }

    deinit { timer?.invalidate() }
}

/// Rubber band: past `limit`, a drag moves only part of the way (like scrolling past the end).
func dsRubberBand(_ x: CGFloat, min lo: CGFloat, max hi: CGFloat, resistance: CGFloat = 0.35) -> CGFloat {
    if x < lo { return lo - (lo - x) * resistance }
    if x > hi { return hi + (x - hi) * resistance }
    return x
}

// MARK: - Progressive disclosure

/// A "▸ 高级设置" section: a clickable header with a chevron that springs open, and a column of content that
/// stays folded until the user opens it. Lives in a settings page's stack like any other row.
final class DSDisclosure: NSView {
    /// Add the folded views here (they are stretched to the section's width).
    let content: NSStackView
    private let fold: SK.Fold
    private let headerRow: Header
    private(set) var expanded: Bool
    var onToggle: ((Bool) -> Void)?

    /// Clickable header row: chevron + title. The whole row (plus its ring) is the hit area.
    private final class Header: NSView, DSHitExpandable {
        let chevron = NSImageView()
        let label: NSTextField
        var onClick: (() -> Void)?
        var dsHitOutset: NSSize { NSSize(width: DS.Hit.ring, height: DS.Hit.ring) }
        init(title: String) {
            label = NSTextField(labelWithString: title)
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
            chevron.contentTintColor = .secondaryLabelColor
            chevron.wantsLayer = true
            chevron.translatesAutoresizingMaskIntoConstraints = false
            label.font = DS.Font.section
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(chevron); addSubview(label)
            NSLayoutConstraint.activate([
                heightAnchor.constraint(equalToConstant: 28),
                chevron.leadingAnchor.constraint(equalTo: leadingAnchor),
                chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
                chevron.widthAnchor.constraint(equalToConstant: 12),
                chevron.heightAnchor.constraint(equalToConstant: 12),
                label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: DS.Space.s),
                label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
                label.centerYAnchor.constraint(equalTo: centerYAnchor)])
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel(L10n.t(title))
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard !isHidden else { return nil }
            return frame.contains(point) || dsRingContains(point, outset: dsHitOutset) ? self : nil
        }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            if bounds.insetBy(dx: -dsHitOutset.width, dy: -dsHitOutset.height).contains(p) { onClick?() }
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func accessibilityPerformPress() -> Bool { onClick?(); return true }

        func setOpen(_ open: Bool, animated: Bool) {
            guard let l = chevron.layer else { return }
            // Point down when open. Which way is "clockwise" depends on whether the layer tree is flipped.
            let flipped = l.superlayer?.contentsAreFlipped() ?? false
            let angle: CGFloat = open ? (flipped ? .pi / 2 : -.pi / 2) : 0
            let to = DS.rotateAboutCenter(l, angle)
            if animated { DS.springTransform(l, to: to, key: "ds.chevron", stiffness: 420, damping: 26) }
            else {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                l.transform = to
                CATransaction.commit()
            }
        }
        override func layout() {
            super.layout()
            // Keep the chevron's rotation centred after Auto Layout gives it its real size.
            if let l = chevron.layer, l.animation(forKey: "ds.chevron") == nil, let d = superview as? DSDisclosure {
                setOpen(d.expanded, animated: false)
            }
        }
    }

    init(title: String = "高级设置", expanded: Bool = false) {
        self.expanded = expanded
        let row = Header(title: title)
        headerRow = row
        let c = NSStackView()
        c.orientation = .vertical
        c.alignment = .leading
        c.spacing = DS.Space.m
        c.translatesAutoresizingMaskIntoConstraints = false
        c.edgeInsets = NSEdgeInsets(top: DS.Space.s, left: 0, bottom: 0, right: 0)
        content = c
        let f = SK.Fold(c)
        fold = f
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(row); addSubview(f)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            f.topAnchor.constraint(equalTo: row.bottomAnchor),
            f.leadingAnchor.constraint(equalTo: leadingAnchor),
            f.trailingAnchor.constraint(equalTo: trailingAnchor),
            f.bottomAnchor.constraint(equalTo: bottomAnchor)])
        f.folded = !expanded
        row.onClick = { [weak self] in self?.toggle() }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Adds a view to the folded column, stretched to its width unless `full` is false.
    func add(_ v: NSView, full: Bool = true, gap: CGFloat? = nil) {
        v.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(v)
        if full { v.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true }
        if let g = gap { content.setCustomSpacing(g, after: v) }
    }

    /// A small section label inside the folded column.
    func header(_ s: String) {
        let l = NSTextField(labelWithString: s)
        l.font = DS.Font.section
        add(l, full: false, gap: DS.Space.s)
    }

    func toggle() { setExpanded(!expanded, animated: true) }

    func setExpanded(_ on: Bool, animated: Bool) {
        guard on != expanded else { return }
        expanded = on
        headerRow.setOpen(on, animated: animated)
        fold.folded = !on
        if on && animated && !DS.reduceMotion {
            content.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.content.animator().alphaValue = 1
            }
        } else {
            content.alphaValue = 1
        }
        onToggle?(on)
    }
}
