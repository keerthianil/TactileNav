//
//  TMapScreen.swift
//  TactileNav
//
//  The TMAP experiment: LightHouse's tactile map of a Portland address, explored the way the
//  Congress Square map is.
//
//  An experiment, and listed under Tools rather than Maps for that reason. It shows how far the
//  street map's touch and feedback carry over to a TMAP export and — because the export is a
//  drawing rather than a map — where they stop. `TMapDocument` sets out what the file does and
//  does not say; `TMapStreetNetwork` sets out what OpenStreetMap adds to it, which is the
//  junctions and their close-ups.
//

import SwiftUI

struct TMapScreen: View {

    @Environment(\.dismiss) private var dismiss

    private enum LoadPhase {
        case loading
        /// The drawing, and the street network under it if that loaded. The map works without
        /// the network — it is lines alone then, and says so.
        case ready(TMapDocument, TMapStreetNetwork?)
        case failed
    }

    /// The junction pushed onto the stack — see `ExplorerMapScreen.OpenJunction`, which this is.
    private struct OpenJunction: Identifiable, Hashable {
        let id: String
        let junction: Intersection
        let map: StreetMap

        static func == (a: OpenJunction, b: OpenJunction) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    @State private var phase: LoadPhase = .loading
    @State private var hasAppeared = false
    @State private var openJunction: OpenJunction?

    var body: some View {
        content
            .navigationTitle("TMAP (Portland)")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $openJunction) { selection in
                IntersectionDetailScreen(junction: selection.junction, map: selection.map,
                                         origin: .tmap,
                                         onLeave: { openJunction = nil })
            }
            .onAppear {
                guard !hasAppeared else { return }
                hasAppeared = true
                load()
            }
            .onDisappear {
                // Not while a junction is open: pushing the close-up takes this screen off
                // screen too, and the two share one speech channel.
                guard openJunction == nil else { return }
                StreetFeedbackController.shared.silence()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Loading map")
                .accessibilityLabel("Loading the TMAP map")

        case .ready(let document, let network):
            TMapView(document: document,
                     junctions: network?.junctions ?? [],
                     name: Self.mapName,
                     introduction: Self.introduction(for: document, network: network),
                     onBackGesture: { dismiss() },
                     onJunctionDoubleTap: { junction in
                         guard openJunction == nil, let network else { return }
                         openJunction = OpenJunction(id: junction.id, junction: junction.intersection,
                                                     map: network.map)
                     })
                .ignoresSafeArea(edges: .bottom)

        case .failed:
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                Text("The TMAP map could not be loaded.")
                    .multilineTextAlignment(.center)
            }
            .padding()
            .accessibilityElement(children: .combine)
        }
    }

    /// Off the main thread, as the street map loads. The device metrics and label font are read
    /// here, on the main actor, and the OpenStreetMap extract is built off it.
    private func load() {
        let context = PortlandMapLoader.LoadContext.current()
        Task.detached(priority: .userInitiated) {
            let document = try? TMapDocument.load()
            let network = document.flatMap { try? TMapStreetNetwork.load(for: $0, context: context) }
            await MainActor.run {
                phase = document.map { .ready($0, network) } ?? .failed
            }
        }
    }

    /// What VoiceOver reads when focus lands on the map. A name, not a description — see
    /// `PortlandMapScreen.mapName`.
    static let mapName = "TMAP street map of Portland"

    /// The rest of it, in the app's own voice once VoiceOver has finished with the name. Says
    /// plainly what the map cannot do, so a uniform buzz is not mistaken for a uniform street.
    static func introduction(for document: TMapDocument, network: TMapStreetNetwork?) -> String {
        let named = document.lines.filter { $0.streetName != nil }.count
        let lines = "\(document.lines.count) lines, \(named) of them named"
        let contents: String
        if let network {
            let count = network.junctions.count
            contents = "\(lines), and \(count) \(count == 1 ? "intersection" : "intersections"). "
                + "Drag one finger to explore. Double tap an intersection to open it. "
        } else {
            contents = "\(lines). Drag one finger to explore. "
                + "Intersections could not be loaded, so none can be opened. "
        }
        return "TMAP map of Portland. " + contents
            + "Every line feels the same, because the map does not say which lines are streets and which are paths."
    }
}
