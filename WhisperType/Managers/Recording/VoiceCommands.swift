import Foundation

/// One frame from Silero is 512 mono samples at 16 kHz (32 ms).
/// Decisions use the audio clock, including while Nano is busy with an earlier check.
struct VoiceCommands {
    enum Event: Equatable {
        case check(id: Int, samples: [Float])
        case wake(samples: [Float])
        case candidate(id: Int)
        case resume
        case finish(id: Int)
        case cancel
    }

    private enum Phase {
        case listening
        case opening(start: Int)
        case checking(start: Int, id: Int)
        case dictating(start: Int)
        case done
    }

    private enum Pending {
        case check(id: Int, isolated: Bool)
        case finish(id: Int, word: String)
        case cancel
    }

    private static let pause = 16         // 512 ms
    private static let lookback = 6       // 192 ms before speech
    private static let opening = 20       // 640 ms after onset
    private static let probeDelay = 6     // 192 ms after speech
    private static let tail = 40_000      // 2.5 seconds of PCM
    private static let capacity = 125     // at most four seconds, including inference latency

    private(set) var ending: String?
    private(set) var quietFrames = 0
    private var phase = Phase.listening
    private var pending: Pending?
    private var nextID = 0
    private var frames = [[Float]]()
    private var cursor = 0
    private var onset = 0
    private var armed = false
    private var heardSpeech = false

    var hasPendingCheck: Bool {
        if case .checking = phase { return true }
        return pending != nil
    }

    /// Drop audio and invalidate outstanding checks without recycling their IDs.
    /// Carry uninterrupted quiet across sessions only when the mic stayed open.
    mutating func reset(quietFrames: Int = 0) {
        let next = nextID
        self = VoiceCommands()
        nextID = next
        self.quietFrames = quietFrames
        armed = quietFrames >= Self.pause
    }

    mutating func push(_ samples: [Float], probability: Float) -> [Event] {
        if case .done = phase { return [] }
        frames.append(samples)
        if frames.count > Self.capacity { frames.removeFirst() }
        cursor += 1

        quietFrames = probability < 0.35 ? quietFrames + 1 : 0
        if quietFrames >= Self.pause { armed = true }
        if probability >= 0.5 {
            heardSpeech = true
            if armed {
                armed = false
                onset = cursor - 1
                if case .listening = phase { phase = .opening(start: onset) }
            }
        }

        switch phase {
        case .opening(let start):
            return checkOpening(start: start)
        case .checking(let start, _):
            // A stalled recognizer must never promote a truncated opening.
            if clipStart(start) < cursor - frames.count { return rejectOpening(start: start) }
        case .dictating(let start):
            if quietFrames == 0 {
                defer { pending = nil }
                if case .finish = pending { return [.resume] }
            } else {
                return checkPause(start: start)
            }
        case .listening, .done:
            break
        }
        return []
    }

    mutating func resolve(_ id: Int, transcript: String) -> [Event] {
        switch phase {
        case .checking(let start, let expected) where id == expected:
            guard Self.isWake(Self.words(transcript).first) else {
                return rejectOpening(start: start)
            }
            phase = .dictating(start: start)
            let opening = frames.suffix(cursor - clipStart(start)).flatMap { $0 }
            // A short dictation may have ended while the first decode was in flight.
            return [.wake(samples: opening)] + checkPause(start: start)

        case .dictating:
            guard case .check(let expected, let isolated) = pending, id == expected else { return [] }
            let words = Self.words(transcript).map { $0.lowercased() }
            if isolated && words == ["cancel", "dictation"] {
                pending = .cancel
                return confirm()
            }

            guard let word = words.last, word == "over" || word == "thanks" else {
                pending = nil
                return []
            }
            pending = .finish(id: id, word: word)
            return [.candidate(id: id)] + confirm()

        default:
            return []
        }
    }

    private func clipStart(_ frame: Int) -> Int {
        max(0, frame - Self.lookback)
    }

