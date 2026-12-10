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

func screens() -> [CGRect] {
  var count: UInt32 = 0
  CGGetActiveDisplayList(0, nil, &count)
  var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
  CGGetActiveDisplayList(count, &ids, &count)
  return ids.map { CGDisplayBounds($0) }.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
}

// Ordinary windows front to back, with the monitor (from the left, from 1) each one's center is on.
func windows() -> [(id: CGWindowID, pid: pid_t, screen: Int)] {
  let displays = screens()
  let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
  return info.compactMap { w in
    guard (w[kCGWindowLayer as String] as? Int) == 0, let id = w[kCGWindowNumber as String] as? CGWindowID,
          let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
          let box = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box),
          frame.width >= 100, frame.height >= 100,
          let screen = displays.firstIndex(where: { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else { return nil }
    return (id, pid, screen + 1)
  }
}

func raise(_ window: (id: CGWindowID, pid: pid_t, screen: Int)) -> String? {
  let app = AXUIElementCreateApplication(window.pid)
  var list: CFTypeRef?
  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list)
  let element = (list as? [AXUIElement] ?? []).first { element in
    var id: CGWindowID = 0
    return axWindowID(element, &id) == .success && id == window.id
  }
  guard let element else { return "could not reach window \(window.id) through Accessibility" }
  AXUIElementPerformAction(element, kAXRaiseAction as CFString)
  AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
  AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
  return nil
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

// `mouthpiece monitor 2` focuses the frontmost window on the second monitor from the left. When focus is already on that
// monitor it raises the window at the back instead, so saying it again cycles through every window there.
func monitor(_ number: Int) -> String? {
  let count = screens().count
  guard (1...count).contains(number) else { return "there is no monitor \(number); this Mac has \(count)" }
  let all = windows()
  let here = all.filter { $0.screen == number }
  guard let front = here.first, let back = here.last else { return "no windows on monitor \(number)" }
  let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
  let focused = all.first { $0.pid == active }
  return raise(focused?.screen == number ? back : front)
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "monitor" {
  if let error = monitor(Int(CommandLine.arguments[2]) ?? 0) {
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
var listening = false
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

func endsInChord(_ text: String) -> Bool {
  let task = Process()
  task.executableURL = URL(fileURLWithPath: cli)
  task.arguments = ["ends-in-chord", text]
  try! task.run()
  task.waitUntilExit()
  return task.terminationStatus == 0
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
        if result.isFinal {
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
  guard endsInChord(text) else { return }
  type(text, 1)
  pressed += 1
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
RunLoop.main.run()
