//
//  TMapTests.swift
//  TactileNavTests
//
//  The TMAP experiment, against the bundled Portland export.
//
//  What is pinned here is the honesty of the reading as much as its correctness: that every
//  line the export draws arrives, that only the lines TMAP labelled are named, that nothing
//  else is given a name or a type, and that the finger's tolerance survives the scale-to-fit.
//

import CoreGraphics
import Foundation
import Testing
import TactileMapCore
import UIKit
@testable import TactileNav

/// The midpoint of a line's longest segment — on the line, and as far from its ends, where
/// other lines meet it, as the line allows.
private func pointOn(_ line: TMapLine) -> CGPoint {
    let (a, b) = zip(line.points, line.points.dropFirst())
        .max { hypot($0.0.x - $0.1.x, $0.0.y - $0.1.y) < hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }!
    return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
}

/// An iPhone 17 in portrait, below an inline navigation bar.
private let phone = CGRect(x: 0, y: 0, width: 393, height: 749)

@MainActor
struct TMapDocumentTests {

    @Test func theBundledExportParsesCompletely() throws {
        let document = try TMapDocument.load()
        #expect(document.size == CGSize(width: 792, height: 1224))
        #expect(document.lines.count == 19)
        #expect(document.lines.filter { $0.strokeWidth == 2 }.count == 16)
        #expect(document.lines.filter { $0.strokeWidth == 1 }.count == 3)
        #expect(document.markers.count == 1)
        // The scale bar, and the three strokes of the north arrow.
        #expect(document.orientationStrokes.count == 4)
        #expect(document.northLabel?.text == "N")
        #expect(document.skippedElements == 0)
    }

    /// Twelve labels on the map, twelve lines named — each label names exactly one line.
    @Test func everyLabelNamesExactlyOneLine() throws {
        let document = try TMapDocument.load()
        #expect(document.streetLabels.count == 12)
        #expect(document.lines.filter { $0.streetName != nil }.count == 12)
    }

    /// Spot checks, at the ends TMAP actually printed a label beyond.
    @Test func labelledLinesCarryTheNamesFromTheKey() throws {
        let document = try TMapDocument.load()
        func name(endingAt point: CGPoint) -> String? {
            document.lines.first { $0.points.first == point || $0.points.last == point }?.streetName
        }
        #expect(name(endingAt: CGPoint(x: 677.0, y: 898.089061)) == "Woodfords St")
        #expect(name(endingAt: CGPoint(x: 115.0, y: 872.306981)) == "Woodford St")
        #expect(name(endingAt: CGPoint(x: 426.490724, y: 1084.0)) == "Deering Ave")
        // Forest Avenue leaves the map twice, and is labelled both times, on two separate lines.
        #expect(name(endingAt: CGPoint(x: 154.736374, y: 100.0)) == "Forest Ave")
        #expect(name(endingAt: CGPoint(x: 618.410414, y: 1084.0)) == "Forest Ave")
    }

    /// A line with no label at either end is not given one — not even where it plainly carries
    /// a named street on, because that is a junction inference this does not make. And a thin
    /// line is not called a path: the key's path symbol is dashed, and nothing on the map is.
    @Test func unlabelledLinesStayUnnamed() throws {
        let document = try TMapDocument.load()
        let unnamed = document.lines.filter { $0.streetName == nil }
        #expect(unnamed.count == 7)
        #expect(unnamed.allSatisfy { $0.announcement == "Street" })
        #expect(document.lines.filter { $0.strokeWidth == 1 }.allSatisfy { $0.streetName == nil })
    }

    @Test func theKeyReadsAsElevenStreets() throws {
        let url = try #require(Bundle.main.url(forResource: TMapDocument.keyResource, withExtension: "svg"))
        let names = TMapDocument.streetNames(fromKey: try Data(contentsOf: url))
        #expect(names.count == 11)
        #expect(names["wdf"] == "Woodfords St")
        #expect(names["wdfr"] == "Woodford St")
        #expect(names["grc"] == "Grace St Plc")
    }

    /// Without its key the map still loads. It just names nothing.
    @Test func aMissingKeyStillGivesAMap() throws {
        let url = try #require(Bundle.main.url(forResource: TMapDocument.mapResource, withExtension: "svg"))
        let document = TMapDocument.parse(svg: try Data(contentsOf: url), key: nil)
        #expect(document.lines.count == 19)
        #expect(document.lines.allSatisfy { $0.streetName == nil })
        #expect(document.streetLabels.isEmpty)
    }

