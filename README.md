# voice

Hands free dictation into a [Herdr](https://herdr.dev) pane on macOS 26. Press Hyper+M and talk. Each phrase is typed into whichever Herdr pane is focused, even while another app is in front, and saying "new line" presses Enter. Press Hyper+M again to stop.

Transcription is Apple's on-device `DictationTranscriber` (the model behind system dictation), so it's free, offline and runs on the Neural Engine.

### Layout

- `app/main.swift`: Voice.app, a menu-less app run by a LaunchAgent. It owns the microphone grant, listens while toggled on, and hands each finished phrase to `voice type`.
- `bin/voice`: `voice toggle` starts or stops listening (SIGUSR1/SIGUSR2 to the app). `voice type` types a phrase into the focused pane through `herdr-app` and presses Enter for each line break.
- `launchd/com.adgoolsb.voice.plist`: the LaunchAgent, with `{HOME}` filled in by setup.
- `setup.sh`: idempotent install. Links `~/.local/bin/voice`, installs the LaunchAgent, and rebuilds the app when its source changes.

### Setup

```
./setup.sh
```

The build signs with a stable local identity (`Herdr Local Signing` in `~/Library/Keychains/herdr-signing.keychain-db`), so the microphone grant survives rebuilds. An ad hoc signature makes macOS ask again after every build.

It expects `herdr-ui` from Addison's agent config and `hc` on the path, so it's not a drop-in tool for other setups yet.

### Key binding

Hyper is caps lock mapped by Karabiner to Command+Control+Option+Shift. The rule:

```json
{
  "description": "Hyper+M voice into the focused Herdr pane",
  "manipulators": [{
    "type": "basic",
    "from": { "key_code": "m", "modifiers": { "mandatory": ["command", "control", "option", "shift"] } },
    "to": [{ "shell_command": "~/.local/bin/voice toggle" }]
  }]
}
```

Every phrase, with its confidence and how many seconds after you stopped talking it was typed, goes to `~/Library/Logs/voice.log`.
