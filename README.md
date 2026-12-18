# Adam Music

Lokaler Musikplayer für iOS im Stil von Apple Music. Spielt die Musik aus dem SpotiFLAC-Ordner,
übernimmt SpotiFLAC-Playlists (gleiche Namen, gleiche Reihenfolge) und hat eine Swipe-Warteschlange,
ein „•••“-Menü pro Song, Favoriten, Songtexte, Endlos-Wiedergabe, Überblenden und einen Sleep-Timer.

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
3. Song nach rechts wischen = **Als Nächstes** (Priorität 1, 2, 3 …). Dasselbe geht über **•••** →
   *Zur Warteschlange hinzufügen*. Im „•••“-Menü gibt es außerdem Playlist, Album, Künstler und Sleeptimer.
4. In der Warteschlange: Zufall, Wiederholen, **∞ Endlos** (zufällige Songs, wenn die Warteschlange leer ist)
   und **Überblenden** (6 Sekunden zwischen Songs).

## Entwicklung

Kein Mac nötig: `powershell -ExecutionPolicy Bypass -File scripts\ci.ps1 -Only AdamMusicTests/<Testklasse>`
pusht den Branch und lässt die Tests in GitHub Actions laufen. Spec und Plan liegen in `docs/superpowers/`.