    /// Anything unreadable is counted and left out, and everything readable still arrives —
    /// including what comes after it, and even when the file stops without closing.
    @Test func unreadableElementsAreSkippedNotFatal() {
        let svg = """
        <svg width="100" height="200" xmlns="http://www.w3.org/2000/svg">
          <path d="M0,0 10,10 20,0" style="stroke-width:2px"/>
          <path d="M0,0 C10,10 20,20 30,30" style="stroke-width:2px"/>
          <path d="M5,5" style="stroke-width:2px"/>
          <path d="M0,0 nope,10" style="stroke-width:2px"/>
          <path style="stroke-width:2px"/>
          <text x="oops" y="3">abc</text>
          <circle cx="1" r="2"/>
          <line x1="0" y1="0" x2="1"/>
          <path d="M50,50 60,60" style="stroke-width:1px"/>
        """
        let document = TMapDocument.parse(svg: Data(svg.utf8), key: nil)
        #expect(document.lines.count == 2)
        #expect(document.skippedElements == 7)
        #expect(document.size == CGSize(width: 100, height: 200))
    }

    /// TMAP writes every interior vertex twice. The repeats go; the shape does not change.
    @Test func repeatedVerticesAreDropped() {
        let points = TMapDocument.polyline(fromPathData: "M1,1 2,2 2,2 3,3 3,3 4,1")
        #expect(points == [CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2), CGPoint(x: 3, y: 3), CGPoint(x: 4, y: 1)])
    }
}

@MainActor
struct TMapFitTests {

    @Test func theFitPreservesAspectAndCentres() {
        let fit = TMapFit(fitting: CGSize(width: 792, height: 1224), into: phone)
        // Width-limited on a phone: edge to edge across, centred top to bottom.
        #expect(abs(fit.scale - 393.0 / 792.0) < 1e-9)
        #expect(abs(fit.toView(.zero).x) < 1e-9)
        #expect(abs(fit.toView(CGPoint(x: 792, y: 0)).x - 393) < 1e-9)
        let top = fit.toView(.zero).y
        let bottom = fit.toView(CGPoint(x: 0, y: 1224)).y
        #expect(abs(top - (phone.height - bottom)) < 1e-9)
    }

    @Test func toSVGUndoesToView() {
        let fit = TMapFit(fitting: CGSize(width: 792, height: 1224), into: phone)
        for point in [CGPoint(x: 0, y: 0), CGPoint(x: 394.7, y: 897.99), CGPoint(x: 792, y: 1224)] {
            let back = fit.toSVG(fit.toView(point))
            #expect(abs(back.x - point.x) < 1e-9 && abs(back.y - point.y) < 1e-9)
        }
    }

    /// Before the first layout the view has no size. Nothing it computes may be non-finite.
    @Test func aViewWithNoSizeStillGivesFiniteCoordinates() {
        let fit = TMapFit(fitting: CGSize(width: 792, height: 1224), into: .zero)
        let point = fit.toSVG(CGPoint(x: 10, y: 10))
        #expect(point.x.isFinite && point.y.isFinite)
    }
}

@MainActor
struct TMapHitTestTests {

    /// Every line can be found by touching it, through the fit, with a still finger.
    @Test func everyLineIsFoundFromAPointOnIt() throws {
        let document = try TMapDocument.load()
        let fit = TMapFit(fitting: document.size, into: phone)
        for line in document.lines {
            let found = document.line(at: fit.toView(pointOn(line)), fit: fit, velocity: 0,
                                      streetWidth: StreetMapSizing.roadWidth)
            #expect(found?.id == line.id, "line \(line.id) was not found from a point on it")
        }
    }

    /// The finger's tolerance is the street map's 22 pt on screen at every fit. Applied in SVG
    /// units instead, it would shrink with the map.
    @Test func theCatchRadiusIsInScreenPointsAtEveryScale() {
        let svg = #"<svg width="1000" height="1000"><path d="M100,500 900,500" style="stroke-width:2px"/></svg>"#
        let document = TMapDocument.parse(svg: Data(svg.utf8), key: nil)
        let radius = StreetMapSizing.roadHitRadius
        for side in [250.0, 500.0, 1000.0] {
            let fit = TMapFit(fitting: document.size, into: CGRect(x: 0, y: 0, width: side, height: side))
            let onLine = fit.toView(CGPoint(x: 500, y: 500))
            let inside = CGPoint(x: onLine.x, y: onLine.y + radius - 1)
            let outside = CGPoint(x: onLine.x, y: onLine.y + radius + 1)
            #expect(document.line(at: inside, fit: fit, velocity: 0, streetWidth: 20) != nil)
            #expect(document.line(at: outside, fit: fit, velocity: 0, streetWidth: 20) == nil)
        }
    }

