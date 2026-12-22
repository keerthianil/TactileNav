//
//  TMapStreetNetwork.swift
//  TactileNav
//
//  The real streets under the TMAP drawing, so its junctions can be felt and opened.
//
//  The export is a drawing: it has no junctions, sidewalks or crossings (see `TMapDocument`).
//  OpenStreetMap, which TMAP draws from, has the junctions and the crossings. So the junction
//  close-up comes from there, exactly as Congress Square's does: the same `StreetMap`, the same
//  `IntersectionScene`, the same screen and the same haptics. The TMAP drawing is still what is
//  drawn and felt on the overview; OpenStreetMap only answers "what is this junction?"
//
//  **Lined up by measurement, not by assumption.** The drawing is placed on the ground by a
//  similarity transform (scale, rotation, offset) fitted to the places where its lines meet,
//  against the places where OpenStreetMap's streets meet. The scale bar seeds the fit, and the
//  fit then has to agree with it. At Woodfords Corner it does: within half a percent of the
//  printed 30 m bar, with a tenth of a degree of rotation, and most meetings land within about
//  3 m of a real junction. See `TMapStreetNetworkTests`.
//
//  **Only meetings that are street junctions become junctions.** A meeting with no street
//  junction near it is left as plain ink. At Woodfords Corner that is five of thirteen: two
//  where a thin line reaches a street, two at the ends of an unlabelled line OpenStreetMap has
//  no named street for, and one where Woodford Street simply continues into the next stretch of
//  itself.
//
//  **Crossings are mapped; sidewalks mostly are not.** The crossings are recorded as points on
//  the road rather than as lines, and are placed as lines across the road at those points — see
//  `crossings(in:box:roads:)`. Sidewalks are not mapped as lines anywhere near these junctions,
//  and only a few streets say on the street itself whether they have them. So that the
//  close-ups have what Congress Square's do — pavement around the corners, crossings reaching
//  it, kerb dots where they meet — a street that says nothing is **assumed** to have a sidewalk
//  on both sides. That was a deliberate choice for this experiment, made knowing it is an
//  assumption. Where OpenStreetMap does say (`sidewalk=both`, `left`, `right`, `no`), it is
//  followed, and every sidewalk records which it is in its id. See
//  `sidewalks(along:wayTags:near:)`.
//
//  The extract is bundled, not fetched: a study map must not change underfoot or need a signal.
//  Map data © OpenStreetMap contributors, ODbL.
//

import CoreGraphics
import CoreText
import Foundation
import TactileMapCore

// MARK: - Alignment

