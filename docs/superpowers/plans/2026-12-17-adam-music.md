# Adam Music Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Eine sideloadbare iOS-App „Adam Music“ (Swift/SwiftUI), die die SpotiFLAC-Musik des Nutzers lokal abspielt, seine SpotiFLAC-Playlists in gleicher Reihenfolge zeigt, im Stil von Apple Music aussieht und eine Swipe-Warteschlange, Favoriten und einen Sleep-Timer hat.

**Architecture:** Drei Schichten: reiner Swift-Kern (Queue, Timer, Index, Backup-Lesen, Zuordnung, JSON-Speicher; vollständig unit-getestet), iOS-Dienste (AVPlayer, MediaPlayer, Dateizugriff, Metadaten) und SwiftUI-Oberfläche über zwei `@Observable`-Controller. XcodeGen erzeugt das Projekt; GitHub Actions (macOS) baut, testet 100× und liefert eine unsignierte IPA.

**Tech Stack:** Swift 5-Sprachmodus, SwiftUI, Observation, AVFoundation, MediaPlayer, XCTest/XCUITest, XcodeGen, ZIPFoundation, GitHub Actions, Python 3 + Pillow (nur Icon-Erzeugung und Backup-Inspektion).

**Spec:** `docs/superpowers/specs/2026-12-17-adam-music-design.md`

## Global Constraints

- iOS-Deployment-Target **17.0**, nur iPhone (`TARGETED_DEVICE_FAMILY = 1`), nur Hochformat.
- `SWIFT_VERSION = 5.0` (Swift-5-Sprachmodus, keine strikte Concurrency-Prüfung).
- Einzige Fremdabhängigkeit: **ZIPFoundation `from: 0.9.19`**. Nichts weiteres hinzufügen.
- Anzeigename **„Adam Music“**, Swift-Modul/Target `AdamMusic`, Bundle-ID `app.adammusic.player`, IPA-Name `AdamMusic.ipa`.
- Akzentfarbe `#FA233B`; Icon: vertikaler Verlauf `#FA5C70` → `#FA233B`, weißes fettes „A“ ≈ 60 % der Höhe, 1024×1024 PNG ohne Alpha.
- Alle UI-Texte auf Deutsch.
- Unterstützte Endungen: `flac, mp3, m4a, aac, wav, aif, aiff, caf` (Groß/Klein egal).
- Sleep-Timer-Werte ausschließlich **15, 30, 45, 60** Minuten.
- Swipe rechts hängt **immer hinten** an „Als Nächstes“ an; Priorität = neue Länge (1-basiert).
- Keine Backup-Dateien oder persönlichen Daten ins Repo: `local-fixtures/` ist in `.gitignore`.
- **Kein lokales Swift** (Windows). Jeder Testlauf ist ein CI-Lauf über `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only <Filter>` (≈ 6–10 min). Der „Fail“-Lauf eines Tasks darf entfallen, wenn der erwartete Fehler nur „cannot find … in scope“ ist (dann im Commit-Text „red skipped: compile error“ vermerken); der „Pass“-Lauf entfällt nie.
- Entwicklung auf Branch `dev`; `main` bekommt nur die geprüfte Endfassung (Task 18).
- Commit-Nachrichten enden mit `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Wisch nach rechts, während nichts läuft** → der Song wird geladen (pausiert, Mini-Player erscheint) statt in einer unsichtbaren Queue zu verschwinden. Test: Task 14 `testEnqueueWhileIdleLoadsSongPaused`.
2. **SpotiFLAC-Ordner nicht erreichbar** (Bookmark ungültig, Ordner gelöscht) → Bibliothek zeigt weiter die zuletzt bekannten Songs, Banner „Ordner neu auswählen“. Test: Task 13 `testCachedSongsStayVisibleWhenFolderIsGone`.
3. **Datei gelöscht, steht aber noch im Index** → Wiedergabe springt zum nächsten abspielbaren Song; sind alle weg, stoppt sie sauber. Tests: Task 14 `testMissingFileIsSkipped`, `testAllFilesMissingStopsCleanly`.
4. **Kaputte oder feindselige Dateien** (abgeschnittenes FLAC, absurde Längenfelder, Nicht-ZIP als Backup) → kein Absturz, klare Meldung, keine Datenänderung. Tests: Task 6 `testTruncatedFileDoesNotCrash`, `testHostileLengthsDoNotCrash`; Task 8 `testNonZipThrowsUnreadable`; Task 13 `testBrokenBackupLeavesDataUntouched`.
5. **Derselbe Song in mehreren Playlist-Ordnern** → einmal in „Songs“, aber in jeder Ordner-Playlist. Test: Task 7 `testDuplicateFilesAppearOnceUsingSmallestPath`.

## Dateistruktur

```
klang/                                   (lokaler Ordner; GitHub-Repo heißt adam-music)
  .gitignore, .gitattributes, project.yml, README.md
  .github/workflows/ci.yml               Push/PR/manuell: Tests (100×), UI-Test, IPA, Release
  .github/workflows/ui-stress.yml        manuell: UI-Tests 100×
  scripts/ci.ps1                         Windows: Branch pushen, CI starten, Ergebnis abwarten
  scripts/pick-simulator.sh              CI: UDID eines iPhone-Simulators
  scripts/package-ipa.sh                 CI: unsignierte IPA bauen
  scripts/make_icon.py                   lokal: App-Icon rendern
  scripts/inspect_backup.py              lokal: Aufbau eines SpotiFLAC-Backups anzeigen
  docs/GERAETE-CHECKLISTE.md
  AdamMusic/
    App/AdamMusicApp.swift               Einstieg, Controller-Erzeugung, UI-Test-Modus
    App/AudioFixture.swift               erzeugt stille Audiodateien (Tests, UI-Test-Modus)
    Core/SongID.swift                    Normalizer, SongID
    Core/Track.swift                     RootKind, ScannedMetadata, Track, FilenameParser
    Core/PlaybackQueue.swift
    Core/SleepTimer.swift
    Core/FLACMetadataParser.swift
    Core/LibraryIndex.swift              LibraryIndex, Album, Artist, FolderPlaylist
    Core/SpotiflacBackupReader.swift     ImportedEntry/-Playlist, BackupError, Reader
    Core/Store.swift                     OwnPlaylist, UserData, IndexCache, Store
    Core/PlaylistResolver.swift          PlaylistItem, ResolvedPlaylist, Resolver
    Services/ArtworkCache.swift
    Services/MetadataReader.swift
    Services/FolderAccess.swift          ScanRoot, FileEntry, Bookmark, Scan
    Services/AudioEngine.swift
    Services/NowPlayingBridge.swift
    Controllers/LibraryController.swift
    Controllers/PlayerController.swift
    UI/RootView.swift                    Tabs, Mini-Player-Einblendung, Toast, Hinweise
    UI/Components.swift                  ArtworkView, SongRow, SongActions, SongList, PlayShuffleButtons
    UI/LibraryViews.swift                Bibliothek, Alben, Künstler, Favoriten, Suche
    UI/PlaylistViews.swift
    UI/MiniPlayer.swift
    UI/PlayerView.swift                  Vollbild-Player, VolumeSlider, AirPlayButton
    UI/QueueView.swift
    Resources/Assets.xcassets/           AppIcon, AccentColor
  AdamMusicTests/
    Support/Fixtures.swift               makeTrack, makeTempDir, zipDirectory, backupZip
    Support/FLACBuilder.swift
    SmokeTests.swift, SongIDTests.swift, PlaybackQueueTests.swift, SleepTimerTests.swift,
    FLACMetadataParserTests.swift, LibraryIndexTests.swift, SpotiflacBackupReaderTests.swift,
    StoreTests.swift, PlaylistResolverTests.swift, FolderScanIntegrationTests.swift,
    LibraryControllerTests.swift, PlayerControllerTests.swift
  AdamMusicUITests/
    LaunchUITests.swift, QueueSwipeUITests.swift
```

---

### Task 1: Repository, Projektgerüst und CI-Pipeline

**Files:**
- Create: `.gitignore`, `.gitattributes`, `project.yml`, `AdamMusic/App/AdamMusicApp.swift`, `AdamMusic/Resources/Assets.xcassets/Contents.json`, `AdamMusic/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`, `AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`, `.github/workflows/ci.yml`, `.github/workflows/ui-stress.yml`, `scripts/ci.ps1`, `scripts/pick-simulator.sh`, `scripts/package-ipa.sh`
- Test: `AdamMusicTests/SmokeTests.swift`, `AdamMusicUITests/LaunchUITests.swift`

**Interfaces:**
- Produces: buildbares Projekt `AdamMusic.xcodeproj` (nur in CI erzeugt), Scheme `AdamMusic`, Targets `AdamMusic`, `AdamMusicTests`, `AdamMusicUITests`; `scripts/ci.ps1 [-Only <Filter>] [-Iterations <n>]` (Standard: alle Unit-Tests, 1 Iteration).

- [ ] **Step 1: Voraussetzungen beim Nutzer einholen**

Den Nutzer bitten, in seinem Terminal auszuführen (öffnet den Browser; nur er kann das bestätigen):

```powershell
gh auth refresh -h github.com -s workflow
```

Danach prüfen: `gh auth status` muss `workflow` unter „Token scopes“ zeigen.

- [ ] **Step 2: Repo-Hygiene anlegen**

`.gitignore`:
```
*.xcodeproj/
Config/
build/
*.xcresult
.DS_Store
local-fixtures/
__pycache__/
```

`.gitattributes`:
```
* text=auto
*.sh text eol=lf
*.yml text eol=lf
*.png binary
```

- [ ] **Step 3: `project.yml` schreiben**

```yaml
name: AdamMusic
options:
  bundleIdPrefix: app.adammusic
  deploymentTarget:
    iOS: "17.0"
  createIntermediateGroups: true
packages:
  ZIPFoundation:
    url: https://github.com/weichsel/ZIPFoundation
    from: "0.9.19"
settings:
  base:
    SWIFT_VERSION: "5.0"
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
targets:
  AdamMusic:
    type: application
    platform: iOS
    sources: [AdamMusic]
    dependencies:
      - package: ZIPFoundation
    info:
      path: Config/AdamMusic-Info.plist
      properties:
        CFBundleDisplayName: Adam Music
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        UIBackgroundModes: [audio]
        UIFileSharingEnabled: true
        LSSupportsOpeningDocumentsInPlace: true
        UILaunchScreen: {}
        UISupportedInterfaceOrientations: [UIInterfaceOrientationPortrait]
        UIApplicationSceneManifest:
          UIApplicationSupportsMultipleScenes: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: app.adammusic.player
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
  AdamMusicTests:
    type: bundle.unit-test
    platform: iOS
    sources: [AdamMusicTests]
    dependencies:
      - target: AdamMusic
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
  AdamMusicUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [AdamMusicUITests]
    dependencies:
      - target: AdamMusic
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
schemes:
  AdamMusic:
    build:
      targets:
        AdamMusic: all
    test:
      config: Debug
      targets:
        - AdamMusicTests
        - AdamMusicUITests
    archive:
      config: Release
```

- [ ] **Step 4: Minimal-App und Asset-Katalog**

`AdamMusic/App/AdamMusicApp.swift` (wird in Task 15 ersetzt):
```swift
import SwiftUI

@main
struct AdamMusicApp: App {
    var body: some Scene {
        WindowGroup { Text("Adam Music") }
    }
}
```

`AdamMusic/Resources/Assets.xcassets/Contents.json`:
```json
{ "info" : { "author" : "xcode", "version" : 1 } }
```

`AdamMusic/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`:
```json
{
  "colors" : [ { "color" : { "color-space" : "srgb", "components" : { "alpha" : "1.000", "blue" : "0.231", "green" : "0.137", "red" : "0.980" } }, "idiom" : "universal" } ],
  "info" : { "author" : "xcode", "version" : 1 }
}
```

`AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json` (Bild folgt in Task 2):
```json
{
  "images" : [ { "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" } ],
  "info" : { "author" : "xcode", "version" : 1 }
}
```

- [ ] **Step 5: Smoke-Tests schreiben**

`AdamMusicTests/SmokeTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class SmokeTests: XCTestCase {
    func testHostAppBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "app.adammusic.player")
    }
}
```

`AdamMusicUITests/LaunchUITests.swift`:
```swift
import XCTest

final class LaunchUITests: XCTestCase {
    func testAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Adam Music"].waitForExistence(timeout: 15))
    }
}
```

- [ ] **Step 6: CI-Skripte**

`scripts/pick-simulator.sh`:
```bash
#!/usr/bin/env bash
# Prints the UDID of an available iPhone simulator on the newest iOS runtime.
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
def version(key):
    parts = key.rsplit("iOS-", 1)[-1].split("-")
    return [int(p) for p in parts if p.isdigit()]
for runtime in sorted((k for k in devices if "iOS" in k), key=version, reverse=True):
    for d in devices[runtime]:
        if d["name"].startswith("iPhone"):
            print(d["udid"]); sys.exit(0)
sys.exit("no iPhone simulator found")
'
```

`scripts/package-ipa.sh`:
```bash
#!/usr/bin/env bash
# Builds an unsigned AdamMusic.ipa for sideloading (Sideloadly/AltStore sign it on install).
set -euo pipefail
rm -rf build/AdamMusic.xcarchive build/Payload build/AdamMusic.ipa
xcodebuild archive -project AdamMusic.xcodeproj -scheme AdamMusic -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/AdamMusic.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" | xcbeautify
mkdir -p build/Payload
cp -R build/AdamMusic.xcarchive/Products/Applications/AdamMusic.app build/Payload/
(cd build && zip -qry AdamMusic.ipa Payload)
ls -lh build/AdamMusic.ipa
```

`scripts/ci.ps1`:
```powershell
# Pushes the current branch, runs the CI workflow on it and waits; exits 1 if CI fails.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 [-Only AdamMusicTests/PlaybackQueueTests] [-Iterations 1]
param([string]$Only = "AdamMusicTests", [int]$Iterations = 1)
$branch = git rev-parse --abbrev-ref HEAD
git push -q -u origin $branch
if ($LASTEXITCODE -ne 0) { exit 1 }
$before = gh run list --workflow ci.yml --branch $branch --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId"
gh workflow run ci.yml --ref $branch -f only=$Only -f iterations=$Iterations
if ($LASTEXITCODE -ne 0) { exit 1 }
do {
    Start-Sleep -Seconds 5
    $id = gh run list --workflow ci.yml --branch $branch --event workflow_dispatch --limit 1 --json databaseId --jq ".[0].databaseId"
} while (-not $id -or $id -eq $before)
gh run watch $id --exit-status --interval 20 | Select-Object -Last 15
if ($LASTEXITCODE -ne 0) {
    gh run view $id --log-failed | Select-Object -Last 150
    exit 1
}
Write-Output "CI OK: https://github.com/$(gh repo view --json nameWithOwner --jq .nameWithOwner)/actions/runs/$id"
```

- [ ] **Step 7: Workflows**

`.github/workflows/ci.yml`:
```yaml
name: CI
on:
  push:
    branches: [main]
    tags: ["v*"]
  pull_request:
  workflow_dispatch:
    inputs:
      only:
        description: "Nur diese Tests (leer = alle Unit-Tests + UI-Test + IPA)"
        required: false
        default: ""
      iterations:
        description: "Wiederholungen der Unit-Tests"
        required: false
        default: "100"

permissions:
  contents: write