    /// Each touch sample hit-tests every line, so that has to cost next to nothing against the
    /// 0.1 s the street map allows between hit tests. Bounded at 0.1 ms, a thousandth of it.
    @Test func aHitTestCostsAlmostNothingNextToTheUpdateInterval() throws {
        let document = try TMapDocument.load()
        let fit = TMapFit(fitting: document.size, into: phone)
        let samples = 5_000
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for index in 0..<samples {
                let point = CGPoint(x: CGFloat(index % 393), y: CGFloat((index * 7) % 749))
                _ = document.line(at: point, fit: fit, velocity: 0, streetWidth: StreetMapSizing.roadWidth)
            }
        }
        let perSample = elapsed / samples
        print("TMAP hit-test cost per touch sample: \(perSample)")
        #expect(perSample < .microseconds(100))
    }

    /// A fast finger gets the street map's speed bonus, in screen points too.
    @Test func speedWidensTheCatchAsOnTheStreetMap() {
        let svg = #"<svg width="1000" height="1000"><path d="M100,500 900,500" style="stroke-width:2px"/></svg>"#
        let document = TMapDocument.parse(svg: Data(svg.utf8), key: nil)
        let fit = TMapFit(fitting: document.size, into: CGRect(x: 0, y: 0, width: 500, height: 500))
        let onLine = fit.toView(CGPoint(x: 500, y: 500))
        let beyond = CGPoint(x: onLine.x, y: onLine.y + StreetMapSizing.roadHitRadius + 10)
        #expect(document.line(at: beyond, fit: fit, velocity: 0, streetWidth: 20) == nil)
        // 600 pt/s ÷ 30 = a 20 pt bonus, under the 30 pt cap.
        #expect(document.line(at: beyond, fit: fit, velocity: 600, streetWidth: 20) != nil)
    }

    /// Forest Avenue and the thin loop beside it are the closest pair of lines that never meet:
    /// about 23 pt apart on a phone, under the 44 pt two catch radii span. So there is no
    /// silence between them — the nearer line always answers. This is the price of fitting the
    /// whole export on one screen, and it is pinned so it is a known cost rather than a surprise.
    @Test func betweenTheTwoClosestLinesTheNearerAnswersAndNothingIsSilent() throws {
        let document = try TMapDocument.load()
        let fit = TMapFit(fitting: document.size, into: phone)
        let forest = document.lines[12], loop = document.lines[17]
        #expect(forest.streetName == "Forest Ave")
        #expect(loop.strokeWidth == 1)

        // Where along the loop it comes closest to Forest Avenue.
        var closest: (onLoop: CGPoint, onForest: CGPoint, gap: CGFloat)?
        for (a, b) in zip(loop.points, loop.points.dropFirst()) {
            for step in 0...100 {
                let t = CGFloat(step) / 100
                let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                let q = closestPointOnPolyline(p, forest.points)
                let gap = hypot(p.x - q.x, p.y - q.y)
                if closest == nil || gap < closest!.gap { closest = (p, q, gap) }
            }
        }
        let pair = try #require(closest)
        let gapOnScreen = pair.gap * fit.scale
        #expect(gapOnScreen < 2 * StreetMapSizing.roadHitRadius)

        func between(_ t: CGFloat) -> CGPoint {
            fit.toView(CGPoint(x: pair.onLoop.x + (pair.onForest.x - pair.onLoop.x) * t,
                               y: pair.onLoop.y + (pair.onForest.y - pair.onLoop.y) * t))
        }
        let width = StreetMapSizing.roadWidth
        #expect(document.line(at: between(0.25), fit: fit, velocity: 0, streetWidth: width)?.id == loop.id)
        #expect(document.line(at: between(0.75), fit: fit, velocity: 0, streetWidth: width)?.id == forest.id)
        #expect(document.line(at: between(0.5), fit: fit, velocity: 0, streetWidth: width) != nil)
    }
}

@MainActor
struct TMapViewWiringTests {

