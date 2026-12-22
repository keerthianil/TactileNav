# TactileNav

An iOS accessibility app for blind and low-vision users, built at UNAR Labs / Northeastern University.
Touch-explorable tactile maps with haptic feedback and spatial audio, designed VoiceOver-first.

## Screens

The home screen has two sections.

| Section | Screen | What it is |
|---|---|---|
| Maps | **Congress Square** | A pannable tactile street map of downtown Portland, Maine, from a bundled OpenStreetMap extract, with a study route marked on it. Double tap a junction to open it. |
| Maps | **Street Crossing Audio** | Simulated traffic at one real junction (Congress Street at High Street), for practising when to step off by ear. |
| Maps | **Find a Place** | Search anywhere by postcode, street or landmark. The street network around it is downloaded from OpenStreetMap and opened as the same kind of tactile map. |
| Tools | **Feedback Customization Tester** | A haptic sandbox: tap one of five patterns to feel it. |
| Tools | **Data Files** | The CSV touch logs, to share or delete. |
| Tools | **TMAP (Portland)** | **Experimental.** A LightHouse TMAP tactile-map export of Woodfords Corner, explored by touch, with junctions found by lining the drawing up with OpenStreetMap. |

Congress Square, Find a Place and TMAP all open junctions into the same **intersection close-up**
(described under Congress Square below).

The app is portrait-only. Every size on the map is a physical millimetre measurement, and rotating
mid-exploration would move the whole map out from under the finger.

## Congress Square

Drag **one finger** to explore — a street under the finger buzzes and says its name. Drag **two
fingers** to pan. There is no zoom: every width is a physical millimetre measurement, and a variable
scale would make that untrue.

The extract covers roughly 3.7 × 2.4 km of downtown Portland, from Marginal Way to the Commercial
Street waterfront. On the overview it is **roads plus the junctions where they cross** (see
Intersections below). The data also carries sidewalks and crossings, and those are deliberately left
off the overview: at city scale they crowd every junction with lines a few millimetres apart, which
reads as noise under a finger rather than as a street network. Sidewalks and crossings belong to the
intersection close-up, where there is room to tell them apart.

### Sizing

Line width and map scale are two independent numbers, and keeping them independent is the whole trick.