jobs:
  build-test:
    runs-on: macos-15
    timeout-minutes: 150
    env:
      ONLY: ${{ inputs.only }}
      ITERATIONS: ${{ inputs.iterations || '100' }}
    steps:
      - uses: actions/checkout@v4
      - uses: maxim-lobanov/setup-xcode@v1
        with:
          xcode-version: latest-stable
      - name: Werkzeuge
        run: |
          brew install xcodegen
          command -v xcbeautify >/dev/null || brew install xcbeautify
      - name: Projekt erzeugen
        run: xcodegen generate
      - name: Simulator wählen
        run: echo "SIM_ID=$(bash scripts/pick-simulator.sh)" >> "$GITHUB_ENV"
      - name: Unit- und Integrationstests
        run: |
          set -o pipefail
          xcodebuild test -project AdamMusic.xcodeproj -scheme AdamMusic \
            -destination "id=$SIM_ID" \
            -only-testing:"${ONLY:-AdamMusicTests}" \
            -test-iterations "$ITERATIONS" -run-tests-until-failure \
            -resultBundlePath build/unit.xcresult | xcbeautify --renderer github-actions
      - name: UI-Test
        if: env.ONLY == ''
        run: |
          set -o pipefail
          xcodebuild test -project AdamMusic.xcodeproj -scheme AdamMusic \
            -destination "id=$SIM_ID" -only-testing:AdamMusicUITests \
            -resultBundlePath build/ui.xcresult | xcbeautify --renderer github-actions
      - name: IPA bauen
        if: env.ONLY == ''
        run: bash scripts/package-ipa.sh
      - name: IPA hochladen
        if: env.ONLY == ''
        uses: actions/upload-artifact@v4
        with:
          name: AdamMusic-ipa
          path: build/AdamMusic.ipa
      - name: Testergebnisse bei Fehler
        if: failure()
        uses: actions/upload-artifact@v4
        with:
          name: test-results
          path: build/*.xcresult
      - name: Release
        if: startsWith(github.ref, 'refs/tags/v')
        env:
          GH_TOKEN: ${{ github.token }}
        run: gh release create "$GITHUB_REF_NAME" build/AdamMusic.ipa --title "Adam Music $GITHUB_REF_NAME" --notes "Unsignierte IPA – mit Sideloadly oder AltStore installieren (siehe README)."
```

`.github/workflows/ui-stress.yml`:
```yaml
name: UI-Stresstest
on:
  workflow_dispatch:
    inputs:
      iterations:
        description: "Wiederholungen der UI-Tests"
        required: false
        default: "100"

jobs:
  ui-stress:
    runs-on: macos-15
    timeout-minutes: 330
    steps:
      - uses: actions/checkout@v4
      - uses: maxim-lobanov/setup-xcode@v1
        with:
          xcode-version: latest-stable
      - name: Werkzeuge
        run: |
          brew install xcodegen
          command -v xcbeautify >/dev/null || brew install xcbeautify
      - run: xcodegen generate
      - name: Simulator wählen
        run: echo "SIM_ID=$(bash scripts/pick-simulator.sh)" >> "$GITHUB_ENV"
      - name: UI-Tests wiederholt
        run: |
          set -o pipefail
          xcodebuild test -project AdamMusic.xcodeproj -scheme AdamMusic \
            -destination "id=$SIM_ID" -only-testing:AdamMusicUITests \
            -test-iterations "${{ inputs.iterations }}" -run-tests-until-failure \
            -resultBundlePath build/ui-stress.xcresult | xcbeautify --renderer github-actions
      - name: Testergebnisse bei Fehler
        if: failure()
        uses: actions/upload-artifact@v4
        with:
          name: ui-stress-results
          path: build/*.xcresult
```

- [ ] **Step 8: Öffentliches GitHub-Repo anlegen und pushen**

```powershell
git add -A
git commit -m "chore: Projektgerüst, CI und IPA-Build`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
gh repo create adam-music --public --source . --remote origin --description "Adam Music – lokaler Musikplayer für iOS (SwiftUI)"
git push -u origin main
```

- [ ] **Step 9: Ersten vollen CI-Lauf prüfen**

Run: `gh run watch $(gh run list --workflow ci.yml --branch main --limit 1 --json databaseId --jq ".[0].databaseId") --exit-status`
Expected: grün; Smoke-Test 100/100, LaunchUITest grün, Artefakt `AdamMusic-ipa` vorhanden (`gh run view <id>` listet es). Bei Rot: Log lesen (`gh run view <id> --log-failed`), Ursache beheben, erneut pushen.

- [ ] **Step 10: Entwicklungs-Branch anlegen**

```powershell
git switch -c dev
git push -u origin dev
```

---

### Task 2: App-Icon

**Files:**
- Create: `scripts/make_icon.py`, `AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`
- Modify: `AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`

**Interfaces:**
- Produces: Asset `AppIcon` mit einer 1024er-PNG.

- [ ] **Step 1: Skript schreiben**

`scripts/make_icon.py`:
```python
"""Renders the Adam Music app icon (1024x1024, no alpha). Run: python scripts/make_icon.py"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 1024
TOP, BOTTOM = (0xFA, 0x5C, 0x70), (0xFA, 0x23, 0x3B)
FONTS = [
    "C:/Windows/Fonts/ARLRDBD.TTF",   # Arial Rounded MT Bold (rund, kräftig)
    "C:/Windows/Fonts/seguibl.ttf",   # Segoe UI Black
    "C:/Windows/Fonts/ariblk.ttf",    # Arial Black
]
OUT = Path(__file__).resolve().parent.parent / "AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

img = Image.new("RGB", (SIZE, SIZE))
draw = ImageDraw.Draw(img)
for y in range(SIZE):
    t = y / (SIZE - 1)
    draw.line([(0, y), (SIZE, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))

font_path = next((f for f in FONTS if Path(f).exists()), None)
if font_path is None:
    sys.exit("Keine passende Schrift gefunden")
probe = ImageFont.truetype(font_path, 700)
left, top, right, bottom = draw.textbbox((0, 0), "A", font=probe)
font = ImageFont.truetype(font_path, round(700 * 0.60 * SIZE / (bottom - top)))
left, top, right, bottom = draw.textbbox((0, 0), "A", font=font)
draw.text(((SIZE - (right - left)) / 2 - left, (SIZE - (bottom - top)) / 2 - top), "A", font=font, fill="white")

OUT.parent.mkdir(parents=True, exist_ok=True)
img.save(OUT)
print(OUT)
```

- [ ] **Step 2: Rendern**

Run: `python -c "import PIL" ; if ($LASTEXITCODE -ne 0) { python -m pip install --user pillow } ; python scripts/make_icon.py`
Expected: Pfad der PNG wird ausgegeben.

- [ ] **Step 3: Vorschau dem Nutzer zeigen (Gate)**

Die PNG mit `SendUserFile` (display `render`) senden und fragen, ob das Icon so passt. **Erst nach seinem OK weiter.** Wünscht er Änderungen (Farbe, Schrift, Größe): Konstanten im Skript anpassen, neu rendern, erneut zeigen.

- [ ] **Step 4: Asset-Katalog verweisen**

`AdamMusic/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`:
```json
{
  "images" : [ { "filename" : "AppIcon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" } ],
  "info" : { "author" : "xcode", "version" : 1 }
}
```

- [ ] **Step 5: Build prüfen und committen**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SmokeTests`
Expected: `CI OK`.

```powershell
git add scripts/make_icon.py AdamMusic/Resources
git commit -m "feat: App-Icon „A“ im Apple-Music-Stil`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Song-Identität, Dateinamen und Track-Modell

**Files:**
- Create: `AdamMusic/Core/SongID.swift`, `AdamMusic/Core/Track.swift`, `AdamMusicTests/Support/Fixtures.swift`
- Test: `AdamMusicTests/SongIDTests.swift`

**Interfaces:**
- Produces:
  - `enum Normalizer { static func norm(_: String) -> String; static func primaryArtist(_: String) -> String }`
  - `struct SongID: RawRepresentable, Hashable, Codable, Comparable { let rawValue: String; init(rawValue:); static func make(isrc: String?, title: String, artist: String) -> SongID; static func titleArtistKey(title: String, artist: String) -> String }`
  - `enum RootKind: String, Codable, Hashable { case spotiflac, local }`
  - `struct ScannedMetadata: Equatable` (alle Felder optional bzw. `duration: Double = 0`): `title, artist, albumArtist, album: String?; trackNumber, discNumber: Int?; isrc: String?; duration: Double`
  - `struct Track: Codable, Hashable, Identifiable` mit Feldern in dieser Reihenfolge: `id: SongID, root: RootKind, relativePath: String, title: String, artist: String, albumArtist: String?, album: String, trackNumber: Int?, discNumber: Int?, isrc: String?, duration: Double, created: Date, modified: Date, fileSize: Int64`; berechnet: `primaryArtist`, `displayAlbumArtist`, `albumKey`, `playlistFolder: String?`, `sortPath`; `static func make(root:relativePath:metadata:created:modified:fileSize:) -> Track`
  - `enum FilenameParser { static let unknownArtist = "Unbekannter Künstler"; static let unknownAlbum = "Unbekanntes Album"; static func parse(_ filename: String) -> (title: String, artist: String) }`
  - Test-Helfer: `makeTrack(...)`, `makeTempDir(_:)`

- [ ] **Step 1: Test-Helfer schreiben**

`AdamMusicTests/Support/Fixtures.swift`:
```swift
import Foundation
@testable import AdamMusic

func makeTrack(_ title: String, _ artist: String = "Artist", path: String? = nil, root: RootKind = .spotiflac,
               isrc: String? = nil, album: String = "Album", albumArtist: String? = nil,
               trackNumber: Int? = nil, discNumber: Int? = nil, duration: Double = 200,
               created: TimeInterval = 0) -> Track {
    Track(id: SongID.make(isrc: isrc, title: title, artist: artist), root: root,
          relativePath: path ?? "\(title) - \(artist).flac", title: title, artist: artist,
          albumArtist: albumArtist, album: album, trackNumber: trackNumber, discNumber: discNumber,
          isrc: isrc, duration: duration, created: Date(timeIntervalSince1970: created),
          modified: Date(timeIntervalSince1970: created), fileSize: 1)
}

/// A fresh, empty directory that is reused (wiped) per name, so repeated test iterations stay clean.
func makeTempDir(_ name: String = UUID().uuidString) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("AdamMusicTests", isDirectory: true)
        .appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
```

- [ ] **Step 2: Failing tests schreiben**

`AdamMusicTests/SongIDTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class SongIDTests: XCTestCase {
    func testNormFoldsCaseDiacriticsWhitespaceAndFeat() {
        XCTAssertEqual(Normalizer.norm("  Beyoncé   (feat. JAY-Z) "), "beyonce")
        XCTAssertEqual(Normalizer.norm("Die Ärzte [ft. Someone]"), "die arzte")
        XCTAssertEqual(Normalizer.norm("Song (With You)"), "song")
        XCTAssertEqual(Normalizer.norm("Song (Remix)"), "song (remix)")
    }

    func testPrimaryArtist() {
        XCTAssertEqual(Normalizer.primaryArtist("A, B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A & B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A feat. B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A ft. B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("A x B"), "A")
        XCTAssertEqual(Normalizer.primaryArtist("Lil Nas X"), "Lil Nas X")
    }

    func testSongIDPrefersISRC() {
        XCTAssertEqual(SongID.make(isrc: " usum71900764 ", title: "T", artist: "A").rawValue, "isrc:USUM71900764")
        XCTAssertEqual(SongID.make(isrc: nil, title: "Halo", artist: "Beyoncé feat. X").rawValue, "ta:halo|beyonce")
        XCTAssertEqual(SongID.make(isrc: "  ", title: "Halo", artist: "Beyoncé").rawValue, "ta:halo|beyonce")
    }

    func testFilenameParserSplitsAtLastDash() {
        XCTAssertEqual(FilenameParser.parse("Song - Artist.flac").title, "Song")
        XCTAssertEqual(FilenameParser.parse("Song - Artist.flac").artist, "Artist")
        XCTAssertEqual(FilenameParser.parse("Song - Remix - Artist.flac").title, "Song - Remix")
        XCTAssertEqual(FilenameParser.parse("Song - Remix - Artist.flac").artist, "Artist")
        XCTAssertEqual(FilenameParser.parse("JustTitle.mp3").title, "JustTitle")
        XCTAssertEqual(FilenameParser.parse("JustTitle.mp3").artist, FilenameParser.unknownArtist)
    }

    func testTrackMakeUsesTagsFirst() {
        let meta = ScannedMetadata(title: "Tagged", artist: "Tag Artist", albumArtist: "AA", album: "Al",
                                   trackNumber: 2, discNumber: 1, isrc: "ABC", duration: 99)
        let t = Track.make(root: .spotiflac, relativePath: "Chill/File - Name.flac", metadata: meta,
                           created: .distantPast, modified: .distantPast, fileSize: 5)
        XCTAssertEqual(t.title, "Tagged")
        XCTAssertEqual(t.artist, "Tag Artist")
        XCTAssertEqual(t.album, "Al")
        XCTAssertEqual(t.id.rawValue, "isrc:ABC")
        XCTAssertEqual(t.playlistFolder, "Chill")
        XCTAssertEqual(t.albumKey, "aa|al")
    }

    func testTrackMakeFallsBackToFilenameAndFolder() {
        let blank = ScannedMetadata(title: "  ", artist: nil, album: "")
        let inFolder = Track.make(root: .spotiflac, relativePath: "Chill/Song - Artist.flac", metadata: blank,
                                  created: .distantPast, modified: .distantPast, fileSize: 1)
        XCTAssertEqual(inFolder.title, "Song")
        XCTAssertEqual(inFolder.artist, "Artist")
        XCTAssertEqual(inFolder.album, "Chill")
        let atRoot = Track.make(root: .local, relativePath: "Song - Artist.flac", metadata: blank,
                                created: .distantPast, modified: .distantPast, fileSize: 1)
        XCTAssertEqual(atRoot.album, FilenameParser.unknownAlbum)
        XCTAssertNil(atRoot.playlistFolder)
    }

    func testPlaylistFolderOnlyForDirectSpotiflacSubfolders() {
        XCTAssertEqual(makeTrack("S", path: "Chill/S.flac").playlistFolder, "Chill")
        XCTAssertNil(makeTrack("S", path: "Artist/Album/S.flac").playlistFolder)
        XCTAssertNil(makeTrack("S", path: "S.flac").playlistFolder)
        XCTAssertNil(makeTrack("S", path: "Chill/S.flac", root: .local).playlistFolder)
    }
}
```

- [ ] **Step 3: Run to verify it fails** (darf entfallen, siehe Global Constraints)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SongIDTests`
Expected: FAIL – „cannot find 'Normalizer' in scope“.

- [ ] **Step 4: Implementieren**

`AdamMusic/Core/SongID.swift`:
```swift
import Foundation

/// Text normalisation shared by IDs, sorting, search and playlist matching.
enum Normalizer {
    private static let featPattern = #"\s*[\(\[](feat\.?|ft\.?|with)\s[^\)\]]*[\)\]]"#

    static func norm(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        t = t.replacingOccurrences(of: featPattern, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func primaryArtist(_ artist: String) -> String {
        var result = artist
        for separator in [", ", " & ", " feat. ", " ft. ", " x "] {
            if let range = result.range(of: separator, options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
            }
        }
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? artist : trimmed
    }
}

/// Stable identity of a song: ISRC if known, otherwise normalised title + primary artist.
struct SongID: RawRepresentable, Hashable, Codable, Comparable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static func make(isrc: String?, title: String, artist: String) -> SongID {
        if let isrc = isrc?.trimmingCharacters(in: .whitespacesAndNewlines), !isrc.isEmpty {
            return SongID(rawValue: "isrc:" + isrc.uppercased())
        }
        return SongID(rawValue: "ta:" + titleArtistKey(title: title, artist: artist))
    }

    static func titleArtistKey(title: String, artist: String) -> String {
        Normalizer.norm(title) + "|" + Normalizer.norm(Normalizer.primaryArtist(artist))
    }

    static func < (a: SongID, b: SongID) -> Bool { a.rawValue < b.rawValue }
}
```

`AdamMusic/Core/Track.swift`:
```swift
import Foundation

enum RootKind: String, Codable, Hashable { case spotiflac, local }

/// Tags as read from a file; any field may be missing.
struct ScannedMetadata: Equatable {
    var title: String?
    var artist: String?
    var albumArtist: String?
    var album: String?
    var trackNumber: Int?
    var discNumber: Int?
    var isrc: String?
    var duration: Double = 0
}

struct Track: Codable, Hashable, Identifiable {
    var id: SongID
    var root: RootKind
    var relativePath: String
    var title: String
    var artist: String
    var albumArtist: String?
    var album: String
    var trackNumber: Int?
    var discNumber: Int?
    var isrc: String?
    var duration: Double
    var created: Date
    var modified: Date
    var fileSize: Int64

    var primaryArtist: String { Normalizer.primaryArtist(artist) }
    var displayAlbumArtist: String { albumArtist ?? primaryArtist }
    var albumKey: String { Normalizer.norm(displayAlbumArtist) + "|" + Normalizer.norm(album) }
    /// Name of the playlist folder if the file sits directly in a subfolder of the SpotiFLAC root.
    var playlistFolder: String? {
        guard root == .spotiflac else { return nil }
        let parts = relativePath.split(separator: "/")
        return parts.count == 2 ? String(parts[0]) : nil
    }
    /// Deterministic tie-break between duplicate files.
    var sortPath: String { relativePath + "\u{0}" + root.rawValue }

    static func make(root: RootKind, relativePath: String, metadata m: ScannedMetadata,
                     created: Date, modified: Date, fileSize: Int64) -> Track {
        let parsed = FilenameParser.parse((relativePath as NSString).lastPathComponent)
        let title = m.title.nonBlank ?? parsed.title
        let artist = m.artist.nonBlank ?? parsed.artist
        let parent = (relativePath as NSString).deletingLastPathComponent
        let album = m.album.nonBlank
            ?? (parent.isEmpty ? FilenameParser.unknownAlbum : (parent as NSString).lastPathComponent)
        return Track(id: SongID.make(isrc: m.isrc, title: title, artist: artist), root: root,
                     relativePath: relativePath, title: title, artist: artist,
                     albumArtist: m.albumArtist.nonBlank, album: album, trackNumber: m.trackNumber,
                     discNumber: m.discNumber, isrc: m.isrc.nonBlank, duration: m.duration,
                     created: created, modified: modified, fileSize: fileSize)
    }
}

enum FilenameParser {
    static let unknownArtist = "Unbekannter Künstler"
    static let unknownAlbum = "Unbekanntes Album"

    /// "Title - Artist.ext" (SpotiFLAC default), split at the last " - ".
    static func parse(_ filename: String) -> (title: String, artist: String) {
        let base = (filename as NSString).deletingPathExtension
        if let range = base.range(of: " - ", options: .backwards) {
            let title = base[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let artist = base[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !title.isEmpty && !artist.isEmpty { return (title, artist) }
        }
        return (base, unknownArtist)
    }
}

extension Optional where Wrapped == String {
    /// nil for nil, empty or whitespace-only strings; trimmed otherwise.
    var nonBlank: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
```

- [ ] **Step 5: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SongIDTests`
Expected: `CI OK`.

- [ ] **Step 6: Commit**

```powershell
git add AdamMusic/Core AdamMusicTests
git commit -m "feat: Song-Identität, Dateinamen-Parser und Track-Modell`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: PlaybackQueue

**Files:**
- Create: `AdamMusic/Core/PlaybackQueue.swift`
- Test: `AdamMusicTests/PlaybackQueueTests.swift`

**Interfaces:**
- Consumes: `SongID` (Task 3)
- Produces:
  - `enum RepeatMode: String, Codable, CaseIterable { case off, all, one }` (Reihenfolge wichtig für Zyklus)
  - `enum BackResult: Equatable { case restart, previous(SongID) }`
  - `struct PlaybackQueue` mit `private(set) var context, originalContext, upNext: [SongID]`, `contextIndex: Int?`, `current: SongID?`, `history: [HistoryEntry]`, `isShuffled: Bool`; `var repeatMode: RepeatMode`; `var shuffler: ([SongID]) -> [SongID]`; `var upcomingContext: [SongID]`; Methoden `play(context:startAt:)`, `enqueue(_:) -> Int` (discardable), `advance(auto:) -> SongID?` (discardable), `peekNext() -> SongID?`, `back(elapsed:) -> BackResult`, `setShuffle(_:)`, `moveUpNext(from:to:)` (SwiftUI-`onMove`-Semantik: `to` = Einfügeposition vor dem Entfernen), `removeUpNext(at:)`, `removeUpcoming(at:)` (Offset innerhalb `upcomingContext`).

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/PlaybackQueueTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class PlaybackQueueTests: XCTestCase {
    private let a = SongID(rawValue: "a"), b = SongID(rawValue: "b"), c = SongID(rawValue: "c"), d = SongID(rawValue: "d")
    private let x = SongID(rawValue: "x"), y = SongID(rawValue: "y"), z = SongID(rawValue: "z")

    private func queue(_ ids: [SongID], at index: Int = 0) -> PlaybackQueue {
        var q = PlaybackQueue()
        q.shuffler = { Array($0.reversed()) }
        q.play(context: ids, startAt: index)
        return q
    }

    func testEnqueueIntoEmptyQueueIsPriorityOneAndPlaysNext() {
        var q = queue([a, b, c])
        XCTAssertEqual(q.enqueue(x), 1)
        XCTAssertEqual(q.advance(auto: true), x)
    }

    func testFurtherEnqueuesAppendInOrder() {
        var q = queue([a, b, c])
        XCTAssertEqual(q.enqueue(x), 1)
        XCTAssertEqual(q.enqueue(y), 2)
        XCTAssertEqual(q.enqueue(z), 3)
        XCTAssertEqual(q.upNext, [x, y, z])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), y)
        XCTAssertEqual(q.advance(auto: true), z)
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testContextResumesWhereItLeftOff() {
        var q = queue([a, b, c])
        q.enqueue(x)
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testPlayKeepsUpNext() {
        var q = queue([a, b])
        q.enqueue(x)
        q.play(context: [c, d], startAt: 0)
        XCTAssertEqual(q.current, c)
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), d)
    }

    func testSameSongMayBeEnqueuedTwice() {
        var q = queue([a])
        q.enqueue(x)
        XCTAssertEqual(q.enqueue(x), 2)
        XCTAssertEqual(q.upNext, [x, x])
    }

    func testEndOfContextWithoutRepeatStops() {
        var q = queue([a, b], at: 1)
        XCTAssertNil(q.advance(auto: true))
        XCTAssertNil(q.current)
    }

    func testRepeatAllWraps() {
        var q = queue([a, b], at: 1)
        q.repeatMode = .all
        XCTAssertEqual(q.advance(auto: true), a)
    }

    func testRepeatOneOnlyAppliesToAutoAdvance() {
        var q = queue([a, b])
        q.repeatMode = .one
        XCTAssertEqual(q.advance(auto: true), a)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testBackAfterThreeSecondsRestarts() {
        var q = queue([a, b])
        q.advance(auto: false)
        XCTAssertEqual(q.back(elapsed: 3.5), .restart)
        XCTAssertEqual(q.current, b)
    }

    func testBackWithinThreeSecondsGoesToPreviousAndRestoresPosition() {
        var q = queue([a, b, c])
        q.advance(auto: false)
        XCTAssertEqual(q.back(elapsed: 1), .previous(a))
        XCTAssertEqual(q.current, a)
        XCTAssertEqual(q.advance(auto: false), b)
    }

    func testBackWithEmptyHistoryRestarts() {
        var q = queue([a, b])
        XCTAssertEqual(q.back(elapsed: 0), .restart)
    }

    func testBackToUpNextSongThenContinuesContext() {
        var q = queue([a, b, c])
        q.enqueue(x)
        q.advance(auto: true)          // x
        q.advance(auto: true)          // b
        XCTAssertEqual(q.back(elapsed: 0), .previous(x))
        XCTAssertEqual(q.advance(auto: true), b)
    }

    func testShuffleOnlyShufflesRemainingContextAndKeepsUpNext() {
        var q = queue([a, b, c, d], at: 1)
        q.enqueue(x)
        q.setShuffle(true)
        XCTAssertEqual(q.context, [a, b, d, c])
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.advance(auto: true), x)
        XCTAssertEqual(q.advance(auto: true), d)
    }

    func testShuffleOffRestoresOriginalOrderAtCurrentSong() {
        var q = queue([a, b, c, d], at: 1)
        q.setShuffle(true)
        XCTAssertEqual(q.advance(auto: true), d)
        q.setShuffle(false)
        XCTAssertEqual(q.context, [a, b, c, d])
        XCTAssertEqual(q.contextIndex, 3)
        XCTAssertNil(q.advance(auto: true))
    }

    func testPlayWithShuffleOnShufflesAfterStart() {
        var q = PlaybackQueue()
        q.shuffler = { Array($0.reversed()) }
        q.setShuffle(true)
        q.play(context: [a, b, c, d], startAt: 1)
        XCTAssertEqual(q.context, [a, b, d, c])
        XCTAssertEqual(q.current, b)
    }

    func testMoveAndRemoveUpNext() {
        var q = queue([a])
        q.enqueue(x); q.enqueue(y); q.enqueue(z)
        q.moveUpNext(from: 2, to: 0)
        XCTAssertEqual(q.upNext, [z, x, y])
        q.moveUpNext(from: 0, to: 3)
        XCTAssertEqual(q.upNext, [x, y, z])
        q.removeUpNext(at: 1)
        XCTAssertEqual(q.upNext, [x, z])
        q.removeUpNext(at: 9)
        q.moveUpNext(from: 9, to: 0)
        XCTAssertEqual(q.upNext, [x, z])
    }

    func testRemoveUpcoming() {
        var q = queue([a, b, c, d])
        q.removeUpcoming(at: 1)
        XCTAssertEqual(q.context, [a, b, d])
        XCTAssertEqual(q.upcomingContext, [b, d])
        q.removeUpcoming(at: 5)
        XCTAssertEqual(q.upcomingContext, [b, d])
    }

    func testPeekNextDoesNotMutate() {
        var q = queue([a, b])
        q.enqueue(x)
        XCTAssertEqual(q.peekNext(), x)
        XCTAssertEqual(q.upNext, [x])
        XCTAssertEqual(q.current, a)
    }

    func testPlayWithInvalidIndexIsIgnored() {
        var q = queue([a, b])
        q.play(context: [c], startAt: 3)
        XCTAssertEqual(q.current, a)
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlaybackQueueTests`
Expected: FAIL – „cannot find 'PlaybackQueue' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Core/PlaybackQueue.swift`:
```swift
import Foundation

enum RepeatMode: String, Codable, CaseIterable { case off, all, one }
enum BackResult: Equatable { case restart, previous(SongID) }

/// The whole queue logic: a context (album, playlist, list) plus a FIFO „Als Nächstes“ list
/// filled by swipe-right. Pure value type, no AVFoundation.
struct PlaybackQueue {
    struct HistoryEntry: Equatable {
        let id: SongID
        let contextIndex: Int?
    }

    private(set) var context: [SongID] = []
    private(set) var originalContext: [SongID] = []
    private(set) var contextIndex: Int?
    private(set) var upNext: [SongID] = []
    private(set) var current: SongID?
    private(set) var history: [HistoryEntry] = []
    private(set) var isShuffled = false
    var repeatMode: RepeatMode = .off
    /// Injected so tests are deterministic.
    var shuffler: ([SongID]) -> [SongID] = { $0.shuffled() }

    var upcomingContext: [SongID] {
        guard let i = contextIndex, i + 1 < context.count else { return [] }
        return Array(context[(i + 1)...])
    }

    mutating func play(context newContext: [SongID], startAt index: Int) {
        guard newContext.indices.contains(index) else { return }
        pushHistory()
        originalContext = newContext
        context = newContext
        contextIndex = index
        if isShuffled { shuffleAfter(index) }
        current = context[index]
    }

    /// Always appends; an empty list makes the song priority 1 = next.
    @discardableResult
    mutating func enqueue(_ id: SongID) -> Int {
        upNext.append(id)
        return upNext.count
    }

    @discardableResult
    mutating func advance(auto: Bool) -> SongID? {
        if auto, repeatMode == .one, let current { return current }
        pushHistory()
        if !upNext.isEmpty {
            current = upNext.removeFirst()
            return current
        }
        let next = (contextIndex ?? -1) + 1
        if next < context.count {
            contextIndex = next
            current = context[next]
        } else if repeatMode == .all, !context.isEmpty {
            contextIndex = 0
            current = context[0]
        } else {
            current = nil
        }
        return current
    }

    /// What `advance(auto: true)` would return, without changing anything.
    func peekNext() -> SongID? {
        var copy = self
        return copy.advance(auto: true)
    }

    mutating func back(elapsed: TimeInterval) -> BackResult {
        guard elapsed <= 3, let previous = history.popLast() else { return .restart }
        current = previous.id
        contextIndex = previous.contextIndex
        return .previous(previous.id)
    }

    mutating func setShuffle(_ on: Bool) {
        guard on != isShuffled else { return }
        isShuffled = on
        guard let i = contextIndex, context.indices.contains(i) else { return }
        if on {
            shuffleAfter(i)
        } else {
            let anchor = context[i]
            context = originalContext
            contextIndex = originalContext.firstIndex(of: anchor) ?? 0
        }
    }

    /// SwiftUI `onMove` semantics: `destination` is the insertion offset before removal.
    mutating func moveUpNext(from source: Int, to destination: Int) {
        guard upNext.indices.contains(source), (0...upNext.count).contains(destination) else { return }
        let item = upNext.remove(at: source)
        upNext.insert(item, at: destination > source ? destination - 1 : destination)
    }

    mutating func removeUpNext(at index: Int) {
        guard upNext.indices.contains(index) else { return }
        upNext.remove(at: index)
    }

    /// `offset` counts within `upcomingContext`.
    mutating func removeUpcoming(at offset: Int) {
        guard let i = contextIndex else { return }
        let index = i + 1 + offset
        guard offset >= 0, context.indices.contains(index) else { return }
        let id = context.remove(at: index)
        if isShuffled {
            if let j = originalContext.firstIndex(of: id) { originalContext.remove(at: j) }
        } else {
            originalContext.remove(at: index)
        }
    }

    private mutating func pushHistory() {
        if let current { history.append(HistoryEntry(id: current, contextIndex: contextIndex)) }
    }

    private mutating func shuffleAfter(_ i: Int) {
        context = Array(context[...i]) + shuffler(Array(context[(i + 1)...]))
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlaybackQueueTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Core/PlaybackQueue.swift AdamMusicTests/PlaybackQueueTests.swift
git commit -m "feat: Warteschlange mit Swipe-Priorität, Zufall und Wiederholen`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: SleepTimer

**Files:**
- Create: `AdamMusic/Core/SleepTimer.swift`
- Test: `AdamMusicTests/SleepTimerTests.swift`

**Interfaces:**
- Produces: `struct SleepTimer { static let allowedMinutes = [15, 30, 45, 60]; private(set) var endDate: Date?; var isActive: Bool; mutating func start(minutes: Int, now: Date) -> Bool (discardable); mutating func cancel(); func remaining(at: Date) -> TimeInterval?; func isExpired(at: Date) -> Bool }`. (Statt einer injizierten Uhr bekommt jede Methode das aktuelle Datum – gleiche Testbarkeit, weniger Code.)

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/SleepTimerTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class SleepTimerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testEachAllowedDurationExpiresExactlyAtItsEnd() {
        for minutes in [15, 30, 45, 60] {
            var timer = SleepTimer()
            XCTAssertTrue(timer.start(minutes: minutes, now: t0))
            let length = TimeInterval(minutes * 60)
            XCTAssertEqual(timer.remaining(at: t0), length)
            XCTAssertFalse(timer.isExpired(at: t0.addingTimeInterval(length - 0.001)))
            XCTAssertTrue(timer.isExpired(at: t0.addingTimeInterval(length)))
        }
    }

    func testOtherDurationsAreRejected() {
        for minutes in [0, -15, 10, 20, 90] {
            var timer = SleepTimer()
            XCTAssertFalse(timer.start(minutes: minutes, now: t0))
            XCTAssertFalse(timer.isActive)
        }
    }

    func testCancel() {
        var timer = SleepTimer()
        timer.start(minutes: 15, now: t0)
        timer.cancel()
        XCTAssertFalse(timer.isActive)
        XCTAssertNil(timer.remaining(at: t0))
        XCTAssertFalse(timer.isExpired(at: t0.addingTimeInterval(10_000)))
    }

    func testRemainingNeverNegative() {
        var timer = SleepTimer()
        timer.start(minutes: 15, now: t0)
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(99_999)), 0)
    }

    func testRestartReplacesEndDate() {
        var timer = SleepTimer()
        timer.start(minutes: 60, now: t0)
        timer.start(minutes: 15, now: t0)
        XCTAssertEqual(timer.remaining(at: t0), 15 * 60)
    }

    func testInvalidStartKeepsRunningTimer() {
        var timer = SleepTimer()
        timer.start(minutes: 30, now: t0)
        timer.start(minutes: 7, now: t0)
        XCTAssertEqual(timer.remaining(at: t0), 30 * 60)
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SleepTimerTests`
Expected: FAIL – „cannot find 'SleepTimer' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Core/SleepTimer.swift`:
```swift
import Foundation

/// Stores the end date (not a running countdown), so it stays correct while the app is backgrounded.
struct SleepTimer {
    static let allowedMinutes = [15, 30, 45, 60]

    private(set) var endDate: Date?
    var isActive: Bool { endDate != nil }

    @discardableResult
    mutating func start(minutes: Int, now: Date) -> Bool {
        guard Self.allowedMinutes.contains(minutes) else { return false }
        endDate = now.addingTimeInterval(TimeInterval(minutes * 60))
        return true
    }

    mutating func cancel() { endDate = nil }

    func remaining(at now: Date) -> TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSince(now)) }
    }

    func isExpired(at now: Date) -> Bool {
        endDate.map { now >= $0 } ?? false
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SleepTimerTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Core/SleepTimer.swift AdamMusicTests/SleepTimerTests.swift
git commit -m "feat: Sleep-Timer (15/30/45/60 min)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: FLAC-Metadaten

Eigener Parser für FLAC (Vorbis-Kommentare, Cover, Dauer), weil die Musik des Nutzers fast nur FLAC ist und ISRC/Tracknummer zuverlässig gebraucht werden. Andere Formate liest Task 11 über AVFoundation.

**Files:**
- Create: `AdamMusic/Core/FLACMetadataParser.swift`, `AdamMusicTests/Support/FLACBuilder.swift`
- Test: `AdamMusicTests/FLACMetadataParserTests.swift`

**Interfaces:**
- Consumes: `ScannedMetadata` (Task 3)
- Produces:
  - `struct FLACTags: Equatable { var comments: [String: [String]]; var picture: Data?; var duration: Double; func first(_:) -> String?; func joined(_:) -> String?; var metadata: ScannedMetadata; static func leadingInt(_: String?) -> Int? }` (Schlüssel in `comments` sind großgeschrieben)
  - `enum FLACMetadataParser { static func read(url: URL) -> FLACTags? }` (nil nur, wenn die Datei kein FLAC ist)
  - Test-Helfer `FLACBuilder` (`block`, `streamInfo`, `vorbis`, `picture`, `file`, `injectComments`, `le32`, `be32`)

- [ ] **Step 1: Test-Helfer schreiben**

`AdamMusicTests/Support/FLACBuilder.swift`:
```swift
import Foundation

/// Builds FLAC metadata bytes for tests.
enum FLACBuilder {
    static func block(type: UInt8, last: Bool = false, _ body: [UInt8]) -> [UInt8] {
        let n = body.count
        let flag: UInt8 = last ? 0x80 : 0
        return [flag | type, UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)] + body
    }

    static func streamInfo(sampleRate: Int, totalSamples: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 34)
        b[10] = UInt8((sampleRate >> 12) & 0xFF)
        b[11] = UInt8((sampleRate >> 4) & 0xFF)
        b[12] = UInt8((sampleRate & 0x0F) << 4)
        b[13] = UInt8((totalSamples >> 32) & 0x0F)
        b[14] = UInt8((totalSamples >> 24) & 0xFF)
        b[15] = UInt8((totalSamples >> 16) & 0xFF)
        b[16] = UInt8((totalSamples >> 8) & 0xFF)
        b[17] = UInt8(totalSamples & 0xFF)
        return b
    }

    static func vorbis(_ entries: [String], vendor: String = "test") -> [UInt8] {
        var b = le32(vendor.utf8.count) + Array(vendor.utf8) + le32(entries.count)
        for e in entries { b += le32(e.utf8.count) + Array(e.utf8) }
        return b
    }

    static func picture(type: Int, data: [UInt8]) -> [UInt8] {
        let mime = Array("image/jpeg".utf8)
        return be32(type) + be32(mime.count) + mime + be32(0)
            + be32(1) + be32(1) + be32(24) + be32(0) + be32(data.count) + data
    }

    static func file(_ blocks: [UInt8]...) -> Data {
        Data(Array("fLaC".utf8) + blocks.flatMap { $0 })
    }

    /// Appends a VORBIS_COMMENT block to a real FLAC file, keeping all existing blocks and the audio.
    static func injectComments(_ entries: [String], into url: URL) throws {
        let bytes = [UInt8](try Data(contentsOf: url))
        precondition(Array(bytes[0..<4]) == Array("fLaC".utf8), "not a FLAC file")
        var p = 4
        var blocks: [UInt8] = []
        var last = false
        while !last {
            last = bytes[p] & 0x80 != 0
            let high = Int(bytes[p + 1]) << 16
            let length = high | Int(bytes[p + 2]) << 8 | Int(bytes[p + 3])
            var header = Array(bytes[p..<(p + 4)])
            header[0] &= 0x7F
            blocks += header + Array(bytes[(p + 4)..<(p + 4 + length)])
            p += 4 + length
        }
        let out = Array("fLaC".utf8) + blocks + block(type: 4, last: true, vorbis(entries)) + Array(bytes[p...])
        try Data(out).write(to: url)
    }

    static func le32(_ v: Int) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    static func be32(_ v: Int) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }
}
```

- [ ] **Step 2: Failing tests schreiben**

`AdamMusicTests/FLACMetadataParserTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class FLACMetadataParserTests: XCTestCase {
    private func write(_ data: Data) throws -> URL {
        let url = try makeTempDir("flac-parser").appendingPathComponent("t.flac")
        try data.write(to: url)
        return url
    }

    private var fullFile: Data {
        FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, FLACBuilder.vorbis(["TITLE=Song", "ARTIST=A", "artist=B", "ALBUM=Album",
                                                           "ALBUMARTIST=AA", "TRACKNUMBER=3/12", "DISCNUMBER=2",
                                                           "ISRC=USABC1234567"])),
            FLACBuilder.block(type: 6, FLACBuilder.picture(type: 4, data: [1, 2])),
            FLACBuilder.block(type: 6, last: true, FLACBuilder.picture(type: 3, data: [9, 9, 9])))
    }

    func testReadsCommentsDurationAndPrefersFrontCover() throws {
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(fullFile)))
        let m = tags.metadata
        XCTAssertEqual(m.title, "Song")
        XCTAssertEqual(m.artist, "A, B")
        XCTAssertEqual(m.album, "Album")
        XCTAssertEqual(m.albumArtist, "AA")
        XCTAssertEqual(m.trackNumber, 3)
        XCTAssertEqual(m.discNumber, 2)
        XCTAssertEqual(m.isrc, "USABC1234567")
        XCTAssertEqual(m.duration, 10, accuracy: 0.001)
        XCTAssertEqual(tags.picture, Data([9, 9, 9]))
    }

    func testSkipsUnknownBlocks() throws {
        let data = FLACBuilder.file(
            FLACBuilder.block(type: 1, [UInt8](repeating: 0, count: 100)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["TITLE=After Padding"])))
        XCTAssertEqual(FLACMetadataParser.read(url: try write(data))?.metadata.title, "After Padding")
    }

    func testNonFLACReturnsNil() throws {
        XCTAssertNil(FLACMetadataParser.read(url: try write(Data("ID3 not flac".utf8))))
    }

    func testTruncatedFileDoesNotCrash() throws {
        let cut = fullFile.prefix(60)   // ends inside the comment block
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(Data(cut))))
        XCTAssertNil(tags.metadata.title)
        XCTAssertEqual(tags.duration, 10, accuracy: 0.001)
    }

    func testHostileLengthsDoNotCrash() throws {
        let lyingComments = FLACBuilder.le32(4) + Array("test".utf8) + FLACBuilder.le32(5)
            + FLACBuilder.le32(1_000_000) + Array("x".utf8)
        let lyingPicture = FLACBuilder.be32(3) + FLACBuilder.be32(0x7FFF_FFFF) + [1, 2, 3]
        let data = FLACBuilder.file(
            FLACBuilder.block(type: 4, lyingComments),
            FLACBuilder.block(type: 6, last: true, lyingPicture))
        let tags = try XCTUnwrap(FLACMetadataParser.read(url: try write(data)))
        XCTAssertTrue(tags.comments.isEmpty)
        XCTAssertNil(tags.picture)
    }

    func testLeadingInt() {
        XCTAssertEqual(FLACTags.leadingInt("7/10"), 7)
        XCTAssertEqual(FLACTags.leadingInt(" 4 "), 4)
        XCTAssertNil(FLACTags.leadingInt("A"))
        XCTAssertNil(FLACTags.leadingInt(nil))
    }
}
```

- [ ] **Step 3: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/FLACMetadataParserTests`
Expected: FAIL – „cannot find 'FLACMetadataParser' in scope“.

- [ ] **Step 4: Implementieren**

`AdamMusic/Core/FLACMetadataParser.swift`:
```swift
import Foundation

struct FLACTags: Equatable {
    /// Upper-cased keys; a key may appear several times (e.g. ARTIST).
    var comments: [String: [String]] = [:]
    var picture: Data?
    var duration: Double = 0

    func first(_ key: String) -> String? { comments[key.uppercased()]?.first }
    func joined(_ key: String) -> String? { comments[key.uppercased()].map { $0.joined(separator: ", ") } }

    var metadata: ScannedMetadata {
        ScannedMetadata(title: first("TITLE"), artist: joined("ARTIST"),
                        albumArtist: first("ALBUMARTIST") ?? first("ALBUM ARTIST"),
                        album: first("ALBUM"),
                        trackNumber: Self.leadingInt(first("TRACKNUMBER")),
                        discNumber: Self.leadingInt(first("DISCNUMBER")),
                        isrc: first("ISRC"), duration: duration)
    }

    /// "3/12" → 3
    static func leadingInt(_ s: String?) -> Int? {
        guard let head = s?.split(separator: "/").first else { return nil }
        return Int(head.trimmingCharacters(in: .whitespaces))
    }
}

/// Reads only the metadata blocks at the start of a FLAC file. Every length field is bounds-checked;
/// a damaged file yields whatever was readable instead of crashing.
enum FLACMetadataParser {
    private static let maxBlockBytes = 32 << 20

    static func read(url: URL) -> FLACTags? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let magic = try? handle.read(upToCount: 4), magic == Data("fLaC".utf8) else { return nil }

        var tags = FLACTags()
        var frontCoverFound = false
        var isLast = false
        var blocksRead = 0
        while !isLast, blocksRead < 128 {
            blocksRead += 1
            guard let header = try? handle.read(upToCount: 4), header.count == 4 else { break }
            let h = [UInt8](header)
            isLast = h[0] & 0x80 != 0
            let type = h[0] & 0x7F
            let length = Int(h[1]) << 16 | Int(h[2]) << 8 | Int(h[3])
            switch type {
            case 0, 4, 6:
                guard length <= maxBlockBytes, let body = try? handle.read(upToCount: length), body.count == length
                else { return tags }
                let bytes = [UInt8](body)
                if type == 0 {
                    tags.duration = streamInfoDuration(bytes)
                } else if type == 4 {
                    tags.comments.merge(vorbisComments(bytes)) { $0 + $1 }
                } else if !frontCoverFound, let data = pictureData(bytes) {
                    let isFront = be32(bytes, 0) == 3
                    if tags.picture == nil || isFront { tags.picture = data }
                    frontCoverFound = isFront
                }
            default:
                guard let offset = try? handle.offset() else { return tags }
                do { try handle.seek(toOffset: offset + UInt64(length)) } catch { return tags }
            }
        }
        return tags
    }

    static func streamInfoDuration(_ b: [UInt8]) -> Double {
        guard b.count >= 18 else { return 0 }
        let rateHigh = Int(b[10]) << 12
        let sampleRate = rateHigh | Int(b[11]) << 4 | Int(b[12]) >> 4
        let samplesHigh = (Int(b[13]) & 0x0F) << 32
        let samplesMid = Int(b[14]) << 24 | Int(b[15]) << 16
        let total = samplesHigh | samplesMid | Int(b[16]) << 8 | Int(b[17])
        return sampleRate > 0 ? Double(total) / Double(sampleRate) : 0
    }

    static func vorbisComments(_ b: [UInt8]) -> [String: [String]] {
        var p = 0
        func u32() -> Int? {
            guard p + 4 <= b.count else { return nil }
            let low = Int(b[p]) | Int(b[p + 1]) << 8
            let value = low | Int(b[p + 2]) << 16 | Int(b[p + 3]) << 24
            p += 4
            return value
        }
        var result: [String: [String]] = [:]
        guard let vendorLength = u32(), p + vendorLength <= b.count else { return result }
        p += vendorLength
        guard let count = u32() else { return result }
        for _ in 0..<min(count, 10_000) {
            guard let length = u32(), p + length <= b.count else { break }
            let entry = String(decoding: b[p..<(p + length)], as: UTF8.self)
            p += length
            guard let eq = entry.firstIndex(of: "=") else { continue }
            result[entry[..<eq].uppercased(), default: []].append(String(entry[entry.index(after: eq)...]))
        }
        return result
    }

    static func pictureData(_ b: [UInt8]) -> Data? {
        var p = 4
        guard let mimeLength = be32(b, p) else { return nil }
        p += 4 + mimeLength
        guard let descriptionLength = be32(b, p) else { return nil }
        p += 4 + descriptionLength + 16
        guard let dataLength = be32(b, p) else { return nil }
        p += 4
        guard dataLength > 0, p + dataLength <= b.count else { return nil }
        return Data(b[p..<(p + dataLength)])
    }

    private static func be32(_ b: [UInt8], _ p: Int) -> Int? {
        guard p >= 0, p + 4 <= b.count else { return nil }
        let high = Int(b[p]) << 24 | Int(b[p + 1]) << 16
        return high | Int(b[p + 2]) << 8 | Int(b[p + 3])
    }
}
```

- [ ] **Step 5: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/FLACMetadataParserTests`
Expected: `CI OK`.

- [ ] **Step 6: Commit**

```powershell
git add AdamMusic/Core/FLACMetadataParser.swift AdamMusicTests
git commit -m "feat: FLAC-Metadaten (Tags, Cover, Dauer) robust lesen`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: LibraryIndex

**Files:**
- Create: `AdamMusic/Core/LibraryIndex.swift`
- Test: `AdamMusicTests/LibraryIndexTests.swift`

**Interfaces:**
- Consumes: `Track`, `SongID`, `Normalizer` (Task 3)
- Produces:
  - `struct Album: Identifiable, Hashable { let id: String /* = albumKey */; let title: String; let artist: String; let tracks: [Track] }`
  - `struct Artist: Identifiable, Hashable { let id: String; let name: String; let tracks: [Track] }`
  - `struct FolderPlaylist: Hashable { let name: String; let songs: [SongID] }`
  - `struct LibraryIndex { init(files: [Track]); let tracks: [Track]; let byID: [SongID: Track]; let albums: [Album]; let artists: [Artist]; func search(_:) -> [Track]; func candidates(title:artist:) -> [Track]; static func folderPlaylists(files: [Track], hidden: Set<String>) -> [FolderPlaylist] }`

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/LibraryIndexTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class LibraryIndexTests: XCTestCase {
    func testDuplicateFilesAppearOnceUsingSmallestPath() {
        let road = makeTrack("Song", path: "Road/Song - Artist.flac", isrc: "X1")
        let chill = makeTrack("Song", path: "Chill/Song - Artist.flac", isrc: "X1")
        let index = LibraryIndex(files: [road, chill])
        XCTAssertEqual(index.tracks.count, 1)
        XCTAssertEqual(index.tracks[0].relativePath, "Chill/Song - Artist.flac")
        let folders = LibraryIndex.folderPlaylists(files: [road, chill], hidden: [])
        XCTAssertEqual(folders.map(\.name), ["Chill", "Road"])
        XCTAssertEqual(folders.map(\.songs), [[road.id], [road.id]])
    }

    func testSongsSortedIgnoringCaseAndDiacritics() {
        let index = LibraryIndex(files: [makeTrack("zebra"), makeTrack("Über"), makeTrack("apfel")])
        XCTAssertEqual(index.tracks.map(\.title), ["apfel", "Über", "zebra"])
    }

    func testAlbumsGroupedAndOrderedByDiscThenTrack() {
        let files = [
            makeTrack("B", album: "X", albumArtist: "AA", trackNumber: 2),
            makeTrack("A", album: "X", albumArtist: "AA", trackNumber: 1),
            makeTrack("C", album: "X", albumArtist: "AA", trackNumber: 1, discNumber: 2),
            makeTrack("D", album: "X", albumArtist: "AA"),
            makeTrack("E", "Other", album: "X"),
        ]
        let albums = LibraryIndex(files: files).albums
        XCTAssertEqual(albums.count, 2)
        XCTAssertEqual(albums[0].artist, "AA")
        XCTAssertEqual(albums[0].tracks.map(\.title), ["A", "B", "D", "C"])
        XCTAssertEqual(albums[1].artist, "Other")
    }

    func testArtistsGroupedByPrimaryArtist() {
        let index = LibraryIndex(files: [makeTrack("A", "Kendrick"), makeTrack("B", "Kendrick feat. SZA"), makeTrack("C", "SZA")])
        XCTAssertEqual(index.artists.map(\.name), ["Kendrick", "SZA"])
        XCTAssertEqual(index.artists[0].tracks.count, 2)
    }

    func testFolderPlaylistsOnlyDirectSubfoldersSortedByCreationWithoutHidden() {
        let late = makeTrack("Late", path: "Chill/Late - Artist.flac", created: 20)
        let early = makeTrack("Early", path: "Chill/Early - Artist.flac", created: 10)
        let nested = makeTrack("Deep", path: "Old/Album/Deep - Artist.flac")
        let top = makeTrack("Top", path: "Top - Artist.flac")
        let local = makeTrack("Loc", path: "Gym/Loc - Artist.flac", root: .local)
        let hidden = makeTrack("H", path: "Hidden/H - Artist.flac")
        let lists = LibraryIndex.folderPlaylists(files: [late, early, nested, top, local, hidden], hidden: ["Hidden"])
        XCTAssertEqual(lists.map(\.name), ["Chill"])
        XCTAssertEqual(lists[0].songs, [early.id, late.id])
    }

    func testSearchMatchesTitleArtistAlbumIgnoringDiacritics() {
        let halo = makeTrack("Halo", "Beyoncé", album: "I Am")
        let index = LibraryIndex(files: [halo, makeTrack("Other", "Someone", album: "Else")])
        XCTAssertEqual(index.search("beyonce").map(\.id), [halo.id])
        XCTAssertEqual(index.search("i am").map(\.id), [halo.id])
        XCTAssertEqual(index.search("HALO").map(\.id), [halo.id])
        XCTAssertTrue(index.search("   ").isEmpty)
    }

    func testCandidatesUseTitleAndPrimaryArtist() {
        let t = makeTrack("Gamma", "Artist feat. Guest")
        let index = LibraryIndex(files: [t])
        XCTAssertEqual(index.candidates(title: "GAMMA", artist: "artist").map(\.id), [t.id])
        XCTAssertTrue(index.candidates(title: "Gamma", artist: "Nobody").isEmpty)
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/LibraryIndexTests`
Expected: FAIL – „cannot find 'LibraryIndex' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Core/LibraryIndex.swift`:
```swift
import Foundation

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let tracks: [Track]
}

