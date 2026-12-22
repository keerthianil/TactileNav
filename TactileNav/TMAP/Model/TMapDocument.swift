//
//  TMapDocument.swift
//  TactileNav
//
//  A LightHouse TMAP export, read for what it is: a drawing of a map rather than a map.
//
//  TMAP turns an address into an embossable SVG. What comes out is ink — polylines in one
//  colour at two widths, braille labels beyond the ends of some of them, a marker, a north
//  arrow and a scale bar. There are no element types, no sidewalks, no crossings, no junctions,
//  and no street names on the lines themselves. Everything here comes out of that drawing, and
//  nothing is added to it.
//
//  Two things can be recovered exactly, and are:
//
//  • **Which street a line is, for the lines TMAP labelled.** Each label sits at a fixed offset
//    beyond the end of the line it names, at the edge of the map — 12.8 units off a side, 15
//    above the top, 30 below the bottom — and the export's own key spells every label out
//    ("WDF    Woodfords St -- E-W"). Joining the two names those lines without guessing. A line
//    with no label at either end stays unnamed: deciding which street an interior stretch
//    continues means reconstructing junctions, which this does not attempt.
//
//  • **The two line widths.** Some lines are drawn at 2 px and some at 1 px, and that ratio is
//    kept. It is *not* read as a type. The key defines a Path as a 1 px dashed line in a
//    different grey, and no line on the map is drawn that way — the dash pattern appears on the
//    key's sample swatch and nowhere else, in the SVG or in TMAP's own PDF. A 1 px line is a
//    thinner line, and nothing more is claimed about it.
//
//  Two more things are read because the street network needs them, and both are measured, not
//  inferred: the scale bar's length, from the braille number TMAP prints over it, and the
//  places where lines share a vertex. Which of those places are street junctions is not
//  decided here — OpenStreetMap decides it. See `TMapStreetNetwork`.
//

import CoreGraphics
import Foundation
import TactileMapView

// MARK: - Model

/// One polyline from the export, in the export's own coordinates.
nonisolated struct TMapLine: Identifiable, Sendable, Equatable {
    /// Position in document order. Stable for a given file, so it doubles as the feedback
    /// identifier: moving from one line to the next is a change, staying on one is not.
    let id: Int
    let points: [CGPoint]
    /// As authored, in SVG units. Only its ratio to the widest line is used.
    let strokeWidth: CGFloat
    /// The label TMAP printed at one of this line's ends, if it printed one.
    let code: String?
    /// The street that label stands for, from the export's key.
    let streetName: String?

    /// What a finger on this line hears: the street's name where the key gives one, and
    /// "Street" where it does not. Every line is a street as far as feedback goes, because a
    /// street is all the file says any of them is.
    var announcement: String { streetName ?? "Street" }
}

/// A piece of text placed on the map: a street label, or the "N" of the north arrow.
nonisolated struct TMapLabel: Sendable, Equatable {
    enum Anchor: Sendable { case start, middle, end }

    /// The baseline point the SVG positions the text by.
    let position: CGPoint
    let anchor: Anchor
    let text: String
}

/// The scale bar: one horizontal stroke, and the ground it stands for as TMAP prints it.
nonisolated struct TMapScaleBar: Sendable, Equatable {
    /// The stroke's length, in SVG units.
    let length: CGFloat
    /// What the label over it says that length is.
    let meters: CGFloat

    var metersPerUnit: CGFloat { meters / length }
}

/// A vertex two or more of the export's lines share — where the ink joins.
///
/// Not a junction. Two lines also meet where one street simply continues into the next stretch
/// of itself, and where a thin line reaches a street. Only OpenStreetMap can say which meetings
/// are street junctions, and `TMapStreetNetwork` asks it.
nonisolated struct TMapMeeting: Sendable, Equatable {
    let position: CGPoint
    /// The lines that share the vertex, in id order.
    let lineIDs: [Int]
}

