//
//  TMapView.swift
//  TactileNav
//
//  A TMAP export, drawn to fit the screen and explored by touch.
//
//  Built from the street map's own parts rather than alongside them. The touch layer, the
//  swipe-back hold and the follow dot are the ones Congress Square uses; hit-testing is
//  `distanceToPolyline` under the same rule as `StreetMap`; every line goes through
//  `StreetFeedbackController` as a street. What is new is only what TMAP needs and the street
//  map does not: a canvas that draws an SVG's lines, and the one transform between that SVG
//  and the screen (`TMapFit`).
//
//  Junctions are the street map's too: a red box where OpenStreetMap confirms the drawing's
//  lines meet at a street junction (`TMapStreetNetwork`), felt with the junction pulse and ding,
//  outranking the line beneath it, and opened by a double tap into the Congress Square
//  close-up itself.
//
//  Gesture contract — the street map's, less panning:
//    • one finger, press and drag  → explore (street haptic and the line's name, or the
//                                    junction pulse and its name; dwell-gated)
//    • one finger, single tap      → speak the junction or line under the finger
//    • one finger, double tap      → open the junction under the finger
//    • three-finger swipe or drag  → go back
//
//  There is no panning. The whole export fits on screen, so a two-finger drag moves nothing.
//

import SwiftUI
import TactileMapCore
import TactileMapView
import UIKit

// MARK: - Canvas

/// Draws the export in the app's own colours, at the size `TMapFit` gives it.
final class TMapCanvasView: UIView {

    let document: TMapDocument
    /// Drawn as the street map draws its junctions, over the lines that meet there.
    let junctions: [TMapJunction]

    /// The fit for the bounds the view has right now. Computed rather than stored, so drawing
    /// and hit-testing cannot be working from two different sizes.
    var fit: TMapFit { TMapFit(fitting: document.size, into: bounds) }

    init(document: TMapDocument, junctions: [TMapJunction] = []) {
        self.document = document
        self.junctions = junctions
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = UIColor(cgColor: StreetMapSizing.backgroundColor)
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let fit = fit

        ctx.setFillColor(StreetMapSizing.backgroundColor)
        ctx.fill(rect)

        // Every line in the street colour, because a street is the only kind the export makes
        // any of them. Thinnest first, so the wider lines sit on top where they meet — the order
        // the street map uses for its own categories. Round caps and joins for the same reason
        // it gives: a mitred bend leaves a spike of ink pointing away from the street.
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(StreetMapSizing.color(of: .street))
        for line in document.lines.sorted(by: { $0.strokeWidth < $1.strokeWidth }) {
            ctx.setLineWidth(document.drawnWidth(of: line, streetWidth: StreetMapSizing.roadWidth))
            ctx.beginPath()
            ctx.addLines(between: line.points.map(fit.toView))
            ctx.strokePath()
        }

        drawJunctions(fit: fit, in: ctx)
        drawOrientation(fit: fit, in: ctx)
        drawMarkers(fit: fit, in: ctx)
        // The codes as TMAP's own print map shows them. A full name would not fit: the labels
        // sit in the margin beyond the end of each line, with a few millimetres to the edge.
        for label in document.streetLabels {
            draw(label.text.uppercased(), at: label, fit: fit, color: StreetMapSizing.color(of: .street))
        }
    }

    /// A red square with a thin white outline at each junction — the street map's own box, at
    /// its own physical size, so a junction is the same thing under a finger on both maps. See
    /// `PortlandStreetCanvasView.drawIntersections`.
    private func drawJunctions(fit: TMapFit, in ctx: CGContext) {
        guard !junctions.isEmpty else { return }
        let side = StreetMapSizing.intersectionBoxWidth
        let border = max(PhysicalDimensions.mmToPoints(StreetMapSizing.intersectionBorderMM), 1)
        for junction in junctions {
            let centre = fit.toView(junction.position)
            let box = CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
            ctx.setFillColor(StreetMapSizing.intersectionColor)
            ctx.fill(box)
            ctx.setStrokeColor(StreetMapSizing.intersectionBorderColor)
            ctx.setLineWidth(border)
            ctx.stroke(box.insetBy(dx: border / 2, dy: border / 2))
        }
    }

