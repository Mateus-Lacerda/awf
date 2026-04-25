import AppKit
@preconcurrency import ApplicationServices
import Combine
import Foundation

@MainActor
final class TypingMonitorService: ObservableObject {
    @Published private(set) var permissionState: PermissionState = .unknown
    @Published private(set) var metrics: TypingMetrics = .zero
    @Published private(set) var globalStats: GlobalStats
    @Published private(set) var menuBarTitle = "--"
    @Published var showCharacterTrail = false
    @Published private(set) var characterTrailText = ""
    @Published var menuBarMode: MenuBarMode = MenuBarMode(
        rawValue: UserDefaults.standard.string(forKey: "menuBarMode") ?? ""
    ) ?? .liveOnly {
        didSet {
            UserDefaults.standard.set(menuBarMode.rawValue, forKey: "menuBarMode")
            refreshMenuBarTitle()
        }
    }

    private var engine = TypingMetricsEngine()
    private let globalStatsStore = GlobalStatsStore()
    private var characterTrail = LiveEventTrail()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tickTimer: Timer?

    init() {
        self.globalStats = globalStatsStore.load()
    }

    func start() {
        requestAccessibilityAccess(prompt: true)
        startTicker()

        if permissionState == .granted {
            startEventTapIfNeeded()
        }

        refreshMenuBarTitle()
    }

    func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
        stopEventTap()
    }

    @objc
    func quit() {
        NSApp.terminate(nil)
    }

    @objc
    func resetStats() {
        globalStatsStore.reset()
        globalStats = .empty
        metrics = engine.resetAll()
        characterTrail.reset()
        characterTrailText = ""
        refreshMenuBarTitle()
    }

    func requestAccessibilityAccess(prompt: Bool) {
        var options: CFDictionary?
        if prompt {
            options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        }

        let trusted = AXIsProcessTrustedWithOptions(options)
        permissionState = trusted ? .granted : .denied

        if trusted {
            startEventTapIfNeeded()
        } else {
            stopEventTap()
        }

        refreshMenuBarTitle()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    var formattedEffectiveWPM: String {
        formatNumber(metrics.effectiveWPM)
    }

    var formattedRawWPM: String {
        formatNumber(metrics.rawWPM)
    }

    var formattedAccuracy: String {
        guard metrics.activityState != .idle else {
            return "- %"
        }

        return "\(formatNumber(metrics.accuracy))%"
    }

    var formattedConsistency: String {
        guard metrics.activityState != .idle else {
            return "- %"
        }

        return "\(formatNumber(metrics.consistency))%"
    }

    var formattedLastSessionWPM: String {
        metrics.lastSession.isEmpty ? "-" : formatNumber(metrics.lastSession.wpm)
    }

    var formattedLastSessionRawWPM: String {
        metrics.lastSession.isEmpty ? "-" : formatNumber(metrics.lastSession.rawWPM)
    }

    var formattedLastSessionAccuracy: String {
        formatOptionalPercent(metrics.lastSession.accuracy)
    }

    var formattedLastSessionConsistency: String {
        formatOptionalPercent(metrics.lastSession.consistency)
    }

    var formattedGlobalAverageWPM: String {
        globalStats.sessionCount == 0 ? "-" : formatNumber(globalStats.averageWPM)
    }

    var formattedGlobalAverageRawWPM: String {
        globalStats.sessionCount == 0 ? "-" : formatNumber(globalStats.averageRawWPM)
    }

    var formattedGlobalAverageAccuracy: String {
        formatOptionalPercent(globalStats.averageAccuracy)
    }

    var formattedGlobalAverageConsistency: String {
        formatOptionalPercent(globalStats.averageConsistency)
    }

    var formattedGlobalSessionCount: String {
        "\(globalStats.sessionCount)"
    }

    var compactGlobalSummary: String {
        guard globalStats.sessionCount > 0 else {
            return "Global Avg: -"
        }

        return "Global Avg: \(formatNumber(globalStats.averageWPM)) WPM"
    }

    var subtitle: String {
        switch permissionState {
        case .granted:
            return "Global typing monitor is active."
        case .denied, .unknown:
            return "Accessibility access is required for global capture."
        }
    }

    var permissionDescription: String {
        switch permissionState {
        case .granted:
            return "Permission granted. awf is listening for global key events."
        case .denied:
            return "Permission denied. Allow awf in System Settings > Privacy & Security > Accessibility."
        case .unknown:
            return "Permission has not been checked yet."
        }
    }

    var activityDescription: String {
        switch metrics.activityState {
        case .idle:
            return "Idle"
        case .typing:
            return "Typing"
        case .waitingBoundary:
            return "Waiting for next word boundary"
        }
    }

    private func startTicker() {
        guard tickTimer == nil else {
            return
        }

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { [weak self] in
                await MainActor.run {
                    self?.updateFromTick()
                }
            }
        }
    }

    private func updateFromTick() {
        let previousCount = metrics.completedSessionCount
        metrics = engine.tick(at: Date())
        mergeLastCompletedSessionIfNeeded(previousCount: previousCount)
        refreshMenuBarTitle()
    }

    private func refreshMenuBarTitle() {
        guard permissionState == .granted else {
            menuBarTitle = "--"
            return
        }

        switch menuBarMode {
        case .liveOnly:
            menuBarTitle = "\(Int(metrics.effectiveWPM.rounded())) WPM"
        case .alwaysAverage:
            menuBarTitle = globalStats.sessionCount > 0
                ? "avg \(Int(globalStats.averageWPM.rounded())) WPM"
                : "avg -- WPM"
        case .averageWhenIdle:
            if metrics.activityState == .idle && globalStats.sessionCount > 0 {
                menuBarTitle = "avg \(Int(globalStats.averageWPM.rounded())) WPM"
            } else {
                menuBarTitle = "\(Int(metrics.effectiveWPM.rounded())) WPM"
            }
        }
    }

    private func startEventTapIfNeeded() {
        guard eventTap == nil else {
            return
        }

        let eventMask = CGEventMask(1) << CGEventType.keyDown.rawValue

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }

            let service = Unmanaged<TypingMonitorService>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                service.reenableEventTap()
                return Unmanaged.passUnretained(event)
            }

            guard type == .keyDown else {
                return Unmanaged.passUnretained(event)
            }

            service.handleKeyEvent(event: event)
            return Unmanaged.passUnretained(event)
        }

        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(eventMask),
            callback: callback,
            userInfo: userInfo
        ) else {
            permissionState = .denied
            refreshMenuBarTitle()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func reenableEventTap() {
        guard let eventTap else {
            return
        }

        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    private func stopEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }

        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }

        eventTap = nil
        runLoopSource = nil
    }

    nonisolated private func handleKeyEvent(event: CGEvent) {
        guard let mapped = EventMapper.map(event: event) else { return }

        Task {
            await MainActor.run {
                self.characterTrail.apply(mapped)
                self.characterTrailText = self.characterTrail.text

                if case .arrow = mapped { return }

                let previousCount = self.metrics.completedSessionCount
                self.metrics = self.engine.process(mapped, at: Date())
                self.mergeLastCompletedSessionIfNeeded(previousCount: previousCount)
                self.refreshMenuBarTitle()
            }
        }
    }

    private func formatNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func formatOptionalPercent(_ value: Double?) -> String {
        guard let value else {
            return "- %"
        }

        return "\(formatNumber(value))%"
    }

    private func mergeLastCompletedSessionIfNeeded(previousCount: Int) {
        guard metrics.completedSessionCount > previousCount else {
            return
        }

        guard !metrics.lastSession.isEmpty else {
            return
        }

        globalStats = globalStatsStore.merge(session: metrics.lastSession, into: globalStats)
        globalStatsStore.save(globalStats)
    }
}

