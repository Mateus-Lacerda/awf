#if canImport(Testing)
import Foundation
import Testing
@testable import TypeLogger

struct TypingMetricsEngineTests {
    @Test
    func committedWordIncreasesEffectiveWPM() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("i"), at: start.addingTimeInterval(0.1))
        let metrics = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.2))

        #expect(metrics.effectiveWPM > 0)
        #expect(metrics.activityState == .waitingBoundary)
    }

    @Test
    func backspaceAffectsAccuracyButNotCommittedOutput() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("e"), at: start.addingTimeInterval(0.1))
        _ = engine.process(.text("x"), at: start.addingTimeInterval(0.2))
        _ = engine.process(.backspace, at: start.addingTimeInterval(0.3))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.4))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.5))
        _ = engine.process(.text("o"), at: start.addingTimeInterval(0.6))
        let metrics = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.7))

        #expect(metrics.effectiveWPM > 0)
        #expect(metrics.accuracy < 100)
    }

    @Test
    func idleResetClearsMetrics() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("a"), at: start)
        _ = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.2))
        let metrics = engine.tick(at: start.addingTimeInterval(4))

        #expect(metrics == .zero)
    }

    @Test
    func storesLastSessionAverageWPMWhenSessionEndsInIdle() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("e"), at: start.addingTimeInterval(0.05))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.1))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.15))
        _ = engine.process(.text("o"), at: start.addingTimeInterval(0.2))
        _ = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.25))

        let idle = engine.tick(at: start.addingTimeInterval(4))
        let expectedSessionWPM = (Double(6) / 5) / (0.25 / 60)

        #expect(idle.lastSession.wpm == expectedSessionWPM)
        #expect(idle.effectiveWPM == 0)
    }

    @Test
    func sessionAverageUsesWholeSessionOutputAndTime() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("e"), at: start.addingTimeInterval(0.05))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.1))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.15))
        _ = engine.process(.text("o"), at: start.addingTimeInterval(0.2))
        _ = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.25))

        _ = engine.process(.text("w"), at: start.addingTimeInterval(1.2))
        _ = engine.process(.text("o"), at: start.addingTimeInterval(1.25))
        _ = engine.process(.text("r"), at: start.addingTimeInterval(1.3))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(1.35))
        _ = engine.process(.text("d"), at: start.addingTimeInterval(1.4))
        _ = engine.process(.delimiter(" "), at: start.addingTimeInterval(1.45))

        let idle = engine.tick(at: start.addingTimeInterval(5))
        let expectedSessionWPM = (Double(12) / 5) / (1.45 / 60)

        #expect(idle.lastSession.wpm == expectedSessionWPM)
    }

    @Test
    func ignoresSingleShortWordSessionAsNoise() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("o"), at: start)
        _ = engine.process(.text("k"), at: start.addingTimeInterval(0.1))
        let idle = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.2))
        let settled = engine.tick(at: start.addingTimeInterval(4))

        #expect(idle.completedSessionCount == 0)
        #expect(settled.completedSessionCount == 0)
        #expect(settled.lastSession == .empty)
    }

    @Test
    func acceptsSingleLongWordSession() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)
        let word = Array("characteristically")

        for (index, character) in word.enumerated() {
            _ = engine.process(.text(character), at: start.addingTimeInterval(Double(index) * 0.05))
        }

        _ = engine.process(.delimiter(" "), at: start.addingTimeInterval(Double(word.count) * 0.05))
        let settled = engine.tick(at: start.addingTimeInterval(4))

        #expect(settled.completedSessionCount == 1)
        #expect(settled.lastSession.isEmpty == false)
    }
}
#elseif canImport(XCTest)
import XCTest
@testable import TypeLogger

final class TypingMetricsEngineTests: XCTestCase {
    func testCommittedWordIncreasesEffectiveWPM() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("i"), at: start.addingTimeInterval(0.1))
        let metrics = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.2))

        XCTAssertGreaterThan(metrics.effectiveWPM, 0)
        XCTAssertEqual(metrics.activityState, .waitingBoundary)
    }

    func testBackspaceAffectsAccuracyButNotCommittedOutput() {
        var engine = TypingMetricsEngine()
        let start = Date(timeIntervalSince1970: 0)

        _ = engine.process(.text("h"), at: start)
        _ = engine.process(.text("e"), at: start.addingTimeInterval(0.1))
        _ = engine.process(.text("x"), at: start.addingTimeInterval(0.2))
        _ = engine.process(.backspace, at: start.addingTimeInterval(0.3))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.4))
        _ = engine.process(.text("l"), at: start.addingTimeInterval(0.5))
        _ = engine.process(.text("o"), at: start.addingTimeInterval(0.6))
        let metrics = engine.process(.delimiter(" "), at: start.addingTimeInterval(0.7))

        XCTAssertGreaterThan(metrics.effectiveWPM, 0)
        XCTAssertLessThan(metrics.accuracy, 100)
    }
}
#endif
