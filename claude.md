# ScoreVault

Personal DJ tagging and playback app in SwiftUI, one codebase for iPhone and Mac.
It plays audio files I own from an iCloud Drive folder and writes tags **into the files
themselves** so Rekordbox and Traktor see them. (Formerly "TagThis" / "DJTagger"; the
folder and some legacy names still say DJTagger.)

## Build and run

- Sources live in `ScoreVault/`. Open `ScoreVault.xcodeproj`, scheme `ScoreVault`.
- Mac build check: `xcodebuild -scheme ScoreVault -destination 'platform=macOS' build`
- iOS build check: `xcodebuild -scheme ScoreVault -destination 'generic/platform=iOS' build`
- Dependency: SFBAudioEngine (wraps TagLib) via Swift Package Manager.
- A lot of recent code was written without compiling. **Always build after changes and
  fix errors before reporting back.** Check both platforms when touching shared UI.

## What the app does

- Genre buttons (multi-select, joined into the Genre tag), comment-tag buttons (Comments
  tag), BPM, "Played" (Composer tag), Notes to Self (Lyrics tag), editable Title, Artist
  and Year (Year is stored in the release-date tag, four digits).
- Song list with resizable columns, sortable headers, and a right-click header menu to
  show or hide columns (`TrackColumns.swift`). Artists view, playlists, smart playlists.
- Waveform, BPM detector, Analyze, "Download all from iCloud", media keys.
- Skins (Theme tokens, `Theme.make(skin)`, `\.theme` environment key). The newest is
  **PhDJ Booth**: black, white hairlines, colour-coded genre buttons from the Score ring.
- Exports `ScoreVault Rekordbox.xml` into the music folder (`RekordboxExporter.swift`),
  rewritten a few seconds after playlist or tag changes. Rekordbox reads it via
  Preferences > Advanced > Database > Imported Library.

## Architecture

- Environment objects: `Library`, `Player`, `EditorModel`, `PlaylistStore`,
  `SmartPlaylistStore`, `TagConfig`, `Analyzer`, `ThemeStore`, `RekordboxExporter`.
- Tag reads and writes go through `TagIO` (`FileTags`, `FieldUpdate`/`BPMUpdate`). A save
  only touches fields the user actually edited, so BPM decimals and full dates in the
  file are never rewritten by an unrelated save.
- Shared data files in the music folder sync via iCloud and are read/written with
  `NSFileCoordinator`: `ScoreVault Playlists.json`, `ScoreVault Smart Playlists.json`,
  `ScoreVault Settings.json`. `sharedReadURL` falls back to the old "DJTagger ..." names.
- Playlists store paths relative to the music folder so they work on both devices.
- Brand mark: `BrandMark.swift` (Score ring, 7 trimmed circles). macOS toolbar only.

## BPM detector (`BPMDetector.swift`)

Six-band onset flux, autocorrelation with harmonic sum, octave choice by beat-grid score
and a prior centred on 120 BPM, fine tune to 0.01. User range setting `bpmRange`
(wide 60-200 default, club 75-155, fast 85-175, slow 60-130). Tested on six real tracks
(Coffee 100, Cambiar 123, Terrace 124, Amoriri 63, Cola 125, Love is the answer 174).
Amoriri still reads 84 (half-time); the desktop /2 and x2 buttons exist to fix these by hand.
Don't change the algorithm without re-checking those six.

## Conventions and preferences

- Platform: `#if os(macOS)` for desktop-only things (the BPM /2 and x2 buttons, the toolbar
  brand mark, column resize cursor). Keep the iPhone layout simple.
- Decorative overlays in skins must have `.allowsHitTesting(false)`, or they swallow clicks
  on text fields.
- A bare `Color.clear` or `Color` in a header grows to fill the screen: give it a fixed height.
- Header backgrounds use `ignoresSafeAreaEdges: []` so they don't paint behind the sidebar.
- Never delete or move the user's audio files. Playlists only point at files.
- Design changes: show me a mockup first and wait for approval before building.
- When I ask for a change, hand back only the files that changed unless I ask for the
  full project.
- Keep explanations short and plain. I'm not a Swift developer.

## Known open items

- Crate skin "Booth": fonts and paper texture are mocked up but not chosen or built.
- Genre colours are only applied in the PhDJ Booth skin.
- Unverified: SFBAudioEngine property names for `lyrics` and `releaseDate`. If a build
  error points at `TagIO.swift`, start there.
- Rekordbox XML import quirk: re-importing an already-imported playlist may skip tracks
  Rekordbox already has; use "Import To Collection" on the XML playlist if so.