struct Artist: Identifiable, Hashable {
    let id: String
    let name: String
    let tracks: [Track]
}

struct FolderPlaylist: Hashable {
    let name: String
    let songs: [SongID]
}

/// Derived, read-only views of the scanned files. Rebuilt whenever files change.
struct LibraryIndex {
    let tracks: [Track]
    let byID: [SongID: Track]
    let albums: [Album]
    let artists: [Artist]
    private let byTitleArtist: [String: [Track]]
    private let searchKeys: [SongID: String]

    init(files: [Track]) {
        var chosen: [SongID: Track] = [:]
        for file in files {
            if let existing = chosen[file.id], existing.sortPath <= file.sortPath { continue }
            chosen[file.id] = file
        }
        byID = chosen

        let keyed = chosen.values.map { track in
            (key: Normalizer.norm(track.title) + "\u{1}" + Normalizer.norm(track.artist) + "\u{1}" + track.id.rawValue,
             track: track)
        }
        let sorted = keyed.sorted { $0.key < $1.key }.map(\.track)
        tracks = sorted

        albums = Dictionary(grouping: sorted, by: \.albumKey).map { key, group in
            let ordered = group.sorted {
                ($0.discNumber ?? 1, $0.trackNumber ?? Int.max, Normalizer.norm($0.title))
                    < ($1.discNumber ?? 1, $1.trackNumber ?? Int.max, Normalizer.norm($1.title))
            }
            return Album(id: key, title: ordered[0].album, artist: ordered[0].displayAlbumArtist, tracks: ordered)
        }
        .sorted { (Normalizer.norm($0.title), $0.id) < (Normalizer.norm($1.title), $1.id) }

        artists = Dictionary(grouping: sorted) { Normalizer.norm($0.primaryArtist) }
            .map { key, group in Artist(id: key, name: group[0].primaryArtist, tracks: group) }
            .sorted { $0.id < $1.id }

        byTitleArtist = Dictionary(grouping: sorted) { SongID.titleArtistKey(title: $0.title, artist: $0.artist) }

        var keys: [SongID: String] = [:]
        for t in sorted { keys[t.id] = Normalizer.norm(t.title + " " + t.artist + " " + t.album) }
        searchKeys = keys
    }

