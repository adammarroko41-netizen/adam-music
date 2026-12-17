# Adam Music – lokaler Musikplayer für iOS (Design)

Datum: 2026-12-17 · Status: zur Freigabe

## 1. Ziel und Kontext

**Was der Nutzer will:** Eine native iOS-App (Swift/SwiftUI), die lokal gespeicherte Musik abspielt, per Sideloading installiert wird und sich in Optik und Bedienung an Apple Music orientiert. Die Musik stammt aus der App **SpotiFLAC** (FLAC-Dateien in der Dateien-App unter „Auf meinem iPhone → SpotiFLAC“). Die dort angelegten Playlists sollen in Adam Music **mit gleichem Namen und gleicher Reihenfolge** erscheinen.

**Erfolg heißt:** Der Nutzer installiert die von GitHub Actions gebaute IPA mit Sideloadly/AltStore, wählt einmal den SpotiFLAC-Ordner, sieht Bibliothek und Playlists, spielt Songs ab (auch im Hintergrund/Sperrbildschirm), reiht per Wisch nach rechts ein, nutzt Favoriten und Sleep-Timer.

**Rahmen:**
- Entwicklung unter Windows, kein Mac → Build ausschließlich auf GitHub-Actions-macOS-Runnern; öffentliches Repo (unbegrenzte Minuten).
- iOS 17+, nur iPhone (Hochformat).
- Einzige Fremdabhängigkeit: ZIPFoundation (SPM) zum Lesen der SpotiFLAC-Backup-ZIP.
- App-Name **„Adam Music“** (Anzeigename; Swift-Target/Modul `AdamMusic`), Bundle-ID `app.adammusic.player`. Ordner in der Dateien-App: „Auf meinem iPhone → Adam Music“.
- **App-Icon:** im Stil des Apple-Music-Icons – Quadrat mit vertikalem Verlauf von hellem Pink-Rot `#FA5C70` (oben) zu Rot `#FA233B` (unten), darauf ein großes, fettes, weißes **„A“** (gerundete, kräftige Sans-Serif), mittig, ca. 60 % der Höhe. Kein Apple-Notensymbol, kein Apple-Logo. Eine 1024×1024-PNG ohne Transparenz in `Assets.xcassets/AppIcon.appiconset` (iOS rundet die Ecken selbst). Das Icon wird einmal erzeugt, dem Nutzer als Vorschau gezeigt und erst nach seinem OK eingecheckt.
- **Akzentfarbe** der App = `#FA233B` (passend zum Icon). Stil an Apple Music angelehnt.

**SpotiFLAC-Einstellungen des Nutzers (Stand heute):** Ordnerstruktur „Nach Playlist“ (`SpotiFLAC/<Playlist>/<Track>.flac`), Dateinamenformat `{title} - {artist}`, „Playlist-Quellordner“ an (wirkungslos bei „Nach Playlist“). Gilt nur für neue Downloads; ältere Dateien können anders liegen.

## 2. Architektur

Drei Schichten; der Kern hat keine UIKit/AVFoundation-Abhängigkeit und ist vollständig unit-getestet.

```
UI (SwiftUI)  ──liest──▶  PlayerController / LibraryController (@Observable)
                                │                    │
                       Kern (reines Swift)     Dienste (iOS)
                       PlaybackQueue           AudioEngine (AVPlayer + AVAudioSession)
                       SleepTimer              NowPlayingBridge (MediaPlayer)
                       LibraryIndex            FolderAccess (Bookmark + FileManager-Scan)
                       Normalizer/SongID       MetadataReader (AVURLAsset)
                       FilenameParser
                       SpotiflacBackupReader
                       PlaylistResolver
                       Store (JSON)
```

**Projektstruktur**
```
adam-music/
  project.yml                      # XcodeGen
  AdamMusic/App/                       # AdamMusicApp, Info.plist-Werte via project.yml
  AdamMusic/Core/                      # reines Swift
  AdamMusic/Services/                  # AVFoundation, MediaPlayer, FileManager
  AdamMusic/UI/                        # Views
  AdamMusicTests/                      # Unit- + Integrationstests
  AdamMusicUITests/                    # UI-Test
  .github/workflows/ci.yml         # Push/PR: Tests (100×) + IPA
  .github/workflows/ui-stress.yml  # manuell: UI-Tests 100×
  docs/
```

**Info.plist:** `UIBackgroundModes = [audio]`, `UIFileSharingEnabled = YES`, `LSSupportsOpeningDocumentsInPlace = YES`.

## 3. Kern