/// Export SVG units to metres on the ground, in `OSMDocumentBuilder.Box`'s space (x east,
/// y south): `q = [a −b; b a]·p + translation`.
nonisolated struct TMapAlignment: Sendable, Equatable {
    let a: CGFloat
    let b: CGFloat
    let translation: CGPoint

    func toMeters(_ point: CGPoint) -> CGPoint {
        CGPoint(x: a * point.x - b * point.y + translation.x,
                y: b * point.x + a * point.y + translation.y)
    }

    var metersPerUnit: CGFloat { hypot(a, b) }

    /// Clockwise, in degrees. Zero for a north-up export.
    var rotationDegrees: CGFloat { atan2(b, a) * 180 / .pi }

    /// The least-squares similarity carrying each `from` onto its `to`. nil without at least
    /// two distinct points to fit.
    static func fitting(_ pairs: [(from: CGPoint, to: CGPoint)]) -> TMapAlignment? {
        guard pairs.count >= 2 else { return nil }
        let n = CGFloat(pairs.count)
        let meanFrom = CGPoint(x: pairs.map(\.from.x).reduce(0, +) / n,
                               y: pairs.map(\.from.y).reduce(0, +) / n)
        let meanTo = CGPoint(x: pairs.map(\.to.x).reduce(0, +) / n,
                             y: pairs.map(\.to.y).reduce(0, +) / n)
        var spread: CGFloat = 0, sumA: CGFloat = 0, sumB: CGFloat = 0
        for (from, to) in pairs {
            let px = from.x - meanFrom.x, py = from.y - meanFrom.y
            let qx = to.x - meanTo.x, qy = to.y - meanTo.y
            spread += px * px + py * py
            sumA += px * qx + py * qy
            sumB += px * qy - py * qx
        }
        guard spread > 0 else { return nil }
        let a = sumA / spread, b = sumB / spread
        return TMapAlignment(a: a, b: b,
                             translation: CGPoint(x: meanTo.x - (a * meanFrom.x - b * meanFrom.y),
                                                  y: meanTo.y - (b * meanFrom.x + a * meanFrom.y)))
    }

    /// Places `meetings` (SVG units) over `junctions` (metres).
    ///
    /// First every placement the scale bar allows — north up, at the bar's scale, one meeting
    /// laid on one junction — keeping the one that lays the most meetings within `tolerance` of
    /// a junction. Then a least-squares fit to those matches, repeated as the matches settle.
    /// nil if fewer than three meetings ever match: two points always fit, so they prove nothing.
    static func align(meetings: [CGPoint], to junctions: [CGPoint],
                      metersPerUnit seed: CGFloat, tolerance: CGFloat) -> TMapAlignment? {
        guard seed > 0, !meetings.isEmpty, !junctions.isEmpty else { return nil }

        // Called meetings² × junctions times by the search below, so a plain loop rather than
        // building an array of distances each time.
        func nearest(_ point: CGPoint) -> (point: CGPoint, distance: CGFloat) {
            var best = junctions[0]
            var bestSquared = CGFloat.greatestFiniteMagnitude
            for junction in junctions {
                let dx = junction.x - point.x, dy = junction.y - point.y
                let squared = dx * dx + dy * dy
                if squared < bestSquared { best = junction; bestSquared = squared }
            }
            return (best, bestSquared.squareRoot())
        }
        func matches(_ alignment: TMapAlignment) -> [(from: CGPoint, to: CGPoint, distance: CGFloat)] {
            meetings.compactMap { meeting in
                let found = nearest(alignment.toMeters(meeting))
                return found.distance <= tolerance ? (meeting, found.point, found.distance) : nil
            }
        }

        var best: (alignment: TMapAlignment, count: Int, error: CGFloat)?
        for meeting in meetings {
            for junction in junctions {
                let candidate = TMapAlignment(a: seed, b: 0, translation: CGPoint(
                    x: junction.x - seed * meeting.x, y: junction.y - seed * meeting.y))
                // Only the count and the total miss matter here, so no array per candidate.
                var count = 0
                var error: CGFloat = 0
                for other in meetings {
                    let distance = nearest(candidate.toMeters(other)).distance
                    if distance <= tolerance { count += 1; error += distance }
                }
                if best == nil || count > best!.count || (count == best!.count && error < best!.error) {
                    best = (candidate, count, error)
                }
            }
        }
        guard var alignment = best?.alignment else { return nil }

        for _ in 0..<4 {
            let found = matches(alignment)
            guard found.count >= 3,
                  let refined = fitting(found.map { ($0.from, $0.to) }) else { return nil }
            alignment = refined
        }
        return matches(alignment).count >= 3 ? alignment : nil
    }
}

// MARK: - A junction on the drawing

/// A meeting on the TMAP drawing that OpenStreetMap confirms is a street junction.
nonisolated struct TMapJunction: Sendable {
    /// Where the export's lines meet, in SVG units. The box is drawn and felt here, on the
    /// drawing, not where OpenStreetMap puts it.
    let position: CGPoint
    /// The export's lines that meet here.
    let lineIDs: [Int]
    /// OpenStreetMap's junction at the same place, in `TMapStreetNetwork.map`'s space. It is
    /// what is spoken, and what the close-up opens.
    let intersection: Intersection
    /// How far apart the two are on the ground once aligned.
    let offsetMeters: CGFloat

    var id: String { intersection.id }
    var announcement: String { intersection.announcement }

    /// The junction nearest a point on screen within `radius` screen points.
    ///
    /// In screen points, as every catch radius on the street map is: it is a fingertip's
    /// tolerance, and it must not shrink with the scale-to-fit.
    static func nearest(to viewPoint: CGPoint, among junctions: [TMapJunction], fit: TMapFit,
                        within radius: CGFloat) -> TMapJunction? {
        junctions
            .map { junction -> (TMapJunction, CGFloat) in
                let centre = fit.toView(junction.position)
                return (junction, hypot(centre.x - viewPoint.x, centre.y - viewPoint.y))
            }
            .filter { $0.1 <= radius }
            .min { $0.1 < $1.1 }?.0
    }
}

// MARK: - The network