    func search(_ query: String) -> [Track] {
        let q = Normalizer.norm(query)
        guard !q.isEmpty else { return [] }
        return tracks.filter { searchKeys[$0.id]?.contains(q) == true }
    }

    func candidates(title: String, artist: String) -> [Track] {
        byTitleArtist[SongID.titleArtistKey(title: title, artist: artist)] ?? []
    }

    /// Every direct subfolder of the SpotiFLAC root becomes a playlist, ordered by download time.
    /// Uses all files (not the de-duplicated tracks): a song may live in several playlist folders.
    static func folderPlaylists(files: [Track], hidden: Set<String>) -> [FolderPlaylist] {
        var grouped: [String: [Track]] = [:]
        for file in files {
            guard let folder = file.playlistFolder, !hidden.contains(folder) else { continue }
            grouped[folder, default: []].append(file)
        }
        return grouped.map { name, group in
            let ordered = group.sorted {
                ($0.created, $0.modified, $0.relativePath) < ($1.created, $1.modified, $1.relativePath)
            }
            var seen = Set<SongID>()
            return FolderPlaylist(name: name, songs: ordered.map(\.id).filter { seen.insert($0).inserted })
        }
        .sorted { (Normalizer.norm($0.name), $0.name) < (Normalizer.norm($1.name), $1.name) }
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/LibraryIndexTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Core/LibraryIndex.swift AdamMusicTests/LibraryIndexTests.swift
git commit -m "feat: Bibliotheks-Index mit Duplikaterkennung, Alben, Künstlern, Ordner-Playlists`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: SpotiFLAC-Backup lesen

**Files:**
- Create: `AdamMusic/Core/SpotiflacBackupReader.swift`
- Modify: `AdamMusicTests/Support/Fixtures.swift` (Helfer `zipDirectory`, `backupZip` anhängen)
- Test: `AdamMusicTests/SpotiflacBackupReaderTests.swift`

**Interfaces:**
- Consumes: ZIPFoundation (`Archive`)
- Produces:
  - `struct ImportedEntry: Codable, Hashable { var title: String; var artist: String; var album: String?; var isrc: String?; var durationSeconds: Double? }`
  - `struct ImportedPlaylist: Codable, Hashable { var name: String; var entries: [ImportedEntry] }`
  - `enum BackupError: Error, Equatable { case unreadableArchive, tooLarge, noPlaylistsFound }`
  - `enum SpotiflacBackupReader { static func read(zipAt: URL) throws -> [ImportedPlaylist]; static func parse(jsonData: Data) -> [ImportedPlaylist]? }`
  - Test-Helfer `zipDirectory(_:to:)`, `backupZip(_ playlists: [(String, [String])], in: URL) throws -> URL`

- [ ] **Step 1: Test-Helfer anhängen**

An `AdamMusicTests/Support/Fixtures.swift` anhängen:
```swift
/// Zips a directory with Foundation only (NSFileCoordinator .forUploading), no extra dependency.
func zipDirectory(_ dir: URL, to dest: URL) throws {
    var coordinationError: NSError?
    var copyError: Error?
    NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &coordinationError) { zipURL in
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: zipURL, to: dest)
        } catch { copyError = error }
    }
    if let error = coordinationError ?? copyError { throw error }
}

/// A SpotiFLAC-like backup ZIP: playlists with tracks by title, artist "Artist".
func backupZip(_ playlists: [(String, [String])], in base: URL) throws -> URL {
    let dir = base.appendingPathComponent("backup-src-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let lists: [[String: Any]] = playlists.map { name, titles in
        let tracks: [[String: Any]] = titles.map { title in
            ["key": title, "track": ["name": title, "artistName": "Artist", "duration": 1] as [String: Any]]
        }
        return ["id": name, "name": name, "tracks": tracks]
    }
    let json: [String: Any] = ["playlists": lists]
    try JSONSerialization.data(withJSONObject: json).write(to: dir.appendingPathComponent("collections.json"))
    let zip = base.appendingPathComponent("backup-\(UUID().uuidString).zip")
    try zipDirectory(dir, to: zip)
    return zip
}
```

- [ ] **Step 2: Failing tests schreiben**

`AdamMusicTests/SpotiflacBackupReaderTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class SpotiflacBackupReaderTests: XCTestCase {
    /// Shape taken from SpotiFLAC's own test fixture (test/fixtures/collection_restore_contract.json).
    private let contract = #"""
    {"playlists": [
      {"id":"p1","name":"Chill","tracks":[
        {"key":"k1","track":{"id":"1","name":"First","artistName":"Artist A","albumName":"Al","isrc":"USAAA0000001","duration":201}},
        {"key":"k2","track":{"id":"2","name":"","artistName":"Nobody"}},
        {"key":"k3","track":{"id":"3","name":"Second","artistName":"Artist B","isrc":"","duration":185000}}
      ]},
      {"id":"empty"},
      {"id":"p2","name":"  Road  ","tracks":[]}
    ]}
    """#

    func testParsesPlaylistsInOrderAndSkipsBrokenEntries() throws {
        let lists = try XCTUnwrap(SpotiflacBackupReader.parse(jsonData: Data(contract.utf8)))
        XCTAssertEqual(lists.map(\.name), ["Chill", "Road"])
        XCTAssertEqual(lists[0].entries.map(\.title), ["First", "Second"])
        XCTAssertEqual(lists[0].entries[0].artist, "Artist A")
        XCTAssertEqual(lists[0].entries[0].isrc, "USAAA0000001")
        XCTAssertNil(lists[0].entries[1].isrc)
        XCTAssertEqual(lists[0].entries[0].durationSeconds, 201)
        XCTAssertEqual(lists[0].entries[1].durationSeconds, 185)
        XCTAssertEqual(lists[1].entries, [])
    }

    func testFindsPlaylistsNestedAsJSONString() throws {
        let wrapper = try JSONSerialization.data(withJSONObject: ["version": 2, "collections": contract])
        XCTAssertEqual(SpotiflacBackupReader.parse(jsonData: wrapper)?.map(\.name), ["Chill", "Road"])
    }

    func testReadsTrackJSONStrings() {
        let json = #"{"playlists":[{"name":"X","tracks":[{"track_key":"k","track_json":"{\"name\":\"T\",\"artistName\":\"A\"}"}]}]}"#
        XCTAssertEqual(SpotiflacBackupReader.parse(jsonData: Data(json.utf8))?.first?.entries.first?.title, "T")
    }

    func testReturnsNilWithoutPlaylists() {
        XCTAssertNil(SpotiflacBackupReader.parse(jsonData: Data(#"{"wishlist":[]}"#.utf8)))
        XCTAssertNil(SpotiflacBackupReader.parse(jsonData: Data("not json".utf8)))
    }

    func testReadsZipArchive() throws {
        let base = try makeTempDir("backup-zip")
        let src = base.appendingPathComponent("src/metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try Data(contract.utf8).write(to: src.appendingPathComponent("collections.json"))
        try Data([0x89, 0x50]).write(to: src.appendingPathComponent("avatar.png"))
        let zip = base.appendingPathComponent("backup.zip")
        try zipDirectory(base.appendingPathComponent("src"), to: zip)
        XCTAssertEqual(try SpotiflacBackupReader.read(zipAt: zip).map(\.name), ["Chill", "Road"])
    }

    func testZipWithoutPlaylistsThrows() throws {
        let base = try makeTempDir("backup-empty")
        let src = base.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try Data(#"{"a":1}"#.utf8).write(to: src.appendingPathComponent("other.json"))
        let zip = base.appendingPathComponent("backup.zip")
        try zipDirectory(src, to: zip)
        XCTAssertThrowsError(try SpotiflacBackupReader.read(zipAt: zip)) {
            XCTAssertEqual($0 as? BackupError, .noPlaylistsFound)
        }
    }

    func testNonZipThrowsUnreadable() throws {
        let file = try makeTempDir("backup-bad").appendingPathComponent("x.zip")
        try Data("nope".utf8).write(to: file)
        XCTAssertThrowsError(try SpotiflacBackupReader.read(zipAt: file)) {
            XCTAssertEqual($0 as? BackupError, .unreadableArchive)
        }
    }
}
```

- [ ] **Step 3: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SpotiflacBackupReaderTests`
Expected: FAIL – „cannot find 'SpotiflacBackupReader' in scope“.

- [ ] **Step 4: Implementieren**

`AdamMusic/Core/SpotiflacBackupReader.swift`:
```swift
import Foundation
import ZIPFoundation

struct ImportedEntry: Codable, Hashable {
    var title: String
    var artist: String
    var album: String?
    var isrc: String?
    var durationSeconds: Double?
}

struct ImportedPlaylist: Codable, Hashable {
    var name: String
    var entries: [ImportedEntry]
}

enum BackupError: Error, Equatable { case unreadableArchive, tooLarge, noPlaylistsFound }

/// Reads playlists (name + exact order) from a SpotiFLAC backup ZIP.
/// The ZIP is read in memory (never extracted to disk) and searched structurally,
/// so it survives SpotiFLAC renaming files inside the archive.
enum SpotiflacBackupReader {
    static let maxArchiveBytes = 200 << 20
    static let maxJSONBytes = 20 << 20

    static func read(zipAt url: URL) throws -> [ImportedPlaylist] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxArchiveBytes else { throw BackupError.tooLarge }
        let archive: Archive
        do { archive = try Archive(url: url, accessMode: .read) } catch { throw BackupError.unreadableArchive }
        for entry in archive where entry.type == .file && entry.path.lowercased().hasSuffix(".json") {
            guard Int64(entry.uncompressedSize) <= Int64(maxJSONBytes) else { continue }
            var data = Data()
            do { _ = try archive.extract(entry) { data.append($0) } } catch { continue }
            if let playlists = parse(jsonData: data) { return playlists }
        }
        throw BackupError.noPlaylistsFound
    }

    static func parse(jsonData: Data) -> [ImportedPlaylist]? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed]) else { return nil }
        return findPlaylists(in: root, depth: 0)
    }

    private static func findPlaylists(in value: Any, depth: Int) -> [ImportedPlaylist]? {
        guard depth < 8 else { return nil }
        if let string = value as? String {
            guard string.contains("\"playlists\""), let data = string.data(using: .utf8),
                  let nested = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return findPlaylists(in: nested, depth: depth + 1)
        }
        if let dict = value as? [String: Any] {
            if let raw = dict["playlists"] as? [Any] {
                let lists = raw.compactMap { playlist(from: $0) }
                if !lists.isEmpty || raw.isEmpty { return lists }
            }
            for (_, child) in dict {
                if let found = findPlaylists(in: child, depth: depth + 1) { return found }
            }
        }
        if let array = value as? [Any] {
            for child in array {
                if let found = findPlaylists(in: child, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func playlist(from value: Any) -> ImportedPlaylist? {
        guard let dict = value as? [String: Any],
              let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
        else { return nil }
        let tracks = dict["tracks"] as? [Any] ?? []
        return ImportedPlaylist(name: name, entries: tracks.compactMap { entry(from: $0) })
    }

    private static func entry(from value: Any) -> ImportedEntry? {
        guard let dict = value as? [String: Any] else { return nil }
        var track = dict
        if let object = dict["track"] as? [String: Any] {
            track = object
        } else if let string = (dict["track"] ?? dict["track_json"]) as? String, let data = string.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            track = object
        }
        guard let title = (track["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty
        else { return nil }
        let artist = (track["artistName"] as? String) ?? (track["artist"] as? String) ?? ""
        let rawDuration = (track["duration"] as? NSNumber)?.doubleValue
        let isrc = (track["isrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ImportedEntry(title: title, artist: artist, album: track["albumName"] as? String,
                             isrc: (isrc?.isEmpty ?? true) ? nil : isrc,
                             durationSeconds: rawDuration.map { $0 > 10_000 ? $0 / 1000 : $0 })
    }
}
```

- [ ] **Step 5: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SpotiflacBackupReaderTests`
Expected: `CI OK`. Falls ZIPFoundation-Signaturen abweichen (z. B. `uncompressedSize` als `Int`), nur die Typumwandlung anpassen.

- [ ] **Step 6: Commit**

```powershell
git add AdamMusic/Core/SpotiflacBackupReader.swift AdamMusicTests
git commit -m "feat: SpotiFLAC-Backup lesen (Playlists in exakter Reihenfolge)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Store

**Files:**
- Create: `AdamMusic/Core/Store.swift`
- Test: `AdamMusicTests/StoreTests.swift`

**Interfaces:**
- Consumes: `SongID`, `Track` (Task 3), `ImportedPlaylist` (Task 8)
- Produces:
  - `struct OwnPlaylist: Codable, Hashable, Identifiable { var id: UUID = UUID(); var name: String; var songs: [SongID] = [] }`
  - `struct UserData: Codable, Equatable { var version = 1; var favorites: [SongID: Date]; var ownPlaylists: [OwnPlaylist]; var importedPlaylists: [ImportedPlaylist]; var hiddenFolders: Set<String>; var folderBookmark: Data? }`
  - `struct IndexCache: Codable, Equatable { var version = 1; var files: [Track] = [] }`
  - `final class Store { init(directory: URL); static func appDefault() -> Store; func loadUserData() -> (data: UserData, recovered: Bool); func save(_: UserData) throws; func loadIndex() -> IndexCache; func save(_: IndexCache) throws }`

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/StoreTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class StoreTests: XCTestCase {
    private var dir: URL!
    private var store: Store!

    override func setUpWithError() throws {
        dir = try makeTempDir("store")
        store = Store(directory: dir)
    }

    func testUserDataRoundTrip() throws {
        var data = UserData()
        data.favorites = [SongID(rawValue: "isrc:A"): Date(timeIntervalSince1970: 5)]
        data.ownPlaylists = [OwnPlaylist(name: "Mix", songs: [SongID(rawValue: "isrc:A")])]
        data.importedPlaylists = [ImportedPlaylist(name: "Chill", entries: [ImportedEntry(title: "T", artist: "A")])]
        data.hiddenFolders = ["Old"]
        data.folderBookmark = Data([1, 2, 3])
        try store.save(data)
        let loaded = store.loadUserData()
        XCTAssertEqual(loaded.data, data)
        XCTAssertFalse(loaded.recovered)
    }

    func testMissingFileGivesEmptyData() {
        let loaded = store.loadUserData()
        XCTAssertEqual(loaded.data, UserData())
        XCTAssertFalse(loaded.recovered)
    }

    func testCorruptUserDataIsMovedAsideNotOverwritten() throws {
        let file = dir.appendingPathComponent("userdata.json")
        try Data("{ broken".utf8).write(to: file)
        let loaded = store.loadUserData()
        XCTAssertTrue(loaded.recovered)
        XCTAssertEqual(loaded.data, UserData())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("userdata.corrupt-") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(aside[0])), Data("{ broken".utf8))
    }

    func testIndexRoundTripAndCorruptIndexIsEmpty() throws {
        let cache = IndexCache(files: [makeTrack("Song")])
        try store.save(cache)
        XCTAssertEqual(store.loadIndex(), cache)
        try Data("nope".utf8).write(to: dir.appendingPathComponent("index.json"))
        XCTAssertEqual(store.loadIndex(), IndexCache())
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/StoreTests`
Expected: FAIL – „cannot find 'Store' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Core/Store.swift`:
```swift
import Foundation

struct OwnPlaylist: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var songs: [SongID] = []
}

struct UserData: Codable, Equatable {
    var version = 1
    var favorites: [SongID: Date] = [:]
    var ownPlaylists: [OwnPlaylist] = []
    var importedPlaylists: [ImportedPlaylist] = []
    var hiddenFolders: Set<String> = []
    var folderBookmark: Data?
}

/// Rebuildable scan cache; losing it only costs a full rescan.
struct IndexCache: Codable, Equatable {
    var version = 1
    var files: [Track] = []
}

/// Two JSON files, written atomically. A user-data file that cannot be read is moved aside,
/// never overwritten, so favourites and playlists are not lost to a bad write or a bug.
final class Store {
    let directory: URL

    init(directory: URL) { self.directory = directory }

    static func appDefault() -> Store {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Store(directory: base.appendingPathComponent("AdamMusic", isDirectory: true))
    }

    private var userDataURL: URL { directory.appendingPathComponent("userdata.json") }
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    func loadUserData() -> (data: UserData, recovered: Bool) {
        guard FileManager.default.fileExists(atPath: userDataURL.path) else { return (UserData(), false) }
        if let raw = try? Data(contentsOf: userDataURL),
           let data = try? JSONDecoder().decode(UserData.self, from: raw) {
            return (data, false)
        }
        let aside = directory.appendingPathComponent("userdata.corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: userDataURL, to: aside)
        return (UserData(), true)
    }

    func save(_ data: UserData) throws { try write(data, to: userDataURL) }

    func loadIndex() -> IndexCache {
        guard let raw = try? Data(contentsOf: indexURL),
              let cache = try? JSONDecoder().decode(IndexCache.self, from: raw) else { return IndexCache() }
        return cache
    }

    func save(_ index: IndexCache) throws { try write(index, to: indexURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/StoreTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Core/Store.swift AdamMusicTests/StoreTests.swift
git commit -m "feat: JSON-Speicher mit Schutz vor Datenverlust`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 10: PlaylistResolver

**Files:**
- Create: `AdamMusic/Core/PlaylistResolver.swift`
- Test: `AdamMusicTests/PlaylistResolverTests.swift`

**Interfaces:**
- Consumes: `LibraryIndex`, `FolderPlaylist` (Task 7), `ImportedPlaylist`, `ImportedEntry` (Task 8), `OwnPlaylist` (Task 9)
- Produces:
  - `struct PlaylistItem: Hashable { let songID: SongID?; let title: String; let artist: String; var isMissing: Bool }`
  - `struct ResolvedPlaylist: Identifiable, Hashable { enum Source: Hashable { case own(UUID), backup, folder }; let id: String; let name: String; let source: Source; let items: [PlaylistItem]; var playableIDs: [SongID] }`
  - `enum PlaylistResolver { static let durationTolerance: Double = 3; static func match(_: ImportedEntry, in: LibraryIndex) -> SongID?; static func resolve(own: [OwnPlaylist], imported: [ImportedPlaylist], folders: [FolderPlaylist], index: LibraryIndex) -> [ResolvedPlaylist] }` – Reihenfolge des Ergebnisses: eigene, dann Backup (mit zusammengeführten Ordnern), dann übrige Ordner.

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/PlaylistResolverTests.swift`:
```swift
import XCTest
@testable import AdamMusic

final class PlaylistResolverTests: XCTestCase {
    private let alpha = makeTrack("Alpha", isrc: "ISRC0000000A", duration: 200)
    private let beta = makeTrack("Beta", "Artist feat. Guest", duration: 180)
    private let gamma1 = makeTrack("Gamma", isrc: "ISRC0000000C", duration: 200)
    private let gamma2 = makeTrack("Gamma", isrc: "ISRC0000000D", duration: 240)
    private var index: LibraryIndex { LibraryIndex(files: [alpha, beta, gamma1, gamma2]) }

    private func entry(_ title: String, _ artist: String = "Artist", isrc: String? = nil, duration: Double? = nil) -> ImportedEntry {
        ImportedEntry(title: title, artist: artist, album: nil, isrc: isrc, durationSeconds: duration)
    }

    func testISRCWinsOverTitle() {
        XCTAssertEqual(PlaylistResolver.match(entry("Other Title", isrc: "isrc0000000a"), in: index), alpha.id)
    }

    func testTitleArtistMatchIgnoresCaseDiacriticsAndFeat() {
        XCTAssertEqual(PlaylistResolver.match(entry("BETA", "ártist"), in: index), beta.id)
    }

    func testDurationBreaksTies() {
        XCTAssertEqual(PlaylistResolver.match(entry("Gamma", duration: 238), in: index), gamma2.id)
        XCTAssertEqual(PlaylistResolver.match(entry("Gamma", duration: 201), in: index), gamma1.id)
        XCTAssertNil(PlaylistResolver.match(entry("Gamma", duration: 220), in: index))
    }

    func testAmbiguousWithoutDurationTakesFirst() {
        XCTAssertNotNil(PlaylistResolver.match(entry("Gamma"), in: index))
    }

    func testMissingSongKeepsItsPosition() {
        let lists = PlaylistResolver.resolve(own: [], imported: [ImportedPlaylist(name: "P", entries: [entry("Alpha"), entry("Nope"), entry("Beta")])],
                                             folders: [], index: index)
        XCTAssertEqual(lists[0].items.map(\.title), ["Alpha", "Nope", "Beta"])
        XCTAssertTrue(lists[0].items[1].isMissing)
        XCTAssertEqual(lists[0].playableIDs, [alpha.id, beta.id])
    }

    func testBackupMergesWithSameNamedFolder() {
        let folder = FolderPlaylist(name: "chill", songs: [beta.id, alpha.id, gamma1.id])
        let lists = PlaylistResolver.resolve(own: [], imported: [ImportedPlaylist(name: "Chill", entries: [entry("Alpha", isrc: "ISRC0000000A")])],
                                             folders: [folder], index: index)
        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists[0].name, "Chill")
        XCTAssertEqual(lists[0].source, .backup)
        XCTAssertEqual(lists[0].playableIDs, [alpha.id, beta.id, gamma1.id])
    }

    func testOwnThenBackupThenUnmatchedFolders() {
        let own = OwnPlaylist(name: "Mine", songs: [alpha.id, SongID(rawValue: "isrc:GONE")])
        let lists = PlaylistResolver.resolve(own: [own], imported: [ImportedPlaylist(name: "B", entries: [])],
                                             folders: [FolderPlaylist(name: "F", songs: [beta.id])], index: index)
        XCTAssertEqual(lists.map(\.name), ["Mine", "B", "F"])
        XCTAssertEqual(lists[0].source, .own(own.id))
        XCTAssertEqual(lists[0].items.map(\.isMissing), [false, true])
        XCTAssertEqual(lists[2].source, .folder)
        XCTAssertEqual(lists[2].playableIDs, [beta.id])
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlaylistResolverTests`
Expected: FAIL – „cannot find 'PlaylistResolver' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Core/PlaylistResolver.swift`:
```swift
import Foundation

struct PlaylistItem: Hashable {
    /// nil = song not found locally (shown greyed out, keeps its position).
    let songID: SongID?
    let title: String
    let artist: String
    var isMissing: Bool { songID == nil }
}

struct ResolvedPlaylist: Identifiable, Hashable {
    enum Source: Hashable { case own(UUID), backup, folder }
    let id: String
    let name: String
    let source: Source
    let items: [PlaylistItem]
    var playableIDs: [SongID] { items.compactMap(\.songID) }
}

enum PlaylistResolver {
    static let durationTolerance: Double = 3

    /// ISRC first, then normalised title + primary artist; several hits are decided by duration (±3 s).
    static func match(_ entry: ImportedEntry, in index: LibraryIndex) -> SongID? {
        if let isrc = entry.isrc, let track = index.byID[SongID.make(isrc: isrc, title: "", artist: "")] {
            return track.id
        }
        let candidates = index.candidates(title: entry.title, artist: entry.artist)
        guard candidates.count > 1, let duration = entry.durationSeconds else { return candidates.first?.id }
        return candidates
            .map { (track: $0, delta: abs($0.duration - duration)) }
            .filter { $0.delta <= durationTolerance }
            .min { $0.delta < $1.delta }?
            .track.id
    }

    static func resolve(own: [OwnPlaylist], imported: [ImportedPlaylist], folders: [FolderPlaylist],
                        index: LibraryIndex) -> [ResolvedPlaylist] {
        var result = own.map { playlist in
            ResolvedPlaylist(id: "own:\(playlist.id.uuidString)", name: playlist.name, source: .own(playlist.id),
                             items: playlist.songs.map { item(for: $0, in: index) })
        }
        var mergedFolders = Set<String>()
        for (offset, playlist) in imported.enumerated() {
            var items = playlist.entries.map { PlaylistItem(songID: match($0, in: index), title: $0.title, artist: $0.artist) }
            let key = Normalizer.norm(playlist.name)
            if let folder = folders.first(where: { Normalizer.norm($0.name) == key }) {
                mergedFolders.insert(folder.name)
                var present = Set(items.compactMap(\.songID))
                for id in folder.songs where present.insert(id).inserted {
                    items.append(item(for: id, in: index))
                }
            }
            result.append(ResolvedPlaylist(id: "backup:\(offset)", name: playlist.name, source: .backup, items: items))
        }
        for folder in folders where !mergedFolders.contains(folder.name) {
            result.append(ResolvedPlaylist(id: "folder:\(folder.name)", name: folder.name, source: .folder,
                                           items: folder.songs.map { item(for: $0, in: index) }))
        }
        return result
    }

    private static func item(for id: SongID, in index: LibraryIndex) -> PlaylistItem {
        guard let track = index.byID[id] else { return PlaylistItem(songID: nil, title: "Nicht verfügbar", artist: "") }
        return PlaylistItem(songID: id, title: track.title, artist: track.artist)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlaylistResolverTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Core/PlaylistResolver.swift AdamMusicTests/PlaylistResolverTests.swift
git commit -m "feat: Playlists zuordnen und mit Ordnern zusammenführen`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 11: Dateizugriff, Metadaten, Cover und Integrationstest

**Files:**
- Create: `AdamMusic/App/AudioFixture.swift`, `AdamMusic/Services/ArtworkCache.swift`, `AdamMusic/Services/MetadataReader.swift`, `AdamMusic/Services/FolderAccess.swift`
- Test: `AdamMusicTests/FolderScanIntegrationTests.swift`

**Interfaces:**
- Consumes: `Track`, `ScannedMetadata`, `RootKind` (Task 3), `FLACMetadataParser`, `FLACTags` (Task 6)
- Produces:
  - `enum AudioFixture { static func writeSilence(to: URL, seconds: Double, sampleRate: Double = 8000) throws }` (Format nach Endung: wav, m4a, flac)
  - `enum ArtworkCache { static func store(_: Data, for albumKey: String); static func image(for albumKey: String) -> UIImage?; static func hasArtwork(for: String) -> Bool; static func stableHash(_: String) -> String }`
  - `enum MetadataReader { static func read(url: URL) async -> (metadata: ScannedMetadata, artwork: Data?) }`
  - `struct ScanRoot: Sendable { let url: URL; let kind: RootKind }`, `struct FileEntry { url, relativePath, size: Int64, created, modified }`
  - `enum FolderAccess { static let audioExtensions: Set<String>; static func makeBookmark(for: URL) throws -> Data; static func resolve(bookmark: Data) -> (url: URL, refreshed: Data?)?; static func listAudioFiles(in: URL) -> [FileEntry]; static func scan(roots: [ScanRoot], cache: [Track]) async -> [Track] }`

- [ ] **Step 1: Failing integration test schreiben**

`AdamMusicTests/FolderScanIntegrationTests.swift`:
```swift
import AVFoundation
import XCTest
@testable import AdamMusic

final class FolderScanIntegrationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = try makeTempDir("scan")
        let chill = root.appendingPathComponent("Chill", isDirectory: true)
        try FileManager.default.createDirectory(at: chill, withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song A - Artist A.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: root.appendingPathComponent("Song B - Artist B.m4a"), seconds: 1)
        let flac = chill.appendingPathComponent("Song C - Artist C.flac")
        try AudioFixture.writeSilence(to: flac, seconds: 1)
        try FLACBuilder.injectComments(["TITLE=Tagged C", "ARTIST=Artist C", "ALBUM=Album C",
                                        "ISRC=TEST00000001", "TRACKNUMBER=2"], into: flac)
        try Data("x".utf8).write(to: root.appendingPathComponent("notes.txt"))
        try Data("x".utf8).write(to: root.appendingPathComponent(".hidden.flac"))
    }

    private func scan(cache: [Track] = []) async -> [Track] {
        await FolderAccess.scan(roots: [ScanRoot(url: root, kind: .spotiflac)], cache: cache)
    }

    func testScanFindsAudioReadsTagsAndFallsBackToFilenames() async throws {
        let tracks = await scan()
        XCTAssertEqual(tracks.map(\.relativePath).sorted(),
                       ["Chill/Song A - Artist A.wav", "Chill/Song C - Artist C.flac", "Song B - Artist B.m4a"])
        let a = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".wav") })
        XCTAssertEqual(a.title, "Song A")
        XCTAssertEqual(a.artist, "Artist A")
        XCTAssertEqual(a.playlistFolder, "Chill")
        XCTAssertEqual(a.duration, 1, accuracy: 0.1)
        let c = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".flac") })
        XCTAssertEqual(c.title, "Tagged C")
        XCTAssertEqual(c.isrc, "TEST00000001")
        XCTAssertEqual(c.trackNumber, 2)
        XCTAssertEqual(c.id.rawValue, "isrc:TEST00000001")
        XCTAssertEqual(c.duration, 1, accuracy: 0.1)
        let b = try XCTUnwrap(tracks.first { $0.relativePath.hasSuffix(".m4a") })
        XCTAssertNil(b.playlistFolder)
    }

    func testEveryFormatIsPlayableAndDecodable() async throws {
        for file in FolderAccess.listAudioFiles(in: root) {
            let playable = try await AVURLAsset(url: file.url).load(.isPlayable)
            XCTAssertTrue(playable, file.relativePath)
            let decoded = try AVAudioFile(forReading: file.url)
            XCTAssertGreaterThan(decoded.length, 0, file.relativePath)
        }
    }

    func testUnchangedFilesReuseCacheAndChangedFilesAreReread() async throws {
        var first = await scan()
        let i = try XCTUnwrap(first.firstIndex { $0.relativePath.hasSuffix(".m4a") })
        first[i].title = "Cached Title"
        let reused = await scan(cache: first)
        XCTAssertEqual(reused.first { $0.relativePath.hasSuffix(".m4a") }?.title, "Cached Title")

        let path = root.appendingPathComponent("Song B - Artist B.m4a").path
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: path)
        let reread = await scan(cache: first)
        XCTAssertEqual(reread.first { $0.relativePath.hasSuffix(".m4a") }?.title, "Song B")
    }

    func testStableHashIsDeterministic() {
        XCTAssertEqual(ArtworkCache.stableHash("aa|al"), ArtworkCache.stableHash("aa|al"))
        XCTAssertNotEqual(ArtworkCache.stableHash("aa|al"), ArtworkCache.stableHash("aa|am"))
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/FolderScanIntegrationTests`
Expected: FAIL – „cannot find 'AudioFixture' in scope“.

- [ ] **Step 3: AudioFixture**

`AdamMusic/App/AudioFixture.swift`:
```swift
import AVFoundation

/// Writes silent audio files. Used by tests and by the UI-test launch mode (`-uitest-library`).
enum AudioFixture {
    /// Format follows the extension: wav (PCM), m4a (AAC), flac.
    static func writeSilence(to url: URL, seconds: Double, sampleRate: Double = 8000) throws {
        let settings: [String: Any]
        switch url.pathExtension.lowercased() {
        case "m4a":
            settings = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1]
        case "flac":
            settings = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        default:
            settings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        var remaining = AVAudioFrameCount(seconds * format.sampleRate)
        while remaining > 0 {
            let n = min(chunk, remaining)
            buffer.frameLength = n
            for channel in 0..<Int(format.channelCount) {
                buffer.floatChannelData?[channel].update(repeating: 0, count: Int(n))
            }
            try file.write(from: buffer)
            remaining -= n
        }
    }
}
```

- [ ] **Step 4: ArtworkCache**

`AdamMusic/Services/ArtworkCache.swift`:
```swift
import UIKit

/// Album covers, downscaled to 600 px JPEG in Caches/Artwork, keyed by `Track.albumKey`.
enum ArtworkCache {
    static let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Artwork", isDirectory: true)
    private static let memory = NSCache<NSString, UIImage>()

    static func fileURL(for albumKey: String) -> URL {
        directory.appendingPathComponent(stableHash(albumKey) + ".jpg")
    }

    static func hasArtwork(for albumKey: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: albumKey).path)
    }

    /// Ignores data that is not an image.
    static func store(_ data: Data, for albumKey: String) {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(1, 600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? jpeg.write(to: fileURL(for: albumKey), options: .atomic)
    }

    static func image(for albumKey: String) -> UIImage? {
        if let cached = memory.object(forKey: albumKey as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: fileURL(for: albumKey).path) else { return nil }
        memory.setObject(image, forKey: albumKey as NSString)
        return image
    }

    /// FNV-1a 64. `hashValue` is randomised per launch and unusable for file names.
    static func stableHash(_ s: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in s.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
```

- [ ] **Step 5: MetadataReader**

`AdamMusic/Services/MetadataReader.swift`:
```swift
import AVFoundation

enum MetadataReader {
    /// FLAC via our own parser (reliable ISRC/track numbers), everything else via AVFoundation.
    /// Never throws; missing values stay nil and `Track.make` falls back to the file name.
    static func read(url: URL) async -> (metadata: ScannedMetadata, artwork: Data?) {
        if url.pathExtension.lowercased() == "flac", let tags = FLACMetadataParser.read(url: url) {
            var metadata = tags.metadata
            if metadata.duration == 0 { metadata.duration = await duration(of: AVURLAsset(url: url)) }
            return (metadata, tags.picture)
        }
        let asset = AVURLAsset(url: url)
        var m = ScannedMetadata()
        m.duration = await duration(of: asset)
        let common = (try? await asset.load(.commonMetadata)) ?? []
        let all = (try? await asset.load(.metadata)) ?? []
        m.title = await string(common, .commonIdentifierTitle)
        m.artist = await string(common, .commonIdentifierArtist)
        m.album = await string(common, .commonIdentifierAlbumName)
        m.albumArtist = await string(all, .iTunesMetadataAlbumArtist)
        if m.albumArtist == nil { m.albumArtist = await string(all, .id3MetadataBand) }
        m.trackNumber = await number(all, id3: .id3MetadataTrackNumber, iTunes: .iTunesMetadataTrackNumber)
        m.discNumber = await number(all, id3: .id3MetadataPartOfASet, iTunes: .iTunesMetadataDiscNumber)
        m.isrc = await string(all, .id3MetadataInternationalStandardRecordingCode)
        let artworkItem = AVMetadataItem.metadataItems(from: common, filteredByIdentifier: .commonIdentifierArtwork).first
        let artwork = try? await artworkItem?.load(.dataValue)
        return (m, artwork ?? nil)
    }

    private static func duration(of asset: AVURLAsset) async -> Double {
        guard let time = try? await asset.load(.duration), time.isNumeric else { return 0 }
        return time.seconds
    }

    private static func string(_ items: [AVMetadataItem], _ id: AVMetadataIdentifier) async -> String? {
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first else { return nil }
        let value = try? await item.load(.stringValue)
        return value ?? nil
    }

    /// ID3 stores "3/12" as text; iTunes stores big-endian bytes [0, 0, n_hi, n_lo, ...].
    private static func number(_ items: [AVMetadataItem], id3: AVMetadataIdentifier, iTunes: AVMetadataIdentifier) async -> Int? {
        if let text = await string(items, id3) { return FLACTags.leadingInt(text) }
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: iTunes).first,
              let data = (try? await item.load(.dataValue)) ?? nil, data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        let value = Int(bytes[2]) << 8 | Int(bytes[3])
        return value > 0 ? value : nil
    }
}
```

- [ ] **Step 6: FolderAccess**

`AdamMusic/Services/FolderAccess.swift`:
```swift
import Foundation

struct ScanRoot: Sendable {
    let url: URL
    let kind: RootKind
}

struct FileEntry {
    let url: URL
    let relativePath: String
    let size: Int64
    let created: Date
    let modified: Date
}

enum FolderAccess {
    static let audioExtensions: Set<String> = ["flac", "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf"]

    static func makeBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Resolves the bookmark and starts security-scoped access for the app's lifetime.
    /// nil if the folder is gone or unreachable.
    static func resolve(bookmark: Data) -> (url: URL, refreshed: Data?)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        guard (try? url.checkResourceIsReachable()) == true else { return nil }
        return (url, stale ? (try? makeBookmark(for: url)) : nil)
    }

    static func listAudioFiles(in root: URL) -> [FileEntry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                               options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var result: [FileEntry] = []
        for case let url as URL in enumerator where audioExtensions.contains(url.pathExtension.lowercased()) {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let modified = values.contentModificationDate ?? .distantPast
            result.append(FileEntry(url: url, relativePath: String(path.dropFirst(rootPath.count + 1)),
                                    size: Int64(values.fileSize ?? 0), created: values.creationDate ?? modified,
                                    modified: modified))
        }
        return result.sorted { $0.relativePath < $1.relativePath }
    }

    /// Incremental: a file with the same root, path, size and modification date reuses its cached track.
    static func scan(roots: [ScanRoot], cache: [Track]) async -> [Track] {
        var cached: [String: Track] = [:]
        for track in cache { cached[track.root.rawValue + "/" + track.relativePath] = track }
        var result: [Track] = []
        for root in roots {
            for file in listAudioFiles(in: root.url) {
                if let hit = cached[root.kind.rawValue + "/" + file.relativePath],
                   hit.fileSize == file.size, hit.modified == file.modified {
                    result.append(hit)
                    continue
                }
                // ponytail: one file at a time; use a TaskGroup if the first scan of a big library feels slow
                let (metadata, artwork) = await MetadataReader.read(url: file.url)
                let track = Track.make(root: root.kind, relativePath: file.relativePath, metadata: metadata,
                                       created: file.created, modified: file.modified, fileSize: file.size)
                if !ArtworkCache.hasArtwork(for: track.albumKey), let cover = artwork ?? sidecarCover(next: file.url) {
                    ArtworkCache.store(cover, for: track.albumKey)
                }
                result.append(track)
            }
        }
        return result
    }

    private static func sidecarCover(next file: URL) -> Data? {
        let folder = file.deletingLastPathComponent()
        for name in ["cover.jpg", "folder.jpg", "cover.png"] {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) { return data }
        }
        return nil
    }
}
```

- [ ] **Step 7: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/FolderScanIntegrationTests`
Expected: `CI OK`. Falls der Simulator keinen FLAC-Encoder hat (Fehler in `writeSilence` für `.flac`): Ursache im Log prüfen, nicht den Test abschwächen – Rückfrage an den Nutzer.

- [ ] **Step 8: Commit**

```powershell
git add AdamMusic/App/AudioFixture.swift AdamMusic/Services AdamMusicTests/FolderScanIntegrationTests.swift
git commit -m "feat: Ordner-Scan, Metadaten und Cover mit Integrationstest`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 12: AudioEngine und Sperrbildschirm

Keine eigenen Unit-Tests: beides ist dünne Hülle um AVPlayer/MediaPlayer. Es wird über `PlayerControllerTests` (Task 14), den UI-Test (Task 16) und die Geräte-Checkliste geprüft. Dieser Task muss kompilieren.

**Files:**
- Create: `AdamMusic/Services/AudioEngine.swift`, `AdamMusic/Services/NowPlayingBridge.swift`

**Interfaces:**
- Consumes: `Track` (Task 3), `ArtworkCache` (Task 11)
- Produces:
  - `@MainActor final class AudioEngine { var onEnded, onFailed: (@MainActor () -> Void)?; var onTick: (@MainActor (Double) -> Void)?; var onExternalPause, onExternalResume: (@MainActor () -> Void)?; func load(url: URL, autoplay: Bool); func play(); func pause(); func stop(); func seek(to: Double); func prepareNext(url: URL?) }`
  - `@MainActor final class NowPlayingBridge { struct Handlers { play, pause, toggle, next, previous: @MainActor () -> Void; seek: @MainActor (Double) -> Void }; init(handlers:); func update(track: Track, elapsed: Double, duration: Double, isPlaying: Bool); func clear() }`

- [ ] **Step 1: AudioEngine schreiben**

`AdamMusic/Services/AudioEngine.swift`:
```swift
import AVFoundation

/// One AVPlayer plus the audio session: background playback, interruptions, headphones.
@MainActor
final class AudioEngine {
    var onEnded: (@MainActor () -> Void)?
    var onFailed: (@MainActor () -> Void)?
    var onTick: (@MainActor (Double) -> Void)?
    var onExternalPause: (@MainActor () -> Void)?
    var onExternalResume: (@MainActor () -> Void)?

    private let player = AVPlayer()
    private var observers: [NSObjectProtocol] = []
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var prepared: (url: URL, item: AVPlayerItem)?
    private var wantsToPlay = false
    private var resumeAfterInterruption = false
    private var sessionActive = false

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        player.automaticallyWaitsToMinimizeStalling = false
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleInterruption(note) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.handleRouteChange(note) }
        })
        observers.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                self.onEnded?()
            }
        })
        observers.append(center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                self.onFailed?()
            }
        })
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.onTick?(time.seconds.isFinite ? time.seconds : 0) }
        }
    }

    func load(url: URL, autoplay: Bool) {
        let item: AVPlayerItem
        if let prepared, prepared.url == url { item = prepared.item } else { item = AVPlayerItem(url: url) }
        prepared = nil
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.onFailed?() }
        }
        player.replaceCurrentItem(with: item)
        if autoplay { play() } else { pause() }
    }

    func play() {
        if !sessionActive {
            try? AVAudioSession.sharedInstance().setActive(true)
            sessionActive = true
        }
        wantsToPlay = true
        player.play()
    }

    func pause() {
        wantsToPlay = false
        player.pause()
    }

    func stop() {
        pause()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    /// Prepares the next song ~10 s before the end to keep the gap between songs small.
    func prepareNext(url: URL?) {
        guard let url else { prepared = nil; return }
        guard prepared?.url != url else { return }
        prepared = (url, AVPlayerItem(asset: AVURLAsset(url: url), automaticallyLoadedAssetKeys: [.duration, .isPlayable]))
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            resumeAfterInterruption = wantsToPlay
            wantsToPlay = false
            onExternalPause?()
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if options.contains(.shouldResume) && resumeAfterInterruption {
                play()
                onExternalResume?()
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        pause()
        onExternalPause?()
    }
}
```

- [ ] **Step 2: NowPlayingBridge schreiben**

`AdamMusic/Services/NowPlayingBridge.swift`:
```swift
import MediaPlayer
import UIKit

/// Lock screen / Control Center: info and remote commands.
@MainActor
final class NowPlayingBridge {
    struct Handlers {
        let play: @MainActor () -> Void
        let pause: @MainActor () -> Void
        let toggle: @MainActor () -> Void
        let next: @MainActor () -> Void
        let previous: @MainActor () -> Void
        let seek: @MainActor (Double) -> Void
    }

    init(handlers: Handlers) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in MainActor.assumeIsolated { handlers.play() }; return .success }
        center.pauseCommand.addTarget { _ in MainActor.assumeIsolated { handlers.pause() }; return .success }
        center.togglePlayPauseCommand.addTarget { _ in MainActor.assumeIsolated { handlers.toggle() }; return .success }
        center.nextTrackCommand.addTarget { _ in MainActor.assumeIsolated { handlers.next() }; return .success }
        center.previousTrackCommand.addTarget { _ in MainActor.assumeIsolated { handlers.previous() }; return .success }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { handlers.seek(event.positionTime) }
            return .success
        }
    }

    func update(track: Track, elapsed: Double, duration: Double, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let image = ArtworkCache.image(for: track.albumKey) {
            info[MPMediaItemPropertyArtwork] = Self.artwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// nonisolated: MediaPlayer calls the request handler off the main thread.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
```

- [ ] **Step 3: Kompilieren**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/SmokeTests`
Expected: `CI OK` (Build inkl. neuer Dateien grün).

- [ ] **Step 4: Commit**

```powershell
git add AdamMusic/Services/AudioEngine.swift AdamMusic/Services/NowPlayingBridge.swift
git commit -m "feat: Audio-Session, AVPlayer und Sperrbildschirm-Steuerung`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 13: LibraryController

**Files:**
- Create: `AdamMusic/Controllers/LibraryController.swift`
- Test: `AdamMusicTests/LibraryControllerTests.swift`

**Interfaces:**
- Consumes: alles aus Tasks 3–11
- Produces: `@MainActor @Observable final class LibraryController` mit
  - Zustand (lesbar): `files: [Track]`, `index: LibraryIndex`, `playlists: [ResolvedPlaylist]`, `userData: UserData`, `isScanning: Bool`, `unplayable: Set<SongID>`, `spotiflacRoot: URL?`, `folderAccessLost: Bool`, `needsFolder: Bool`, `favorites: [Track]`; schreibbar: `message: String?`
  - `init(store: Store, localRoot: URL)`, `static func uiTestInstance() -> LibraryController`
  - `func track(for: SongID) -> Track?`, `func url(for: Track) -> URL?` (nil, wenn Datei fehlt)
  - `func rescan() async`, `func setFolder(_: URL) async`, `func importBackup(from: URL) async`
  - `func isFavorite(_:) -> Bool`, `func toggleFavorite(_:)`
  - `@discardableResult func createPlaylist(name: String) -> UUID`, `renamePlaylist(_:to:)`, `deletePlaylist(_:)`, `add(_: SongID, to: UUID)`, `removeItem(at: Int, from: UUID)`, `moveItem(from: Int, to: Int, in: UUID)` (onMove-Semantik), `hideFolder(_:)`, `markUnplayable(_:)`

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/LibraryControllerTests.swift`:
```swift
import XCTest
@testable import AdamMusic

@MainActor
final class LibraryControllerTests: XCTestCase {
    private var base: URL!

    override func setUp() async throws {
        base = try makeTempDir("library-controller")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("Local"), withIntermediateDirectories: true)
    }

    private func makeController() -> LibraryController {
        LibraryController(store: Store(directory: base.appendingPathComponent("Store")),
                          localRoot: base.appendingPathComponent("Local"))
    }

    private func makeSpotiflac() throws -> URL {
        let root = base.appendingPathComponent("SpotiFLAC", isDirectory: true)
        let chill = root.appendingPathComponent("Chill", isDirectory: true)
        try FileManager.default.createDirectory(at: chill, withIntermediateDirectories: true)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song A - Artist.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: chill.appendingPathComponent("Song B - Artist.wav"), seconds: 1)
        try AudioFixture.writeSilence(to: root.appendingPathComponent("Song C - Artist.wav"), seconds: 1)
        return root
    }

    func testFolderPlaylistsAppearAfterChoosingFolder() async throws {
        let library = makeController()
        XCTAssertTrue(library.needsFolder)
        await library.setFolder(try makeSpotiflac())
        XCTAssertFalse(library.needsFolder)
        XCTAssertEqual(library.index.tracks.count, 3)
        XCTAssertEqual(library.playlists.map(\.name), ["Chill"])
        XCTAssertEqual(library.playlists[0].items.map(\.title), ["Song A", "Song B"])
        XCTAssertNotNil(library.url(for: library.index.tracks[0]))
    }

    func testCachedSongsStayVisibleWhenFolderIsGone() async throws {
        let first = makeController()
        await first.setFolder(try makeSpotiflac())
        try FileManager.default.removeItem(at: base.appendingPathComponent("SpotiFLAC"))
        let library = makeController()
        XCTAssertTrue(library.folderAccessLost)
        await library.rescan()
        XCTAssertEqual(library.index.tracks.count, 3)
        XCTAssertNil(library.url(for: library.index.tracks[0]))
    }

    func testFavoritesAndOwnPlaylistsPersist() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        let first = library.index.tracks[0].id
        let second = library.index.tracks[1].id
        library.toggleFavorite(first)
        let playlist = library.createPlaylist(name: "Mix")
        library.add(first, to: playlist)
        library.add(second, to: playlist)
        library.moveItem(from: 1, to: 0, in: playlist)
        library.renamePlaylist(playlist, to: "Mix 2")

        let reopened = makeController()
        XCTAssertTrue(reopened.isFavorite(first))
        XCTAssertEqual(reopened.favorites.map(\.id), [first])
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.name, "Mix 2")
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.songs, [second, first])
        reopened.removeItem(at: 0, from: playlist)
        XCTAssertEqual(reopened.userData.ownPlaylists.first?.songs, [first])
        reopened.deletePlaylist(playlist)
        XCTAssertTrue(reopened.userData.ownPlaylists.isEmpty)
        reopened.toggleFavorite(first)
        XCTAssertFalse(reopened.isFavorite(first))
    }

    func testBackupImportReplacesPreviousImport() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        await library.importBackup(from: try backupZip([("Chill", ["Song B", "Song A"]), ("Road", ["Song C"])], in: base))
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Chill", "Road"])
        let chill = try XCTUnwrap(library.playlists.first { $0.name == "Chill" })
        XCTAssertEqual(chill.source, .backup)
        XCTAssertEqual(chill.items.map(\.title), ["Song B", "Song A"])

        await library.importBackup(from: try backupZip([("Gym", ["Song C"])], in: base))
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Gym"])
        XCTAssertEqual(Set(library.playlists.map(\.name)), ["Gym", "Chill"])
    }

    func testBrokenBackupLeavesDataUntouched() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        await library.importBackup(from: try backupZip([("Road", ["Song C"])], in: base))
        library.message = nil
        let bad = base.appendingPathComponent("bad.zip")
        try Data("nope".utf8).write(to: bad)
        await library.importBackup(from: bad)
        XCTAssertNotNil(library.message)
        XCTAssertEqual(library.userData.importedPlaylists.map(\.name), ["Road"])
    }

    func testHideFolderRemovesFolderPlaylist() async throws {
        let library = makeController()
        await library.setFolder(try makeSpotiflac())
        library.hideFolder("Chill")
        XCTAssertTrue(library.playlists.isEmpty)
        XCTAssertEqual(makeController().userData.hiddenFolders, ["Chill"])
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/LibraryControllerTests`
Expected: FAIL – „cannot find 'LibraryController' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Controllers/LibraryController.swift`:
```swift
import Foundation
import Observation

/// Owns the files, the index, playlists and user data. All UI reads go through here.
@MainActor
@Observable
final class LibraryController {
    private(set) var files: [Track] = []
    private(set) var index = LibraryIndex(files: [])
    private(set) var playlists: [ResolvedPlaylist] = []
    private(set) var userData = UserData()
    private(set) var isScanning = false
    private(set) var unplayable: Set<SongID> = []
    private(set) var spotiflacRoot: URL?
    private(set) var folderAccessLost = false
    var message: String?

    @ObservationIgnored let store: Store
    @ObservationIgnored let localRoot: URL

    init(store: Store, localRoot: URL) {
        self.store = store
        self.localRoot = localRoot
        let loaded = store.loadUserData()
        userData = loaded.data
        if loaded.recovered {
            message = "Gespeicherte Daten waren beschädigt und wurden gesichert. Die App startet mit leerem Stand."
        }
        files = store.loadIndex().files
        if let bookmark = userData.folderBookmark {
            if let resolved = FolderAccess.resolve(bookmark: bookmark) {
                spotiflacRoot = resolved.url
                if let fresh = resolved.refreshed {
                    userData.folderBookmark = fresh
                    persist()
                }
            } else {
                folderAccessLost = true
            }
        }
        rebuild()
    }

    var needsFolder: Bool { userData.folderBookmark == nil }

    var favorites: [Track] {
        userData.favorites.sorted { $0.value > $1.value }.compactMap { index.byID[$0.key] }
    }

    func track(for id: SongID) -> Track? { index.byID[id] }

    func url(for track: Track) -> URL? {
        let base = track.root == .local ? localRoot : spotiflacRoot
        guard let url = base?.appendingPathComponent(track.relativePath),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func rescan() async {
        guard !isScanning else { return }
        isScanning = true
        var roots = [ScanRoot(url: localRoot, kind: .local)]
        if let spotiflacRoot { roots.append(ScanRoot(url: spotiflacRoot, kind: .spotiflac)) }
        let scanRoots = roots
        let cache = files
        let scanned = await Task.detached(priority: .userInitiated) {
            await FolderAccess.scan(roots: scanRoots, cache: cache)
        }.value
        // Folder unreachable: keep showing what we knew instead of an empty library.
        let kept = spotiflacRoot == nil ? cache.filter { $0.root == .spotiflac } : []
        files = scanned + kept
        try? store.save(IndexCache(files: files))
        rebuild()
        isScanning = false
    }

    func setFolder(_ url: URL) async {
        _ = url.startAccessingSecurityScopedResource()
        do {
            userData.folderBookmark = try FolderAccess.makeBookmark(for: url)
        } catch {
            message = "Der Ordner konnte nicht gespeichert werden."
            return
        }
        if spotiflacRoot != url { files.removeAll { $0.root == .spotiflac } }
        spotiflacRoot = url
        folderAccessLost = false
        persist()
        await rescan()
    }

    func importBackup(from url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let lists = try await Task.detached(priority: .userInitiated) {
                try SpotiflacBackupReader.read(zipAt: url)
            }.value
            userData.importedPlaylists = lists
            changed()
            let missing = playlists.filter { $0.source == .backup }.reduce(0) { $0 + $1.items.filter(\.isMissing).count }
            message = "\(lists.count) Playlists importiert" + (missing > 0 ? ", \(missing) Songs nicht gefunden." : ".")
        } catch BackupError.noPlaylistsFound {
            message = "In dieser Datei wurden keine SpotiFLAC-Playlists gefunden."
        } catch BackupError.tooLarge {
            message = "Die Datei ist zu groß (höchstens 200 MB)."
        } catch {
            message = "Die Datei konnte nicht gelesen werden. Ist es ein SpotiFLAC-Backup (.zip)?"
        }
    }

    func isFavorite(_ id: SongID) -> Bool { userData.favorites[id] != nil }

    func toggleFavorite(_ id: SongID) {
        userData.favorites[id] = isFavorite(id) ? nil : Date()
        persist()
    }

    @discardableResult
    func createPlaylist(name: String) -> UUID {
        let playlist = OwnPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        userData.ownPlaylists.append(playlist)
        changed()
        return playlist.id
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editPlaylist(id) { $0.name = trimmed }
    }

    func deletePlaylist(_ id: UUID) {
        userData.ownPlaylists.removeAll { $0.id == id }
        changed()
    }

    func add(_ song: SongID, to id: UUID) { editPlaylist(id) { $0.songs.append(song) } }

    func removeItem(at offset: Int, from id: UUID) {
        editPlaylist(id) { if $0.songs.indices.contains(offset) { $0.songs.remove(at: offset) } }
    }

    /// SwiftUI `onMove` semantics.
    func moveItem(from source: Int, to destination: Int, in id: UUID) {
        editPlaylist(id) { playlist in
            guard playlist.songs.indices.contains(source), (0...playlist.songs.count).contains(destination) else { return }
            let song = playlist.songs.remove(at: source)
            playlist.songs.insert(song, at: destination > source ? destination - 1 : destination)
        }
    }

    func hideFolder(_ name: String) {
        userData.hiddenFolders.insert(name)
        changed()
    }

    func markUnplayable(_ id: SongID) { unplayable.insert(id) }

    private func editPlaylist(_ id: UUID, _ change: (inout OwnPlaylist) -> Void) {
        guard let i = userData.ownPlaylists.firstIndex(where: { $0.id == id }) else { return }
        change(&userData.ownPlaylists[i])
        changed()
    }

    private func changed() {
        persist()
        rebuild()
    }

    private func persist() {
        do { try store.save(userData) } catch { message = "Speichern fehlgeschlagen: \(error.localizedDescription)" }
    }

    private func rebuild() {
        index = LibraryIndex(files: files)
        playlists = PlaylistResolver.resolve(
            own: userData.ownPlaylists, imported: userData.importedPlaylists,
            folders: LibraryIndex.folderPlaylists(files: files, hidden: userData.hiddenFolders), index: index)
    }
}

extension LibraryController {
    /// `-uitest-library`: five silent 2-minute songs in a throw-away folder, no real data touched.
    static func uiTestInstance() -> LibraryController {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("uitest-\(UUID().uuidString)", isDirectory: true)
        let music = base.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        for i in 1...5 {
            try? AudioFixture.writeSilence(to: music.appendingPathComponent("Test Song \(i) - Test Artist.wav"), seconds: 120)
        }
        return LibraryController(store: Store(directory: base.appendingPathComponent("Store", isDirectory: true)), localRoot: music)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/LibraryControllerTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Controllers/LibraryController.swift AdamMusicTests/LibraryControllerTests.swift
git commit -m "feat: LibraryController (Scan, Backup-Import, Favoriten, Playlists)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 14: PlayerController

**Files:**
- Create: `AdamMusic/Controllers/PlayerController.swift`
- Test: `AdamMusicTests/PlayerControllerTests.swift`

**Interfaces:**
- Consumes: `PlaybackQueue`, `RepeatMode`, `BackResult` (Task 4), `SleepTimer` (Task 5), `AudioEngine`, `NowPlayingBridge` (Task 12), `LibraryController` (Task 13)
- Produces: `@MainActor @Observable final class PlayerController` mit
  - lesbar: `queue: PlaybackQueue`, `isPlaying`, `elapsed`, `duration`, `sleepTimer`, `contextName`, `enqueueCount: Int`, `currentTrack: Track?`; schreibbar: `toast: String?`, `now: () -> Date` (für Tests)
  - `init(library:)`, `play(ids:startAt:contextName:)`, `enqueue(_:)`, `togglePlayPause()`, `resume()`, `pause()`, `next()`, `previous()`, `seek(to:)`, `setShuffle(_:)`, `cycleRepeat()`, `moveUpNext(from:to:)`, `removeUpNext(at:)`, `removeUpcoming(at:)`, `startSleepTimer(minutes:)`, `cancelSleepTimer()`, `tick(_:)`

- [ ] **Step 1: Failing tests schreiben**

`AdamMusicTests/PlayerControllerTests.swift`:
```swift
import XCTest
@testable import AdamMusic

@MainActor
final class PlayerControllerTests: XCTestCase {
    private var library: LibraryController!
    private var player: PlayerController!
    private var ids: [SongID] = []

    override func setUp() async throws {
        let base = try makeTempDir("player-controller")
        let local = base.appendingPathComponent("Local", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        for i in 1...4 {
            try AudioFixture.writeSilence(to: local.appendingPathComponent("S\(i) - Artist.wav"), seconds: 30)
        }
        library = LibraryController(store: Store(directory: base.appendingPathComponent("Store")), localRoot: local)
        await library.rescan()
        player = PlayerController(library: library)
        ids = library.index.tracks.map(\.id)
        XCTAssertEqual(ids.count, 4)
    }

    override func tearDown() async throws {
        player?.pause()
    }

    func testSwipeQueueOrderAndToasts() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.enqueue(ids[3])
        XCTAssertEqual(player.toast, "Als Nächstes · Priorität 1")
        player.enqueue(ids[2])
        XCTAssertEqual(player.toast, "Als Nächstes · Priorität 2")
        XCTAssertEqual(player.enqueueCount, 2)
        XCTAssertEqual(player.queue.upNext, [ids[3], ids[2]])
        player.next()
        XCTAssertEqual(player.queue.current, ids[3])
        player.next()
        XCTAssertEqual(player.queue.current, ids[2])
        player.next()
        XCTAssertEqual(player.queue.current, ids[1])
    }

    func testEnqueueWhileIdleLoadsSongPaused() {
        player.enqueue(ids[1])
        XCTAssertEqual(player.queue.current, ids[1])
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(player.queue.upNext.isEmpty)
        XCTAssertEqual(player.toast, "Bereit zum Abspielen")
        XCTAssertEqual(player.currentTrack?.title, "S2")
    }

    func testSleepTimerExpiryPausesPlayback() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        player.now = { t0 }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.startSleepTimer(minutes: 15)
        XCTAssertTrue(player.sleepTimer.isActive)
        player.tick(1)
        XCTAssertTrue(player.isPlaying)
        player.now = { t0.addingTimeInterval(15 * 60) }
        player.tick(2)
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(player.sleepTimer.isActive)
        XCTAssertEqual(player.toast, "Sleep-Timer abgelaufen")
    }

    func testInvalidSleepDurationIsIgnored() {
        player.startSleepTimer(minutes: 20)
        XCTAssertFalse(player.sleepTimer.isActive)
    }

    func testMissingFileIsSkipped() throws {
        try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: library.index.tracks[1])))
        player.play(ids: ids, startAt: 1, contextName: "Songs")
        XCTAssertEqual(player.queue.current, ids[2])
        XCTAssertTrue(player.isPlaying)
    }

    func testAllFilesMissingStopsCleanly() throws {
        for track in library.index.tracks {
            try FileManager.default.removeItem(at: try XCTUnwrap(library.url(for: track)))
        }
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        XCTAssertNil(player.queue.current)
        XCTAssertFalse(player.isPlaying)
    }

    func testPreviousWithinThreeSecondsGoesBack() {
        player.play(ids: ids, startAt: 0, contextName: "Songs")
        player.next()
        player.tick(1)
        player.previous()
        XCTAssertEqual(player.queue.current, ids[0])
    }

    func testRepeatCycles() {
        XCTAssertEqual(player.queue.repeatMode, .off)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .all)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .one)
        player.cycleRepeat()
        XCTAssertEqual(player.queue.repeatMode, .off)
    }
}
```

- [ ] **Step 2: Run to verify it fails** (darf entfallen)

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlayerControllerTests`
Expected: FAIL – „cannot find 'PlayerController' in scope“.