### 3.1 Song-Identität (`SongID`, `Normalizer`)
- `SongID` = `"isrc:" + ISRC.uppercased()` wenn ISRC vorhanden, sonst `"ta:" + norm(title) + "|" + norm(primaryArtist)`.
- `norm(s)`: Kleinschreibung, Diakritika entfernen (`folding`), Klammerzusätze mit „feat./ft./with“ entfernen, Mehrfach-Leerzeichen zusammenfassen, trimmen.
- `primaryArtist`: erster Teil nach Trennung an `", "`, `" & "`, `" feat. "`, `" ft. "`, `" x "`.
- Favoriten und alle Playlists referenzieren `SongID`, nie Dateipfade.

### 3.2 `PlaybackQueue` (Struct, Werttyp)
Zustand: `context: [SongID]`, `originalContext: [SongID]` (für Zufall aus), `contextIndex: Int?`, `upNext: [SongID]`, `current: SongID?`, `history: [SongID]`, `repeatMode: .off | .all | .one`, `isShuffled: Bool`.

Regeln (jede ist ein eigener Testfall):
1. `play(context:startAt:)` ersetzt den Kontext, setzt `current = context[startAt]`, **`upNext` bleibt erhalten**. Ist Zufall an, wird der Rest nach `startAt` gemischt.
2. `enqueue(id) -> Int` hängt **immer hinten** an `upNext` an und gibt die Priorität (1-basiert = neue Länge) zurück. Leere Queue ⇒ Priorität 1 = nächster Song. Doppelte IDs sind erlaubt.
3. `advance(auto:) -> SongID?`
   - `auto == true` und `repeatMode == .one` ⇒ `current` bleibt (Wiederholung).
   - sonst: `upNext` nicht leer ⇒ erstes Element entnehmen und spielen; `contextIndex` bleibt unverändert (Kontext wird danach an derselben Stelle fortgesetzt).
   - sonst: `contextIndex + 1` im Kontext; am Ende: `.all` ⇒ Index 0, sonst `nil` (Wiedergabe endet, `current = nil`).
   - Vorheriger `current` kommt zusammen mit seinem damaligen `contextIndex` auf `history` (`[(id, contextIndex?)]`).
4. `back(elapsed:) -> BackResult`: `elapsed > 3 s` oder leere `history` ⇒ `.restart`; sonst letztes `history`-Element entnehmen, `current` und `contextIndex` darauf setzen ⇒ `.previous(id)`. Der verlassene Song wird nicht erneut eingereiht.
5. `setShuffle(true)`: mischt nur den Kontext **nach** der aktuellen Position; `upNext` unverändert. `setShuffle(false)`: stellt `originalContext` wieder her, `contextIndex` = Position von `current` darin.
6. `moveUpNext(from:to:)`, `removeUpNext(at:)` für die Warteschlangen-Ansicht; `removeContext(at:)` für Einträge nach der aktuellen Position.
7. Zufallsquelle ist injizierbar (`RandomNumberGenerator`) ⇒ deterministische Tests.

### 3.3 `SleepTimer`
- `init(now: () -> Date)`; `start(minutes:) -> Bool` mit erlaubten Werten **15, 30, 45, 60** (andere ⇒ `false`, Zustand unverändert); `cancel()`; `remaining(at:) -> TimeInterval?`; `isExpired(at:) -> Bool`.
- Speichert den **Endzeitpunkt** (nicht einen laufenden Countdown) ⇒ korrekt nach Hintergrund/Sperre.
- `PlayerController` prüft im ohnehin laufenden 1-s-Fortschrittstick `isExpired`; bei Ablauf: Wiedergabe **pausieren**, Timer zurücksetzen.

### 3.4 `FilenameParser`
- `"Titel - Künstler.flac"` ⇒ (Titel, Künstler); trennt am **letzten** `" - "`. Ohne Trenner ⇒ ganzer Name = Titel, Künstler „Unbekannter Künstler“.
- Wird nur genutzt, wenn Tags fehlen.

### 3.5 `LibraryIndex`
- Eingabe: Liste `TrackFile` (relativer Pfad, Wurzel, Metadaten, Erstellungsdatum).
- Dedupe per `SongID`; bei Duplikaten gewinnt der lexikografisch kleinste relative Pfad (deterministisch).
- Ableitungen: Songs (A–Z nach `norm(title)`), Alben (Schlüssel `albumArtist ?? artist` + `album`, sortiert nach Disc, dann Track, dann Titel), Künstler (nach `primaryArtist`).
- Ordner-Playlists: jeder **direkte** Unterordner der SpotiFLAC-Wurzel mit mindestens einer Audiodatei direkt darin; Reihenfolge nach Erstellungsdatum (Fallback Änderungsdatum, dann Dateiname). Ausgeblendete Ordner (Nutzerliste) werden weggelassen.

