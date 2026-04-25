import Foundation

struct GlobalStatsStore {
    private static let key = "global_stats_v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> GlobalStats {
        guard let data = defaults.data(forKey: Self.key),
              let stats = try? JSONDecoder().decode(GlobalStats.self, from: data) else {
            return .empty
        }

        return stats
    }

    func save(_ stats: GlobalStats) {
        guard let data = try? JSONEncoder().encode(stats) else {
            return
        }

        defaults.set(data, forKey: Self.key)
    }

    func reset() {
        defaults.removeObject(forKey: Self.key)
    }

    func merge(session: SessionStats, into current: GlobalStats) -> GlobalStats {
        let newCount = current.sessionCount + 1

        let averageWPM = weightedAverage(
            currentValue: current.averageWPM,
            currentCount: current.sessionCount,
            newValue: session.wpm
        )
        let averageRawWPM = weightedAverage(
            currentValue: current.averageRawWPM,
            currentCount: current.sessionCount,
            newValue: session.rawWPM
        )
        let averageAccuracy = weightedAverageOptional(
            currentValue: current.averageAccuracy,
            currentCount: current.sessionCount,
            newValue: session.accuracy
        )
        let averageConsistency = weightedAverageOptional(
            currentValue: current.averageConsistency,
            currentCount: current.sessionCount,
            newValue: session.consistency
        )

        return GlobalStats(
            sessionCount: newCount,
            averageWPM: averageWPM,
            averageRawWPM: averageRawWPM,
            averageAccuracy: averageAccuracy,
            averageConsistency: averageConsistency
        )
    }

    private func weightedAverage(currentValue: Double, currentCount: Int, newValue: Double) -> Double {
        ((currentValue * Double(currentCount)) + newValue) / Double(currentCount + 1)
    }

    private func weightedAverageOptional(currentValue: Double?, currentCount: Int, newValue: Double?) -> Double? {
        guard let newValue else {
            return currentValue
        }

        guard let currentValue else {
            return newValue
        }

        return weightedAverage(currentValue: currentValue, currentCount: currentCount, newValue: newValue)
    }
}