    /// The whole path a finger takes: the street map's scroll view delivers the touch, it is
    /// converted into the canvas's coordinates, the fit takes it into the export's, and the line
    /// under it is what the coordinator ends up on.
    @Test func aTouchThroughTheRealWiringLandsOnTheLineUnderIt() throws {
        let document = try TMapDocument.load()
        let view = TMapView(document: document)
        let coordinator = TMapView.Coordinator(parent: view)
        let container = view.makeContainer(coordinator: coordinator)
        container.frame = phone
        container.layoutIfNeeded()

        let canvas = try #require(coordinator.canvas)
        #expect(canvas.frame == container.bounds)

        let woodfords = try #require(document.lines.first { $0.streetName == "Woodfords St" })
        let touch = container.scrollView.convert(canvas.fit.toView(pointOn(woodfords)), from: canvas)
        container.scrollView.onExploreBegan?(touch)
        #expect(coordinator.currentLine?.id == woodfords.id)
        #expect(coordinator.currentLine?.announcement == "Woodfords St")

        container.scrollView.onExploreEnded?()
        #expect(coordinator.currentLine == nil)
    }

    /// UIKit hands a touch to whatever `hitTest` returns. Everywhere on this map that has to be
    /// the street map's scroll view — the view whose raw touches drive exploration — with the
    /// TMAP canvas beneath it and the follow dot above it both letting touches through. If the
    /// canvas or the dot took the touch instead, the map would draw and never answer a finger.
    @Test func everyTouchOnTheMapReachesTheExplorationView() throws {
        let document = try TMapDocument.load()
        let view = TMapView(document: document)
        let coordinator = TMapView.Coordinator(parent: view)
        let container = view.makeContainer(coordinator: coordinator)
        container.frame = phone
        container.layoutIfNeeded()

        let canvas = try #require(coordinator.canvas)
        var points = document.lines.map { container.convert(canvas.fit.toView(pointOn($0)), from: canvas) }
        points += [CGPoint(x: 4, y: 4), CGPoint(x: phone.midX, y: phone.midY),
                   CGPoint(x: phone.maxX - 4, y: phone.maxY - 4)]
        for point in points {
            #expect(container.hitTest(point, with: nil) === container.scrollView, "\(point)")
        }
    }

    /// The margin of the page is blank paper, and silent.
    @Test func blankPaperResolvesToNothing() throws {
        let document = try TMapDocument.load()
        let view = TMapView(document: document)
        let coordinator = TMapView.Coordinator(parent: view)
        let container = view.makeContainer(coordinator: coordinator)
        container.frame = phone
        container.layoutIfNeeded()

        container.scrollView.onExploreBegan?(CGPoint(x: 4, y: 4))
        #expect(coordinator.currentLine == nil)
        container.scrollView.onExploreEnded?()
    }
}

// MARK: - Junctions, from OpenStreetMap

/// The drawing and the street network under it, as the screen loads them.
@MainActor
private func woodfordsCorner() throws -> (document: TMapDocument, network: TMapStreetNetwork) {
    let document = try TMapDocument.load()
    let network = try TMapStreetNetwork.load(for: document, context: .current())
    return (document, network)
}

/// The street names a junction is announced with, order ignored.
private func streets(_ junction: TMapJunction) -> Set<String> {
    Set(junction.intersection.streetNames)
}

/// What the finger is on in the close-up, by kind.
private func surfaces(_ scene: IntersectionScene, _ surface: IntersectionSurface) -> [IntersectionPiece] {
    scene.pieces.filter { $0.surface == surface }
}

@MainActor
struct TMapStreetNetworkTests {

    /// TMAP prints the scale bar's length in braille over its left end. "#cj m" is 30 m.
    @Test func theScaleBarReadsAsThirtyMetres() throws {
        let document = try TMapDocument.load()
        let bar = try #require(document.scaleBar)
        #expect(bar.meters == 30)
        #expect(abs(bar.length - 86.752) < 0.01)

        #expect(TMapDocument.brailleDistance("#cj m") == 30)
        #expect(TMapDocument.brailleDistance("#aj m") == 10)
        #expect(abs((TMapDocument.brailleDistance("#ej ft") ?? 0) - 15.24) < 0.001)
        // Street codes and the north arrow are not distances.
        #expect(TMapDocument.brailleDistance("wdf") == nil)
        #expect(TMapDocument.brailleDistance("N") == nil)
        #expect(TMapDocument.brailleDistance("#cj km") == nil)
    }

    /// Thirteen places where the ink joins, two of them five-way. Exact shared vertices only.
    @Test func thirteenPlacesWhereLinesMeet() throws {
        let document = try TMapDocument.load()
        let meetings = document.meetings
        #expect(meetings.count == 13)
        #expect(meetings.filter { $0.lineIDs.count == 5 }.count == 2)
    }

