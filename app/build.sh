#!/bin/zsh
# Signed with Herdr's stable local identity, not ad hoc, so the microphone grant survives rebuilds.
set -euo pipefail
here=${0:A:h}
app="$HOME/Applications/Mouthpiece.app"
keychain="$HOME/Library/Keychains/herdr-signing.keychain-db"
[[ -e $keychain ]] || { echo "mouthpiece build: $keychain is missing; run herdr-build once to create it" >&2; exit 1; }
mkdir -p "$app/Contents/MacOS"
cp "$here/Info.plist" "$app/Contents/Info.plist"
swiftc -O -swift-version 5 -F /System/Library/PrivateFrameworks -framework SkyLight -o "$app/Contents/MacOS/mouthpiece" "$here/main.swift"
security unlock-keychain -p herdr "$keychain"
searched=($(security list-keychains -d user | tr -d '"' | grep -v '/herdr-signing\.keychain-db$'))
security list-keychains -d user -s "${searched[@]}" "$keychain"
rc=0
codesign --force --keychain "$keychain" --sign "Herdr Local Signing" "$app" || rc=$?
security list-keychains -d user -s "${searched[@]}"
(( rc == 0 )) || exit $rc
echo "built $app"