nonisolated struct TMapStreetNetwork {

    /// OpenStreetMap's streets and crossings, built exactly as a fetched map is. The close-up
    /// is cut from this.
    let map: StreetMap
    let alignment: TMapAlignment
    let junctions: [TMapJunction]
    /// Meetings on the drawing with no street junction near them: left as plain ink.
    let unmatchedMeetings: [TMapMeeting]
    /// Crossings placed from OpenStreetMap's crossing points.
    let crossingCount: Int
    /// Sidewalk stretches on a side OpenStreetMap says has one.
    let mappedSidewalkCount: Int
    /// Sidewalk stretches on a side OpenStreetMap says nothing about — assumed.
    let assumedSidewalkCount: Int

    /// The bundled extract: OpenStreetMap at Woodfords Corner, fetched once with the app's own
    /// Overpass query (`OverpassClient.streetNetworkQuery`) plus the crossing points.
    static let resource = "TMAP-WoodfordsCorner-OSM"

    /// The box that extract was cut to: 1.4 km square, centred on the middle of the TMAP page,
    /// which is about 275 by 420 m.
    ///
    /// Far bigger than the page on purpose. The document builder keeps the vertices of a way
    /// that fall inside the box and drops a segment that crosses its edge — and a quiet street
    /// can be one straight segment hundreds of metres long. In a 600 m box Codman Street lost
    /// all but its first 9.7 m that way, and the close-up drew a stub. At 1.4 km no segment
    /// that crosses the edge passes within 80 m of the page.
    static let box = OSMDocumentBuilder.Box(centreLatitude: 43.6717, centreLongitude: -70.2845,
                                            halfSpanMeters: 700)

    /// How far a meeting may land from a junction and still be that junction, once aligned.
    /// The worst real match at Woodfords Corner is under 7 m — a five-way that OpenStreetMap
    /// draws a few metres from where TMAP draws it — and the nearest wrong one is over 30 m.
    static let matchWithinMeters: CGFloat = 12

    /// How close a crossing point must sit to a street's centreline to be on it. Crossing
    /// points are nodes *of* the street, so this only has to absorb the 1 m simplification the
    /// builder applies to the centreline.
    static let crossingOnStreetMeters: CGFloat = 2

    /// How far a crossing runs past the edge of its street, each side.
    ///
    /// The close-up never draws a roadway narrower than `IntersectionScene.minimumRoadWidthMM`,
    /// which on a phone is about 4.7 m of ground — wider than a one-lane street really is. Cut to
    /// the street's real width, a crossing on one stopped short of both drawn kerbs. A metre
    /// past the edge reaches the kerb as drawn, and is where a painted crossing really ends.
    static let crossingPastKerbMeters: CGFloat = 1

    enum LoadError: Error {
        case missing
        case noScaleBar
        case notAligned
    }

    static func load(for document: TMapDocument, context: PortlandMapLoader.LoadContext,
                     bundle: Bundle = .main) throws -> TMapStreetNetwork {
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            throw LoadError.missing
        }
        return try build(for: document, overpass: Data(contentsOf: url),
                         metrics: context.metrics, labelFont: context.labelFont)
    }

    static func build(for document: TMapDocument, overpass: Data,
                      metrics: StreetMapSizing.Metrics, labelFont: CTFont) throws -> TMapStreetNetwork {
        guard let scaleBar = document.scaleBar else { throw LoadError.noScaleBar }

        // The same builder a fetched postcode goes through, so the streets, lanes and junctions
        // are exactly what the rest of the app would make of this ground.
        let built = try OSMDocumentBuilder.build(overpass: overpass, box: box, name: "Woodfords Corner")
        let roads = built.features.filter { $0.elementType == .road }

        let osmJunctions: [(id: String, position: CGPoint)] = built.features.compactMap { element in
            guard element.elementType == .intersection,
                  case .point(let at) = element.geometry else { return nil }
            return (element.id, CGPoint(x: at.x, y: at.y))
        }

        let meetings = document.meetings
        guard let alignment = TMapAlignment.align(
            meetings: meetings.map(\.position), to: osmJunctions.map(\.position),
            metersPerUnit: scaleBar.metersPerUnit, tolerance: matchWithinMeters)
        else { throw LoadError.notAligned }

        // Each meeting to its nearest junction, and each junction to one meeting at most — the
        // nearer, if two ever reached for the same one.
        var claimed: [String: (meeting: TMapMeeting, distance: CGFloat, ground: CGPoint)] = [:]
        for meeting in meetings {
            let ground = alignment.toMeters(meeting.position)
            guard let nearest = osmJunctions.min(by: {
                hypot($0.position.x - ground.x, $0.position.y - ground.y)
                    < hypot($1.position.x - ground.x, $1.position.y - ground.y)
            }) else { continue }
            let distance = hypot(nearest.position.x - ground.x, nearest.position.y - ground.y)
            guard distance <= matchWithinMeters else { continue }
            if let held = claimed[nearest.id], held.distance <= distance { continue }
            claimed[nearest.id] = (meeting, distance, nearest.position)
        }

        // Crossings and sidewalks join the streets in the one document, so the close-up finds
        // them exactly where it finds a mapped city's.
        let crossings = crossings(in: overpass, box: box, roads: roads)
        let sidewalks = sidewalks(along: roads, wayTags: wayTags(in: overpass),
                                  near: claimed.values.map(\.ground))
        let osm = TactileMapDocument(version: built.version, bounds: built.bounds,
                                     features: built.features + crossings + sidewalks,
                                     metadata: built.metadata)

        let map = StreetMap.build(document: osm, extras: nil, metrics: metrics, labelFont: labelFont)
        let intersectionsByID = Dictionary(map.intersections.map { ($0.id, $0) },
                                           uniquingKeysWith: { first, _ in first })

        let junctions = claimed.compactMap { id, match -> TMapJunction? in
            guard let intersection = intersectionsByID[id] else { return nil }
            return TMapJunction(position: match.meeting.position, lineIDs: match.meeting.lineIDs,
                                intersection: intersection, offsetMeters: match.distance)
        }
        .sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) }

        let unmatched = meetings.filter { meeting in
            !junctions.contains { $0.position == meeting.position }
        }

        return TMapStreetNetwork(
            map: map, alignment: alignment, junctions: junctions, unmatchedMeetings: unmatched,
            crossingCount: crossings.count,
            mappedSidewalkCount: sidewalks.filter { $0.id.hasPrefix(Sidewalk.mappedPrefix) }.count,
            assumedSidewalkCount: sidewalks.filter { $0.id.hasPrefix(Sidewalk.assumedPrefix) }.count)
    }

    // MARK: Crossings

    /// OpenStreetMap's crossing points, as crossings a finger can follow.
    ///
    /// Congress Square's crossings are mapped as short lines from kerb to kerb. Here they are
    /// mapped the other common way: as a point on the street, tagged with what kind of crossing
    /// it is. Where it is, and that it is there, is the data; the line is drawn straight across
    /// the street at that point, as wide as the street the close-up draws — its lane count times
    /// `IntersectionScene.laneWidthMeters`, the same rule the roadway itself is sized by — and
    /// `crossingPastKerbMeters` beyond it each side. With
    /// no sidewalk mapped to reach, the close-up leaves its ends where they are and gives them no
    /// kerb dot, which is what it already does for any crossing with no pavement beside it.
    ///
    /// A point tagged `crossing=no` marks a place you may *not* cross, and is skipped.
    static func crossings(in overpass: Data, box: OSMDocumentBuilder.Box,
                          roads: [MapElement]) -> [MapElement] {
        struct Answer: Decodable {
            struct Element: Decodable {
                let type: String
                let id: Int
                let lat: Double?
                let lon: Double?
                let tags: [String: String]?
            }
            let elements: [Element]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: overpass) else { return [] }

        let streets: [(points: [CGPoint], lanes: Int)] = roads.compactMap { road in
            guard case .lineString(let coordinates) = road.geometry else { return nil }
            return (coordinates.map { CGPoint(x: $0.x, y: $0.y) },
                    Int(road.properties.custom["lanes"] ?? "") ?? 1)
        }

        var result: [MapElement] = []
        for node in answer.elements where node.type == "node" {
            guard let lat = node.lat, let lon = node.lon, let tags = node.tags,
                  tags["highway"] == "crossing", tags["crossing"] != "no" else { continue }
            let point = box.project(latitude: lat, longitude: lon)

            var best: (a: CGPoint, b: CGPoint, distance: CGFloat, lanes: Int)?
            for street in streets {
                for (a, b) in zip(street.points, street.points.dropFirst()) {
                    let distance = distanceToSegment(point, a, b)
                    if best == nil || distance < best!.distance { best = (a, b, distance, street.lanes) }
                }
            }
            guard let best, best.distance <= crossingOnStreetMeters else { continue }
            let length = hypot(best.b.x - best.a.x, best.b.y - best.a.y)
            guard length > 0 else { continue }

            let along = CGVector(dx: (best.b.x - best.a.x) / length, dy: (best.b.y - best.a.y) / length)
            let t = min(max((point.x - best.a.x) * along.dx + (point.y - best.a.y) * along.dy, 0), length)
            let foot = CGPoint(x: best.a.x + along.dx * t, y: best.a.y + along.dy * t)
            let half = CGFloat(max(best.lanes, 1)) * IntersectionScene.laneWidthMeters / 2
                + crossingPastKerbMeters
            let ends = [CGPoint(x: foot.x + along.dy * half, y: foot.y - along.dx * half),
                        CGPoint(x: foot.x - along.dy * half, y: foot.y + along.dx * half)]

            var custom = ["source": "osm crossing node \(node.id)"]
            if let markings = tags["crossing:markings"] { custom["crossing_markings"] = markings }
            if let control = tags["crossing"] { custom["crossing_control"] = control }
            result.append(MapElement(
                id: "cn-\(node.id)",
                elementType: .crosswalk,
                geometry: .lineString(ends.map { TactileCoordinate(x: Double($0.x), y: Double($0.y)) }),
                properties: TactileProperties(name: "Crosswalk", category: "crossing",
                                              isAccessible: true, custom: custom)))
        }
        return result
    }
}