private enum EventMapper {
    static func map(event: CGEvent) -> InputEvent? {
        let flags = event.flags
        if flags.contains(.maskCommand) {
            return nil
        }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        if isPureModifier(keyCode) {
            return nil
        }

        switch keyCode {
        case 51, 117: return .backspace
        case 123:     return .arrow(.left)
        case 124:     return .arrow(.right)
        case 125:     return .arrow(.down)
        case 126:     return .arrow(.up)
        case 36:      return .delimiter("\n")
        case 48:      return .delimiter("\t")
        case 49:      return .delimiter(" ")
        default:      break
        }

        guard let text = event.unicodeString, text.count == 1, let character = text.first else {
            return nil
        }

        if character.isWhitespace {
            return .delimiter(character)
        }

        if character.isLetter || character.isNumber || character == "'" || character == "-" {
            return .text(character)
        }

        if Self.delimiterPunctuation.contains(character) {
            return .delimiter(character)
        }

        return .text(character)
    }

    private static let delimiterPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?"]

    private static func isPureModifier(_ keyCode: CGKeyCode) -> Bool {
        switch keyCode {
        case 54, 55, 56, 57, 58, 59, 60, 61, 62, 63:
            return true
        default:
            return false
        }
    }
}

private extension CGEvent {
    var unicodeString: String? {
        var length = 0
        keyboardGetUnicodeString(maxStringLength: 0, actualStringLength: &length, unicodeString: nil)
        guard length > 0 else {
            return nil
        }

        var buffer = [UniChar](repeating: 0, count: length)
        keyboardGetUnicodeString(
            maxStringLength: length,
            actualStringLength: &length,
            unicodeString: &buffer
        )
        return String(utf16CodeUnits: buffer, count: length)
    }
}
