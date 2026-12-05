import AVFoundation
import Speech
import AppKit

/// Things the pet understands when called by name.
enum VoiceCommand: String {
    case name, come, home, sit, sleep, play, jump, praise, scold, treat

    /// How it's shown in the "heard" caption.
    var label: String {
        switch self {
        case .name: return "Mochi"
        case .come: return "come here"
        case .home: return "go home"
        case .sit: return "sit"
        case .sleep: return "sleep"
        case .play: return "play"
        case .jump: return "jump"
        case .praise: return "good kitty"
        case .scold: return "no"
        case .treat: return "treat"
        }
    }
}

/// Turns heard words into commands. The pet only listens after hearing its name,
/// so ordinary conversation, calls and music don't set it off.
final class VoiceCommands {
    var onCommand: ((VoiceCommand) -> Void)?
    /// Fired the moment the name is heard, before any command follows.
    var onAttention: (() -> Void)?
    /// What was understood, for showing on screen.
    var onHeard: ((String) -> Void)?
    /// A reminder was asked for ("Mochi, remind me in ten minutes to drink water").
    var onReminder: ((String, Date) -> Void)?
    /// "Remind me…" was said but no time could be understood.
    var onReminderUnclear: (() -> Void)?
    private var capturing = false
    private var lastWordAt: CFTimeInterval = 0
    /// Commands fired so far (for testing).
    private(set) var log: [String] = []
    private var attentionUntil: CFTimeInterval = 0
    private var nameHeardAt: CFTimeInterval?
    private var phrase: [String] = []

    /// Word lists, checked in order; the first that matches wins.
    private static let table: [(VoiceCommand, [[String]])] = [
        (.home, [["go", "back"], ["go", "home"], ["go", "away"], ["back"], ["home"], ["bed"], ["house"]]),
        (.come, [["come"], ["here"], ["comere"], ["over"], ["kitty", "kitty"]]),
        (.sleep, [["sleep"], ["nap"], ["night"], ["rest"]]),
        (.sit, [["sit"], ["stay"], ["stop"], ["wait"], ["freeze"]]),
        (.play, [["play"], ["zoom"], ["zoomies"], ["run"], ["dance"], ["spin"]]),
        (.jump, [["jump"], ["up"], ["climb"]]),
        (.treat, [["treat"], ["treats"], ["food"], ["hungry"], ["dinner"], ["breakfast"], ["fish"], ["snack"]]),
        (.praise, [["good"], ["love"], ["cute"], ["nice"], ["sweet"], ["clever"], ["pretty"], ["beautiful"]]),
        (.scold, [["no"], ["bad"], ["naughty"], ["shoo"]]),
    ]

    /// Feed newly heard words, in order.
    func hear(_ words: [String], now: CFTimeInterval = CACurrentMediaTime()) {
        for w in words {
            if capturing {
                // Collecting a whole reminder sentence; the name inside it ("feed Mochi") is just a word.
                phrase.append(w)
                lastWordAt = now
                if phrase.count >= 40 { finishReminder() }
                continue
            }
            if isName(w) {
                // A command only counts right after the name: a few words, within a couple of seconds.
                attentionUntil = now + 2.5
                nameHeardAt = now
                phrase = []
                onAttention?()
                continue
            }
            guard now < attentionUntil else { continue }
            phrase.append(w)
            if phrase.count <= 3, w == "remind" || w == "reminder" {
                capturing = true
                lastWordAt = now
                nameHeardAt = nil
                attentionUntil = 0
                continue
            }
            if phrase.count > 4, match(phrase) == nil {
                attentionUntil = 0
                nameHeardAt = nil
                phrase = []
                continue
            }
            if let cmd = match(phrase) {
                log.append(cmd.rawValue)
                onHeard?(cmd.label)
                attentionUntil = 0
                nameHeardAt = nil
                phrase = []
                onCommand?(cmd)
            }
        }
    }

    /// Called regularly: a name with nothing after it is just a call for attention.
    func tick(now: CFTimeInterval = CACurrentMediaTime()) {
        // A reminder sentence ends when you stop talking.
        if capturing, now - lastWordAt > 1.6 { finishReminder() }
        if let t = nameHeardAt, now - t > 1.8 {
            // Nothing followed the name (or nothing we know): the window for a command is over.
            nameHeardAt = nil
            attentionUntil = 0
            let alone = phrase.isEmpty
            phrase = []
            if alone { log.append("name"); onCommand?(.name) }
        }
    }

    private func finishReminder() {
        // The pet's name inside the text ("feed Mochi") keeps its capital letter.
        let spoken = phrase.map { isName($0) ? Settings.shared.name : $0 }
        capturing = false
        phrase = []
        if let r = ReminderParser.parse(spoken) {
            log.append("remind:\(r.text)")
            onReminder?(r.text, r.due)
        } else {
            log.append("remind:?")
            onReminderUnclear?()
        }
    }

