# Adam Music

Lokaler Musikplayer für iOS im Stil von Apple Music. Spielt die Musik aus dem SpotiFLAC-Ordner,
übernimmt SpotiFLAC-Playlists (gleiche Namen, gleiche Reihenfolge) und hat eine Swipe-Warteschlange,
ein „•••“-Menü pro Song, Favoriten, mitlaufende Songtexte, Endlos-Wiedergabe, Überblenden (1–12 s) und einen Sleep-Timer.
Mini- und Vollbild-Player kommen von [LNPopupUI](https://github.com/LeoNatan/LNPopupUI) (Swift Package, statisch eingebunden).

## Installieren (ohne Mac)

1. Unter **Actions → CI → letzter grüner Lauf → Artifacts** `AdamMusic-ipa` laden
   (oder unter **Releases** die neueste `AdamMusic.ipa`).
2. Mit **Sideloadly** (Windows): iPhone per Kabel verbinden, IPA hineinziehen, Apple-ID eingeben, Start.
   Alternativ **AltStore**/**SideStore**.
3. Auf dem iPhone: *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* einschalten (Neustart),
   danach *Einstellungen → Allgemein → VPN & Geräte## Erste Schritte

1. App öffnen → **SpotiFLAC-Ordner auswählen** → *Auf meinem iPhone → SpotiFLAC*.
2. Weitere Musik: *Einstellungen → Ordner hinzufügen* (beliebig viele Ordner) oder *Einzelne Dateien importieren*
   (die Dateien werden in die App kopiert). **OGG-Dateien** (.ogg/.oga/.opus, z. B. von YouTube) kann iOS nicht
   abspielen; die App wandelt sie beim Einlesen einmal in .m4a um (bei langen Mixes dauert das etwas,
   oben rechts dreht sich dann ein Kreis). Das Original bleibt unverändert.
3. Playlists: Exportiert SpotiFLAC eine Playlist als **.m3u8** in den SpotiFLAC-Ordner, erscheint sie automatisch
   mit dem Dateinamen als Namen (z. B. `mix.m3u8` → „mix“) und in derselben Reihenfolge. Alternativ ein
   SpotiFLAC-Backup (ohne Erweiterungen/Geheimnisse) über
   *Einstellungen → Backup oder Playlists importieren*; dort lassen sich auch einzelne .m3u8-Dateien auswählen.
   Adam Music behält eine eigene Kopie der Playlists, falls der Ordner gewechselt oder geleert wird, und legt bei
   Änderungen selbst Sicherungen an (*Dateien-App → Adam Music → Sicherungen*).
4. Song nach rechts wischen = **Als Nächstes** (Platz 1, 2, 3 …). Dasselbe geht über **•••** →
   *Zur Warteschlange hinzufügen*. Zurück von Platz 2 auf 1 und wieder Weiter spielt Platz 2, nicht Platz 3.
5. Player: Mini-Player antippen oder hochwischen, Herunterwischen schließt. Mond = Sleep-Timer (blendet am Ende aus),
   Sprechblase = Songtext, Liste = Warteschlange mit **∞ Endlos** und **Überblenden**. Zufall und Wiederholen sitzen neben den Tasten.
   Unter dem Zeitbalken steht die Qualität (z. B. „FLAC 24 Bit / 96 kHz“ oder „Dolby Atmos“). Atmos-Songs
   (E-AC-3 mit Atmos, meist .m4a) sammelt die App in der automatischen Playlist **Dolby Atmos**; 5.1 allein ist kein Atmos.
6. *Songs → Auswählen*: mehrere Songs auf einmal in eine Playlist legen. Die Startseite zeigt **Zuletzt gespielt**.

Hintergrund-Wiedergabe steht in `project.yml` (`UIBackgroundModes: audio`); die App braucht keine kostenpflichtigen
Entitlements und lässt sich mit kostenloser Apple-ID signieren.

schlange: Zufall, Wiederholen, **∞ Endlos** (zufällige Songs, wenn die Warteschlange leer ist)
   und **Überblenden** (6 Sekunden zwischen Songs).

## Entwicklung

Kein Mac nötig: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/<Testklasse>`
pusht den Branch und lässt die Tests in GitHub Actions laufen. Spec und Plan liegen in `docs/superpowers/`.