    /// The fit is free to choose its own scale and rotation, and still lands on the printed
    /// scale bar and on north-up. If it did not, the drawing and the ground would disagree.
    @Test func theDrawingLinesUpWithTheGroundAtThePrintedScale() throws {
        let (document, network) = try woodfordsCorner()
        let printed = try #require(document.scaleBar).metersPerUnit
        let fitted = network.alignment.metersPerUnit
        #expect(abs(fitted / printed - 1) < 0.01, "fitted \(fitted) m/unit against \(printed) printed")
        #expect(abs(network.alignment.rotationDegrees) < 0.5)
    }

    /// Eight of the thirteen meetings are street junctions, each within a few metres of where
    /// OpenStreetMap has it. The other five stay ink.
    @Test func eightMeetingsAreStreetJunctionsAndTheRestStayInk() throws {
        let (_, network) = try woodfordsCorner()
        #expect(network.junctions.count == 8)
        #expect(network.unmatchedMeetings.count == 5)
        for junction in network.junctions {
            #expect(junction.offsetMeters < 8, "\(junction.announcement) is \(junction.offsetMeters) m off")
        }
        let offsets = network.junctions.map(\.offsetMeters).sorted()
        #expect(offsets[offsets.count / 2] < 3.5)
    }

    /// Named by the streets that really meet there.
    @Test func junctionsAreNamedByTheStreetsThatMeetThere() throws {
        let (_, network) = try woodfordsCorner()
        let named = Set(network.junctions.map(streets))
        let expected: Set<Set<String>> = [
            ["Codman Street", "Ocean Avenue"],
            ["Concord Street", "Forest Avenue"],
            ["Hersey Street", "Ocean Avenue"],
            ["Forest Avenue", "Ocean Avenue", "Saunders Street"],
            ["Grace Street", "Vannah Avenue"],
            ["Grace Street", "Grace Street Place"],
            ["Deering Avenue", "Forest Avenue", "Woodford Street"],
            ["Grace Street", "Woodford Street"],
        ]
        #expect(named == expected)
    }

    /// Where a thin line reaches a street, nothing says the two meet as streets, and no
    /// junction is made there.
    @Test func noJunctionIsMadeWhereAThinLineMeetsAStreet() throws {
        let (document, network) = try woodfordsCorner()
        let thin = Set(document.lines.filter { $0.strokeWidth < document.maxStrokeWidth }.map(\.id))
        let thinMeetings = document.meetings.filter { !thin.isDisjoint(with: $0.lineIDs) }
        #expect(!thinMeetings.isEmpty)
        for meeting in thinMeetings {
            #expect(network.unmatchedMeetings.contains(meeting), "\(meeting.position)")
        }
    }

