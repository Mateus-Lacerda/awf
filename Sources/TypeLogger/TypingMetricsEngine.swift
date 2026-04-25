import Foundation

struct TypingMetricsEngine {
    static let liveWindow: TimeInterval = 10
    static let idleResetThreshold: TimeInterval = 3
    static let activeGapThreshold: TimeInterval = 1.5
    static let defaultNoiseThreshold = 5

    private(set) var metrics: TypingMetrics = .zero

    private var currentWordBuffer: [Character] = []
    private var currentWordStartedAt: Date?
    private var rawSamples: [KeystrokeSample] = []
    private var effectiveSamples: [CommittedWordSample] = []
    private var rawWPMTimeline: [Double] = []
    private var lastTickSecond: Int?
    private var sessionStartedAt: Date?
    private var sessionEffectiveCharacters: Int = 0
    private var sessionContentCharacters: Int = 0
    private var sessionCommittedWords: Int = 0
    private var sessionMultiLetterWords: Int = 0
    private var sessionRawInputs: Int = 0
    private var sessionActiveDuration: TimeInterval = 0
    private var lastActiveInputAt: Date?

    mutating func process(_ event: InputEvent, at now: Date) -> TypingMetrics {
        handleIdleResetIfNeeded(at: now)

        metrics.lastActivityAt = now
        metrics.activityState = event == .backspace ? derivedActivityState() : .typing

        if sessionStartedAt != nil {
            accumulateActiveTime(at: now)
        }

        switch event {
        case .text(let character):
            if currentWordBuffer.isEmpty {
                currentWordStartedAt = now
            }
            currentWordBuffer.append(character)
            rawSamples.append(KeystrokeSample(timestamp: now, rawUnits: 1))
            sessionRawInputs += 1
        case .delimiter(let character):
            rawSamples.append(KeystrokeSample(timestamp: now, rawUnits: 1))
            sessionRawInputs += 1
            commitCurrentWord(appending: character, at: now)
        case .backspace:
            rawSamples.append(KeystrokeSample(timestamp: now, rawUnits: 1))
            sessionRawInputs += 1
            if !currentWordBuffer.isEmpty {
                currentWordBuffer.removeLast()
            }
            metrics.activityState = derivedActivityState()
        case .arrow:
            break
        }

        pruneSamples(at: now)
        updateDerivedMetrics(at: now)
        return metrics
    }

    mutating func tick(at now: Date) -> TypingMetrics {
        handleIdleResetIfNeeded(at: now)
        pruneSamples(at: now)
        updateDerivedMetrics(at: now)

        let currentSecond = Int(now.timeIntervalSince1970.rounded(.down))
        if currentSecond != lastTickSecond {
            rawWPMTimeline.append(metrics.rawWPM)
            rawWPMTimeline = Array(rawWPMTimeline.suffix(120))
            lastTickSecond = currentSecond
            updateConsistency()
        }

        return metrics
    }

    mutating func resetAll() -> TypingMetrics {
        metrics = .zero
        currentWordBuffer.removeAll(keepingCapacity: false)
        currentWordStartedAt = nil
        rawSamples.removeAll(keepingCapacity: false)
        effectiveSamples.removeAll(keepingCapacity: false)
        rawWPMTimeline.removeAll(keepingCapacity: false)
        lastTickSecond = nil
        sessionStartedAt = nil
        sessionEffectiveCharacters = 0
        sessionContentCharacters = 0
        sessionCommittedWords = 0
        sessionMultiLetterWords = 0
        sessionRawInputs = 0
        sessionActiveDuration = 0
        lastActiveInputAt = nil
        return metrics
    }

    private mutating func commitCurrentWord(appending delimiter: Character, at now: Date) {
        guard !currentWordBuffer.isEmpty else {
            metrics.activityState = .waitingBoundary
            return
        }

        if sessionStartedAt == nil {
            sessionStartedAt = currentWordStartedAt ?? now
            sessionActiveDuration = now.timeIntervalSince(sessionStartedAt ?? now)
            lastActiveInputAt = now
        }

        let delimiterWeight = delimiter.isWhitespace ? 1 : 1
        let effectiveCharacters = currentWordBuffer.count + delimiterWeight
        sessionContentCharacters += currentWordBuffer.count
        sessionEffectiveCharacters += effectiveCharacters
        sessionCommittedWords += 1
        if currentWordBuffer.count > 1 { sessionMultiLetterWords += 1 }
        effectiveSamples.append(
            CommittedWordSample(timestamp: now, effectiveCharacters: effectiveCharacters)
        )
        currentWordBuffer.removeAll(keepingCapacity: true)
        currentWordStartedAt = nil
        metrics.activityState = .waitingBoundary
    }

    private mutating func handleIdleResetIfNeeded(at now: Date) {
        guard let lastActivityAt = metrics.lastActivityAt else {
            return
        }

        guard now.timeIntervalSince(lastActivityAt) >= Self.idleResetThreshold else {
            return
        }

        finalizeSession()
        resetSession()
    }

    private mutating func pruneSamples(at now: Date) {
        let cutoff = now.addingTimeInterval(-Self.liveWindow)
        rawSamples.removeAll { $0.timestamp < cutoff }
        effectiveSamples.removeAll { $0.timestamp < cutoff }
    }