| | Value | On a 460 ppi phone |
|---|---|---|
| Road line width | 4.0 mm | 24.1 pt |
| Block spacing (the map's scale) | 40 mm per 120 m | ≈ 2.0 pt/m |

**Line width** is a perceptual constant — roughly the narrowest line a fingertip can reliably follow —
not a measurement of asphalt. It does not scale with lane count: a four-lane road at 16 mm is wider than
a fingertip, so it stops being a line you can trace and becomes a plane whose edges you cannot feel.

**Map scale** comes from block spacing, *not* from the lane width. Deriving it from the lane width
("4 mm is one 3.3 m lane") sounds principled but makes the drawing life-size: about 55 m of street fits
on a phone, the whole extract becomes 67 screens across, and the viewport holds two streets and a
junction with no grid to orient by. 40 mm per block is a little under a hand span, so a block can be
crossed in one movement and neighbouring junctions are on screen together.

Both numbers are physical millimetres, so both are the same size on every device — only the point count
changes with pixel density. Find a Place lets the reader choose a different block spacing (see
`MapScale`); only the scale moves, and the line stays 4 mm.

### Intersections

A **red square** (6 mm) marks every junction. They come from **OpenStreetMap's own node topology**,
computed when the map document is built — by `tools/fetch_congress_square.py` for the bundled extract,
and by `OSMDocumentBuilder` on the device for Find a Place. Two ways that genuinely meet share a node,
and two ways that merely cross on a bridge do not. That is both the real definition of a junction and
what keeps grade separations — I-295 over a downtown street — from being reported as intersections.
Ways sharing a node but carrying the same name are one street split into pieces and are ignored. The
app reads junctions from the document; it does not compute them at runtime.

Every shape the network contains is included, not just the four-way ones:

| Shape | Count |
|---|---|
| Two-way (a corner where one street becomes another) | 12 |
| Three-way (a T) | 414 |
| Four-way | 209 |
| Five-way | 7 |
| Six-way | 1 |

Each junction carries its arms — a true compass bearing and the street each one carries — which is what
the close-up is drawn from and what the entry announcement reads out ("Four-way intersection of
Congress Street and High Street").

A junction outranks the road it sits on: land on one and you feel the junction, not the street.
**Double tap** one to open it.

### The study route

Congress Square opens with a route marked on it, Hyatt Place to Bangor Savings Bank. It is read from
a bundled GeoJSON `LineString` (`route_1_Hyatt_Place_To_Bangor_Savings_Bank.geojson`), which stands in
for the response a pedestrian routing API would return. It is drawn as a 3.5 mm cyan line with yellow
dots at its two ends. Where a finger is on a road the route runs along, the road's steady buzz is
replaced by the route's rhythmic pulse, so the route can be followed by feel. A route end outranks a
junction.

The line is one unnamed polyline, so turn instructions name no street. `ForeStreetStudyRoute`, a
hand-authored route built from this map's own sidewalks, is also defined in `RouteModel.swift`. Only the
tests use it; no screen shows it.

### The intersection close-up

Double-tapping a junction opens it full screen, drawn from the real geometry around that junction — the
arms at their true bearings, and the sidewalks and crossings OpenStreetMap records at that corner,
within 26 m of the centre. Nothing is schematic: a junction that meets at 43° is drawn at 43°.

| Element | Size | Haptic | Sound and speech |
|---|---|---|---|
| Roadway | true width for its lane count, held between 6 and 12 mm | Continuous buzz, 1.0 / 0.10 | Street name |
| Sidewalk | 4 mm, grey | Continuous buzz, 0.78 / 0.78 | Name |
| Crossing | 2.8 mm, white bars on the roadway | Sharp transient ticks, 1.0 / 1.00, every 0.17 s | A click train, and the name |
| Kerb dot (each end of a crossing) | 5 mm, pink | None | One 440 Hz ding |
| Centre | where the roadways overlap | The roadway's buzz | "Center" |
| Between them | — | Nothing | Nothing |

Opened from Congress Square on a junction the route passes through, the close-up also carries the
route: the roadway it follows pulses as it does on the map, and there is a yellow 6 mm dot where the
route starts or ends ("Your location. Route to …", "End of route.") and an orange 6 mm dot at a turn
("Slight right onto …"), which repeats a 1120 Hz ding and a tap every 0.4 s.

Roadway versus sidewalk is the distinction that matters, and it is carried by **sharpness rather than
intensity**. A low-sharpness rumble and a high-sharpness vibration feel like different materials, where
loud and quiet just feels like the same thing further away.

The roadway is drawn at its *real* width here rather than a fixed one, because the sidewalks and
crossings around it are at their real positions — a fixed width pushes the road's edge across the
sidewalk beside it and the kerb, the most important line at a junction, stops existing. A 0.4 mm white
kerb gap is kept between roadway and pavement.

Drawing order is sidewalk, then roadway, then markings — the order things sit in on the ground.
Pavement does not cross asphalt, so a sidewalk passing behind the roadway is correct, and near a
junction the sidewalks of the next street along genuinely run into the roadway's footprint. Crossing
markings are clipped to the roadway, so paint stops at the kerb and never lands on the pavement or the
background. Painting along a crossing's whole length instead ran grey over the pavements it connects
and merged neighbouring crossings into one blob at the corners.

Each surface is stroked in a single pass per width rather than one piece at a time: overlapping strokes
of the same colour otherwise leave a seam where two antialiased edges blend, which is what made a dozen
sidewalk ways around a junction read as lumpy and doubled instead of as one pavement.

On arrival the close-up announces the junction and its arms. **Back is the Back button, a double tap
anywhere, or a three-finger swipe right** (under VoiceOver, its escape and its three-finger scroll are
the same gestures). The Back button's hint names the map it returns to. There is no one-finger swipe
back — one finger is exploration here, and every accidental exit came from that.

### Feedback

| Under the finger | Haptic | Sound | Speech |
|---|---|---|---|
| Street | Continuous buzz, 1.0 / 0.10 | — | Street name |
| Intersection | Pulsing, 1.0 / 0.5, 0.15 s on / 0.10 s off | 440 Hz ding, 0.16 s, every 0.4 s | "Four-way intersection of A and B" |
| Study route (on a road it follows) | Pulsing, 1.0 / 0.85, 0.12 s on / 0.08 s off | — | The leg's announcement |
| Between them | Nothing | Nothing | Nothing |

Silence off the streets is the point: it is how a blank block reads as blank. The intersection's three
cues — a pulse clearly unlike the road's steady rumble, a repeating ding, and the streets named once —
match the reference app one for one.

Haptics change the instant the thing under the finger changes; speech waits for a 0.2 s dwell and any
newer request cancels the pending one. Sweep across six streets and you feel all six but hear only the
one you stop on — announcing each would produce `"Congr—" "Hi—" "Fre—"`. Junction speech runs through
the same dwell-gated channel, so panning past a row of junctions never stacks or cuts off an
announcement.

### Rendering

The map is far larger than a `CALayer` can back, so the canvas is not the size of the map. It stays the
size of the screen, sits below a transparent scroll view, and redraws the window that scrolling exposes.
A uniform grid narrows the network down to the few polylines whose ink can reach the viewport, and
everything drawn is precomputed at load. The same grid backs hit-testing, so finding what is under a
finger is arithmetic rather than a per-vertex conversion — that headroom is what keeps a fast drag from
dropping samples, and a dropped sample is how a finger skips a 4 mm line without ever feeling it.

The hit radius grows with finger speed, because a fast drag samples further apart and would otherwise
step straight over a line.

## Find a Place

A tactile map of anywhere, built on the device from live OpenStreetMap data. Find a Place leads
through three screens:

1. **Find a Place** — type a postcode, street, place or address and submit. The search runs on submit,
   not on every keystroke. Results carry their full place name, because a postcode such as 02119 exists
   in several countries and the reader has to choose.
2. **Map Options** — choose before the map is made:
   - **Scale:** 1:1500 (80 mm per block, one junction close up), 1:3000 (40 mm, the default and
     Congress Square's scale) or 1:5000 (24 mm, several blocks). The line width stays 4 mm at every
     scale.
   - **Distance units:** feet (the default) or metres.
   - **Features:** streets, paths, service roads and railways, each on or off. Streets alone is the
     default.

   The screen says whether the place is already downloaded. **Create Map** builds it.
3. **The map** — the same engine and gestures as Congress Square, with three additions:
   - A green 6.5 mm dot where the search landed. It has a fast-pulse haptic and outranks everything
     else.
   - A north arrow and a scale bar in the corners.
   - The Recenter button returns to the searched place. The VoiceOver Actions rotor adds **Map
     details**, which speaks the scale, the ground across the screen and what is drawn.

   Junctions open the same close-up.

Extra line types have their own width and feel, so they can be told apart without being named:

| Line | Width | Haptic |
|---|---|---|
| Street | 4.0 mm | Continuous buzz, 1.0 / 0.10 |
| Path (footways, pedestrian streets) | 2.5 mm, grey | Continuous buzz, 0.78 / 0.78 |
| Service road | 2.5 mm, pale blue | Continuous buzz, 1.0 / 0.5 |
| Railway | 3.0 mm, near-black | Ticks, 1.0 / 1.0, 0.05 s on / 0.12 s off |
| Searched place | 6.5 mm dot, green | Fast pulse, 1.0 / 0.7, 0.08 s on / 0.04 s off |

### Pipeline

| Step | Where | What happens |
|---|---|---|
| Geocode | `Services/OSMGeocoder.swift` | Nominatim `/search`, JSON v2, up to 12 results, with an identifying `User-Agent`. Nominatim rather than Apple's geocoder, so the point found agrees with the data fetched next. |
| Cache check | `Model/LiveMapService.swift` | A 3 km square (1.5 km each way) around the point. If the document for that point is already in `Caches/OSMMaps/`, it is used and no network is needed. |
| Download | `Services/OverpassClient.swift` | One Overpass query for every drawable kind (roads, footways, pedestrian ways, crossings, service roads, railways), so switching a category on later is instant. Two public endpoints are tried in turn, each with a 45 s timeout. |
| Build | `Model/OSMDocumentBuilder.swift` | The same logic as the offline tool: project to local metres, classify each way, drop unnamed roads, simplify (Douglas–Peucker, 1 m), clip to the box with a 25 m margin, and find junctions from node topology. The output is a `TactileMapDocument`, identical in form to the bundled maps. |
| Keep | `LiveMapService` | The document is written to `Caches/OSMMaps/map_<lat>_<lon>_<span>.json`, so a place opens offline after the first fetch. (iOS may clear the Caches directory when storage is low.) |
| Map | `StreetMap.build` | Built at the chosen scale with only the chosen categories, so a line switched off cannot be felt or spoken. The opening point snaps to the nearest junction within 80 m. |

Places at or beyond 80° latitude are refused: the flat projection stops being honest there.

For UI tests, the `-osm-stub` launch argument (`Services/OSMStub.swift`) replaces both network calls
with a fixed place and a small fixed street network. It does not prove the live path works; check that
by hand against the real services.

## TMAP (experimental)

Listed under Tools because it is an experiment: how far the street map's touch and feedback carry over
to a **LightHouse TMAP** export. TMAP turns an address into an embossable SVG. The bundled export is
Woodfords Corner, Portland.

**What is drawn is the export.** `Tactile-Map.svg` is parsed (`TMAP/Model/TMapDocument.swift`) and
fitted to the screen, so the whole sheet is visible at once. There is no panning, and two fingers move
nothing. The widest line is drawn at the street map's 4 mm, and thinner lines in proportion (a 1 px
line is half a 2 px one). The map's scale is set by fitting the sheet to the screen, not by block
spacing.

**What the export says, and does not.** It is ink: polylines, braille labels beyond some line ends, a
north arrow and a scale bar. There are no element types, sidewalks, crossings, junctions or street names
on the lines. Street names are recovered exactly by joining each end label to the export's key
(`Print-Legend-1.svg`); an unlabelled line is announced as "Street". **Every line feels the same** (the
street buzz), because the file does not say which lines are streets, paths or crossings, and guessing
on a study map is not acceptable.

**Junctions come from OpenStreetMap** (`TMAP/Model/TMapStreetNetwork.swift`). A bundled Overpass
extract (`TMAP-WoodfordsCorner-OSM.json`) is built into a `StreetMap`. The drawing is placed on the
ground by a scale-rotation-offset fit between the places where its lines meet and the places where
OpenStreetMap's streets meet, seeded by the printed 30 m scale bar. Of the 13 places where lines meet,
the 8 that match a street junction get the red box, the junction pulse and ding, and open the **shared
intersection close-up** on a double tap. The other 5 stay plain ink.

**In the close-ups:**
- Crossings come from OpenStreetMap. They are mapped there as points on the road and drawn as lines
  across it.
- Sidewalks are mostly not mapped near these junctions. Where OpenStreetMap says (`sidewalk=both`,
  `left`, `right` or `no`), that is followed. Where a street says nothing, a sidewalk is **assumed** on
  both sides. This is a deliberate choice for this experiment, so that the close-ups have pavement and
  kerb dots like Congress Square's. Each sidewalk's id records whether it was mapped (`sw-osm-`) or
  assumed (`sw-assumed-`).

The TMAP overview writes no touch log; its close-ups log with `"map": "TMAP"`. `Tactile-Legend-1.svg`,
`Print-Map.svg` and `TMAP.pdf` are bundled reference copies of the export; no code reads them.

## Street Crossing Audio

Simulated traffic on all four legs of Congress Street at High Street, under a signal cycle. The
exercise is the one blind travellers actually perform: work out from sound alone when the parallel
street gets its green, because that surge is the cue to step off. Nothing is narrated — being told the
answer defeats it — though a **Reveal phase** button lets a listener check themselves. **Headphones
needed.**

To feel the shape of this junction rather than hear it, open it from the map: it is the one the opening
viewport is centred on.

**Where you are is stated in as many words**, because "sound is coming from the left" means nothing
until you know what is on your left. The screen says which corner you are standing on, which way you
are facing, which street is in front of you and which runs beside you — and offers the whole thing to
VoiceOver as one sentence. The corner and facing are derived from the same listener position the audio
is computed from, so they cannot drift out of step with what you hear. A diagram of the junction and
the live vehicles is drawn for a sighted observer; it is not an accessibility element.

Two controls shape the exercise:

- **Traffic** — gas, electric or mixed. An all-electric fleet is under 45 dBA at low speed, so the
  surge you would normally step off with is barely there and the technique itself starts to fail.
- **Speed** — slow, normal or fast. Slow stretches each pass out so the rise and fall in pitch is easy
  to follow while you are learning to hear it.

The sound is engine harmonics plus filtered noise, because what you mostly hear from a passing vehicle
is tyre roar — a stack of sine harmonics alone sounds like an organ, not a car. Distance is carried by
three things at once, as it is in the real world: level, pitch shift, and brightness, with a per-voice
low-pass that closes down as a vehicle recedes (about 14 kHz close by, 900 Hz far away). Pan follows
each vehicle's modelled position. An EV keeps the tyre noise and loses almost all of the engine, which
is exactly why it is so hard to hear coming.

## Tools

- **Feedback Customization Tester** (titled "Haptic Tester") — five haptic patterns (light, medium,
  sharp, pulse, buzz) under three headings (corridor, intersection, landmark). Tapping one plays it.
  The selection is not read anywhere else and does not change the feedback on any map. Needs a device.
- **Data Files** — every CSV touch log in the app's Documents directory, with share and delete. See
  Logging.
- **TMAP (Portland)** — see above.

## Gestures

Identical with VoiceOver on or off, on every tactile map.

| Gesture | Action |
|---|---|
| One finger, drag | Explore |
| One finger, tap | Say what is under the finger (on the maps) |
| One finger, double tap | Open the intersection under the finger (on a close-up: go back) |
| Two fingers, drag | Pan the map (not on TMAP, which fits the screen) |
| Three fingers, swipe right | Back |
| VoiceOver Actions rotor | Pan half a screen north, south, east or west, or recentre; Find a Place adds Map details. TMAP has no rotor actions. |

**Panning is one-to-one with your fingers.** There is no momentum and no rubber-banding: the map moves
exactly as far as the fingers move and stops when they stop. A sighted user throws a map and watches
where it lands, but someone reading by touch has a finger holding a place on the grid, and a map that
keeps gliding slides that place away with no way to tell how far it went.

**The pan follows the first finger down.** Put one finger on a corner, add a second anywhere, and the
map does not move until the first finger does; from then on it moves exactly as far as that finger.
The second finger only says "this is a pan". A scroll view's usual pan follows the midpoint of all
the fingers, which jumps halfway to the second finger the moment it lands, and that jump slid the
corner out from under the first.

The double tap is synthesised from the same raw touches as everything else, so it behaves identically
with VoiceOver on and off — a second gesture-recognizer implementation for VoiceOver is exactly the
split that leaves one of the two states broken.

**One finger never navigates.** A navigation controller has two pop gestures — the familiar left-edge
swipe and, since iOS 18, one that pops from a swipe anywhere on the view — and both are switched off
while a tactile screen is open. The second is the one that matters: an explore drag *is* a full-screen
swipe. Back is the Back button and the three-finger swipe (plus the close-up's double tap), and nothing
else.

## VoiceOver

Exploration runs on raw `touchesBegan`/`Moved`/`Ended`, not a gesture recognizer. Inside a
direct-interaction accessibility element VoiceOver hands touches to the responder chain, and recognizers
on that view do not fire dependably — a recognizer-based explore works with VoiceOver off and goes
completely dead with it on.

Each map is a single accessibility element with `.allowsDirectInteraction` and `.silentOnTouch`,
re-applied whenever VoiceOver is toggled.

**All speech goes through one channel**, `TactileSpeechChannel`, which drives its own
`AVSpeechSynthesizer` whether VoiceOver is on or off. It does not post VoiceOver announcements for
exploration. A posted announcement goes into a queue nothing can empty, so names stacked up and arrived
late, and leaving a screen could not stop what was still waiting to be read. VoiceOver users keep their
own voice and rate through `prefersAssistiveTechnologySettings`. The channel is shared app-wide, so
"stop talking" works across a screen change.

Arriving on a map, VoiceOver focus is moved onto the map itself and reads the map's own label, which is
its name ("Congress Square street map"). The rest of the introduction — "Congress Square, downtown
Portland. … streets. Drag one finger to explore…" — follows in the app's own voice once VoiceOver has
finished. A detached string posted as a screen-change announcement is unreliable here: it competes with
the push transition and the navigation title, and is routinely dropped, which is how the map came to
open without saying which map it was. The close-up works the same way: VoiceOver reads the junction's
name, then the app's voice reads its arms.

### Testing

**Both states need testing, and a pass in one proves nothing about the other.** Exploration runs on raw
touches specifically so the two paths are the same code, but that is the claim under test, not a
guarantee — a gesture-recognizer version works with VoiceOver off and is completely dead with it on.

- **VoiceOver off** — drag one finger across each map and confirm it buzzes continuously, that surfaces
  are distinguishable, and that speech names what is under the finger.
- **VoiceOver on** — the same, plus: the map announces its name on arrival, the Actions rotor offers
  pan and recentre, and a three-finger swipe right goes back.
- **Both** — a one-finger swipe from anywhere, including the left edge, must never navigate back.

Haptics need a physical device either way; the simulator has nothing to vibrate.

## Foundation

Built on **TactileMapKit**, the shared tactile-mapping Swift package vendored at
`Packages/TactileMapKit/`. The app supplies its own rendering, sizing and feedback policies on top. The
package ships its own map view, but the app does not use it: every map here needs a viewport that pans
over a canvas larger than a `CALayer` can back, which that view does not provide.

| Module | Used for |
|---|---|
| TactileMapCore | `TactileMapDocument.load`, `MapElement` / `TactileGeometry`, `TactileElementType`, `PhysicalDimensions.mmToPoints` |
| TactileMapFeedback | `CoreHapticsEngine`, `HapticPattern` presets, `ToneGenerator`, `OutdoorFeedbackPolicy` (subclassed), the `SpatialAudioEngine` protocol (adopted by the speech channel) |
| TactileMapView | `HitDetectionConfig` tuning constants only |
| TactileMapLogging | `CSVTouchLogger` |

## Data

| File | What it is |
|---|---|
| `Model/congress_square.json` | The Congress Square extract: a `TactileMapDocument` in local metres (origin at the south-west corner, y growing south), with 643 junctions. Generated by `tools/fetch_congress_square.py`. |
| `Model/portland_peninsula.json` | A wider extract of the whole peninsula, including service roads and railways. Only the tests load it (for the feature-toggle tests); no screen opens it. |
| `Model/route_1_Hyatt_Place_To_Bangor_Savings_Bank.geojson` | The study route shown on Congress Square. |
| `TMAP/Resources/` | The TMAP export and its OpenStreetMap extract — see TMAP. |
| `Caches/OSMMaps/` (on device) | Find a Place downloads, one JSON document per place. |

To regenerate the extract, run `python3 tools/fetch_congress_square.py`. It accepts `--bbox`,
`--center`, `--name`, `--output`, `--cache` (reuse a saved Overpass response) and `--extras` (also
service roads and railways). A bare run reproduces `congress_square.json`.

OpenStreetMap data is © OpenStreetMap contributors, licensed **ODbL**.

## Logging

Exploration sessions write CSVs via `CSVTouchLogger` to the app's Documents directory. They can be read
and shared in the app under **Tools → Data Files**. The app does not turn on Files-app document sharing.

**The map overview** (`CongressSquare_<timestamp>.csv`). Session metadata records the map, the surfaces
drawn, the street count, both sizing numbers (`laneWidthMM`, `blockSpacingMM`), `laneWidthPoints`, the
resolved `pointsPerMeter`, the content size, and whether VoiceOver was on. Both sizing numbers are
needed: one converts a logged position back to ground distance, the other is the physical width of the
line the finger was following, and they are independent.

Each explore event carries the timestamp, elapsed session time, event type, what was under the finger
(a street, a junction, or `Background`), an `on` field (`road`, `intersection` or `background`), the
study-route leg if any, and the position in **content points and in metres from the map's north-west
corner**. Content coordinates, not screen coordinates — the map is far larger than the screen, so a
screen point means nothing once the map has been panned. Pans are logged where they settle, and taps
and double taps are logged with what they opened.

Known gaps in the overview log:
- The file prefix and `"map"` value are always `CongressSquare`, including for Find a Place maps.
- `blockSpacingMM` is always the standard 40 mm. At other scales, read the scale from `pointsPerMeter`.

**The intersection close-up** (`Intersection_<timestamp>.csv`). It writes its own session, because it
is a different coordinate space at a different scale. Its metadata records the source map
(`CongressSquare`, `FindAPlace` or `TMAP`), the junction, what was drawn (roads, sidewalks, crossings,
kerb dots), `pointsPerMeter`, the 26 m radius and the view size. Events carry the surface under the
finger and the position in metres from the junction centre.

The TMAP overview and Street Crossing Audio write no log.

## Build

Open `TactileNav.xcodeproj` and run. **iOS 26.2** or later (the app target's deployment target), on
iPhone or iPad. The vendored TactileMapKit package itself declares iOS 16, but the app requires 26.2.

Haptics need a physical device — the simulator has nothing to vibrate. So does any real check of
VoiceOver behaviour or of the spatial traffic audio. See **VoiceOver → Testing** above for what to
exercise in each state.

```bash
xcodebuild test -project TactileNav.xcodeproj -scheme TactileNav \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:TactileNavTests
```

Use any installed iPhone simulator. Unit tests use Swift Testing (`TactileNavTests.swift`,
`TMapTests.swift`); UI tests are in `TactileNavUITests` and run Find a Place against `-osm-stub`.

## Layout

```
TactileNav.xcodeproj
TactileNav/
  TactileNavApp.swift, ContentView.swift      app entry (portrait only) and the home screen
  Model/      StreetMapGeometry, StreetMapSizing, MapSurface, PortlandMapLoader,
              IntersectionScene, RouteModel, MapLocator,
              OSMDocumentBuilder, LiveMapService,
              IntersectionCrossingModel, HapticFeedbackSelection,
              congress_square.json, portland_peninsula.json, route_1_….geojson
  View/       PortlandMapScreen, PortlandMapView, PortlandStreetCanvasView,
              TouchIndicatorView, SwipeBackSuppression,
              IntersectionDetailScreen, IntersectionTactileView,
              PlaceSearchScreen, MapOptionsScreen, ExplorerMapScreen,
              SpatialAudioSimulationView, CrossingOrientationDiagram,
              FeedbackCustomizationTesterView, FilesListView
  Services/   StreetFeedbackPolicy, TrafficAudioEngine,
              OSMGeocoder, OverpassClient, OSMStub
  TMAP/
    Model/      TMapDocument, TMapStreetNetwork
    View/       TMapScreen, TMapView
    Resources/  Tactile-Map.svg, Print-Legend-1.svg, TMAP-WoodfordsCorner-OSM.json,
                Tactile-Legend-1.svg, Print-Map.svg, TMAP.pdf
  Resources/  seven .mp3 sound effects (not referenced by app code)
  Assets.xcassets
TactileNavTests/           TactileNavTests.swift, TMapTests.swift
TactileNavUITests/         UI tests
Packages/TactileMapKit/    vendored foundation package
tools/                     fetch_congress_square.py (map extract), generate_app_icon.swift
Developer_Guide.md         code-level walkthrough (older than this README)
```
