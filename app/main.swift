import AVFoundation
import AppKit
import Carbon.HIToolbox
import Speech

// `mouthpiece press cmd-shift-left` posts a key combination to whichever app is focused, as if typed. `mouthpiece type`
// runs it for each spoken chord. It runs as this app, so it uses the app's Accessibility grant.
let keyCodes: [String: Int] = [
  "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G,
  "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N,
  "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U,
  "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
  "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6,
  "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
  ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon,
  "'": kVK_ANSI_Quote, "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
  "`": kVK_ANSI_Grave,
  "enter": kVK_Return, "escape": kVK_Escape, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete,
  "forwarddelete": kVK_ForwardDelete, "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
  "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
  "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6, "f7": kVK_F7, "f8": kVK_F8,
  "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
]
let modifierFlags: [String: CGEventFlags] = [
  "cmd": .maskCommand, "shift": .maskShift, "ctrl": .maskControl, "alt": .maskAlternate, "fn": .maskSecondaryFn,
  "hyper": [.maskCommand, .maskControl, .maskAlternate, .maskShift],
]

let modifierKeys: [(flag: CGEventFlags, key: Int)] = [
  (.maskControl, kVK_Control), (.maskAlternate, kVK_Option), (.maskShift, kVK_Shift), (.maskCommand, kVK_Command),
  (.maskSecondaryFn, kVK_Function),
]

func press(_ spec: String) -> String? {
  var parts = spec.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
  let last = parts.removeLast()
  let key = last.isEmpty ? "-" : last
  guard let code = keyCodes[key] else { return "no key named \(key)" }
  var flags: CGEventFlags = []
  for part in parts where !part.isEmpty {
    guard let flag = modifierFlags[part] else { return "no modifier named \(part)" }
    flags.insert(flag)
  }
  guard CGPreflightPostEventAccess() else { return "Mouthpiece needs Accessibility to press keys: System Settings, Privacy & Security, Accessibility" }
  if let next = nextWindowShortcut(), next.code == code, next.flags == flags { return cycleWindows() }
  // Holds each modifier key down around the key, like a keyboard. With only the flags set on the key itself, macOS
  // didn't treat Cmd+` as a shortcut and Herdr typed a backtick.
  let held = modifierKeys.filter { flags.contains($0.flag) }
  let source = CGEventSource(stateID: .hidSystemState)
  func post(_ key: Int, _ down: Bool, _ flags: CGEventFlags) {
    let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)!
    event.flags = flags
    event.post(tap: .cghidEventTap)
  }
  var now: CGEventFlags = []
  for modifier in held {
    now.insert(modifier.flag)
    post(modifier.key, true, now)
  }
  post(code, true, now)
  post(code, false, now)
  for modifier in held.reversed() {
    now.remove(modifier.flag)
    post(modifier.key, false, now)
  }
  return nil
}

@_silgen_name("_AXUIElementGetWindow")
func axWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

// Displays left to right.
func screens() -> [(id: CGDirectDisplayID, bounds: CGRect)] {
  var count: UInt32 = 0
  CGGetActiveDisplayList(0, nil, &count)
  var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
  CGGetActiveDisplayList(count, &ids, &count)
  return ids.map { ($0, CGDisplayBounds($0)) }.sorted { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) }
}

