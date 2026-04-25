import Foundation

enum PermissionState: Equatable {
    case unknown
    case denied
    case granted
}

enum TypingActivityState: Equatable {
    case idle
    case typing
    case waitingBoundary
}

enum ArrowDirection {
    case left, right, up, down
}

enum InputEvent: Equatable {
    case text(Character)
    case delimiter(Character)
    case backspace
    case arrow(ArrowDirection)

    static func == (lhs: InputEvent, rhs: InputEvent) -> Bool {
        switch (lhs, rhs) {
        case (.text(let a), .text(let b)): return a == b
        case (.delimiter(let a), .delimiter(let b)): return a == b
        case (.backspace, .backspace): return true
        case (.arrow, .arrow): return true
        default: return false
        }
    }
}

struct KeystrokeSample: Equatable {
    let timestamp: Date
    let rawUnits: Int
}

struct CommittedWordSample: Equatable {
    let timestamp: Date
    let effectiveCharacters: Int
}

struct SessionStats: Equatable {
    var wpm: Double
    var rawWPM: Double
    var accuracy: Double?
    var consistency: Double?

    static let empty = SessionStats(
        wpm: 0,
        rawWPM: 0,
        accuracy: nil,
        consistency: nil
    )

    var isEmpty: Bool {
        wpm == 0 && rawWPM == 0 && accuracy == nil && consistency == nil
    }
}

struct GlobalStats: Equatable, Codable {
    var sessionCount: Int
    var averageWPM: Double
    var averageRawWPM: Double
    var averageAccuracy: Double?
    var averageConsistency: Double?

    static let empty = GlobalStats(
        sessionCount: 0,
        averageWPM: 0,
        averageRawWPM: 0,
        averageAccuracy: nil,
        averageConsistency: nil
    )
}

struct TypingMetrics: Equatable {
    var effectiveWPM: Double
    var rawWPM: Double
    var accuracy: Double
    var consistency: Double
    var lastSession: SessionStats
    var completedSessionCount: Int
    var activityState: TypingActivityState
    var lastActivityAt: Date?

    static let zero = TypingMetrics(
        effectiveWPM: 0,
        rawWPM: 0,
        accuracy: 100,
        consistency: 100,
        lastSession: .empty,
        completedSessionCount: 0,
        activityState: .idle,
        lastActivityAt: nil
    )
}

enum TrailFontSize: String, CaseIterable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var pointSize: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 17
        case .large: return 23
        }
    }
}

enum MenuBarMode: String, CaseIterable {
    case liveOnly = "Live WPM"
    case alwaysAverage = "Always Average"
    case averageWhenIdle = "Average When Idle"
}

struct LiveEventTrail {
    private(set) var text: String = ""
    private let maxEvents: Int
    private var tokens: [String] = []

    init(maxEvents: Int = 500) {
        self.maxEvents = maxEvents
    }

    mutating func apply(_ event: InputEvent) {
        tokens.append(displayToken(for: event))

        if tokens.count > maxEvents {
            tokens.removeFirst(tokens.count - maxEvents)
        }

        text = tokens.joined(separator: " ")
    }

    mutating func reset() {
        tokens.removeAll(keepingCapacity: false)
        text = ""
    }

    private func displayToken(for event: InputEvent) -> String {
        switch event {
        case .text(let character):
            return String(character)
        case .delimiter(let character):
            switch character {
            case "\n":
                return "↩"
            case "\t":
                return "⇥"
            case " ":
                return "␣"
            default:
                return String(character)
            }
        case .backspace:
            return "←"
        case .arrow(let direction):
            switch direction {
            case .left:  return "◀"
            case .right: return "▶"
            case .up:    return "▲"
            case .down:  return "▼"
            }
        }
    }
}