- [ ] **Step 3: Implementieren**

`AdamMusic/Controllers/PlayerController.swift`:
```swift
import Foundation
import Observation

/// Glue between queue, audio engine, lock screen and sleep timer. Views only talk to this.
@MainActor
@Observable
final class PlayerController {
    private(set) var queue = PlaybackQueue()
    private(set) var isPlaying = false
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var sleepTimer = SleepTimer()
    private(set) var contextName = ""
    /// Bumped on every enqueue; drives the haptic feedback.
    private(set) var enqueueCount = 0
    var toast: String?

    @ObservationIgnored var now: () -> Date = Date.init
    @ObservationIgnored private let library: LibraryController
    @ObservationIgnored private let engine = AudioEngine()
    @ObservationIgnored private var nowPlaying: NowPlayingBridge?

    init(library: LibraryController) {
        self.library = library
        engine.onEnded = { [weak self] in self?.handleEnded() }
        engine.onFailed = { [weak self] in self?.skipUnplayable() }
        engine.onTick = { [weak self] seconds in self?.tick(seconds) }
        engine.onExternalPause = { [weak self] in self?.setPlaying(false) }
        engine.onExternalResume = { [weak self] in self?.setPlaying(true) }
        nowPlaying = NowPlayingBridge(handlers: .init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.togglePlayPause() },
            next: { [weak self] in self?.next() },
            previous: { [weak self] in self?.previous() },
            seek: { [weak self] seconds in self?.seek(to: seconds) }))
    }

    var currentTrack: Track? { queue.current.flatMap { library.track(for: $0) } }

    func play(ids: [SongID], startAt index: Int, contextName name: String) {
        queue.play(context: ids, startAt: index)
        contextName = name
        loadCurrent(autoplay: true)
    }

    /// Swipe right. Nothing loaded yet → the song is loaded (paused) so it does not vanish into an invisible queue.
    func enqueue(_ id: SongID) {
        let priority = queue.enqueue(id)
        enqueueCount += 1
        if queue.current == nil {
            queue.advance(auto: false)
            loadCurrent(autoplay: false)
            toast = "Bereit zum Abspielen"
        } else {
            toast = "Als Nächstes · Priorität \(priority)"
        }
    }

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard queue.current != nil else { return }
        engine.play()
        setPlaying(true)
    }

    func pause() {
        engine.pause()
        setPlaying(false)
    }

    func next() {
        queue.advance(auto: false)
        loadCurrent(autoplay: true)
    }

    func previous() {
        switch queue.back(elapsed: elapsed) {
        case .restart: seek(to: 0)
        case .previous: loadCurrent(autoplay: true)
        }
    }

    func seek(to seconds: Double) {
        engine.seek(to: seconds)
        elapsed = seconds
        refreshNowPlaying()
    }

    func setShuffle(_ on: Bool) { queue.setShuffle(on) }

    func cycleRepeat() {
        let modes = RepeatMode.allCases
        let i = modes.firstIndex(of: queue.repeatMode) ?? 0
        queue.repeatMode = modes[(i + 1) % modes.count]
    }

    func moveUpNext(from source: Int, to destination: Int) { queue.moveUpNext(from: source, to: destination) }
    func removeUpNext(at index: Int) { queue.removeUpNext(at: index) }
    func removeUpcoming(at offset: Int) { queue.removeUpcoming(at: offset) }

    func startSleepTimer(minutes: Int) {
        if sleepTimer.start(minutes: minutes, now: now()) { toast = "Sleep-Timer: \(minutes) Minuten" }
    }

    func cancelSleepTimer() { sleepTimer.cancel() }

    /// Called every 0.5 s while playing: progress, preloading of the next song, sleep timer.
    func tick(_ seconds: Double) {
        elapsed = seconds
        if duration > 0, duration - seconds < 10 {
            engine.prepareNext(url: queue.peekNext().flatMap { url(for: $0) })
        }
        if sleepTimer.isExpired(at: now()) {
            sleepTimer.cancel()
            pause()
            toast = "Sleep-Timer abgelaufen"
        }
    }

    private func loadCurrent(autoplay: Bool) {
        var attempts = 0
        while let id = queue.current, attempts < 1000 {
            if !library.unplayable.contains(id), let url = url(for: id) {
                engine.load(url: url, autoplay: autoplay)
                elapsed = 0
                duration = library.track(for: id)?.duration ?? 0
                setPlaying(autoplay)
                return
            }
            attempts += 1
            queue.advance(auto: false)
        }
        engine.stop()
        elapsed = 0
        duration = 0
        isPlaying = false
        nowPlaying?.clear()
    }

    private func handleEnded() {
        queue.advance(auto: true)
        loadCurrent(autoplay: true)
    }

    private func skipUnplayable() {
        if let id = queue.current { library.markUnplayable(id) }
        queue.advance(auto: false)
        loadCurrent(autoplay: isPlaying)
    }

    private func url(for id: SongID) -> URL? {
        library.track(for: id).flatMap { library.url(for: $0) }
    }

    private func setPlaying(_ playing: Bool) {
        isPlaying = playing
        refreshNowPlaying()
    }

    private func refreshNowPlaying() {
        guard let track = currentTrack else { nowPlaying?.clear(); return }
        nowPlaying?.update(track: track, elapsed: elapsed, duration: duration, isPlaying: isPlaying)
    }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/PlayerControllerTests`