// Ordinary windows front to back, with the display each one's center is on.
func windows() -> [(id: CGWindowID, pid: pid_t, display: CGDirectDisplayID)] {
  let displays = screens()
  let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
  return info.compactMap { w in
    guard (w[kCGWindowLayer as String] as? Int) == 0, let id = w[kCGWindowNumber as String] as? CGWindowID,
          let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
          let box = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box),
          frame.width >= 100, frame.height >= 100,
          let display = displays.first(where: { $0.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else { return nil }
    return (id, pid, display.id)
  }
}

@_silgen_name("GetProcessForPID")
func processForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
@_silgen_name("_SLPSSetFrontProcessWithOptions")
func setFrontProcess(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ window: CGWindowID, _ mode: UInt32) -> CGError
@_silgen_name("SLPSPostEventRecordTo")
func postEventRecord(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ bytes: UnsafeMutablePointer<UInt8>) -> CGError

// Brings one window to the front and gives it focus, leaving the app's other windows where they are, the way AltTab
// does. Making the app frontmost through Accessibility brought every Chrome window forward on every monitor.
func raise(_ window: (id: CGWindowID, pid: pid_t, display: CGDirectDisplayID)) -> String? {
  let app = AXUIElementCreateApplication(window.pid)
  var list: CFTypeRef?
  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list)
  let element = (list as? [AXUIElement] ?? []).first { element in
    var id: CGWindowID = 0
    return axWindowID(element, &id) == .success && id == window.id
  }
  guard let element else { return "could not reach window \(window.id) through Accessibility" }
  var psn = ProcessSerialNumber()
  guard processForPID(window.pid, &psn) == noErr else { return "no process for pid \(window.pid)" }
  let userGenerated: UInt32 = 0x200
  guard setFrontProcess(&psn, window.id, userGenerated) == .success else { return "could not bring window \(window.id) to the front" }
  var record = [UInt8](repeating: 0, count: 0xf8)
  record[0x04] = 0xf8
  record[0x3a] = 0x10
  withUnsafeBytes(of: window.id) { record.replaceSubrange(0x3c..<0x40, with: $0) }
  record.replaceSubrange(0x20..<0x30, with: repeatElement(0xff, count: 0x10))
  for kind: UInt8 in [1, 2] {
    record[0x08] = kind
    _ = postEventRecord(&psn, &record)
  }
  AXUIElementPerformAction(element, kAXRaiseAction as CFString)
  return nil
}

// A colored border flashed around a display or a window, so it's clear what was picked.
func flash(_ frame: NSRect, _ color: NSColor) {
  NSApplication.shared.setActivationPolicy(.accessory)
  let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  panel.level = .screenSaver
  panel.isOpaque = false
  panel.backgroundColor = .clear
  panel.ignoresMouseEvents = true
  panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
  let border = NSView(frame: NSRect(origin: .zero, size: frame.size))
  border.wantsLayer = true
  border.layer?.borderWidth = 8
  border.layer?.borderColor = color.cgColor
  panel.contentView = border
  panel.orderFrontRegardless()
  NSAnimationContext.runAnimationGroup({ context in
    context.duration = 0.5
    panel.animator().alphaValue = 0
  })
  RunLoop.main.run(until: Date().addingTimeInterval(0.55))
}

func flash(_ display: CGDirectDisplayID) {
  guard let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display }) else { return }
  flash(screen.frame, .systemGreen)
}

func frontWindow(of pid: pid_t) -> NSRect? {
  let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
  guard let box = info.first(where: { ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowOwnerPID as String] as? pid_t) == pid })?[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: box) else { return nil }
  // Window bounds count down from the top of the main display; AppKit counts up from its bottom.
  let top = NSScreen.screens[0].frame.height
  return NSRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
}

// `mouthpiece flash-window focus|herdr` flashes the window dictation now types into after a mode switch: the focused
// app's front window in blue, or Herdr's front window in green.
func flashWindow(_ mode: String) -> String? {
  let app = mode == "focus" ? NSWorkspace.shared.frontmostApplication : NSRunningApplication.runningApplications(withBundleIdentifier: "dev.herdr.app").first
  guard let pid = app?.processIdentifier else { return "no \(mode == "focus" ? "focused app" : "Herdr") running" }
  guard let frame = frontWindow(of: pid) else { return "no window to flash" }
  flash(frame, mode == "focus" ? .systemBlue : .systemGreen)
  return nil
}

