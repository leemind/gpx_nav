# gpx_nav

A minimal Flutter app that loads a GPX file, draws it on an OpenStreetMap
base layer, and follows your position along it with simple turn cues.
No routing engine — it just projects your GPS fix onto the pre-recorded
track and tells you when the track's bearing changes ahead of you.

## What's here

```
lib/
  models/
    track_point.dart   - lat/lon + haversine distance/bearing/projection math
    track.dart          - the loaded route: points + nearest-point-on-track lookup
    nav_state.dart       - snapshot emitted on every GPS/compass update
  services/
    gpx_loader.dart      - parses GPX XML, simplifies with Douglas-Peucker
    instructions.dart    - turns bearing changes into turn cues (no road graph needed)
    position_tracker.dart - wires geolocator + flutter_compass into NavState
  screens/
    map_screen.dart      - flutter_map view, GPX picker, view-mode switch
  widgets/
    instruction_banner.dart
  main.dart
test/
  track_test.dart        - geometry unit tests, no device/emulator needed
```

## Getting it running

1. Install the Flutter SDK if you haven't: https://docs.flutter.dev/get-started/install
2. From this directory:
   ```
   flutter pub get
   flutter run
   ```
3. Tap the folder icon to pick a `.gpx` file, tap the mode button to cycle
   North Up → Track Up → 3D.

I wrote all the source by hand rather than running `flutter pub get`/`flutter build`
myself — this sandbox can't reach pub.dev — so treat this as a strong starting
point rather than something guaranteed to compile untouched. Check the package
versions in `pubspec.yaml` against current pub.dev listings before running.

## Required platform permissions

**Android** — add to `android/app/src/main/AndroidManifest.xml`:
```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
```

**iOS** — add to `ios/Runner/Info.plist`:
```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Used to track your position against the loaded route.</string>
```

`geolocator` and `flutter_compass` both need these before the streams will
emit anything on a real device.

## Offline tile caching

Map tiles you've already viewed are cached to persistent storage - see
`lib/services/persistent_tile_provider.dart` and the `_tileProvider` field in
`lib/screens/map_screen.dart`. It's a deliberately simple DIY `TileProvider`:
a tile already on disk is used directly with no network request at all, so
there's nothing to fail once it's cached; a tile you haven't seen before
still needs one fetch the first time.

An earlier attempt used [`flutter_map_tile_caching`](https://pub.dev/packages/flutter_map_tile_caching)
(FMTC), a more full-featured plugin (bulk region pre-download, hit/miss
stats, etc.), but its native ObjectBox dependency didn't build cleanly here
and wasn't worth debugging blind. The DIY version trades that feature set
for near-zero native surface area - just `dart:io` file reads/writes and
Flutter's own stable image-decode API, plus `path_provider` (already a
transitive dependency of `flutter_map` itself, so no new native risk) and
`http` (already in use for the speed limit lookup). No GPL dependency either.

Tiles never expire or get evicted automatically - the cache only grows.
`PersistentTileProvider.clearCache()` and `.cacheSizeBytes()` exist for
wiring up a manual "clear map cache" action in settings, whenever there is
a settings screen to put one in.

If you outgrow this (want to pre-download an entire planned route before a
ride with no signal at all, say), FMTC's bulk-download feature is still the
more complete answer to that specific problem - just worth testing its
native build on a clean project first, in isolation, before pulling it back
into this one.

## Things you'll likely want to tune

- **Tile server**: the code points at `tile.openstreetmap.org` directly.
  That server has a strict usage policy (https://operations.osmfoundation.org/policies/tiles/)
  and isn't meant for anything beyond light development testing. For a real
  app, use a provider like MapTiler, Thunderforest, Stadia Maps, or your own
  tile server — swap the `urlTemplate` in `map_screen.dart`.
- **Turn-cue thresholds**: `instructions.dart` uses fixed angle bands (15°/45°)
  and a fixed lookahead of 3 points. Tune these against how densely your GPX
  files are simplified — `gpx_loader.dart`'s Douglas-Peucker tolerance
  (currently 5m) controls that density.
- **Off-route threshold**: `kOffRouteThresholdMeters` in `position_tracker.dart`,
  currently 40m.
- **3D view**: this is a flat CSS-style perspective transform on the whole
  map widget (`Transform` + a perspective matrix in `map_screen.dart`),
  not a true 3D renderer — `flutter_map` is a 2D tile map. It looks
  reasonable for a nav-style tilted view but won't give you real building
  extrusion or terrain. If you want genuine pitch/tilt with vector tiles,
  swap `flutter_map` for the `maplibre_gl` package instead — bigger
  dependency, needs a vector tile source (e.g. OpenMapTiles, Protomaps,
  MapTiler), but gives you a real 3D camera.
- **Long tracks**: `Track.nearestPointOn` scans a window around the last
  known segment (`searchNear`), not the whole track, once you're actively
  tracking. First fix after loading a very long track (many thousands of
  points) will do a full scan — fine in practice, but worth knowing.

## Running tests

```
flutter test
```

`test/track_test.dart` covers the distance/bearing/projection math and the
turn-cue generator without needing a device or emulator.