    private mutating func updateDerivedMetrics(at now: Date) {
        let liveMinutes = Self.liveWindow / 60
        let rawInputs = rawSamples.reduce(0) { $0 + $1.rawUnits }
        let committedCharacters = effectiveSamples.reduce(0) { $0 + $1.effectiveCharacters }
        let inFlightCharacters = currentWordBuffer.count
        let visibleOutput = committedCharacters + inFlightCharacters

        metrics.rawWPM = rawInputs == 0 ? 0 : Double(rawInputs) / 5 / liveMinutes
        metrics.effectiveWPM = committedCharacters == 0 ? 0 : Double(committedCharacters) / 5 / liveMinutes
        metrics.accuracy = rawInputs == 0 ? 100 : (Double(visibleOutput) / Double(rawInputs)) * 100
        metrics.accuracy = max(0, min(metrics.accuracy, 100))

        if metrics.lastActivityAt == nil {
            metrics.activityState = .idle
        } else if now.timeIntervalSince(metrics.lastActivityAt ?? now) >= Self.idleResetThreshold {
            metrics.activityState = .idle
        } else if currentWordBuffer.isEmpty {
            metrics.activityState = .waitingBoundary
        } else {
            metrics.activityState = .typing
        }
    }

    private mutating func updateConsistency() {
        let usable = rawWPMTimeline.filter { $0 > 0 }
        guard usable.count >= 2 else {
            metrics.consistency = usable.isEmpty ? 100 : 100
            return
        }

        let mean = usable.reduce(0, +) / Double(usable.count)
        guard mean > 0 else {
            metrics.consistency = 100
            return
        }

        let variance = usable.reduce(0) { partialResult, value in
            let delta = value - mean
            return partialResult + delta * delta
        } / Double(usable.count)

        let standardDeviation = sqrt(variance)
        let coefficientOfVariation = standardDeviation / mean
        metrics.consistency = max(0, min(100, (1 - coefficientOfVariation) * 100))
    }

    private func derivedActivityState() -> TypingActivityState {
        currentWordBuffer.isEmpty ? .waitingBoundary : .typing
    }

    private mutating func resetSession() {
        let lastSession = metrics.lastSession
        let completedSessionCount = metrics.completedSessionCount
        currentWordBuffer.removeAll(keepingCapacity: false)
        currentWordStartedAt = nil
        rawSamples.removeAll(keepingCapacity: false)
        effectiveSamples.removeAll(keepingCapacity: false)
        rawWPMTimeline.removeAll(keepingCapacity: false)
        lastTickSecond = nil
        sessionStartedAt = nil
        sessionEffectiveCharacters = 0
        sessionContentCharacters = 0
        sessionCommittedWords = 0
        sessionMultiLetterWords = 0
        sessionRawInputs = 0
        sessionActiveDuration = 0
        lastActiveInputAt = nil
        metrics = .zero
        metrics.lastSession = lastSession
        metrics.completedSessionCount = completedSessionCount
    }

    private mutating func accumulateActiveTime(at now: Date) {
        guard let lastActiveInputAt else {
            lastActiveInputAt = now
            return
        }

        let delta = now.timeIntervalSince(lastActiveInputAt)
        if delta > 0 {
            sessionActiveDuration += min(delta, Self.activeGapThreshold)
        }
        self.lastActiveInputAt = now
    }

    private mutating func finalizeSession() {
        guard sessionStartedAt != nil else {
            return
        }

        guard sessionIsMeaningful else {
            return
        }

        let sessionWPM = sessionActiveDuration > 0
            ? (Double(sessionEffectiveCharacters) / 5) / (sessionActiveDuration / 60)
            : 0
        let sessionRawWPM = sessionActiveDuration > 0
            ? (Double(sessionRawInputs) / 5) / (sessionActiveDuration / 60)
            : 0
        let sessionAccuracy = sessionRawInputs > 0
            ? max(0, min(100, (Double(sessionEffectiveCharacters) / Double(sessionRawInputs)) * 100))
            : nil
        let sessionConsistency = sessionConsistencyValue()

        metrics.lastSession = SessionStats(
            wpm: sessionWPM,
            rawWPM: sessionRawWPM,
            accuracy: sessionAccuracy,
            consistency: sessionConsistency
        )
        metrics.completedSessionCount += 1
    }

    private var sessionIsMeaningful: Bool {
        guard sessionCommittedWords > 0 else { return false }
        // All single-letter words = terminal/vim noise
        guard sessionMultiLetterWords > 0 else { return false }
        let stored = UserDefaults.standard.integer(forKey: "noiseWordThreshold")
        let threshold = stored > 0 ? stored : Self.defaultNoiseThreshold
        return sessionCommittedWords > threshold
    }

    private func sessionConsistencyValue() -> Double? {
        let usable = rawWPMTimeline.filter { $0 > 0 }
        guard usable.count >= 2 else {
            return nil
        }

        let mean = usable.reduce(0, +) / Double(usable.count)
        guard mean > 0 else {
            return nil
        }

        let variance = usable.reduce(0) { partialResult, value in
            let delta = value - mean
            return partialResult + delta * delta
        } / Double(usable.count)

        let standardDeviation = sqrt(variance)
        let coefficientOfVariation = standardDeviation / mean
        return max(0, min(100, (1 - coefficientOfVariation) * 100))
    }
}