// `mouthpiece flash-app /Applications/X.app` flashes the front window of the app "chord go to" just opened, waiting up
// to 2 s for an app that's still launching to show one.
func flashApp(_ path: String) -> String? {
  let wanted = URL(fileURLWithPath: path).resolvingSymlinksInPath()
  for _ in 0..<40 {
    let app = NSWorkspace.shared.runningApplications.first { $0.bundleURL?.resolvingSymlinksInPath() == wanted }
    if let pid = app?.processIdentifier, let frame = frontWindow(of: pid) {
      flash(frame, .systemGreen)
      return nil
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  }
  return "\(wanted.lastPathComponent) showed no window to flash"
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "flash-app" {
  if let error = flashApp(CommandLine.arguments[2]) {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
  }
  exit(0)
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "flash-window" {
  if let error = flashWindow(CommandLine.arguments[2]) {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
  }
  exit(0)
}

// macOS's "Move focus to next window" (Cmd+` unless changed) is carried out by each app, and Herdr has none, so
// Herdr typed a backtick. A chord matching that shortcut raises the focused app's backmost window instead, which
// cycles through its windows in any app.
func nextWindowShortcut() -> (code: Int, flags: CGEventFlags)? {
  let hotkeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
  guard let entry = hotkeys?["27"] as? [String: Any], (entry["enabled"] as? Bool) == true,
        let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int], parameters.count == 3 else { return nil }
  return (parameters[1], CGEventFlags(rawValue: UInt64(parameters[2])))
}

func cycleWindows() -> String? {
  let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
  let own = windows().filter { $0.pid == active }
  guard let back = own.last, own.count > 1 else { return "the focused app has only \(own.count) window" }
  return raise(back)
}

// `mouthpiece monitor 2` focuses the frontmost window on the second external monitor from the left, and `mouthpiece
// monitor laptop` the built-in display. When focus is already on that display it raises the window at the back
// instead, so saying it again cycles through every window there. The display's border flashes either way.
func monitor(_ which: String) -> String? {
  let all = screens()
  let external = all.filter { CGDisplayIsBuiltin($0.id) == 0 }
  let display: CGDirectDisplayID
  if which == "laptop" {
    guard let laptop = all.first(where: { CGDisplayIsBuiltin($0.id) != 0 }) else { return "this Mac has no built-in display on" }
    display = laptop.id
  } else {
    guard let number = Int(which), number >= 1, number <= external.count else { return "there is no monitor \(which); this Mac has \(external.count) besides the laptop" }
    display = external[number - 1].id
  }
  let windows = windows()
  let here = windows.filter { $0.display == display }
  let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
  let focused = windows.first { $0.pid == active }
  let error = (focused?.display == display ? here.last : here.first).map(raise) ?? "no windows on that display"
  flash(display)
  return error
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "monitor" {
  if let error = monitor(CommandLine.arguments[2]) {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
  }
  exit(0)
}

// `mouthpiece text "words"` types the words into whichever app is focused, as key events that carry the text, which is
// how focus mode types.
func typeText(_ text: String) -> String? {
  guard CGPreflightPostEventAccess() else { return "Mouthpiece needs Accessibility to type: System Settings, Privacy & Security, Accessibility" }
  let source = CGEventSource(stateID: .hidSystemState)
  let units = Array(text.utf16)
  for start in stride(from: 0, to: units.count, by: 20) {
    var chunk = Array(units[start..<min(start + 20, units.count)])
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)!
      event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: &chunk)
      event.post(tap: .cghidEventTap)
    }
  }
  return nil
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "text" {
  if let error = typeText(CommandLine.arguments[2]) {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
  }
  exit(0)
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "press" {
  if let error = press(CommandLine.arguments[2]) {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
  }
  exit(0)
}

let state = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state/mouthpiece")
try! FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
try! String(getpid()).write(to: state.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
try? FileManager.default.removeItem(at: state.appendingPathComponent("listening"))
// setup.sh leaves this when it restarts the app mid listening, so a rebuild picks up where it left off. A crash or a
// login starts quiet.
let resume = (try? FileManager.default.removeItem(at: state.appendingPathComponent("resume"))) != nil
let cli = CommandLine.arguments[1]
var mic: AudioQueueRef?
var ticks: Timer?
let work = DispatchQueue(label: "mouthpiece.work")
var listening = false { didSet { menuBar?.refresh() } }
var feed: AsyncStream<AnalyzerInput>.Continuation?
var analyzer: SpeechAnalyzer?

// Phrases are typed in order. Apple's on-device dictation model turns a spoken "new line" into a line break, which
// `mouthpiece type` sends as Enter. The log shows how long after the mic went quiet each one was handed over.
func type(_ text: String, _ confidence: Double) {
  let lag = Date().timeIntervalSince(loud)
  work.async {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: cli)
    task.arguments = ["type", text, String(format: "%.2f", confidence), String(format: "%.1f", lag)]
    try! task.run()
    task.waitUntilExit()
  }
}

func note(_ message: String) {
  work.async {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: cli)
    task.arguments = ["note", message]
    try! task.run()
  }
}

func fail(_ message: String) {
  work.async {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: cli)
    task.arguments = ["fail", message]
    try! task.run()
  }
}