    /// The export's north arrow and scale bar, drawn as the street map draws its own.
    ///
    /// The scale bar's label is not drawn: in the tactile file it is braille ("#cj m", which the
    /// print map gives as "30 m"). It is read — `TMapDocument.scaleBar` — but only to measure
    /// the map against the ground, not to be printed.
    private func drawOrientation(fit: TMapFit, in ctx: CGContext) {
        ctx.setStrokeColor(StreetMapSizing.orientationColor)
        ctx.setLineWidth(2)
        ctx.setLineCap(.round)
        for stroke in document.orientationStrokes {
            ctx.beginPath()
            ctx.move(to: fit.toView(stroke.from))
            ctx.addLine(to: fit.toView(stroke.to))
            ctx.strokePath()
        }
        if let north = document.northLabel {
            draw(north.text, at: north, fit: fit, color: StreetMapSizing.orientationColor)
        }
    }

    /// The address marker, in the app's locator style — it marks the same thing the locator
    /// does, the place the map was made for. Drawn only: it has no feedback of its own, because
    /// the export's key names it ", ME, USA" with the address left blank.
    private func drawMarkers(fit: TMapFit, in ctx: CGContext) {
        let diameter = StreetMapSizing.locatorDiameter
        let border = max(PhysicalDimensions.mmToPoints(StreetMapSizing.locatorBorderMM), 1)
        for marker in document.markers {
            let center = fit.toView(marker)
            let box = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                             width: diameter, height: diameter)
            ctx.setFillColor(StreetMapSizing.locatorColor)
            ctx.fillEllipse(in: box)
            ctx.setStrokeColor(StreetMapSizing.locatorBorderColor)
            ctx.setLineWidth(border)
            ctx.strokeEllipse(in: box.insetBy(dx: border / 2, dy: border / 2))
        }
    }

    /// Text placed the way SVG places it: by its baseline, from its start, middle or end.
    ///
    /// On a white halo. TMAP sets each label about 13 units past the end of its line — clear of
    /// its own 2 px strokes, but the round cap of a line drawn at the app's street width reaches
    /// well past that, and blue text on a blue cap simply vanished. The halo keeps the label
    /// where TMAP put it and legible over the cap.
    private func draw(_ text: String, at label: TMapLabel, fit: TMapFit, color: CGColor) {
        let font = UIFont.systemFont(ofSize: StreetMapSizing.labelFontSize, weight: .semibold)
        // A positive stroke width draws the outline alone, as a percentage of the point size.
        let halo = NSAttributedString(string: text, attributes: [
            .font: font,
            .strokeColor: UIColor(cgColor: StreetMapSizing.backgroundColor),
            .strokeWidth: 45,
        ])
        let fill = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: UIColor(cgColor: color),
        ])
        let width = fill.size().width
        let baseline = fit.toView(label.position)
        let x: CGFloat = switch label.anchor {
        case .start: baseline.x
        case .middle: baseline.x - width / 2
        case .end: baseline.x - width
        }
        let origin = CGPoint(x: x, y: baseline.y - font.ascender)
        halo.draw(at: origin)
        fill.draw(at: origin)
    }
}

// MARK: - TMapView

struct TMapView: UIViewRepresentable {

    let document: TMapDocument
    /// The junctions OpenStreetMap confirms on this drawing. Empty if the street network did not
    /// load, in which case the map is lines alone and says so on a double tap.
    var junctions: [TMapJunction] = []
    /// What VoiceOver reads when focus lands on the map — a name, not a description. See
    /// `PortlandStreetScrollView.mapName`.
    var name = "TMAP street map"
    /// Said in the app's own voice once VoiceOver has finished with the name.
    var introduction = ""
    var onBackGesture: (() -> Void)?
    /// A double tap on a junction. The screen pushes the close-up.
    var onJunctionDoubleTap: ((TMapJunction) -> Void)?

    func makeUIView(context: Context) -> PortlandStreetMapContainerView {
        makeContainer(coordinator: context.coordinator)
    }