nonisolated struct TMapDocument: Sendable {

    /// The page, in SVG units. The model space everything else is in.
    let size: CGSize
    let lines: [TMapLine]
    /// The labels that name a line, as printed.
    let streetLabels: [TMapLabel]
    /// The north arrow's "N", if the export has one.
    let northLabel: TMapLabel?
    /// The address marker. TMAP draws it as concentric circles; this is their shared centre.
    let markers: [CGPoint]
    /// The north arrow and the scale bar — the export's `<line>` elements.
    let orientationStrokes: [(from: CGPoint, to: CGPoint)]
    /// The scale bar, if its label could be read. See `scaleBar(texts:strokes:)`.
    let scaleBar: TMapScaleBar?
    /// Paths, texts, circles and lines that could not be read and were left out.
    let skippedElements: Int
    /// The widest stroke in the export. It is drawn at the app's street width, and the rest in
    /// proportion to it. Worked out once at parse time: hit-testing reads it for every line on
    /// every touch sample.
    let maxStrokeWidth: CGFloat
}

// MARK: - Fit

/// The one transform between the export's coordinates and the screen.
///
/// Scale-to-fit, aspect preserved, centred. Drawing goes through `toView` and hit-testing
/// through `toSVG`, so there is no second copy of the scale that could drift from this one.
nonisolated struct TMapFit: Equatable, Sendable {
    /// Screen points per SVG unit.
    let scale: CGFloat
    /// Where the SVG's origin lands, in view coordinates.
    let origin: CGPoint

    init(fitting size: CGSize, into bounds: CGRect) {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else {
            // Nothing to fit, or nowhere to fit it. Identity keeps every conversion finite.
            scale = 1
            origin = bounds.origin
            return
        }
        scale = min(bounds.width / size.width, bounds.height / size.height)
        origin = CGPoint(x: bounds.midX - size.width * scale / 2,
                         y: bounds.midY - size.height * scale / 2)
    }

    func toView(_ point: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
    }

    func toSVG(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
    }

    /// A distance on screen, in SVG units.
    func toSVG(length: CGFloat) -> CGFloat { length / scale }
}

// MARK: - Hit testing

nonisolated extension TMapDocument {

    /// How wide a line is drawn on screen: the widest line in the export at the app's street
    /// width, every other line in proportion, so a 1 px line is half a 2 px one.
    func drawnWidth(of line: TMapLine, streetWidth: CGFloat) -> CGFloat {
        StreetMapSizing.width(of: .street, streetWidth: streetWidth) * line.strokeWidth / maxStrokeWidth
    }

    /// The line under a point on screen, or nil for empty paper.
    ///
    /// The same rule as `StreetMap.feature(at:velocity:)`: nearest centreline wins, within
    /// `max(half the drawn width, roadHitRadius)` plus a bonus that grows with finger speed.
    /// The radius is a fingertip's tolerance, so it stays in screen points whatever the fit —
    /// it is converted into SVG units through the fit rather than applied in them. Applying
    /// 22 SVG units on a map shown at half size would quietly halve the finger.
    func line(at viewPoint: CGPoint, fit: TMapFit, velocity: CGFloat, streetWidth: CGFloat,
              hitConfig: HitDetectionConfig = .default) -> TMapLine? {
        let point = fit.toSVG(viewPoint)
        let bonus = min(velocity / hitConfig.velocityDivisor, hitConfig.velocityBonusMax)

        var best: (line: TMapLine, distance: CGFloat)?
        for line in lines {
            let radius = max(drawnWidth(of: line, streetWidth: streetWidth) / 2,
                             StreetMapSizing.roadHitRadius)
            let distance = distanceToPolyline(point, line.points)
            guard distance <= fit.toSVG(length: radius + bonus) else { continue }
            if best == nil || distance < best!.distance { best = (line, distance) }
        }
        return best?.line
    }
}

// MARK: - Meetings