// A spoken "new line" shows up as a line break in the model's in-progress words, often a second before it finalizes them.
// Lines are typed from the in-progress words as soon as a line break is settled: followed by more words, or at the end
// with the mic quiet for a moment after it, since the model can still turn a trailing "new line" back into words. The
// final result then skips the lines already typed. Forcing the model to finalize instead garbled the words after it.
// A chord at the end of the in-progress words goes the same way once the mic is quiet. `pressed` counts the chords
// already pressed from the line being spoken, and whatever is typed from that line next starts with one \u{1} for each,
// so `bin/phrase` skips through them. Counting letters instead broke when the model regrouped the words.
let quiet = 0.25
var sent = 0
var trailing: [Substring]?
var speaking: Substring?
var pressed = 0
var checked = ""
// The last in-progress words, logged when the model then finalizes nothing, which is how a chord can vanish untyped.
var lastHeard = ""
// Listening stops by itself after this long without the model hearing any words, as if Hyper+M were pressed.
let idleLimit = 15.0 * 60
var heardWords = Date()
var noise = -70.0
var loud = Date()

func heard(_ buffer: AVAudioPCMBuffer) {
  let frames = Int(buffer.frameLength)
  guard frames > 0 else { return }
  var sum = 0.0
  if let samples = buffer.int16ChannelData?[0] {
    for i in 0..<frames { let x = Double(samples[i]) / 32768; sum += x * x }
  } else if let samples = buffer.floatChannelData?[0] {
    for i in 0..<frames { sum += Double(samples[i] * samples[i]) }
  }
  let db = max(10 * log10(sum / Double(frames) + 1e-10), -70)
  DispatchQueue.main.async {
    noise = db < noise ? db : noise + 0.05
    if db > noise + 15 { loud = Date() }
  }
}

func marked(_ line: Substring) -> Substring { Substring(String(repeating: "\u{1}", count: pressed)) + line }

func unsent(_ lines: ArraySlice<Substring>) -> [Substring] {
  var out = Array(lines)
  if let line = out.first { out[0] = marked(line) }
  pressed = 0
  return out
}

// How many chords the text presses when it ends in one, else 0.
func chordsAtEnd(_ text: String) -> Int {
  let task = Process()
  let out = Pipe()
  task.executableURL = URL(fileURLWithPath: cli)
  task.arguments = ["ends-in-chord", text]
  task.standardOutput = out
  try! task.run()
  let printed = out.fileHandleForReading.readDataToEndOfFile()
  task.waitUntilExit()
  guard task.terminationStatus == 0 else { return 0 }
  return Int(String(decoding: printed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))!
}

func start() async throws {
  let transcriber = DictationTranscriber(locale: Locale(identifier: "en-US"), contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.transcriptionConfidence])
  if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
    try await install.downloadAndInstall()
  }
  let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: false)
  guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber, detector]) else { throw CocoaError(.featureUnsupported) }
  let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
  let speech = SpeechAnalyzer(modules: [transcriber, detector])
  // Leans the model toward the chord words: it heard "shift" as "shipped" and glued "hyper space" together, while
  // ordinary sentences came out the same with and without this (probe on synthetic speech, December 10, 2026).
  let context = AnalysisContext()
  context.contextualStrings[.general] = ["chord", "command", "shift", "control", "option", "hyper", "function", "left", "right", "up", "down", "enter", "escape", "tab", "space", "delete", "backtick", "accent", "home", "end", "page up", "page down", "go to", "clear", "monitor"]
  try await speech.setContext(context)
  feed = continuation
  analyzer = speech
  sent = 0
  trailing = nil
  speaking = nil
  pressed = 0
  Task { @MainActor in
    do {
      for try await result in transcriber.results {
        if !String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { heardWords = Date() }
        let lines = String(result.text.characters).split(separator: "\n", omittingEmptySubsequences: false)
        let breaks = lines.count - 1
        let scores = result.text.runs.compactMap { $0[AttributeScopes.SpeechAttributes.ConfidenceAttribute.self] }
        let heard = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isFinal {
          if heard.isEmpty, !lastHeard.isEmpty { note("model finalized nothing for: \(lastHeard)") }
          lastHeard = ""
          trailing = nil
          speaking = nil
          checked = ""
          if sent > breaks {
            sent -= breaks
          } else {
            let rest = unsent(lines[sent...]).joined(separator: "\n")
            sent = 0
            if !rest.isEmpty { type(rest, scores.min() ?? 0) }
          }
        } else {
          let settled = lines[breaks].isEmpty ? breaks - 1 : breaks
          if settled > sent {
            type(unsent(lines[sent..<settled]).map { $0 + "\n" }.joined(), scores.min() ?? 0)
            sent = settled
          }
          trailing = lines[breaks].isEmpty && breaks > sent ? lines : nil
          speaking = lines[breaks].isEmpty ? nil : lines[breaks]
          if !heard.isEmpty { lastHeard = heard }
        }
      }
    } catch {
      fail("transcriber stopped: \(error.localizedDescription)")
    }
  }
  try await speech.start(inputSequence: stream)
  try record(format, continuation)
  heardWords = Date()
  let timer = Timer(timeInterval: 0.05, repeats: true) { _ in newlineCheck(); chordCheck(); idleCheck() }
  RunLoop.main.add(timer, forMode: .common)
  ticks = timer
}

