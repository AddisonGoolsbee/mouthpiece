#!/bin/zsh
# Idempotent: links the voice command, installs the LaunchAgent and rebuilds Voice.app when its source changes.
set -euo pipefail
here=${0:A:h}
app="$HOME/Applications/Voice.app"
label=com.adgoolsb.voice
plist="$HOME/Library/LaunchAgents/$label.plist"
stamp="$HOME/.cache/voice/app-source.sha"
mkdir -p "$HOME/.local/bin" "${plist:h}" "${stamp:h}"
ln -sfn "$here/bin/voice" "$HOME/.local/bin/voice"
agent=$(sed "s|{HOME}|$HOME|g" "$here/launchd/$label.plist")
if [[ ! -f $plist || $(<$plist) != $agent ]]; then
  print -r -- $agent > "$plist"
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
fi
want=$(cat "$here/app/main.swift" "$here/app/Info.plist" | shasum -a 256 | cut -d' ' -f1)
if [[ ! -d $app || ! -f $stamp || $(<$stamp) != $want ]]; then
  "$here/app/build.sh"
  print -r -- $want > "$stamp"
  state=$HOME/.local/state/voice
  [[ -f $state/listening ]] && touch "$state/resume"
  launchctl kickstart -k "gui/$(id -u)/$label" 2>/dev/null || true
  echo "voice setup: rebuilt Voice.app; allow it the microphone when macOS asks"
fi
launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1 || launchctl bootstrap "gui/$(id -u)" "$plist"