    /// The close-up of Woodfords Corner has what Congress Square's do: roads, sidewalks around
    /// the corners, its signalised crossings, and a pink kerb dot at both ends of every crossing.
    @Test func theWoodfordsCornerCloseUpHasSidewalksCrossingsAndKerbDots() throws {
        let (_, network) = try woodfordsCorner()
        let corner = try #require(network.junctions.first {
            streets($0) == ["Deering Avenue", "Forest Avenue", "Woodford Street"]
        })
        let scene = IntersectionScene.build(junction: corner.intersection, map: network.map,
                                            size: phone.size)
        #expect(surfaces(scene, .road).count >= 3)
        #expect(surfaces(scene, .crossing).count >= 3)
        #expect(surfaces(scene, .sidewalk).count >= 4)
        #expect(surfaces(scene, .crossingEnd).count >= 4)
    }

    /// Every close-up has sidewalks, and none of them runs over a roadway as it is drawn.
    @Test func everyCloseUpHasSidewalksOffTheRoadway() throws {
        let (_, network) = try woodfordsCorner()
        for junction in network.junctions {
            let scene = IntersectionScene.build(junction: junction.intersection, map: network.map,
                                                size: phone.size)
            let sidewalks = surfaces(scene, .sidewalk)
            #expect(sidewalks.count >= 2, "\(junction.announcement)")
            for road in surfaces(scene, .road) {
                for sidewalk in sidewalks {
                    for point in sidewalk.points where phone.contains(point) {
                        let distance = distanceToPolyline(point, road.points)
                        #expect(distance >= road.width / 2,
                                "\(junction.announcement): \(sidewalk.id) runs onto \(road.name) (\(road.id)) at \(point): \(distance) pt from its centreline, half-width \(road.width / 2); sidewalk \(sidewalk.points); road \(road.points)")
                    }
                }
            }
        }
    }

    /// Every crossing in every close-up ends on pavement at both ends, with a kerb dot there —
    /// the pink dots Congress Square's crossings have.
    ///
    /// One exception, and it belongs to the shared close-up rather than to this map: the
    /// close-up only collects sidewalks within `IntersectionScene.radiusMeters` of the junction,
    /// while a crossing is kept if any part of it is inside that. So a crossing at the edge of
    /// the radius can have its far kerb just outside it, and that end is left bare exactly as
    /// it would be in Congress Square. That is allowed only when the end really is beyond the
    /// radius *and* the map does have a pavement waiting for it there — a crossing anywhere
    /// with no pavement at all still fails.
    @Test func everyCrossingEndsInKerbDots() throws {
        let (_, network) = try woodfordsCorner()
        let mapSidewalks = network.map.footways.filter { $0.kind == .sidewalk }
        var crossings = 0
        var beyondTheCloseUp = 0
        for junction in network.junctions {
            let scene = IntersectionScene.build(junction: junction.intersection, map: network.map,
                                                size: phone.size)
            func place(_ point: CGPoint) -> CGPoint {
                let perMetre = scene.scale / network.map.metrics.pointsPerMeter
                return CGPoint(x: scene.center.x + (point.x - junction.intersection.position.x) * perMetre,
                               y: scene.center.y + (point.y - junction.intersection.position.y) * perMetre)
            }
            let dots = surfaces(scene, .crossingEnd).compactMap(\.points.first)
            let merge = PhysicalDimensions.mmToPoints(2.0)
            let radius = IntersectionScene.radiusMeters * scene.scale
            let reach = IntersectionScene.pavementReachMeters * scene.scale
            for crossing in surfaces(scene, .crossing) {
                crossings += 1
                for end in [crossing.points.first!, crossing.points.last!] {
                    if dots.contains(where: { hypot($0.x - end.x, $0.y - end.y) <= merge }) { continue }
                    let outside = hypot(end.x - scene.center.x, end.y - scene.center.y) > radius
                    let pavementOffScene = mapSidewalks.contains {
                        distanceToPolyline(end, $0.points.map(place)) <= reach
                    }
                    let nearest = surfaces(scene, .sidewalk)
                        .map { ($0.id, distanceToPolyline(end, $0.points)) }.min { $0.1 < $1.1 }
                    #expect(outside && pavementOffScene,
                            "\(junction.announcement): \(crossing.name) (\(crossing.id)) has no kerb dot at \(end); crossing \(crossing.points); nearest sidewalk in the close-up \(String(describing: nearest)); beyond the radius \(outside); pavement in the map within reach \(pavementOffScene)")
                    beyondTheCloseUp += 1
                }
            }
        }
        #expect(crossings > 0)
        // The exception has to stay an exception.
        #expect(beyondTheCloseUp * 10 < crossings * 2,
                "\(beyondTheCloseUp) crossing ends are bare out of \(crossings * 2)")
    }

    /// Where OpenStreetMap says a street has sidewalks, they are its; where it says nothing, they
    /// are assumed — and the ids say which, for the touch log.
    @Test func sidewalksSayWhetherTheyAreMappedOrAssumed() throws {
        let (_, network) = try woodfordsCorner()
        #expect(network.mappedSidewalkCount > 0)
        #expect(network.assumedSidewalkCount > 0)
        let ids = network.map.footways.filter { $0.kind == .sidewalk }.map(\.id)
        #expect(ids.contains { $0.hasPrefix(TMapStreetNetwork.Sidewalk.mappedPrefix) })
        #expect(ids.contains { $0.hasPrefix(TMapStreetNetwork.Sidewalk.assumedPrefix) })
    }

    /// The tags, read side by side. Per-side tags win over the street-wide one.
    @Test func sidewalkTagsAreReadSideBySide() {
        typealias Status = TMapStreetNetwork.Sidewalk.Status
        func sides(_ tags: [String: String]) -> [Status] {
            let read = TMapStreetNetwork.sidewalkSides(tags)
            return [read.left, read.right]
        }
        #expect(sides([:]) == [.unknown, .unknown])
        #expect(sides(["sidewalk": "both"]) == [.mapped, .mapped])
        #expect(sides(["sidewalk": "left"]) == [.mapped, .absent])
        #expect(sides(["sidewalk": "right"]) == [.absent, .mapped])
        #expect(sides(["sidewalk": "no"]) == [.absent, .absent])
        #expect(sides(["sidewalk": "separate"]) == [.absent, .absent])
        #expect(sides(["sidewalk": "both", "sidewalk:right": "no"]) == [.mapped, .absent])
        #expect(sides(["sidewalk:both": "yes"]) == [.mapped, .mapped])
    }

    /// Left is left as you travel the way, on a map whose y grows south: heading east, it is north.
    @Test func aSidewalkOnTheLeftOfAnEastboundStreetIsNorthOfIt() {
        let east = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)]
        #expect(TMapStreetNetwork.offset(east, by: 2) == [CGPoint(x: 0, y: -2), CGPoint(x: 10, y: -2)])
        #expect(TMapStreetNetwork.offset(east, by: -2) == [CGPoint(x: 0, y: 2), CGPoint(x: 10, y: 2)])
    }

    /// In every close-up, a crossing reaches both kerbs of the roadway as it is *drawn* — which
    /// for a one-lane street is the close-up's minimum width, wider than the street really is.
    /// A crossing cut to the real width stopped short of both kerbs on Deering Avenue.
    @Test func everyCrossingReachesBothDrawnKerbs() throws {
        let (_, network) = try woodfordsCorner()
        for junction in network.junctions {
            let scene = IntersectionScene.build(junction: junction.intersection, map: network.map,
                                                size: phone.size)
            let roads = surfaces(scene, .road)
            for crossing in surfaces(scene, .crossing) {
                let middle = polylineMidpoint(crossing.points)
                let road = try #require(roads.min {
                    distanceToPolyline(middle, $0.points) < distanceToPolyline(middle, $1.points)
                })
                #expect(polylineLength(crossing.points) >= road.width,
                        "\(junction.announcement): \(crossing.id) is shorter than \(road.name) is wide")
            }
        }
    }

    /// A crossing point becomes a line *across* its street, as wide as the street, centred on it.
    @Test func everyCrossingRunsAcrossItsStreet() throws {
        let (_, network) = try woodfordsCorner()
        let crossings = network.map.footways.filter { $0.kind == .crossing && $0.id.hasPrefix("cn-") }
        #expect(crossings.count == network.crossingCount)
        #expect(network.crossingCount > 0)

        for crossing in crossings {
            let (a, b) = (crossing.points[0], crossing.points[1])
            let middle = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let street = try #require(network.map.roads(near: middle, within: 1).first, "\(crossing.id)")
            #expect(distanceToPolyline(middle, street.points) < 1, "\(crossing.id) is off its street")

            // The street's direction at the crossing, against the crossing's own.
            let segment = zip(street.points, street.points.dropFirst())
                .min { distanceToSegment(middle, $0.0, $0.1) < distanceToSegment(middle, $1.0, $1.1) }!
            let along = CGVector(dx: segment.1.x - segment.0.x, dy: segment.1.y - segment.0.y)
            let across = CGVector(dx: b.x - a.x, dy: b.y - a.y)
            let cosine = (along.dx * across.dx + along.dy * across.dy)
                / (hypot(along.dx, along.dy) * hypot(across.dx, across.dy))
            #expect(abs(cosine) < 0.01, "\(crossing.id) runs along its street, not across it")
        }
    }
}