Expected: `CI OK`.

- [ ] **Step 5: Commit**

```powershell
git add AdamMusic/Controllers/PlayerController.swift AdamMusicTests/PlayerControllerTests.swift
git commit -m "feat: PlayerController (Swipe-Queue, Sleep-Timer, Überspringen fehlender Dateien)`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 15: Oberfläche – Bibliothek, Listen, Mini-Player

**Files:**
- Create: `AdamMusic/UI/RootView.swift`, `AdamMusic/UI/Components.swift`, `AdamMusic/UI/LibraryViews.swift`, `AdamMusic/UI/PlaylistViews.swift`, `AdamMusic/UI/MiniPlayer.swift`
- Modify: `AdamMusic/App/AdamMusicApp.swift` (ersetzen), `AdamMusicUITests/LaunchUITests.swift`
- Placeholder: `AdamMusic/UI/PlayerView.swift` (nur damit `RootView` kompiliert; Task 16 ersetzt ihn)

**Interfaces:**
- Consumes: `LibraryController`, `PlayerController` als `@Environment`-Objekte
- Produces: `RootView`; Komponenten `ArtworkView(albumKey:cornerRadius:)`, `SongRow(track:)`, `View.songActions(_ track:)`, `SongList(tracks:contextName:)`, `PlayShuffleButtons(ids:contextName:)`; Accessibility-IDs `song.<Titel>`, `miniPlayer`, `toast`.