    /// Builds and wires the hierarchy. Split out from `makeUIView`, as `PortlandMapView` does,
    /// because `Context` cannot be made outside SwiftUI and this wiring is what is worth testing.
    func makeContainer(coordinator: Coordinator) -> PortlandStreetMapContainerView {
        // The street map's own container: its touch layer, its swipe-back hold and its
        // first-layout hook. Its street canvas is given no `StreetMap`, so it draws only the
        // background, and the TMAP canvas sits directly above it, under the touch layer.
        let container = PortlandStreetMapContainerView(frame: .zero)
        let canvas = TMapCanvasView(document: document, junctions: junctions)
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.insertSubview(canvas, aboveSubview: container.canvas)

        // Configured as the street map configures it — see `PortlandMapView.makeContainer` for
        // why each of these matters to exploration. Here there is also nothing to scroll to.
        let scrollView = container.scrollView
        scrollView.isScrollEnabled = false
        scrollView.bounces = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delaysContentTouches = false

        coordinator.container = container
        coordinator.canvas = canvas
        container.onFirstLayout = { [weak coordinator] in coordinator?.announceArrival() }

        let indicator = TouchIndicatorView()
        container.addSubview(indicator)
        coordinator.touchIndicator = indicator

        coordinator.bindExplorationTouches(on: scrollView)

        let backSwipe = UISwipeGestureRecognizer(target: coordinator,
                                                 action: #selector(Coordinator.handleBackGesture))
        backSwipe.numberOfTouchesRequired = 3
        backSwipe.direction = .right
        backSwipe.delegate = coordinator
        scrollView.addGestureRecognizer(backSwipe)

        // Three-finger swipe recognizers are unreliable in practice; a slow drag is not.
        let backPan = UIPanGestureRecognizer(target: coordinator,
                                             action: #selector(Coordinator.handleThreeFingerPan(_:)))
        backPan.minimumNumberOfTouches = 3
        backPan.maximumNumberOfTouches = 3
        backPan.delegate = coordinator
        scrollView.addGestureRecognizer(backPan)

        scrollView.onBackGesture = { [weak coordinator] in coordinator?.triggerBack() }
        scrollView.mapName = name
        scrollView.applyAccessibility()

        NotificationCenter.default.addObserver(
            coordinator, selector: #selector(Coordinator.voiceOverStatusChanged),
            name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)

        return container
    }

    func updateUIView(_ container: PortlandStreetMapContainerView, context: Context) {
        context.coordinator.parent = self
        container.scrollView.mapName = name
        container.scrollView.applyAccessibility()
    }

    static func dismantleUIView(_ container: PortlandStreetMapContainerView, coordinator: Coordinator) {
        coordinator.feedback.stopAll()
        container.restoreSwipeBack()
        NotificationCenter.default.removeObserver(coordinator)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    // MARK: - Coordinator

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var parent: TMapView
        let feedback = StreetFeedbackController.shared

        weak var container: PortlandStreetMapContainerView?
        weak var canvas: TMapCanvasView?
        var touchIndicator: TouchIndicatorView?

        /// The line under the finger. Readable so a test can drive the real touch path and see
        /// what it resolved to, as the street map's `currentProbe` is.
        private(set) var currentLine: TMapLine?
        /// The junction under the finger. At most one of this and `currentLine` is set: a
        /// junction outranks the line it sits on, as on the street map.
        private(set) var currentJunction: TMapJunction?

        /// The street map's own thresholds: the same hit-test rate, the same speed bonus.
        private let hitConfig = HitDetectionConfig.default
        private var lastPoint: CGPoint?
        private var lastMoveTime: CFTimeInterval = 0
        private var lastHitTestTime: CFTimeInterval = 0
        private var backTriggered = false
        private var hasAnnouncedArrival = false

        init(parent: TMapView) {
            self.parent = parent
        }

        // MARK: Arrival

        /// The street map's arrival, step for step — see
        /// `PortlandMapView.Coordinator.announceArrival` for why it waits.
        func announceArrival() {
            guard !hasAnnouncedArrival else { return }
            hasAnnouncedArrival = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                self.container?.scrollView.announceAsScreenChange()
                self.feedback.announceScreenEntry(self.parent.introduction)
            }
        }

        // MARK: Exploration

        func bindExplorationTouches(on scrollView: PortlandStreetScrollView) {
            scrollView.onExploreBegan = { [weak self] point in self?.exploreBegan(at: point) }
            scrollView.onExploreMoved = { [weak self] point in self?.exploreMoved(to: point) }
            scrollView.onExploreEnded = { [weak self] in self?.exploreEnded() }
            scrollView.onExploreTapped = { [weak self] point in self?.exploreTapped(at: point) }
            scrollView.onExploreDoubleTapped = { [weak self] point in self?.exploreDoubleTapped(at: point) }
        }

        /// The line under a touch. Touches arrive in the scroll view's coordinates; the fit maps
        /// the canvas's, so the point is converted into those first — the one hop between them.
        private func line(at point: CGPoint, velocity: CGFloat) -> TMapLine? {
            guard let canvas, let scrollView = container?.scrollView else { return nil }
            return parent.document.line(at: canvas.convert(point, from: scrollView),
                                        fit: canvas.fit, velocity: velocity,
                                        streetWidth: StreetMapSizing.roadWidth,
                                        hitConfig: hitConfig)
        }

        /// The junction under a touch, within `radius` screen points of its centre.
        private func junction(at point: CGPoint, within radius: CGFloat) -> TMapJunction? {
            guard let canvas, let scrollView = container?.scrollView else { return nil }
            return TMapJunction.nearest(to: canvas.convert(point, from: scrollView),
                                        among: parent.junctions, fit: canvas.fit, within: radius)
        }

        /// A junction within the street map's own catch radius, grown with finger speed the
        /// same way a line's is — see `StreetMap.probe(at:velocity:)`.
        private func junction(at point: CGPoint, velocity: CGFloat) -> TMapJunction? {
            let bonus = min(velocity / hitConfig.velocityDivisor, hitConfig.velocityBonusMax)
            return junction(at: point, within: StreetMapSizing.intersectionHitRadius + bonus)
        }

        private func exploreBegan(at point: CGPoint) {
            // A finger on the glass outranks the entry summary still playing over it.
            feedback.beginExploring()
            lastPoint = point
            lastMoveTime = CACurrentMediaTime()
            lastHitTestTime = 0
            currentLine = nil
            currentJunction = nil
            updateExploration(at: point, velocity: 0)
            showIndicator(at: point)
        }

        private func exploreMoved(to point: CGPoint) {
            let now = CACurrentMediaTime()
            let speed = velocity(to: point, now: now)
            lastPoint = point
            lastMoveTime = now

            // Hit-test at a bounded rate; the indicator still follows every frame.
            if now - lastHitTestTime >= hitConfig.updateThreshold {
                lastHitTestTime = now
                updateExploration(at: point, velocity: speed)
            }
            showIndicator(at: point)
        }

        private func exploreEnded() {
            feedback.stopAll()
            currentLine = nil
            currentJunction = nil
            lastPoint = nil
            touchIndicator?.hide()
        }

        /// Called only on a change of what is under the finger, as the street map does, so the
        /// buzz or the junction pulse is never restarted while a finger stays on one thing.
        private func updateExploration(at point: CGPoint, velocity: CGFloat) {
            if let junction = junction(at: point, velocity: velocity) {
                guard junction.id != currentJunction?.id else { return }
                currentJunction = junction
                currentLine = nil
                feedback.enterIntersection(identifier: "tmap-junction:\(junction.id)",
                                           announcement: junction.announcement)
                return
            }

            let line = line(at: point, velocity: velocity)
            guard currentJunction != nil || line?.id != currentLine?.id else { return }
            currentJunction = nil
            currentLine = line
            if let line {
                feedback.enter(identifier: "tmap:\(line.id)", announcement: line.announcement)
            } else {
                // Empty paper is silent: no haptic, nothing spoken.
                feedback.leaveAll()
            }
        }

        /// A quick, still touch speaks what is under it at once, as on the street map — the
        /// junction if there is one, otherwise the line.
        private func exploreTapped(at point: CGPoint) {
            let announcement: String
            if let junction = junction(at: point, velocity: 0) {
                announcement = junction.announcement
            } else if let line = line(at: point, velocity: 0) {
                announcement = line.announcement
            } else {
                return
            }
            feedback.playTap()
            feedback.announceImmediately(announcement)
        }

        /// Opens the junction under the finger, with the street map's wider catch: a double tap
        /// is deliberate, and the junction has already been found once — see
        /// `PortlandMapView.Coordinator.exploreDoubleTapped`.
        private func exploreDoubleTapped(at point: CGPoint) {
            feedback.playTap()
            guard !parent.junctions.isEmpty else {
                // The street network did not load, so there is nothing anywhere to open.
                feedback.announceImmediately("Intersections can't be opened on this map")
                return
            }
            guard let junction = junction(at: point, within: StreetMapSizing.intersectionOpenRadius) else {
                feedback.announceImmediately("No intersection here")
                return
            }
            feedback.stopAll()
            parent.onJunctionDoubleTap?(junction)
        }

        private func showIndicator(at point: CGPoint) {
            guard let container else { return }
            touchIndicator?.show(at: container.convert(point, from: container.scrollView))
        }

        private func velocity(to point: CGPoint, now: CFTimeInterval) -> CGFloat {
            guard let last = lastPoint else { return 0 }
            let elapsed = max(0.001, now - lastMoveTime)
            return hypot(point.x - last.x, point.y - last.y) / CGFloat(elapsed)
        }

        // MARK: Back

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func voiceOverStatusChanged() {
            container?.scrollView.applyAccessibility()
        }

        @objc func handleBackGesture() { triggerBack() }

        @objc func handleThreeFingerPan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            if gesture.state == .changed, gesture.translation(in: view).x > 100 { triggerBack() }
            if gesture.state == .ended || gesture.state == .cancelled { backTriggered = false }
        }

        func triggerBack() {
            guard !backTriggered else { return }
            backTriggered = true
            feedback.stopAll()
            feedback.playTap()
            parent.onBackGesture?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.backTriggered = false
            }
        }
    }
}