@MainActor
struct TMapJunctionWiringTests {

    private func makeView(_ document: TMapDocument, _ network: TMapStreetNetwork,
                          onDoubleTap: ((TMapJunction) -> Void)? = nil)
        -> (TMapView.Coordinator, PortlandStreetMapContainerView, TMapCanvasView) {
        let view = TMapView(document: document, junctions: network.junctions,
                            onJunctionDoubleTap: onDoubleTap)
        let coordinator = TMapView.Coordinator(parent: view)
        let container = view.makeContainer(coordinator: coordinator)
        container.frame = phone
        container.layoutIfNeeded()
        return (coordinator, container, coordinator.canvas!)
    }

    /// A finger on a junction feels the junction, not the line it sits on; moving off onto the
    /// line hands back to the line.
    @Test func aJunctionOutranksTheLineBeneathIt() throws {
        let (document, network) = try woodfordsCorner()
        let (coordinator, container, canvas) = makeView(document, network)

        for junction in network.junctions {
            let touch = container.scrollView.convert(canvas.fit.toView(junction.position), from: canvas)
            container.scrollView.onExploreBegan?(touch)
            #expect(coordinator.currentJunction?.id == junction.id, "\(junction.announcement)")
            #expect(coordinator.currentLine == nil)
            container.scrollView.onExploreEnded?()
        }
    }