nonisolated extension TMapDocument {

    /// Every vertex that two or more lines share, top to bottom.
    ///
    /// Exact equality, no tolerance. TMAP writes a shared vertex as the same coordinate in every
    /// line that reaches it, so where the ink joins is already in the file; snapping nearby ends
    /// together would be making joins the export did not draw.
    var meetings: [TMapMeeting] {
        struct Vertex: Hashable { let x: CGFloat, y: CGFloat }
        var linesAt: [Vertex: Set<Int>] = [:]
        for line in lines {
            for point in line.points { linesAt[Vertex(x: point.x, y: point.y), default: []].insert(line.id) }
        }
        return linesAt
            .filter { $0.value.count >= 2 }
            .map { TMapMeeting(position: CGPoint(x: $0.key.x, y: $0.key.y), lineIDs: $0.value.sorted()) }
            .sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) }
    }
}

// MARK: - Loading

nonisolated extension TMapDocument {

    static let mapResource = "Tactile-Map"
    /// The print key rather than the braille one: the same entries, in plain text.
    static let keyResource = "Print-Legend-1"

    enum LoadError: Error {
        case missing(String)
        case noLines
    }

    /// The bundled Portland export. The key is optional — without it the map still loads, and
    /// every line is simply unnamed.
    static func load(bundle: Bundle = .main) throws -> TMapDocument {
        guard let url = bundle.url(forResource: mapResource, withExtension: "svg") else {
            throw LoadError.missing(mapResource)
        }
        let svg = try Data(contentsOf: url)
        let key = bundle.url(forResource: keyResource, withExtension: "svg")
            .flatMap { try? Data(contentsOf: $0) }
        let document = parse(svg: svg, key: key)
        guard !document.lines.isEmpty else { throw LoadError.noLines }
        return document
    }

    /// How far a label may sit from the end of the line it names, in SVG units. TMAP's own
    /// offsets are 12.8, 15 and 30; this leaves room either side of the largest.
    static let labelReach: CGFloat = 40

    /// Reads whatever can be read. An element that cannot be — a malformed number, a curve, a
    /// path with one point — is counted and left out, and the rest of the map still loads.
    static func parse(svg: Data, key: Data?) -> TMapDocument {
        let elements = SVGElementCollector.collect(svg)
        var skipped = 0

        var size = CGSize.zero
        if let root = elements.first(where: { $0.name == "svg" }),
           let width = number(root.attributes["width"]),
           let height = number(root.attributes["height"]) {
            size = CGSize(width: width, height: height)
        }

        var rawLines: [(points: [CGPoint], stroke: CGFloat)] = []
        var texts: [TMapLabel] = []
        var markers: [CGPoint] = []
        var strokes: [(from: CGPoint, to: CGPoint)] = []

        for element in elements {
            let a = element.attributes
            switch element.name {
            case "path":
                guard let d = a["d"], let points = polyline(fromPathData: d) else { skipped += 1; continue }
                rawLines.append((points, strokeWidth(a)))
            case "text":
                guard let x = number(a["x"]), let y = number(a["y"]) else { skipped += 1; continue }
                let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let anchor: TMapLabel.Anchor = switch a["text-anchor"] ?? "start" {
                case "middle": .middle
                case "end": .end
                default: .start
                }
                texts.append(TMapLabel(position: CGPoint(x: x, y: y), anchor: anchor, text: text))
            case "circle":
                guard let cx = number(a["cx"]), let cy = number(a["cy"]) else { skipped += 1; continue }
                let center = CGPoint(x: cx, y: cy)
                // Concentric circles are one marker drawn as a ring on a halo.
                if !markers.contains(where: { hypot($0.x - cx, $0.y - cy) < 0.5 }) { markers.append(center) }
            case "line":
                guard let x1 = number(a["x1"]), let y1 = number(a["y1"]),
                      let x2 = number(a["x2"]), let y2 = number(a["y2"]) else { skipped += 1; continue }
                strokes.append((CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2)))
            default:
                continue
            }
        }

        // No usable page size: fall back to what was drawn, so the fit still has something to fit.
        if size.width <= 0 || size.height <= 0 {
            let all = rawLines.flatMap(\.points)
            size = CGSize(width: all.map(\.x).max() ?? 0, height: all.map(\.y).max() ?? 0)
        }

        let names = key.map(streetNames(fromKey:)) ?? [:]
        let streetLabels = texts.filter { names[$0.text.lowercased()] != nil }

        // Each street label names the line whose end it sits beyond — the nearest end in reach.
        var codeForLine: [Int: String] = [:]
        for label in streetLabels {
            var nearest: (index: Int, distance: CGFloat)?
            for (index, line) in rawLines.enumerated() {
                for end in [line.points[0], line.points[line.points.count - 1]] {
                    let distance = hypot(end.x - label.position.x, end.y - label.position.y)
                    if distance <= labelReach, nearest == nil || distance < nearest!.distance {
                        nearest = (index, distance)
                    }
                }
            }
            if let nearest, codeForLine[nearest.index] == nil {
                codeForLine[nearest.index] = label.text.lowercased()
            }
        }

        let lines = rawLines.enumerated().map { index, raw in
            let code = codeForLine[index]
            return TMapLine(id: index, points: raw.points, strokeWidth: raw.stroke,
                            code: code, streetName: code.flatMap { names[$0] })
        }

        return TMapDocument(size: size,
                            lines: lines,
                            streetLabels: streetLabels,
                            northLabel: texts.first { $0.text == "N" },
                            markers: markers,
                            orientationStrokes: strokes,
                            scaleBar: scaleBar(texts: texts, strokes: strokes),
                            skippedElements: skipped,
                            maxStrokeWidth: lines.map(\.strokeWidth).max() ?? 1)
    }

    /// The scale bar: the horizontal stroke that starts under a printed distance.
    ///
    /// The tactile export prints the distance in braille, "#cj m" — the number sign, then the
    /// letters a to j standing for the digits 1 to 9 and 0, so "#cj" is 30 — and TMAP's own
    /// print map gives the same bar as "30 m". The label is set at the bar's left end, 14 units
    /// above it, so the bar is the horizontal stroke whose left end is nearest the label.
    static func scaleBar(texts: [TMapLabel], strokes: [(from: CGPoint, to: CGPoint)]) -> TMapScaleBar? {
        for label in texts {
            guard let meters = brailleDistance(label.text) else { continue }
            let bar = strokes
                .filter { abs($0.from.y - $0.to.y) < 0.5 && abs($0.from.x - $0.to.x) > 0 }
                .map { (left: CGPoint(x: min($0.from.x, $0.to.x), y: $0.from.y),
                        length: abs($0.to.x - $0.from.x)) }
                .filter { hypot($0.left.x - label.position.x, $0.left.y - label.position.y) <= 30 }
                .min { hypot($0.left.x - label.position.x, $0.left.y - label.position.y)
                     < hypot($1.left.x - label.position.x, $1.left.y - label.position.y) }
            if let bar { return TMapScaleBar(length: bar.length, meters: meters) }
        }
        return nil
    }

    /// A distance in braille ASCII, in metres: "#cj m" is 30 m, "#ej ft" is 50 ft. Anything
    /// else — a street code, the north arrow's "N" — is nil.
    static func brailleDistance(_ text: String) -> CGFloat? {
        let parts = text.lowercased().split(separator: " ")
        guard parts.count == 2, parts[0].first == "#", parts[0].count > 1 else { return nil }
        let digits = "jabcdefghi"   // j is 0, a is 1, … i is 9
        var value = 0
        for letter in parts[0].dropFirst() {
            guard let digit = digits.firstIndex(of: letter) else { return nil }
            value = value * 10 + digits.distance(from: digits.startIndex, to: digit)
        }
        switch parts[1] {
        case "m": return CGFloat(value)
        case "ft": return CGFloat(value) * 0.3048
        default: return nil
        }
    }

    /// The key's entries, by lowercased code. Each reads "WDF    Woodfords St -- E-W": a code,
    /// the street's name, and the direction it runs. Anything else on the key — its title, the
    /// Street and Path swatches, the address line — has no " -- " and is passed over.
    static func streetNames(fromKey key: Data) -> [String: String] {
        var names: [String: String] = [:]
        for element in SVGElementCollector.collect(key) where element.name == "text" {
            let entry = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let separator = entry.range(of: " -- ") else { continue }
            let head = entry[..<separator.lowerBound]
            guard let gap = head.firstIndex(where: \.isWhitespace) else { continue }
            let code = head[..<gap]
            let name = head[gap...].trimmingCharacters(in: .whitespaces)
            guard !code.isEmpty, code.allSatisfy(\.isLetter), !name.isEmpty else { continue }
            names[code.lowercased()] = name
        }
        return names
    }

    /// TMAP's path data: one absolute moveto and a run of implicit linetos, "M x,y x,y …".
    ///
    /// Straight segments are all it writes, and all this accepts. Anything else — a curve, an
    /// arc, a relative command, a second subpath — returns nil, because drawing it as straight
    /// lines would be drawing something the file does not say. TMAP repeats every interior
    /// vertex (each segment starts where the last ended, written twice); the repeats are
    /// dropped, which changes no geometry.
    static func polyline(fromPathData data: String) -> [CGPoint]? {
        let trimmed = data.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "M" else { return nil }
        let body = trimmed.dropFirst()
        guard !body.contains(where: { $0.isLetter && !"LeE".contains($0) }) else { return nil }

        let fields = body.split { $0.isWhitespace || $0 == "," || $0 == "L" }
        let values = fields.compactMap { Double($0) }.filter(\.isFinite)
        guard values.count == fields.count, values.count >= 4, values.count.isMultiple(of: 2) else { return nil }

        var points: [CGPoint] = []
        for index in stride(from: 0, to: values.count, by: 2) {
            let point = CGPoint(x: values[index], y: values[index + 1])
            if points.last != point { points.append(point) }
        }
        return points.count >= 2 ? points : nil
    }

    /// From the `style` attribute TMAP writes ("stroke-width:2px; …"), or a plain attribute.
    private static func strokeWidth(_ attributes: [String: String]) -> CGFloat {
        if let style = attributes["style"] {
            for declaration in style.split(separator: ";") {
                let parts = declaration.split(separator: ":", maxSplits: 1)
                if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "stroke-width",
                   let width = number(String(parts[1])), width > 0 {
                    return width
                }
            }
        }
        if let width = number(attributes["stroke-width"]), width > 0 { return width }
        return 1
    }

    /// A finite number from an attribute, tolerating a "px" unit.
    private static func number(_ raw: String?) -> CGFloat? {
        guard var text = raw?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasSuffix("px") { text.removeLast(2) }
        guard let value = Double(text), value.isFinite else { return nil }
        return CGFloat(value)
    }
}

// MARK: - XML

/// Flattens an SVG into its elements, with each `<text>` element's characters attached.
///
/// Event-based, so a file that breaks partway still yields everything before the break. The
/// DTD the export declares is never fetched.
private nonisolated final class SVGElementCollector: NSObject, XMLParserDelegate {

    struct Element {
        let name: String
        let attributes: [String: String]
        var text = ""
    }

    private var elements: [Element] = []
    private var openText: Int?

    static func collect(_ data: Data) -> [Element] {
        let collector = SVGElementCollector()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = collector
        _ = parser.parse()
        return collector.elements
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        elements.append(Element(name: elementName, attributes: attributeDict))
        if elementName == "text" { openText = elements.count - 1 }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard let openText else { return }
        elements[openText].text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "text" { openText = nil }
    }
}
