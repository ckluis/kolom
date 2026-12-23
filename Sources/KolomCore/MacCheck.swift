import Foundation

public enum MacQuestion: Equatable { case slow, memory, processor }

/// What Kolom measured when it was asked why the Mac is slow.
public struct MacReading {
    public struct App {
        public var name: String
        /// Bytes, and the share of all cores.
        public var memory: Double
        public var processor: Double
        public var canQuit: Bool
        /// Terminal sessions that would end with it.
        public var sessions: Int
        public init(name: String, memory: Double, processor: Double, canQuit: Bool, sessions: Int = 0) {
            self.name = name
            self.memory = memory
            self.processor = processor
            self.canQuit = canQuit
            self.sessions = sessions
        }
    }
    /// 0…1
    public var memory: Double
    public var processor: Double
    /// macOS itself says memory is short.
    public var pressure: Bool
    /// Bytes moved from memory to the disk.
    public var swap: Double
    /// Apps macOS paused, or that stopped answering.
    public var stopped: [String]
    public var apps: [App]
    public init(memory: Double, processor: Double, pressure: Bool, swap: Double, stopped: [String], apps: [App]) {
        self.memory = memory
        self.processor = processor
        self.pressure = pressure
        self.swap = swap
        self.stopped = stopped
        self.apps = apps
    }
}

/// An answer made of what was measured only, and the app worth offering to quit. An app
/// with terminal sessions is named but never offered: quitting it ends the work in them.
public func macAnswer(_ question: MacQuestion, _ reading: MacReading) -> (text: String, quit: String?) {
    func percent(_ share: Double) -> String { "\(Int((min(1, max(0, share)) * 100).rounded()))%" }
    let short = reading.pressure || reading.memory >= 0.9
    let busy = reading.processor >= 0.8
    var parts: [String] = []
    let byMemory: Bool
    switch question {
    case .memory: byMemory = true
    case .processor: byMemory = false
    case .slow: byMemory = short || !busy
    }
    switch question {
    case .slow where short:
        parts.append("Memory is short: \(percent(reading.memory)) is in use" + (reading.swap >= 1e9 ? ", with \(memoryText(reading.swap)) moved to the disk" : ""))
        if busy { parts.append("The processor is busy too, at \(percent(reading.processor))") }
    case .slow where busy: parts.append("The processor is busy, at \(percent(reading.processor))")
    case .slow: parts.append("Nothing stands out now: processor \(percent(reading.processor)), memory \(percent(reading.memory))")
    case .memory: parts.append("\(percent(reading.memory)) of memory is in use")
    case .processor: parts.append("The processor is at \(percent(reading.processor))")
    }
    if !reading.stopped.isEmpty {
        parts.append("\(spokenList(reading.stopped)) \(reading.stopped.count == 1 ? "has" : "have") stopped answering; the card in its place can resume it")
    }
    func use(_ app: MacReading.App) -> String { byMemory ? memoryText(app.memory) : percent(app.processor) }
    func share(_ app: MacReading.App) -> Double { byMemory ? app.memory : app.processor }
    let ranked = reading.apps.sorted { share($0) > share($1) }.filter { share($0) >= (byMemory ? 1e8 : 0.01) }
    guard let first = ranked.first else { return (parts.joined(separator: ". ") + ".", nil) }
    parts.append("\(first.name) uses the most: \(use(first))")
    // Nothing is wrong: no reason to close anything.
    if question == .slow, !short, !busy { return (parts.joined(separator: ". ") + ".", nil) }
    if first.sessions > 0 {
        parts.append("Quitting it would end \(first.sessions == 1 ? "a terminal session" : "\(first.sessions) terminal sessions"), so close what you can spare there")
    }
    let offer = ranked.first { $0.canQuit && $0.sessions == 0 }
    if let offer, offer.name != first.name { parts.append("The biggest you could quit is \(offer.name): \(use(offer))") }
    return (parts.joined(separator: ". ") + ".", offer?.name)
}
func memoryText(_ bytes: Double) -> String {
    let gigabytes = bytes / 1_073_741_824
    return gigabytes >= 1 ? String(format: "%.1f GB", locale: Locale(identifier: "en_US_POSIX"), gigabytes) : "\(Int(bytes / 1_048_576)) MB"
}

/// "Why is my Mac so slow", "which app is using the most memory".
func writtenMacQuestion(_ text: String) -> MacQuestion? {
    func has(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    let asks = has(#"^(what|which|who|why|how come|is (something|anything|an app))\b"#)
    guard asks else { return nil }
    if has(#"\b(memory|ram)\b"#), has(#"\b(us(e|es|ing)|eat\w*|hog\w*|tak(e|es|ing)|full|most|low|out of|short)\b"#) { return .memory }
    if has(#"\b(cpu|processor)\b"#) || has(#"\b(fans?|hot)\b.*\b(loud|on|hot|running|spinning|mac)\b"#) { return .processor }
    if has(#"\b(slow\w*|sluggish|lag\w*|freezing|stutter\w*)\b"#) { return .slow }
    return nil
}