### 3.6 `SpotiflacBackupReader`
- Öffnet die ZIP mit ZIPFoundation **im Speicher** (kein Entpacken auf Platte ⇒ keine Pfad-Traversal-Gefahr). Grenzen: max. 20 MB pro JSON-Eintrag, max. 200 MB Archiv.
- Sucht strukturell (nicht über einen festen Dateinamen) in allen `.json`-Einträgen ein Objekt mit Schlüssel `playlists`: Array aus Objekten mit `name` und `tracks`; jedes Track-Element `{ key, track: { name, artistName, albumName, isrc?, duration } }`. `duration` > 10 000 ⇒ als Millisekunden interpretiert.
- Ergebnis: `[ImportedPlaylist(name, entries: [ImportedEntry(title, artist, album, isrc, durationSeconds)])]` in Backup-Reihenfolge. Leere/kaputte Einträge werden übersprungen, nicht der ganze Import.
- Fehler: keine passende Struktur ⇒ `BackupError.noPlaylistsFound`; ungültige ZIP ⇒ `.unreadableArchive`. Bestehende Daten bleiben bei Fehlern unverändert.
- **Annahme aus dem SpotiFLAC-Quellcode** (`rust_backend/.../native_backup`, `test/fixtures/collection_restore_contract.json`); wird mit einer echten Backup-Datei des Nutzers verifiziert (lokal, nicht ins Repo).

### 3.7 `PlaylistResolver`
- Zuordnung Eintrag → lokale Datei: (1) ISRC gleich; (2) `norm(title)` und `norm(primaryArtist)` gleich, bei mehreren Treffern der mit Dauerabweichung ≤ 3 s und kleinster Abweichung; sonst **fehlt**.
- Zusammenführung: Backup-Playlist und Ordner-Playlist mit gleichem Namen (Vergleich nach `norm`) ⇒ **eine** Playlist: zuerst Backup-Reihenfolge, dann Ordner-Songs, die nicht im Backup sind (nach Erstellungsdatum).
- Fehlende Einträge behalten ihre Position (ausgegraut, nicht abspielbar) und werden bei jedem Scan neu aufgelöst.
- Erneuter Backup-Import ersetzt alle zuvor importierten Playlists vollständig.

### 3.8 `Store`
Zwei Dateien unter `Application Support/AdamMusic/`, geschrieben atomar (`Data.write(options: .atomic)`):
- `index.json` – Cache: pro Datei Pfad, Wurzel, Größe, Änderungsdatum, Metadaten. Verlust unkritisch (wird neu aufgebaut).
- `userdata.json` – Favoriten (`[SongID: Date]`), eigene Playlists, importierte Playlists, ausgeblendete Ordner, Ordner-Bookmark. Schema mit `version`-Feld. Lesefehler ⇒ Datei wird als `userdata.corrupt-<datum>.json` beiseitegelegt, nicht überschrieben.

## 4. Dienste

### 4.1 `AudioEngine`
- `AVAudioSession` Kategorie `.playback`, Modus `.default`, aktiviert beim ersten Abspielen.
- Ein `AVPlayer`; pro Song neues `AVPlayerItem`. Das nächste Item wird 10 s vor Ende vorbereitet (`AVURLAsset` mit geladener `duration`), um die Lücke zwischen Songs klein zu halten. **Bekannte Grenze:** kein echtes Gapless.
- Song-Ende (`AVPlayerItemDidPlayToEndTime`) ⇒ `queue.advance(auto: true)`.
- Unterbrechungen: `.began` ⇒ Pause-Status merken; `.ended` mit `.shouldResume` ⇒ fortsetzen.
- Route-Change `.oldDeviceUnavailable` (Kopfhörer ab) ⇒ pausieren.
- Nicht abspielbares Item (`status == .failed`) ⇒ Song markieren, `advance(auto: false)`.
- Zugriff auf Dateien im SpotiFLAC-Ordner: `startAccessingSecurityScopedResource()` auf der Wurzel für die Lebensdauer der App.

### 4.2 `NowPlayingBridge`
- `MPNowPlayingInfoCenter`: Titel, Künstler, Album, Cover, Dauer, Position, Rate.
- `MPRemoteCommandCenter`: play, pause, togglePlayPause, nextTrack, previousTrack, changePlaybackPosition.