    private mutating func checkOpening(start: Int) -> [Event] {
        guard cursor - start >= Self.opening || quietFrames >= Self.pause else { return [] }
        let first = clipStart(start)
        let count = min(start + Self.opening, cursor) - first
        let audio = frames.suffix(cursor - first).prefix(count).flatMap { $0 }
        nextID += 1
        phase = .checking(start: start, id: nextID)
        return [.check(id: nextID, samples: audio)]
    }

    private mutating func rejectOpening(start: Int) -> [Event] {
        // A later utterance may already have begun after another full pause.
        if onset > start && clipStart(onset) >= cursor - frames.count {
            phase = .opening(start: onset)
            return checkOpening(start: onset)
        }
        phase = .listening
        return []
    }

    private mutating func checkPause(start: Int) -> [Event] {
        guard heardSpeech, quietFrames >= Self.probeDelay else { return confirm() }
        heardSpeech = false
        // An isolated command needs its entire utterance, bounded by two pauses.
        // A 2.5 s suffix of a longer sentence cannot establish isolation.
        // A delayed wake decision may have consumed much of the pause already.
        // Use the same clip we would have checked on the sixth quiet frame.
        let excessQuiet = quietFrames - Self.probeDelay
        let count = cursor - excessQuiet - clipStart(onset)
        let isolated = onset > start && count * VAD_FRAME_SIZE <= Self.tail
        let tailFrames = (Self.tail + VAD_FRAME_SIZE - 1) / VAD_FRAME_SIZE
        let audio = frames.dropLast(excessQuiet).suffix(min(count, tailFrames)).flatMap { $0 }
        nextID += 1
        pending = .check(id: nextID, isolated: isolated)
        return [.check(id: nextID, samples: Array(audio.suffix(Self.tail)))]
    }

    private mutating func confirm() -> [Event] {
        guard quietFrames >= Self.pause else { return [] }
        let event: Event
        switch pending {
        case .finish(let id, let word):
            ending = word
            event = .finish(id: id)
        case .cancel:
            event = .cancel
        default:
            return []
        }
        phase = .done
        pending = nil
        frames.removeAll()
        return [event]
    }

    private static func words(_ text: String) -> [Substring] {
        // Keep internal apostrophes and hyphens so “okay-ish” and “do-over”
        // cannot trigger commands, even when the probe and final text differ.
        text.matches(of: #/[\p{L}\p{N}]+(?:[-‐‑_'’][\p{L}\p{N}]+)*/#).map(\.output)
    }

    private static func isWake(_ first: Substring?) -> Bool {
        switch first?.lowercased() {
        case "okay", "ok": true
        default: false
        }
    }

    /// Strip one confirmed command at each requested edge. If the clean transcript
    /// disagrees with the verbatim probe, let the caller offer a draft for review.
    static func clean(_ text: String, removeWake: Bool, ending: String?) -> String? {
        guard removeWake || ending != nil else { return text }
        let tokens = words(text)
        var body = text[...]
        if removeWake {
            guard let first = tokens.first, isWake(first) else { return nil }
            body = body[first.endIndex...].drop { $0.isWhitespace || ",.:!?;…—–".contains($0) }
        }
        if let ending {
            guard let last = tokens.last, last.startIndex >= body.startIndex,
                  last.lowercased() == ending.lowercased() else {
                return nil
            }
            body = body[..<last.startIndex]
            while let last = body.last, last.isWhitespace || ",;:—–".contains(last) {
                body = body.dropLast()
            }
        }
        guard let first = body.first, body.contains(where: { $0.isLetter || $0.isNumber }) else { return "" }
        var result = first.uppercased() + body.dropFirst()
        if let last = result.last, !last.isPunctuation {
            switch text.last {
            case "?": result += "?"
            case "!": result += "!"
            default: result += "."
            }
        }
        return result
    }
}
