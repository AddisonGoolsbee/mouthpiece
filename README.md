# mouthpiece

Hands free dictation into a [Herdr](https://herdr.dev) pane on macOS 26. Press Hyper+M and talk. Each phrase is typed into whichever Herdr pane is focused, even while another app is in front, and saying "new line" presses Enter. Saying "chord" followed by a key combination presses it in whichever app is focused. Press Hyper+M again to stop; it also stops by itself, with a notification, after 15 minutes without hearing any words.

Transcription is Apple's on-device `DictationTranscriber` (the model behind system dictation), so it's free, offline and runs on the Neural Engine.

### Modes and the menu bar

In Herdr mode (the default) phrases go to the pane Herdr has focused. In focus mode they're typed into whichever app is focused, like a keyboard, so dictation works in Messages or Chrome. "chord toggle focus" (or "chord toggle herdr") switches; the menu bar icon is a speech bubble, outlined in Herdr mode and filled in focus mode, greyed out while not listening, and its menu starts and stops listening and picks the mode.

"chord toggle nod" pauses or resumes nod, and "chord toggle keepalive" turns keepalive (keeping the Mac awake) on or off. Toggle names match loosely ("not" finds nod).

### Chords

"chord command shift left" presses Cmd+Shift+Left. "chord" (or "cord" or "court", as the model often hears it) takes any of command, shift, control, option, function and hyper (all four of command, control, option and shift), then exactly one key: a letter, a digit, F1 to F12, enter, escape, tab, space, delete, forward delete, home, end, page up, page down, an arrow, or a punctuation key by name (comma, period, slash, backslash, semicolon, quote, minus, equals, left bracket, right bracket, and backtick, which also answers to accent and tick). A chord at the end of what you're saying is pressed as soon as you pause, from the model's in-progress words, without waiting for it to finalize. Words after the key are typed as usual, into the pane Herdr has focused after the chord. If the words after "chord" aren't a combination, they're all typed as text, so a misheard chord never presses anything.

The model writes what it heard, which is often another word pronounced the same, so after "chord" every word is also tried as the command words that sound like it: "chord pain too" is pane 2, "chord command shipped right" is Cmd+Shift+Right, "chord command see" is Cmd+C. `bin/homophones.tsv` maps each English word pronounced like a command word (the same sounds, or one sound off for command words of four sounds or more) to it; `tools/homophones` builds it from the [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict) (BSD license, Carnegie Mellon University) and the pre-commit hook reruns it whenever `bin/phrase` changes. Only the words a command uses are swapped, so the rest of the phrase is typed as dictated.

Chords are posted to the focused app like real key presses, so they need Accessibility for Mouthpiece.app in System Settings, Privacy & Security.

Karabiner only sees the physical keyboard, so a posted chord never reaches its rules. A chord that a Karabiner rule binds to a shell command, like "chord hyper g" for Hyper+G, runs that command instead of pressing the keys. Saying "chord hyper m" stops listening.

"chord clear" empties the unsent Claude Code prompt in the pane you dictate into.

"chord split" splits the focused Herdr pane to the right and "chord split down" downward, "chord pane full screen" zooms it (again to unzoom), and "chord pane minimize" minimizes or restores it, the same Herdr commands as Cmd+D, Cmd+Shift+D, Cmd+Shift+Enter and Cmd+Shift+M.

Every Herdr pane has a number, shown before its name in the header (`herdr-pane-numbers` in Addison's agent config keeps them: a pane keeps its number while it lives, and a new pane takes the lowest free one). "chord pane three" focuses pane 3 and flashes a green border around just that pane. If a Herdr window already shows it, that window comes forward; only when none does, the front window switches to its space.

"chord monitor two" focuses the frontmost window on the second external monitor from the left, and "chord laptop" the built-in display; a green border flashes around the display picked. Said again while focus is on that monitor, it raises the window at the back, so it cycles through every window there.

"chord go to chrome" switches to the installed app whose name sounds closest, and flashes a green border around its window, so "chord go to her" finds Herdr and "chord go to vs code" finds Visual Studio Code. The name runs to the next punctuation. Single words of a longer name count a little less than the whole name, and nothing opens (you get a notification) when no app is close. Apps a LaunchAgent runs, like Mouthpiece itself, are left out.

### Layout

- `app/main.swift`: Mouthpiece.app, a menu-less app run by a LaunchAgent. It owns the microphone and Accessibility grants, listens while toggled on, and hands each finished phrase to `mouthpiece type`. `Mouthpiece.app/Contents/MacOS/mouthpiece press cmd-shift-left` posts one key combination.
- `bin/mouthpiece`: `mouthpiece toggle` starts or stops listening (SIGUSR1/SIGUSR2 to the app). `mouthpiece type` types a phrase into the focused pane through `herdr-app`, presses Enter for each line break and presses each chord.
- `bin/phrase`: splits a phrase into text, Enter, chord and go to pieces.
- `bin/app`: finds the installed app whose name sounds closest to spoken words.
- `bin/homophones.tsv` and `tools/homophones`: words pronounced like command words, from the CMU Pronouncing Dictionary.
- `launchd/com.adgoolsb.mouthpiece.plist`: the LaunchAgent, with `{HOME}` filled in by setup.
- `setup.sh`: idempotent install. Links `~/.local/bin/mouthpiece`, installs the LaunchAgent, and rebuilds the app when its source changes.

### Tests

`test/run` checks every feature in about 6 seconds: the phrase parser against a table of transcripts (including ones that broke before), app name matching against fixture folders, and `mouthpiece type` end to end against a fake home whose Herdr, `hc` and app binary are stubs that record what they were asked to do. It also checks, read-only, that the running Herdr still has `terminal.type` and `terminal.send_key` with the arguments Mouthpiece passes, and the built app's argument errors. The pre-commit hook (`.githooks`, set by `setup.sh`) runs it, regenerates `bin/homophones.tsv` into the commit when `bin/phrase` or `tools/homophones` is staged, and typechecks the app when `app/` is staged. Every new feature adds a case.

### Setup

```
./setup.sh
```

The build signs with a stable local identity (`Herdr Local Signing` in `~/Library/Keychains/herdr-signing.keychain-db`), so the microphone and Accessibility grants survive rebuilds. An ad hoc signature makes macOS ask again after every build.

It expects `herdr-ui` from Addison's agent config and `hc` on the path, so it's not a drop-in tool for other setups yet.

### Key binding

Hyper is caps lock mapped by Karabiner to Command+Control+Option+Shift. The rule:

```json
{
  "description": "Hyper+M Mouthpiece dictation into the focused Herdr pane",
  "manipulators": [{
    "type": "basic",
    "from": { "key_code": "m", "modifiers": { "mandatory": ["command", "control", "option", "shift"] } },
    "to": [{ "shell_command": "~/.local/bin/mouthpiece toggle" }]
  }]
}
```

Every phrase and chord, with its confidence and how many seconds after you stopped talking it was typed, goes to `~/Library/Logs/mouthpiece.log`.
