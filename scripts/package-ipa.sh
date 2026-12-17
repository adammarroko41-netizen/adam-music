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