- [ ] **Step 1: App-Einstieg ersetzen**

`AdamMusic/App/AdamMusicApp.swift`:
```swift
import SwiftUI

@main
struct AdamMusicApp: App {
    @State private var library: LibraryController
    @State private var player: PlayerController

    init() {
        let library = ProcessInfo.processInfo.arguments.contains("-uitest-library")
            ? LibraryController.uiTestInstance()
            : LibraryController(store: .appDefault(),
                                localRoot: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
        _library = State(initialValue: library)
        _player = State(initialValue: PlayerController(library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(player)
        }
    }
}
```

- [ ] **Step 2: Komponenten**

`AdamMusic/UI/Components.swift`:
```swift
import SwiftUI

struct ArtworkView: View {
    let albumKey: String?
    var cornerRadius: CGFloat = 6

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let albumKey, let image = ArtworkCache.image(for: albumKey) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(colors: [Color(.systemGray4), Color(.systemGray5)], startPoint: .top, endPoint: .bottom)
                        Image(systemName: "music.note").font(.title2).foregroundStyle(.secondary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SongRow: View {
    let track: Track
    @Environment(LibraryController.self) private var library

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(albumKey: track.albumKey).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body).lineLimit(1)
                Text(track.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if library.isFavorite(track.id) {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(.tint).accessibilityLabel("Favorit")
            }
            if library.unplayable.contains(track.id) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary).accessibilityLabel("Nicht abspielbar")
            }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// Swipe right = „Als Nächstes“ (full swipe allowed), long press = context menu. Used on every song row.
struct SongActions: ViewModifier {
    let track: Track
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { player.enqueue(track.id) } label: {
                    Label("Als Nächstes", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                .tint(.accentColor)
            }
            .contextMenu {
                Button { player.enqueue(track.id) } label: {
                    Label("Als Nächstes", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Menu {
                    ForEach(library.userData.ownPlaylists) { playlist in
                        Button(playlist.name) { library.add(track.id, to: playlist.id) }
                    }
                    Button { library.add(track.id, to: library.createPlaylist(name: "Neue Playlist")) } label: {
                        Label("Neue Playlist", systemImage: "plus")
                    }
                } label: {
                    Label("Zur Playlist hinzufügen", systemImage: "text.badge.plus")
                }
                Button { library.toggleFavorite(track.id) } label: {
                    library.isFavorite(track.id)
                        ? Label("Aus Favoriten entfernen", systemImage: "heart.slash")
                        : Label("Zu Favoriten", systemImage: "heart")
                }
            }
    }
}

extension View {
    func songActions(_ track: Track) -> some View { modifier(SongActions(track: track)) }
}

struct SongList: View {
    let tracks: [Track]
    let contextName: String
    @Environment(PlayerController.self) private var player

    var body: some View {
        List {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                Button { player.play(ids: tracks.map(\.id), startAt: i, contextName: contextName) } label: {
                    SongRow(track: track)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("song.\(track.title)")
                .songActions(track)
            }
        }
        .listStyle(.plain)
    }
}

struct PlayShuffleButtons: View {
    let ids: [SongID]
    let contextName: String
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            Button { start(shuffled: false) } label: {
                Label("Wiedergeben", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            Button { start(shuffled: true) } label: {
                Label("Zufällig", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(ids.isEmpty)
    }

    private func start(shuffled: Bool) {
        guard !ids.isEmpty else { return }
        player.setShuffle(shuffled)
        player.play(ids: ids, startAt: shuffled ? Int.random(in: ids.indices) : 0, contextName: contextName)
    }
}
```

- [ ] **Step 3: Mini-Player**

`AdamMusic/UI/MiniPlayer.swift`:
```swift
import SwiftUI

struct MiniPlayer: View {
    let open: () -> Void
    @Environment(PlayerController.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(albumKey: player.currentTrack?.albumKey).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.currentTrack?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(player.currentTrack?.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Nächster Titel")
        }
        .foregroundStyle(.primary)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
        .accessibilityAddTraits(.isButton)
    }
}
```

- [ ] **Step 4: Bibliothek, Alben, Künstler, Favoriten, Suche**

`AdamMusic/UI/LibraryViews.swift`:
```swift
import SwiftUI
import UniformTypeIdentifiers

struct LibraryHomeView: View {
    private enum ImportMode { case folder, backup }

    @Environment(LibraryController.self) private var library
    @State private var showImporter = false
    @State private var importMode = ImportMode.folder

    var body: some View {
        Group {
            if library.needsFolder && library.index.tracks.isEmpty {
                ContentUnavailableView {
                    Label("Keine Musik", systemImage: "music.note.house")
                } description: {
                    Text("Wähle deinen SpotiFLAC-Ordner in der Dateien-App aus (Auf meinem iPhone → SpotiFLAC).")
                } actions: {
                    Button("SpotiFLAC-Ordner auswählen") { pick(.folder) }.buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    if library.folderAccessLost {
                        Section {
                            Button { pick(.folder) } label: {
                                Label("Kein Zugriff auf den SpotiFLAC-Ordner – Ordner neu auswählen",
                                      systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                    }
                    Section {
                        NavigationLink { PlaylistsView() } label: { Label("Playlists", systemImage: "music.note.list") }
                        NavigationLink { ArtistsView() } label: { Label("Künstler", systemImage: "music.mic") }
                        NavigationLink { AlbumsView() } label: { Label("Alben", systemImage: "square.stack") }
                        NavigationLink {
                            SongList(tracks: library.index.tracks, contextName: "Songs").navigationTitle("Songs")
                        } label: { Label("Songs", systemImage: "music.note") }
                    }
                    .font(.title3)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Bibliothek")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { pick(.folder) } label: { Label("SpotiFLAC-Ordner wählen", systemImage: "folder") }
                    Button { pick(.backup) } label: { Label("SpotiFLAC-Backup importieren", systemImage: "square.and.arrow.down") }
                    Button { Task { await library.rescan() } } label: { Label("Neu einlesen", systemImage: "arrow.clockwise") }
                } label: {
                    if library.isScanning { ProgressView() } else { Image(systemName: "ellipsis.circle") }
                }
                .accessibilityLabel("Mehr")
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: importMode == .backup ? [.zip] : [.folder]) { result in
            guard case .success(let url) = result else { return }
            let mode = importMode
            Task {
                switch mode {
                case .folder: await library.setFolder(url)
                case .backup: await library.importBackup(from: url)
                }
            }
        }
    }

    private func pick(_ mode: ImportMode) {
        importMode = mode
        showImporter = true
    }
}

struct AlbumsView: View {
    @Environment(LibraryController.self) private var library
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(library.index.albums) { album in
                    NavigationLink { AlbumDetailView(album: album) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ArtworkView(albumKey: album.id, cornerRadius: 8)
                            Text(album.title).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                            Text(album.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("Alben")
    }
}

struct AlbumDetailView: View {
    let album: Album
    @Environment(PlayerController.self) private var player

    var body: some View {
        List {
            VStack(spacing: 8) {
                ArtworkView(albumKey: album.id, cornerRadius: 10)
                    .frame(width: 240, height: 240)
                    .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                Text(album.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text(album.artist).font(.title3).foregroundStyle(.tint)
                PlayShuffleButtons(ids: album.tracks.map(\.id), contextName: album.title).padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, track in
                Button { player.play(ids: album.tracks.map(\.id), startAt: i, contextName: album.title) } label: {
                    HStack(spacing: 16) {
                        Text(track.trackNumber.map { "\($0)" } ?? "–").foregroundStyle(.secondary).frame(width: 24)
                        Text(track.title).lineLimit(1)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .songActions(track)
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ArtistsView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        List(library.index.artists) { artist in
            NavigationLink(artist.name) {
                SongList(tracks: artist.tracks, contextName: artist.name).navigationTitle(artist.name)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Künstler")
    }
}

struct FavoritesView: View {
    @Environment(LibraryController.self) private var library

    var body: some View {
        SongList(tracks: library.favorites, contextName: "Favoriten")
            .overlay {
                if library.favorites.isEmpty {
                    ContentUnavailableView("Noch keine Favoriten", systemImage: "heart",
                                           description: Text("Tippe im Player auf das Herz."))
                }
            }
            .navigationTitle("Favoriten")
    }
}

struct SearchView: View {
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @State private var query = ""

    var body: some View {
        let q = Normalizer.norm(query)
        let songs = library.index.search(query)
        let albums = q.isEmpty ? [] : library.index.albums.filter { Normalizer.norm($0.title + " " + $0.artist).contains(q) }
        let artists = q.isEmpty ? [] : library.index.artists.filter { $0.id.contains(q) }
        let playlists = q.isEmpty ? [] : library.playlists.filter { Normalizer.norm($0.name).contains(q) }
        List {
            if !artists.isEmpty {
                Section("Künstler") {
                    ForEach(artists) { artist in
                        NavigationLink(artist.name) {
                            SongList(tracks: artist.tracks, contextName: artist.name).navigationTitle(artist.name)
                        }
                    }
                }
            }
            if !albums.isEmpty {
                Section("Alben") {
                    ForEach(albums) { album in
                        NavigationLink { AlbumDetailView(album: album) } label: {
                            Label { Text(album.title) } icon: { ArtworkView(albumKey: album.id).frame(width: 32, height: 32) }
                        }
                    }
                }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        NavigationLink(playlist.name) { PlaylistDetailView(playlistID: playlist.id) }
                    }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, track in
                        Button { player.play(ids: songs.map(\.id), startAt: i, contextName: "Suche") } label: {
                            SongRow(track: track)
                        }
                        .buttonStyle(.plain)
                        .songActions(track)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Songs, Alben, Künstler")
        .overlay {
            if !q.isEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }
}
```

- [ ] **Step 5: Playlists**

`AdamMusic/UI/PlaylistViews.swift`:
```swift
import SwiftUI

struct PlaylistsView: View {
    @Environment(LibraryController.self) private var library
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        List(library.playlists) { playlist in
            NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playlist.name)
                        Text("\(playlist.items.count) Songs").font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: icon(for: playlist.source))
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .toolbar {
            Button { newName = ""; showNew = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Neue Playlist")
        }
        .alert("Neue Playlist", isPresented: $showNew) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Erstellen") {
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty { library.createPlaylist(name: newName) }
            }
        }
        .overlay {
            if library.playlists.isEmpty {
                ContentUnavailableView("Keine Playlists", systemImage: "music.note.list",
                                       description: Text("Importiere dein SpotiFLAC-Backup oder erstelle eine eigene Playlist."))
            }
        }
    }

    private func icon(for source: ResolvedPlaylist.Source) -> String {
        switch source {
        case .own: "music.note.list"
        case .backup: "arrow.down.doc"
        case .folder: "folder"
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: String
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""

    private var playlist: ResolvedPlaylist? { library.playlists.first { $0.id == playlistID } }

    var body: some View {
        if let playlist {
            content(playlist)
        } else {
            ContentUnavailableView("Playlist nicht gefunden", systemImage: "music.note.list")
        }
    }

    private func ownID(_ playlist: ResolvedPlaylist) -> UUID? {
        if case .own(let id) = playlist.source { return id }
        return nil
    }

    @ViewBuilder
    private func content(_ playlist: ResolvedPlaylist) -> some View {
        List {
            PlayShuffleButtons(ids: playlist.playableIDs, contextName: playlist.name)
                .listRowSeparator(.hidden)
            ForEach(Array(playlist.items.enumerated()), id: \.offset) { i, item in
                row(playlist, item, i)
            }
            .onMove(perform: ownID(playlist).map { id -> (IndexSet, Int) -> Void in
                { source, destination in
                    if let from = source.first { library.moveItem(from: from, to: destination, in: id) }
                }
            })
        }
        .listStyle(.plain)
        .navigationTitle(playlist.name)
        .toolbar {
            Menu {
                switch playlist.source {
                case .own(let id):
                    Button { newName = playlist.name; renaming = true } label: { Label("Umbenennen", systemImage: "pencil") }
                    Button(role: .destructive) { library.deletePlaylist(id); dismiss() } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                case .folder:
                    Button { library.hideFolder(playlist.name); dismiss() } label: {
                        Label("Ordner ausblenden", systemImage: "eye.slash")
                    }
                case .backup:
                    Text("Aus dem SpotiFLAC-Backup. Änderungen bitte in SpotiFLAC machen und neu importieren.")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Playlist-Optionen")
        }
        .alert("Umbenennen", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern") { if let id = ownID(playlist) { library.renamePlaylist(id, to: newName) } }
        }
    }

    @ViewBuilder
    private func row(_ playlist: ResolvedPlaylist, _ item: PlaylistItem, _ i: Int) -> some View {
        if let id = item.songID, let track = library.track(for: id) {
            let start = playlist.items[..<i].filter { !$0.isMissing }.count
            Button { player.play(ids: playlist.playableIDs, startAt: start, contextName: playlist.name) } label: {
                SongRow(track: track)
            }
            .buttonStyle(.plain)
            .songActions(track)
            .swipeActions(edge: .trailing) {
                if let own = ownID(playlist) {
                    Button(role: .destructive) { library.removeItem(at: i, from: own) } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle").frame(width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1)
                    Text(item.artist).font(.subheadline).lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 56)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.title), fehlt")
            .swipeActions(edge: .trailing) {
                if let own = ownID(playlist) {
                    Button(role: .destructive) { library.removeItem(at: i, from: own) } label: {
                        Label("Entfernen", systemImage: "trash")
                    }
                }
            }
        }
    }
}
```

