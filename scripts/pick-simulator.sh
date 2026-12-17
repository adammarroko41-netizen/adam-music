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