### 4.3 `FolderAccess`
- Ordnerwahl per `UIDocumentPickerViewController(forOpeningContentTypes: [.folder])`; Bookmark speichern; bei `bookmarkDataIsStale` neu erzeugen; bei Fehler Banner „Ordner neu auswählen“.
- Rekursiver Scan mit `FileManager.enumerator(at:includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])`, Endungen `flac, mp3, m4a, aac, wav, aif, aiff, caf` (Groß/Klein egal).
- Zweite Wurzel: eigener `Documents`-Ordner der App.
- Inkrementell: unveränderte Dateien (Pfad + Größe + Änderungsdatum gleich) übernehmen Metadaten aus `index.json`.
- Scan bei Start und bei `scenePhase == .active`; läuft im Hintergrund-Task, UI bleibt bedienbar.

### 4.4 `MetadataReader`
- `AVURLAsset.load(.commonMetadata, .duration)` für Titel, Künstler, Album, Cover; format-spezifische Metadaten (`.metadata`) für Album-Künstler, Track-/Disc-Nummer, ISRC (ID3 `TSRC`, Vorbis-Kommentar `ISRC`; andernfalls keine ISRC).
- Fehlende Tags ⇒ `FilenameParser`, dann Ordnername als Album.
- Cover: eingebettet, sonst `cover.jpg`/`folder.jpg` im Ordner. Verkleinerte Fassung (600 px) im Caches-Ordner, Schlüssel = Album-Schlüssel.

## 5. Oberfläche

- **Tabs:** Bibliothek · Favoriten · Suche (durchsucht Songs, Alben, Künstler, Playlists nach `norm`). Mini-Player als `safeAreaInset` über der Tab-Leiste.
- **Bibliothek:** Large Title; Zeilen „Playlists, Künstler, Alben, Songs“ (SF Symbols `music.note.list`, `music.mic`, `square.stack`, `music.note`). Toolbar-Menü: „SpotiFLAC-Ordner wählen“, „SpotiFLAC-Backup importieren“, „Neu einlesen“.
- **Listen:** Song-Zeile 56 pt hoch, Cover 48 pt mit 6 pt Eckenradius, Titel `.body`, Künstler `.subheadline` `.secondary`. Alben als 2-Spalten-Raster mit 8 pt Radius.
- **Wisch nach rechts** auf jeder Song-Zeile (`.swipeActions(edge: .leading, allowsFullSwipe: true)`): Aktion „Als Nächstes“ (`text.line.first.and.arrowtriangle.forward`), Akzentfarbe; danach Haptik (`.sensoryFeedback(.success)`) und Toast „Als Nächstes · Priorität N“.
- **Langer Druck (Kontextmenü):** Als Nächstes, Zur Playlist hinzufügen, Favorit an/aus.
- **Vollbild-Player** (`fullScreenCover`, Schließen per Wisch nach unten): Hintergrund = unscharfes Cover; Cover groß (skaliert bei Pause auf 80 %, Federanimation); Titel/Künstler + Herz + `ellipsis`-Menü; Zeitleiste mit Zeiten; Zurück/Play/Vor; Lautstärke (`MPVolumeView`-Wrapper); untere Leiste: Sleep-Timer (`moon.zzz`, zeigt Restzeit wenn aktiv), AirPlay (`AVRoutePickerView`), Warteschlange (`list.bullet`).
- **Warteschlangen-Ansicht:** Abschnitt „Als Nächstes“ mit Badge „1, 2, 3…“, verschiebbar und löschbar; Abschnitt „Aus <Kontextname>“; Schalter Zufall/Wiederholen.
- **Sleep-Timer-Menü:** 15 / 30 / 45 / 60 Minuten, „Timer aus“.
- **Playlists:** Liste mit Herkunftssymbol (Ordner / Backup / eigene); eigene: anlegen, umbenennen, löschen, sortieren, Song entfernen. Fehlende Songs grau mit `exclamationmark.circle`.
- **Erster Start:** Leerer Zustand mit Button „SpotiFLAC-Ordner auswählen“ und kurzem Hinweis.
- Hell/Dunkel nach System; Dynamic Type unterstützt; alle Symbol-Buttons mit Accessibility-Label.

## 6. Fehlerbehandlung (Übersicht)

| Situation | Verhalten |
|---|---|
| Ordner-Bookmark ungültig | Banner „Ordner neu auswählen“, Bibliothek aus Cache sichtbar, Songs nicht abspielbar |
| Datei nicht abspielbar | Überspringen, Song markiert |
| Backup unlesbar / ohne Playlists | Meldung, keine Daten verändert |
| `userdata.json` beschädigt | beiseitelegen, mit leerem Stand starten, Hinweis anzeigen |
| Datei verschwindet während Wiedergabe | wie „nicht abspielbar“ |