// An input-only audio queue in the model's own format (16 kHz mono). AVAudioEngine opened the speakers alongside the mic
// and kept coreaudiod at about 11% CPU while listening, and needed a sample rate converter on top.
func record(_ format: AVAudioFormat, _ continuation: AsyncStream<AnalyzerInput>.Continuation) throws {
  let bytes = format.streamDescription.pointee.mBytesPerFrame
  var queue: AudioQueueRef?
  var status = AudioQueueNewInputWithDispatchQueue(&queue, format.streamDescription, 0, DispatchQueue(label: "mouthpiece.mic")) { queue, buffer, _, _, _ in
    let frames = buffer.pointee.mAudioDataByteSize / bytes
    if frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) {
      pcm.frameLength = frames
      memcpy(pcm.mutableAudioBufferList.pointee.mBuffers.mData, buffer.pointee.mAudioData, Int(buffer.pointee.mAudioDataByteSize))
      heard(pcm)
      continuation.yield(AnalyzerInput(buffer: pcm))
    }
    AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
  }
  guard status == noErr, let queue else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  mic = queue
  for _ in 0..<3 {
    var buffer: AudioQueueBufferRef?
    AudioQueueAllocateBuffer(queue, UInt32(format.sampleRate / 10) * bytes, &buffer)
    if let buffer { AudioQueueEnqueueBuffer(queue, buffer, 0, nil) }
  }
  status = AudioQueueStart(queue, nil)
  guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
}

func idleCheck() {
  guard listening, Date().timeIntervalSince(heardWords) >= idleLimit else { return }
  listening = false
  try? FileManager.default.removeItem(at: state.appendingPathComponent("listening"))
  fail("Stopped listening after \(Int(idleLimit / 60)) minutes without hearing any words")
  then("could not stop cleanly") { try await stop() }
}

func newlineCheck() {
  guard let lines = trailing, Date().timeIntervalSince(loud) >= quiet else { return }
  trailing = nil
  type(unsent(lines[sent..<(lines.count - 1)]).map { $0 + "\n" }.joined(), 1)
  sent = lines.count - 1
}

