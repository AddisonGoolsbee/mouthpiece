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
git -C "$here" config core.hooksPath .githooks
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
  if [[ -f $state/listening ]]; then
    # A restart drops whatever is being said, so it waits for 10 s without a new phrase in the log, two minutes at most.
    for _ in $(seq 120); do
      (( $(date +%s) - $(stat -f %m "$HOME/Library/Logs/mouthpiece.log") >= 10 )) && break
      sleep 1
    done
    touch "$state/resume"
  fi
  launchctl kickstart -k "gui/$(id -u)/$label" 2>/dev/null || true
  echo "mouthpiece setup: rebuilt Mouthpiece.app; allow it the microphone, and Accessibility for chords, when macOS asks"
fi
launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1 || launchctl bootstrap "gui/$(id -u)" "$plist"