    private func match(_ words: [String]) -> VoiceCommand? {
        for (cmd, patterns) in Self.table {
            for p in patterns where contains(words, p) { return cmd }
        }
        return nil
    }

    private func contains(_ words: [String], _ pattern: [String]) -> Bool {
        guard words.count >= pattern.count else { return false }
        for i in 0...(words.count - pattern.count) where Array(words[i..<i + pattern.count]) == pattern {
            return true
        }
        return false
    }

    /// The name, allowing for how speech recognition might spell it ("mochi", "mochee", "moshi").
    private func isName(_ w: String) -> Bool {
        let parts = Settings.shared.name.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 }
        return parts.contains { part in
            if w == part { return true }
            guard w.count >= 3, abs(w.count - part.count) <= 2, w.first == part.first else { return false }
            return Self.distance(w, part) <= (part.count >= 6 ? 2 : 1)
        }
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var prev = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...max(1, b.count) where !b.isEmpty {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    /// Lower-case words from a transcript.
    static func words(_ text: String) -> [String] {
        var t = text.lowercased()
        for (a, b) in [("a.m.", "am"), ("p.m.", "pm"), ("a. m.", "am"), ("p. m.", "pm"), ("a.m", "am"), ("p.m", "pm")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        // "5pm" -> "5 pm"
        t = t.replacingOccurrences(of: "(\\d)\\s*(am|pm)\\b", with: "$1 $2", options: .regularExpression)
        return t.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == ":") }
            .map { String($0).replacingOccurrences(of: "'", with: "") }
    }
}

/// Listens to the microphone with on-device speech recognition. Audio never leaves the Mac.
final class VoiceListener {
    static let shared = VoiceListener()

    enum Problem { case speechDenied, micDenied, noOnDevice, noMic }

    let commands = VoiceCommands()
    var onProblem: ((Problem) -> Void)?
    private(set) var listening = false

    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private let lock = NSLock()
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var consumed = 0
    private var lastWords: [String] = []
    private var flushTimer: Timer?
    private var restartTimer: Timer?
    private var wanted = false

    func setEnabled(_ on: Bool) {
        wanted = on
        if on { start() } else { stop() }
    }

    private func start() {
        guard !listening else { return }
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard self.wanted else { return }
                guard status == .authorized else { return self.fail(.speechDenied) }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard self.wanted else { return }
                        ok ? self.begin() : self.fail(.micDenied)
                    }
                }
            }
        }
    }

    private func begin() {
        guard !listening else { return }
        let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer()
        // Only on-device recognition: nothing is sent anywhere.
        guard let rec, rec.supportsOnDeviceRecognition else { return fail(.noOnDevice) }
        recognizer = rec
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return fail(.noMic) }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            let r = self.request
            self.lock.unlock()
            r?.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            return fail(.noMic)
        }
        listening = true
        newTask()
    }

    private func stop() {
        flushTimer?.invalidate()
        restartTimer?.invalidate()
        generation += 1
        task?.cancel()
        task = nil
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        if listening {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        listening = false
    }

    private func fail(_ p: Problem) {
        stop()
        wanted = false
        onProblem?(p)
    }

    /// Recognition tasks are limited to about a minute, so start fresh ones regularly
    /// (and after every command, so old words aren't heard twice).
    private func newTask() {
        guard listening, let rec = recognizer else { return }
        generation += 1
        let gen = generation
        task?.cancel()
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.requiresOnDeviceRecognition = true
        r.shouldReportPartialResults = true
        r.contextualStrings = [Settings.shared.name, "come here", "go back", "go home", "good kitty"]
        lock.lock()
        request?.endAudio()
        request = r
        lock.unlock()
        consumed = 0
        lastWords = []
        task = rec.recognitionTask(with: r) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.generation == gen else { return }
                if let result { self.handle(result.bestTranscription.formattedString, final: result.isFinal) }
                if error != nil || result?.isFinal == true {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        if self.generation == gen { self.newTask() }
                    }
                }
            }
        }
        restartTimer?.invalidate()
        restartTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            guard let self, self.generation == gen else { return }
            self.flush()
            self.newTask()
        }
    }

    private func handle(_ text: String, final: Bool) {
        let words = VoiceCommands.words(text)
        lastWords = words
        // The last word may still change as more audio arrives; hold it back briefly.
        let stable = final ? words.count : max(consumed, words.count - 1)
        deliver(upTo: stable)
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in self?.flush() }
    }

    private func flush() {
        deliver(upTo: lastWords.count)
    }

    private func deliver(upTo n: Int) {
        guard n > consumed, n <= lastWords.count else { return }
        let fresh = Array(lastWords[consumed..<n])
        consumed = n
        commands.hear(fresh)
    }
}