## 7. Tests und Definition of Done

**Unit-Tests (AdamMusicTests, XCTest):**
- `PlaybackQueue`: jede Regel aus 3.2 einzeln, inkl. leere Queue ⇒ Priorität 1, drei Wische ⇒ 1/2/3 in Reihenfolge, upNext vor Kontext, Kontextfortsetzung nach upNext, repeat one/all/off, back < und > 3 s, Zufall an/aus mit fester Zufallsquelle, `play` erhält upNext.
- `SleepTimer` mit Test-Uhr: jede der vier Dauern, Ablauf exakt an der Grenze, cancel, ungültige Dauer.
- `Normalizer`/`SongID`, `FilenameParser`, `LibraryIndex` (Dedupe, Gruppierung, Ordner-Playlists, ausgeblendete Ordner).
- `SpotiflacBackupReader` mit synthetischer ZIP (im Test erzeugt) im Format aus 3.6 sowie kaputter ZIP und ZIP ohne Playlists.
- `PlaylistResolver`: ISRC-Treffer, Titel/Künstler-Treffer, Dauer-Gleichstand, fehlend, Zusammenführung, Reimport ersetzt.
- `Store`: Roundtrip, beschädigte Datei wird beiseitegelegt.

**Integrationstest:** erzeugt zur Laufzeit echte kurze WAV-, M4A- und FLAC-Dateien (`AVAudioFile`) mit Tags, scannt sie mit `FolderAccess`/`MetadataReader`, prüft Index und dass `AVPlayerItem` `.readyToPlay` erreicht.

**UI-Test (AdamMusicUITests):** Start mit Launch-Argument `-uitest-library` (lädt eingebaute Testbibliothek); Wisch rechts auf Song A, dann B ⇒ Warteschlange zeigt A = 1, B = 2; Vollbild-Player öffnen/schließen; Sleep-Timer 15 min setzen ⇒ Restzeit sichtbar.

**CI (`ci.yml`, macOS-Runner, bei Push und PR):**
1. Xcode auswählen, `brew install xcodegen`, `xcodegen generate`.
2. Unit- + Integrationstests: `xcodebuild test -only-testing:AdamMusicTests -test-iterations 100 -run-tests-until-failure` auf iPhone-Simulator.
3. UI-Tests einmal.
4. `xcodebuild archive` mit `CODE_SIGNING_ALLOWED=NO`, `Payload/AdamMusic.app` → `AdamMusic.ipa`, Upload als Artefakt.
5. Bei Tag `v*`: GitHub-Release mit `AdamMusic.ipa`.

**`ui-stress.yml`** (manuell): UI-Tests mit `-test-iterations 100 -run-tests-until-failure`.

**Definition of Done (vom Nutzer gefordert):** „Fertig“ wird erst gemeldet, wenn
1. der CI-Lauf grün ist: Build, **100/100** Unit-/Integrations-Iterationen, UI-Test,
2. `ui-stress.yml` **100/100** grün ist,
3. eine Code-Review des gesamten Codes ohne offene Befunde abgeschlossen ist,
4. der Backup-Import gegen die echte Backup-Datei des Nutzers lokal geprüft ist (sofern geliefert).

Tritt irgendwo ein Fehler auf: Ursache beheben, dann **alle** Prüfungen erneut vollständig (wieder 100 Iterationen).

**Nicht automatisch prüfbar** (Geräte-Checkliste für den Nutzer, `docs/GERAETE-CHECKLISTE.md`): Installation per Sideloadly/AltStore, Ordnerwahl, Ton über Lautsprecher/Kopfhörer, Hintergrundwiedergabe, Sperrbildschirm-Steuerung, Anruf-Unterbrechung, Kopfhörer abziehen, Sleep-Timer bei gesperrtem Gerät, Backup-Import, Wisch-Geste.

## 8. Nicht im Umfang

Liedtexte, Equalizer, Crossfade/echtes Gapless, CarPlay, iCloud-Sync, Tag-Bearbeitung, Opus/OGG, iPad-Layout, Live-Sync mit SpotiFLAC (iOS-Sandbox verhindert das).

## 9. Offene Punkte / Voraussetzungen

- **GitHub-Token:** braucht Scope `workflow`, um Workflow-Dateien zu pushen: `gh auth refresh -h github.com -s workflow` (Nutzer führt aus).
- **Echte SpotiFLAC-Backup-ZIP** (ohne Erweiterungen und Geheimnisse) für die Verifikation von 3.6.
- Sideloading mit kostenloser Apple-ID: Neu-Signieren alle 7 Tage (AltStore automatisch).
