import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Maps") {
                    NavigationLink {
                        PortlandMapScreen(routeBuilder: { map in
                            GeoJSONRoute.build(resource: "route_1_Hyatt_Place_To_Bangor_Savings_Bank",
                                              departureName: "Hyatt Place",
                                              destinationName: "Bangor Savings Bank", map: map)
                        })
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Congress Square")
                                    .font(.headline)
                                Text("Pannable tactile street map of downtown Portland")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "map.fill")
                                .foregroundColor(Color(red: 0x02/255, green: 0x3E/255, blue: 0x8A/255))
                        }
                    }
                    .accessibilityHint("Opens the street map. Drag one finger to explore streets by touch, two fingers to pan. The study route is marked: it pulses under a finger, where the rest of the street network buzzes")

                    NavigationLink {
                        SpatialAudioSimulationView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Street Crossing Audio")
                                    .font(.headline)
                                Text("Judge a four-way signal by ear at Congress and High")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "ear.and.waveform")
                                .foregroundColor(.blue)
                        }
                    }
                    .accessibilityHint("Listen to traffic on all four legs of a real intersection and work out when it is safe to cross. Headphones needed")

                    NavigationLink {
                        PlaceSearchScreen()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Find a Place")
                                    .font(.headline)
                                Text("Search anywhere by postcode, street or landmark")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "magnifyingglass.circle.fill")
                                .foregroundColor(.orange)
                        }
                    }
                    .accessibilityHint("Searches OpenStreetMap for anywhere in the world, downloads the streets around it, and opens them as a tactile map. Needs an internet connection the first time")

                    NavigationLink("TMAP (Portland)",
                                   destination: TMapScreen())
                        .accessibilityHint("Opens an experimental tactile map of Portland made from a LightHouse TMAP export. Drag one finger to explore the streets by touch, and double tap an intersection to open it. Every line feels the same, because the export does not say which lines are streets, paths or crossings")
                }

                Section("Tools") {
                    NavigationLink("Feedback Customization Tester",
                                   destination: FeedbackCustomizationTesterView())
                    NavigationLink("Data Files",
                                   destination: FilesListView())
                }
            }
            .navigationTitle("TactileNav")
        }
    }
}

#Preview {
    ContentView()
}
