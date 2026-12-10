#!/bin/zsh
# Idempotent: links the mouthpiece command, installs the LaunchAgent and rebuilds Mouthpiece.app when its source changes.
set -euo pipefail
here=${0:A:h}
app="$HOME/Applications/Mouthpiece.app"
label=com.adgoolsb.mouthpiece
plist="$HOME/Library/LaunchAgents/$label.plist"
stamp="$HOME/.cache/mouthpiece/app-source.sha"
mkdir -p "$HOME/.local/bin" "${plist:h}" "${stamp:h}"
ln -sfn "$here/bin/mouthpiece" "$HOME/.local/bin/mouthpiece"
agent=$(sed "s|{HOME}|$HOME|g" "$here/launchd/$label.plist")
if [[ ! -f $plist || $(<$plist) != $agent ]]; then
  print -r -- $agent > "$plist"
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
fi
want=$(cat "$here/app/main.swift" "$here/app/Info.plist" | shasum -a 256 | cut -d' ' -f1)
if [[ ! -d $app || ! -f $stamp || $(<$stamp) != $want ]]; then
  "$here/app/build.sh"
  print -r -- $want > "$stamp"
  state=$HOME/.local/state/mouthpiece
  [[ -f $state/listening ]] && touch "$state/resume"
  launchctl kickstart -k "gui/$(id -u)/$label" 2>/dev/null || true
  echo "mouthpiece setup: rebuilt Mouthpiece.app; allow it the microphone, and Accessibility for chords, when macOS asks"
fi
launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1 || launchctl bootstrap "gui/$(id -u)" "$plist"