func chordCheck() {
  guard let line = speaking, Date().timeIntervalSince(loud) >= quiet else { return }
  let text = String(marked(line))
  let held = FileManager.default.fileExists(atPath: state.appendingPathComponent("held").path)
  guard String(line) != checked, held || text.range(of: #"\b(chord|cord|court)\b"#, options: [.regularExpression, .caseInsensitive]) != nil else { return }
  checked = String(line)
  let count = chordsAtEnd(text)
  guard count > 0 else { return note("heard, not a chord: \(line)") }
  type(text, 1)
  pressed += count
}

func stop() async throws {
  ticks?.invalidate()
  ticks = nil
  if let queue = mic {
    AudioQueueStop(queue, true)
    AudioQueueDispose(queue, true)
    mic = nil
  }
  feed?.finish()
  feed = nil
  try await analyzer?.finalizeAndFinishThroughEndOfInput()
  analyzer = nil
}

// Starts and stops run one after another. A quick on, off, on used to begin a second start before the first finished,
// and installing the mic tap twice crashed the app.
var lifecycle = Task<Void, Never> {}
func then(_ failure: String, _ step: @escaping @MainActor () async throws -> Void) {
  let previous = lifecycle
  lifecycle = Task { @MainActor in
    await previous.value
    do { try await step() } catch { fail("\(failure): \(error.localizedDescription)") }
  }
}

// The menu bar icon is a mouth with a small badge for where dictation goes, a terminal for the focused Herdr pane or a
// keyboard for the focused app, greyed out while not listening. Its menu starts and stops listening and picks the mode. It follows the state folder,
// so `chord toggle focus` and Hyper+M show up right away.
final class MenuBar: NSObject {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  let listen = NSMenuItem(title: "", action: #selector(toggleListening), keyEquivalent: "")
  let herdr = NSMenuItem(title: "Type into the focused Herdr pane", action: #selector(useHerdr), keyEquivalent: "")
  let focus = NSMenuItem(title: "Type into the focused app", action: #selector(useFocus), keyEquivalent: "")
  var watcher: DispatchSourceFileSystemObject?
  var mode: URL { state.appendingPathComponent("mode") }

  override init() {
    super.init()
    let menu = NSMenu()
    status.isEnabled = false
    for entry in [listen, herdr, focus] { entry.target = self }
    for entry in [status, listen, .separator(), herdr, focus] { menu.addItem(entry) }
    item.menu = menu
    let folder = DispatchSource.makeFileSystemObjectSource(fileDescriptor: open(state.path, O_EVTONLY), eventMask: .write, queue: .main)
    folder.setEventHandler { [weak self] in self?.refresh() }
    folder.resume()
    watcher = folder
    refresh()
  }

  func refresh() {
    let focused = FileManager.default.fileExists(atPath: mode.path)
    item.button?.image = icon(focused)
    item.button?.appearsDisabled = !listening
    status.title = (listening ? "Listening, typing into " : "Not listening; types into ") + (focused ? "the focused app" : "the focused Herdr pane")
    listen.title = listening ? "Stop listening" : "Start listening"
    herdr.state = focused ? .off : .on
    focus.state = focused ? .on : .off
  }

  func icon(_ focused: Bool) -> NSImage {
    let mouth = NSImage(systemSymbolName: "mouth.fill", accessibilityDescription: "Mouthpiece")!
      .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!
    let badge = NSImage(systemSymbolName: focused ? "keyboard.fill" : "terminal.fill", accessibilityDescription: nil)!
      .withSymbolConfiguration(.init(pointSize: 8, weight: .semibold))!
    let size = NSSize(width: mouth.size.width + badge.size.width + 1, height: max(mouth.size.height, 18))
    let image = NSImage(size: size, flipped: false) { _ in
      mouth.draw(at: NSPoint(x: 0, y: (size.height - mouth.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
      badge.draw(at: NSPoint(x: mouth.size.width + 1, y: 0), from: .zero, operation: .sourceOver, fraction: 1)
      return true
    }
    image.isTemplate = true
    return image
  }

  @objc func toggleListening() {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: cli)
    task.arguments = ["toggle"]
    try! task.run()
  }

  @objc func useHerdr() { try? FileManager.default.removeItem(at: mode) }
  @objc func useFocus() { FileManager.default.createFile(atPath: mode.path, contents: Data("focus\n".utf8)) }
}
var menuBar: MenuBar?

NSApplication.shared.setActivationPolicy(.accessory)
menuBar = MenuBar()
AVCaptureDevice.requestAccess(for: .audio) { _ in }
if !CGPreflightPostEventAccess() { CGRequestPostEventAccess() }
signal(SIGUSR1, SIG_IGN)
signal(SIGUSR2, SIG_IGN)
let onStart = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
onStart.setEventHandler {
  guard !listening else { return }
  listening = true
  then("could not start listening") { try await start() }
}
onStart.resume()
let onStop = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
onStop.setEventHandler {
  guard listening else { return }
  listening = false
  then("could not stop cleanly") { try await stop() }
}
onStop.resume()
if resume {
  FileManager.default.createFile(atPath: state.appendingPathComponent("listening").path, contents: nil)
  listening = true
  then("could not start listening") { try await start() }
  note("listening again after restart")
}
NSApplication.shared.run()