// MARK: - Sidewalks

nonisolated extension TMapStreetNetwork {

    enum Sidewalk {
        /// Every sidewalk's id says where it came from, so a touch log can tell the two apart.
        static let mappedPrefix = "sw-osm-"
        static let assumedPrefix = "sw-assumed-"

        /// How far a sidewalk's centreline sits beyond the edge of its street's lanes.
        ///
        /// Two jobs, and the second sets the number. On the ground it is about where a US
        /// sidewalk is: a kerb, a grass strip, then the walk. In the close-up it is what lets the
        /// roadway be drawn at its own width *and* keep its kerb gap: the close-up never draws a
        /// roadway under 6 mm, which for a one-lane street is wider than the street, and the 4 mm
        /// sidewalk beside it has to clear that on the smallest phone. On a 375-point screen a
        /// one-lane street needs 4.8 m between centrelines; 3.5 m gives it 5.15, where 3 m left
        /// the roadway touching its pavement.
        static let setbackMeters: CGFloat = 3.5

        /// Sidewalks are made only along streets this close to one of the map's junctions —
        /// the close-up's 26 m radius, with room for a street to bend away and come back.
        static let reachMeters: CGFloat = 60

        /// How finely a sidewalk is tested against the streets it meets. Far below a fingertip:
        /// at the close-up's scale it is about 2 points.
        static let sampleMeters: CGFloat = 0.25

        /// A scrap shorter than this, left between two side streets, is not kept.
        static let shortestMeters: CGFloat = 2

        /// Half the close-up's narrowest roadway, in metres — its 6 mm floor at the close-up's
        /// scale is about 4.7 m on a phone — rounded up. A street is never treated as narrower.
        static let narrowestHalfRoadMeters: CGFloat = 2.5

        /// Half a sidewalk as the close-up draws it: 4 mm, about 3.3 m at its scale, rounded up.
        static let halfWidthMeters: CGFloat = 1.75

        enum Side: String { case left, right }

        /// What OpenStreetMap says about one side of a street.
        enum Status: Equatable {
            /// It says there is a sidewalk.
            case mapped
            /// It says there is none — or that it is mapped as its own line, which the extract
            /// carries as a real footway if there is one.
            case absent
            /// It says nothing. Assumed to have one.
            case unknown
        }
    }

    /// Each side of a street, from its tags: `sidewalk=both|left|right|no|separate`, and the
    /// per-side `sidewalk:both|left|right=yes|no|separate`, the per-side ones winning. Left and
    /// right are as seen travelling the way in its own direction.
    static func sidewalkSides(_ tags: [String: String])
        -> (left: Sidewalk.Status, right: Sidewalk.Status) {
        func status(_ value: String?) -> Sidewalk.Status? {
            switch value {
            case "yes": return .mapped
            case "no", "none", "separate": return .absent
            default: return nil
            }
        }
        var left = Sidewalk.Status.unknown, right = Sidewalk.Status.unknown
        switch tags["sidewalk"] {
        case "both", "yes": (left, right) = (.mapped, .mapped)
        case "left": (left, right) = (.mapped, .absent)
        case "right": (left, right) = (.absent, .mapped)
        case "no", "none", "separate": (left, right) = (.absent, .absent)
        default: break
        }
        if let both = status(tags["sidewalk:both"]) { (left, right) = (both, both) }
        if let value = status(tags["sidewalk:left"]) { left = value }
        if let value = status(tags["sidewalk:right"]) { right = value }
        return (left, right)
    }

    /// Every way's tags, by way id. The document builder keeps what a road needs and drops the
    /// rest, sidewalk tags included, so they are read from the extract directly.
    static func wayTags(in overpass: Data) -> [Int: [String: String]] {
        struct Answer: Decodable {
            struct Element: Decodable {
                let type: String
                let id: Int
                let tags: [String: String]?
            }
            let elements: [Element]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: overpass) else { return [:] }
        var tags: [Int: [String: String]] = [:]
        for element in answer.elements where element.type == "way" { tags[element.id] = element.tags ?? [:] }
        return tags
    }

    /// The sidewalks of every street near a junction, as Congress Square's would be mapped.
    ///
    /// Each runs alongside its street at `Sidewalk.setbackMeters` beyond the lanes, and runs on
    /// into the corner until it reaches the kerb of the street it meets. The two sidewalks at a
    /// corner therefore overlap there rather than stopping short of each other, and the corner
    /// is solid pavement — the way a real one is, and the way Congress Square's mapped sidewalks
    /// join. Stopping each at the other's sidewalk line instead left a notch at every corner,
    /// and a crossing landing near a corner landed in the notch, with nowhere for its kerb dot.
    ///
    /// Every other piece of street cuts it, including a piece of the same street: a street
    /// split where it bends must not run its inside sidewalk across its own next stretch. A
    /// piece that carries straight on does not cut it, because its square end stops exactly
    /// where the sidewalk's own street ends. And a stretch that bends back nearer its own street
    /// than it should be — the inside of a bend tighter than the setback — is dropped.
    static func sidewalks(along roads: [MapElement], wayTags: [Int: [String: String]],
                          near junctions: [CGPoint]) -> [MapElement] {
        struct Street {
            let id: String
            let name: String
            let points: [CGPoint]
            let setback: CGFloat
            /// How close another street's sidewalk may come: its kerb, plus half a sidewalk.
            let kerb: CGFloat
            let reach: CGRect
            let tags: [String: String]
        }
        let streets: [Street] = roads.compactMap { road in
            guard case .lineString(let coordinates) = road.geometry, coordinates.count >= 2 else { return nil }
            let points = coordinates.map { CGPoint(x: $0.x, y: $0.y) }
            let lanes = CGFloat(max(Int(road.properties.custom["lanes"] ?? "") ?? 1, 1))
            let halfRoad = max(lanes * IntersectionScene.laneWidthMeters / 2, Sidewalk.narrowestHalfRoadMeters)
            let setback = lanes * IntersectionScene.laneWidthMeters / 2 + Sidewalk.setbackMeters
            // "r-<way id>", or "r-<way id>-<piece>" where clipping split the way.
            let parts = road.id.split(separator: "-")
            let wayID = parts.count >= 2 ? Int(parts[1]) : nil
            return Street(id: road.id, name: road.properties.name, points: points, setback: setback,
                          kerb: halfRoad + Sidewalk.halfWidthMeters,
                          reach: boundingBox(points).insetBy(dx: -setback, dy: -setback),
                          tags: wayID.flatMap { wayTags[$0] } ?? [:])
        }

        var result: [MapElement] = []
        for street in streets
        where junctions.contains(where: { distanceToPolyline($0, street.points) <= Sidewalk.reachMeters }) {
            let sides = sidewalkSides(street.tags)
            for (side, status) in [(Sidewalk.Side.left, sides.left), (.right, sides.right)]
            where status != .absent {
                let line = offset(street.points, by: side == .left ? street.setback : -street.setback)
                let span = boundingBox(line)
                let others = streets.filter { $0.id != street.id && $0.reach.intersects(span) }
                let length = polylineLength(line)

                // The stretches clear of every other street's sidewalk line.
                var runs: [(start: CGFloat, end: CGFloat)] = []
                var runStart: CGFloat?
                var travelled: CGFloat = 0
                while true {
                    let at = min(travelled, length)
                    let point = pointAlongPolyline(line, distance: at) ?? line[line.count - 1]
                    // `reach` is wider than `kerb`, so a point outside it cannot be cut by that
                    // street — the cheap test first.
                    let clear = !others.contains {
                        $0.reach.contains(point) && squareEndedDistance(point, $0.points) < $0.kerb
                    }
                        && distanceToPolyline(point, street.points) >= street.setback - 0.5
                    if clear, runStart == nil { runStart = at }
                    if !clear, let start = runStart { runs.append((start, at)); runStart = nil }
                    if at >= length { break }
                    travelled += Sidewalk.sampleMeters
                }
                if let start = runStart { runs.append((start, length)) }

                let prefix = status == .mapped ? Sidewalk.mappedPrefix : Sidewalk.assumedPrefix
                let source = status == .mapped
                    ? "OpenStreetMap: \(street.name) has a sidewalk on this side"
                    : "Assumed: OpenStreetMap says nothing about a sidewalk on \(street.name)"
                for (index, run) in runs.enumerated() where run.end - run.start >= Sidewalk.shortestMeters {
                    let points = subpath(of: line, from: run.start, to: run.end)
                    guard points.count >= 2 else { continue }
                    result.append(MapElement(
                        id: "\(prefix)\(street.id)-\(side.rawValue)-\(index)",
                        elementType: .street,
                        geometry: .lineString(points.map { TactileCoordinate(x: Double($0.x), y: Double($0.y)) }),
                        properties: TactileProperties(
                            name: "Sidewalk", category: "footway", isAccessible: true,
                            custom: ["footway": "sidewalk", "source": source])))
                }
            }
        }
        return result
    }

    /// A polyline moved `distance` to its left — negative for its right — as seen travelling
    /// along it, with y growing south. Bends are mitred, the mitre capped at twice the distance
    /// so a sharp one does not throw a spike out across the block.
    static func offset(_ points: [CGPoint], by distance: CGFloat) -> [CGPoint] {
        func leftNormal(_ a: CGPoint, _ b: CGPoint) -> CGVector? {
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 0 else { return nil }
            return CGVector(dx: (b.y - a.y) / length, dy: -(b.x - a.x) / length)
        }
        let normals = zip(points, points.dropFirst()).map { leftNormal($0, $1) }
        return points.indices.map { index in
            let before = index > 0 ? normals[index - 1] : nil
            let after = index < normals.count ? normals[index] : nil
            guard var normal = before ?? after else { return points[index] }
            if let before, let after {
                let sum = CGVector(dx: before.dx + after.dx, dy: before.dy + after.dy)
                let length = hypot(sum.dx, sum.dy)
                if length > 0.0001 {
                    let unit = CGVector(dx: sum.dx / length, dy: sum.dy / length)
                    let cosine = max(unit.dx * before.dx + unit.dy * before.dy, 0.5)
                    normal = CGVector(dx: unit.dx / cosine, dy: unit.dy / cosine)
                }
            }
            return CGPoint(x: points[index].x + normal.dx * distance,
                           y: points[index].y + normal.dy * distance)
        }
    }

    /// Distance to a street's centreline with its two ends cut square rather than rounded.
    ///
    /// A side street ends on the centreline of the street it meets. Rounded, its end reaches
    /// right across that street and cuts the pavement on the *far* side too — leaving a gap
    /// where nothing joins. Square, it cuts only the near side, where the side street really
    /// does go through.
    static func squareEndedDistance(_ point: CGPoint, _ line: [CGPoint]) -> CGFloat {
        var nearest = CGFloat.greatestFiniteMagnitude
        for (a, b) in zip(line, line.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > 0 else { continue }
            let along = ((point.x - a.x) * dx + (point.y - a.y) * dy) / length
            guard along >= 0, along <= length else { continue }
            nearest = min(nearest, abs((point.x - a.x) * dy - (point.y - a.y) * dx) / length)
        }
        // Inside bends the segments' square ends leave a notch; the vertex closes it.
        for vertex in line.dropFirst().dropLast() {
            nearest = min(nearest, hypot(point.x - vertex.x, point.y - vertex.y))
        }
        return nearest
    }
}