- [ ] **Step 6: RootView und Player-Platzhalter**

`AdamMusic/UI/RootView.swift`:
```swift
import SwiftUI

struct RootView: View {
    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPlayer = false

    var body: some View {
        TabView {
            tab { LibraryHomeView() }
                .tabItem { Label("Bibliothek", systemImage: "music.note.house.fill") }
            tab { FavoritesView() }
                .tabItem { Label("Favoriten", systemImage: "heart.fill") }
            tab { SearchView() }
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
        }
        .overlay(alignment: .top) { toast }
        .animation(.spring, value: player.toast)
        .sensoryFeedback(.success, trigger: player.enqueueCount)
        .fullScreenCover(isPresented: $showPlayer) { PlayerView() }
        .alert("Hinweis", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.message ?? "")
        }
        .task { await library.rescan() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.rescan() } }
        }
    }

    private func tab<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom) {
                if player.queue.current != nil {
                    MiniPlayer { showPlayer = true }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
            }
    }

    @ViewBuilder
    private var toast: some View {
        if let text = player.toast {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityIdentifier("toast")
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(1.6))
                    if player.toast == text { player.toast = nil }
                }
        }
    }
}
```

`AdamMusic/UI/PlayerView.swift` (Platzhalter, Task 16 ersetzt ihn vollständig):
```swift
import SwiftUI

struct PlayerView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button("Schließen") { dismiss() }
    }
}
```

- [ ] **Step 7: Launch-Test anpassen**

`AdamMusicUITests/LaunchUITests.swift`:
```swift
import XCTest

final class LaunchUITests: XCTestCase {
    func testAppLaunchesIntoLibraryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Bibliothek"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 15))
    }
}
```

- [ ] **Step 8: Build + alle Tests + UI-Test**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only ""`
Expected: `CI OK` (leerer Filter = alle Unit-Tests 1×, UI-Tests, IPA). Bei Compile-Fehlern in SwiftUI: genau die gemeldete Zeile korrigieren, Verhalten nicht ändern.

- [ ] **Step 9: Commit**

```powershell
git add AdamMusic AdamMusicUITests
git commit -m "feat: Bibliothek, Listen, Playlists, Suche, Mini-Player`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 16: Vollbild-Player, Warteschlange und UI-Test

**Files:**
- Create: `AdamMusic/UI/QueueView.swift`
- Modify: `AdamMusic/UI/PlayerView.swift` (vollständig ersetzen)
- Test: `AdamMusicUITests/QueueSwipeUITests.swift`

**Interfaces:**
- Consumes: `PlayerController`, `LibraryController`, `ArtworkView`, `SleepTimer.allowedMinutes`
- Produces: Accessibility-IDs `closePlayer`, `playPause`, `favoriteButton`, `sleepTimerButton` (Wert „aktiv“/„aus“), `queueButton`, `shuffleButton`, `repeatButton`, `upnext-<n>`.

- [ ] **Step 1: Failing UI-Test schreiben**

`AdamMusicUITests/QueueSwipeUITests.swift`:
```swift
import XCTest

final class QueueSwipeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSwipeRightBuildsPriorityQueueAndSleepTimerWorks() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()

        let songs = app.buttons["Songs"]
        XCTAssertTrue(songs.waitForExistence(timeout: 20))
        songs.tap()

        let first = app.buttons["song.Test Song 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        let mini = app.descendants(matching: .any)["miniPlayer"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))

        enqueue("Test Song 2", in: app)
        enqueue("Test Song 3", in: app)

        mini.tap()
        let queueButton = app.buttons["queueButton"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 10))
        queueButton.tap()

        let one = app.staticTexts["upnext-1"]
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        XCTAssertEqual(one.label, "Test Song 2")
        XCTAssertEqual(app.staticTexts["upnext-2"].label, "Test Song 3")
        XCTAssertFalse(app.staticTexts["upnext-3"].exists)

        let sleep = app.buttons["sleepTimerButton"]
        XCTAssertEqual(sleep.value as? String, "aus")
        sleep.tap()
        let fifteen = app.buttons["15 Minuten"]
        XCTAssertTrue(fifteen.waitForExistence(timeout: 5))
        fifteen.tap()
        XCTAssertEqual(sleep.value as? String, "aktiv")

        app.buttons["closePlayer"].tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
    }

    private func enqueue(_ title: String, in app: XCUIApplication) {
        let row = app.buttons["song.\(title)"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeRight()
        let action = app.buttons["Als Nächstes"]
        if action.waitForExistence(timeout: 1.5) { action.tap() }
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 5))
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicUITests/QueueSwipeUITests`
Expected: FAIL – `queueButton` existiert nicht (Platzhalter-Player). Dieser Lauf ist Pflicht, weil er kein Compile-Fehler ist.

- [ ] **Step 3: QueueView**

`AdamMusic/UI/QueueView.swift`:
```swift
import SwiftUI

struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                toggle("Zufall", systemImage: "shuffle", on: player.queue.isShuffled) {
                    player.setShuffle(!player.queue.isShuffled)
                }
                .accessibilityIdentifier("shuffleButton")
                toggle("Wiederholen", systemImage: player.queue.repeatMode == .one ? "repeat.1" : "repeat",
                       on: player.queue.repeatMode != .off) {
                    player.cycleRepeat()
                }
                .accessibilityIdentifier("repeatButton")
            }
            List {
                Section("Als Nächstes") {
                    ForEach(Array(player.queue.upNext.enumerated()), id: \.offset) { i, id in
                        HStack(spacing: 10) {
                            Text("\(i + 1)")
                                .font(.caption.bold())
                                .frame(width: 22, height: 22)
                                .background(Color.accentColor, in: Circle())
                                .accessibilityHidden(true)
                            title(for: id, identifier: "upnext-\(i + 1)")
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onMove { source, destination in
                        if let from = source.first { player.moveUpNext(from: from, to: destination) }
                    }
                    .onDelete { $0.sorted(by: >).forEach { player.removeUpNext(at: $0) } }
                }
                Section(player.contextName.isEmpty ? "Danach" : "Aus „\(player.contextName)“") {
                    ForEach(Array(player.queue.upcomingContext.enumerated()), id: \.offset) { _, id in
                        title(for: id, identifier: nil).listRowBackground(Color.clear)
                    }
                    .onDelete { $0.sorted(by: >).forEach { player.removeUpcoming(at: $0) } }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .frame(maxHeight: .infinity)
    }

    private func title(for id: SongID, identifier: String?) -> some View {
        let track = library.track(for: id)
        return VStack(alignment: .leading, spacing: 1) {
            Text(track?.title ?? "Nicht verfügbar")
                .lineLimit(1)
                .accessibilityIdentifier(identifier ?? "")
            Text(track?.artist ?? "")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
    }

    private func toggle(_ title: String, systemImage: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.white.opacity(on ? 0.3 : 0.1), in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityValue(on ? "an" : "aus")
    }
}
```

- [ ] **Step 4: Vollbild-Player**

`AdamMusic/UI/PlayerView.swift`:
```swift
import AVKit
import MediaPlayer
import SwiftUI

struct PlayerView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryController.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var showQueue = false
    @State private var scrub: Double?
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        let track = player.currentTrack
        VStack(spacing: 20) {
            header
            if showQueue { QueueView() } else { artwork(track) }
            titleRow(track)
            scrubber
            transport
            VolumeSlider().frame(height: 34)
            bottomBar
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .foregroundStyle(.white)
        .background { background(track) }
        .offset(y: dragOffset)
        .environment(\.colorScheme, .dark)
        .onChange(of: player.queue.current) { _, current in
            if current == nil { dismiss() }
        }
    }

    private var dismissDrag: some Gesture {
        DragGesture()
            .onChanged { dragOffset = max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 140 { dismiss() } else { withAnimation(.spring) { dragOffset = 0 } }
            }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Player schließen")
            .accessibilityIdentifier("closePlayer")
            Spacer()
            Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 5)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .contentShape(Rectangle())
        .gesture(dismissDrag)
    }

    private func artwork(_ track: Track?) -> some View {
        ArtworkView(albumKey: track?.albumKey, cornerRadius: 12)
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            .scaleEffect(player.isPlaying ? 1 : 0.8)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: player.isPlaying)
            .frame(maxHeight: .infinity)
            .gesture(dismissDrag)
    }

    private func titleRow(_ track: Track?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title ?? "").font(.title3.bold()).lineLimit(1)
                Text(track?.artist ?? "").font(.title3).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer()
            if let track {
                let favorite = library.isFavorite(track.id)
                Button { library.toggleFavorite(track.id) } label: {
                    Image(systemName: favorite ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(favorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
                .accessibilityIdentifier("favoriteButton")
            }
        }
    }

    private var scrubber: some View {
        let total = max(player.duration, 1)
        let position = min(scrub ?? player.elapsed, total)
        return VStack(spacing: 4) {
            Slider(value: Binding(get: { position }, set: { scrub = $0 }), in: 0...total,
                   onEditingChanged: { editing in
                       if !editing, let target = scrub {
                           player.seek(to: target)
                           scrub = nil
                       }
                   })
                .tint(.white)
                .accessibilityLabel("Position")
            HStack {
                Text(format(position))
                Spacer()
                Text("-" + format(total - position))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 34)) }
                .accessibilityLabel("Zurück")
            Spacer()
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 52))
                    .frame(width: 70, height: 70)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Wiedergabe")
            .accessibilityIdentifier("playPause")
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 34)) }
                .accessibilityLabel("Weiter")
            Spacer()
        }
    }

    private var bottomBar: some View {
        HStack {
            Menu {
                ForEach(SleepTimer.allowedMinutes, id: \.self) { minutes in
                    Button("\(minutes) Minuten") { player.startSleepTimer(minutes: minutes) }
                }
                if player.sleepTimer.isActive {
                    Button("Timer aus", role: .destructive) { player.cancelSleepTimer() }
                }
            } label: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if let remaining = player.sleepTimer.remaining(at: context.date) {
                        Label(format(remaining), systemImage: "moon.zzz.fill").font(.subheadline.monospacedDigit())
                    } else {
                        Image(systemName: "moon.zzz").font(.title3)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Sleep-Timer")
            .accessibilityValue(player.sleepTimer.isActive ? "aktiv" : "aus")
            .accessibilityIdentifier("sleepTimerButton")
            Spacer()
            AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            Spacer()
            Button { withAnimation(.spring) { showQueue.toggle() } } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(showQueue ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Warteschlange")
            .accessibilityIdentifier("queueButton")
        }
    }

    private func background(_ track: Track?) -> some View {
        ZStack {
            Color.black
            ArtworkView(albumKey: track?.albumKey, cornerRadius: 0)
                .scaleEffect(3)
                .blur(radius: 60)
                .opacity(0.8)
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private func format(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(red: 0.98, green: 0.137, blue: 0.231, alpha: 1)
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
```

- [ ] **Step 5: Run to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicUITests/QueueSwipeUITests`
Expected: `CI OK`.

- [ ] **Step 6: Kurzer Stabilitätscheck des UI-Tests**

Run: `gh workflow run ui-stress.yml --ref dev -f iterations=10` und dann `gh run watch $(gh run list --workflow ui-stress.yml --branch dev --limit 1 --json databaseId --jq ".[0].databaseId") --exit-status`
Expected: 10/10 grün. Bei einem Fehlschlag: Ursache im `.xcresult` (Artefakt) suchen und an der Wurzel beheben (z. B. fehlendes `waitForExistence`), nicht mit `sleep` überdecken.

- [ ] **Step 7: Commit**

```powershell
git add AdamMusic/UI AdamMusicUITests
git commit -m "feat: Vollbild-Player, Warteschlange, Sleep-Timer-Menü, UI-Test`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 17: Dokumentation und Backup-Inspektion

**Files:**
- Create: `README.md`, `docs/GERAETE-CHECKLISTE.md`, `scripts/inspect_backup.py`

- [ ] **Step 1: README**

`README.md`:
```markdown
# Adam Music

Lokaler Musikplayer für iOS im Stil von Apple Music. Spielt die Musik aus dem SpotiFLAC-Ordner,
übernimmt SpotiFLAC-Playlists (gleiche Namen, gleiche Reihenfolge) und hat eine Swipe-Warteschlange,
Favoriten und einen Sleep-Timer.

## Installieren (ohne Mac)

1. Unter **Actions → CI → letzter grüner Lauf → Artifacts** `AdamMusic-ipa` laden
   (oder unter **Releases** die neueste `AdamMusic.ipa`).
2. Mit **Sideloadly** (Windows): iPhone per Kabel verbinden, IPA hineinziehen, Apple-ID eingeben, Start.
   Alternativ **AltStore**/**SideStore**.
3. Auf dem iPhone: *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* einschalten (Neustart),
   danach *Einstellungen → Allgemein → VPN & Geräteverwaltung* → Entwickler-App vertrauen.
4. Mit kostenloser Apple-ID muss die App alle 7 Tage neu signiert werden (AltStore macht das automatisch).

## Erste Schritte

1. App öffnen → **SpotiFLAC-Ordner auswählen** → *Auf meinem iPhone → SpotiFLAC*.
2. Für Playlists in exakter Reihenfolge: in SpotiFLAC ein Backup erstellen (ohne Erweiterungen/Geheimnisse),
   dann in Adam Music *Bibliothek → ⋯ → SpotiFLAC-Backup importieren*.
3. Song nach rechts wischen = **Als Nächstes** (Priorität 1, 2, 3 …).

## Entwicklung

Kein Mac nötig: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/<Testklasse>`
pusht den Branch und lässt die Tests in GitHub Actions laufen. Spec und Plan liegen in `docs/superpowers/`.
```

- [ ] **Step 2: Geräte-Checkliste**

`docs/GERAETE-CHECKLISTE.md`:
```markdown
# Geräte-Checkliste (ca. 5 Minuten)

Diese Punkte kann nur ein echtes iPhone prüfen. Bitte abhaken und Auffälliges notieren.

- [ ] App installiert, Icon „A“ auf rotem Verlauf, Name „Adam Music“
- [ ] SpotiFLAC-Ordner ausgewählt, Songs und Ordner-Playlists erscheinen
- [ ] SpotiFLAC-Backup importiert, Playlists in gleicher Reihenfolge wie in SpotiFLAC
- [ ] Ton über Lautsprecher und über Kopfhörer
- [ ] Wiedergabe läuft weiter bei gesperrtem Bildschirm und mit Stummschalter
- [ ] Sperrbildschirm/Kontrollzentrum: Titel, Cover, Play/Pause, Vor, Zurück, Zeitleiste
- [ ] Anruf annehmen (oder Siri) → Musik pausiert, danach geht sie weiter
- [ ] Kopfhörer abziehen / AirPods herausnehmen → Musik pausiert
- [ ] Zweimal nach rechts wischen → Warteschlange zeigt Priorität 1 und 2 in dieser Reihenfolge
- [ ] Sleep-Timer 15 min, iPhone sperren → nach 15 min ist die Musik aus
- [ ] Herz im Player → Song erscheint unter Favoriten, auch nach App-Neustart
```

- [ ] **Step 3: Backup-Inspektion**

`scripts/inspect_backup.py`:
```python
"""Shows where and how a SpotiFLAC backup stores playlists — counts and key names only, no song titles.
Usage: python -I scripts/inspect_backup.py local-fixtures/spotiflac-backup.zip"""
import json
import sys
import zipfile


def find(value, path="$", depth=0):
    if depth > 8:
        return None
    if isinstance(value, str) and '"playlists"' in value:
        try:
            return find(json.loads(value), path + "<json-string>", depth + 1)
        except ValueError:
            return None
    if isinstance(value, dict):
        if isinstance(value.get("playlists"), list):
            return path + ".playlists", value["playlists"]
        for key, child in value.items():
            hit = find(child, f"{path}.{key}", depth + 1)
            if hit:
                return hit
    if isinstance(value, list):
        for i, child in enumerate(value):
            hit = find(child, f"{path}[{i}]", depth + 1)
            if hit:
                return hit
    return None


def track_of(entry):
    if not isinstance(entry, dict):
        return None
    track = entry.get("track", entry.get("track_json"))
    if isinstance(track, str):
        try:
            track = json.loads(track)
        except ValueError:
            return None
    return track if isinstance(track, dict) else None


with zipfile.ZipFile(sys.argv[1]) as archive:
    for info in archive.infolist():
        print(f"Eintrag: {info.filename} ({info.file_size} Bytes)")
    for info in archive.infolist():
        if not info.filename.lower().endswith(".json") or info.file_size > 20 << 20:
            continue
        try:
            data = json.loads(archive.read(info))
        except ValueError:
            print(f"  {info.filename}: kein gültiges JSON")
            continue
        hit = find(data)
        if not hit:
            continue
        where, playlists = hit
        print(f"\nPlaylists in {info.filename} unter {where}: {len(playlists)}")
        for p in playlists[:50]:
            tracks = p.get("tracks") or [] if isinstance(p, dict) else []
            track = track_of(tracks[0]) if tracks else None
            keys = sorted(track) if track else None
            duration = track.get("duration") if track else None
            print(f"  - Name vorhanden: {bool(isinstance(p, dict) and p.get('name'))}, Songs: {len(tracks)}, "
                  f"Song-Felder: {keys}, duration-Beispiel: {duration}")
        break
    else:
        print("\nKeine Playlists gefunden.")
```

- [ ] **Step 4: Commit**

```powershell
git add README.md docs/GERAETE-CHECKLISTE.md scripts/inspect_backup.py
git commit -m "docs: README, Geräte-Checkliste, Backup-Inspektion`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 18: Abschlussprüfung (Definition of Done)

Erst wenn **alle** Schritte grün sind, darf „fertig“ gemeldet werden. Jeder Fehler in irgendeinem Schritt: Ursache beheben (superpowers:systematic-debugging), committen und **ab Step 1 komplett neu** prüfen.

- [ ] **Step 1: Echtes SpotiFLAC-Backup prüfen**

Den Nutzer bitten, ein SpotiFLAC-Backup (ohne Erweiterungen, ohne Geheimnisse) nach `E:\claude code\klang\local-fixtures\spotiflac-backup.zip` zu legen. Dann:

Run: `python -I scripts/inspect_backup.py local-fixtures/spotiflac-backup.zip`
Expected: „Playlists in … gefunden“, Song-Felder enthalten `name`, `artistName`, `isrc`, `duration`. Weicht der Aufbau ab: `SpotiflacBackupReader` anpassen und einen Test mit **anonymisiertem** Nachbau der echten Struktur (erfundene Titel) zu `SpotiflacBackupReaderTests` hinzufügen. Die echte Datei nie committen. Liefert der Nutzer keine Datei, diesen Punkt im Abschlussbericht als offen nennen.

- [ ] **Step 2: Code-Review des gesamten Codes**

REQUIRED SUB-SKILL: superpowers:requesting-code-review über den Diff `main..dev`. Jeden bestätigten Befund beheben (mit Test, wo Verhalten betroffen ist) und committen.

- [ ] **Step 3: Nach `main` bringen – voller CI-Lauf**

```powershell
git switch main
git merge --ff-only dev
git push origin main
gh run watch $(gh run list --workflow ci.yml --branch main --event push --limit 1 --json databaseId --jq ".[0].databaseId") --exit-status
```
Expected: grün – Unit- und Integrationstests **100/100 Iterationen**, UI-Test grün, Artefakt `AdamMusic-ipa` vorhanden.

- [ ] **Step 4: UI-Stresstest 100×**

```powershell
gh workflow run ui-stress.yml --ref main -f iterations=100
gh run watch $(gh run list --workflow ui-stress.yml --branch main --limit 1 --json databaseId --jq ".[0].databaseId") --exit-status
```
Expected: 100/100 grün.

- [ ] **Step 5: Release erstellen**

```powershell
git tag v1.0.0
git push origin v1.0.0
gh run watch $(gh run list --workflow ci.yml --event push --limit 1 --json databaseId --jq ".[0].databaseId") --exit-status
gh release view v1.0.0
```
Expected: Release `v1.0.0` mit `AdamMusic.ipa`.

- [ ] **Step 6: Abschlussbericht an den Nutzer**

Mit Links belegen: CI-Lauf (100/100), UI-Stresstest (100/100), Release-Link. Ehrlich nennen, was nur am Gerät prüfbar ist (`docs/GERAETE-CHECKLISTE.md`), und ob Step 1 mit echter Datei erfolgt ist. Den Nutzer bitten, die Checkliste am iPhone durchzugehen.