    /// The junction boxes must not swallow the lines between them: every line still has
    /// somewhere along it, clear of every junction's catch, where it is felt as itself.
    ///
    /// Searched for rather than taken from the middle of a line: a short line such as Grace St
    /// Place runs from a junction to the edge of the page, and on a phone most of it is inside
    /// that junction's catch — exactly as a short block is on the street map.
    @Test func everyLineCanStillBeFeltBetweenItsJunctions() throws {
        let (document, network) = try woodfordsCorner()
        let (coordinator, container, canvas) = makeView(document, network)
        let fit = canvas.fit

        for line in document.lines {
            let length = polylineLength(line.points)
            let clear = stride(from: 0, through: length, by: 1)
                .compactMap { pointAlongPolyline(line.points, distance: $0) }
                .map(fit.toView)
                .first { point in
                    TMapJunction.nearest(to: point, among: network.junctions, fit: fit,
                                         within: StreetMapSizing.intersectionHitRadius) == nil
                        && document.line(at: point, fit: fit, velocity: 0,
                                         streetWidth: StreetMapSizing.roadWidth)?.id == line.id
                }
            let point = try #require(clear, "line \(line.id) is covered by junctions or other lines")
            container.scrollView.onExploreBegan?(container.scrollView.convert(point, from: canvas))
            #expect(coordinator.currentJunction == nil, "line \(line.id) resolved to a junction")
            #expect(coordinator.currentLine?.id == line.id, "line \(line.id)")
            container.scrollView.onExploreEnded?()
        }
    }

    /// A double tap on a junction opens that junction; a double tap on blank paper opens nothing.
    @Test func aDoubleTapOpensTheJunctionUnderTheFinger() throws {
        let (document, network) = try woodfordsCorner()
        var opened: [String] = []
        // Held for the whole test: the scroll view holds its coordinator weakly, as SwiftUI's
        // own ownership expects, so a coordinator dropped here would leave every tap unanswered.
        let (coordinator, container, canvas) = makeView(document, network) { opened.append($0.id) }
        defer { withExtendedLifetime(coordinator) {} }

        let junction = try #require(network.junctions.first)
        let touch = container.scrollView.convert(canvas.fit.toView(junction.position), from: canvas)
        #expect(container.scrollView.onExploreDoubleTapped != nil, "double tap is not wired")
        container.scrollView.onExploreDoubleTapped?(touch)
        #expect(opened == [junction.id], "on the junction at \(touch): opened \(opened)")

        container.scrollView.onExploreDoubleTapped?(CGPoint(x: 4, y: 4))
        #expect(opened == [junction.id], "on blank paper: opened \(opened)")
    }
}

/// The junction close-up is shared by every street map, and used to say it belonged to Congress
/// Square whichever map opened it: in the Back button's hint, and in the session log.
@MainActor
struct CloseUpOriginTests {

    /// Congress Square's own wording, unchanged by the close-up learning where it came from.
    @Test func congressSquareReadsExactlyAsBefore() throws {
        #expect(CloseUpOrigin.congressSquare.backHint == "Returns to the Congress Square map")
        #expect(CloseUpOrigin.congressSquare.logName == "CongressSquare")

        // And a Congress Square close-up's log still files under CongressSquare.
        let map = try PortlandMapLoader.loadStreetMap(context: .current())
        let junction = try #require(map.intersections.first {
            $0.streetNames.contains("Congress Street") && $0.streetNames.contains("High Street")
        })
        let view = IntersectionTouchView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        view.origin = .congressSquare
        view.source = (junction, map)
        view.layoutIfNeeded()
        let metadata = try #require(view.sessionMetadata())
        #expect(metadata["map"] == "CongressSquare")
        #expect(metadata["screen"] == "IntersectionCloseUp")
    }

    @Test func aTMapCloseUpLogsAsTMap() throws {
        let (_, network) = try woodfordsCorner()
        let junction = try #require(network.junctions.first)

        let view = IntersectionTouchView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        view.origin = .tmap
        view.source = (junction.intersection, network.map)
        view.layoutIfNeeded()
        let metadata = try #require(view.sessionMetadata())
        #expect(metadata["map"] == "TMAP")
        #expect(CloseUpOrigin.tmap.backHint == "Returns to the TMAP street map of Portland")
    }

    @Test func aFindAPlaceCloseUpIsNamedForThePlace() {
        let origin = CloseUpOrigin.findAPlace("Monument Square")
        #expect(origin.backHint == "Returns to the Monument Square map")
        #expect(origin.logName == "FindAPlace")
    }
}
