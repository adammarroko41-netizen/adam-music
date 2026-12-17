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
