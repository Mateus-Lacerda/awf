import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = TypingMonitorService()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusMenu = NSMenu()
    private let statsWindow = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 100),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )

    private var statsController: NSHostingController<FloatingStatsView>?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png")
            ?? Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = image
        }

        statusMenu.delegate = self
        statusMenu.autoenablesItems = false
        configureStatsWindow()

        if let button = statusItem.button {
            button.title = monitor.menuBarTitle
        }
        statusItem.menu = statusMenu

        monitor.$menuBarTitle
            .receive(on: RunLoop.main)
            .sink { [weak self] title in
                self?.statusItem.button?.title = title
            }
            .store(in: &cancellables)

        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    @objc
    private func checkAccessibility() {
        monitor.requestAccessibilityAccess(prompt: true)
    }

    @objc
    private func openAccessibilitySettings() {
        monitor.openAccessibilitySettings()
    }

    @objc
    private func setMenuBarMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = MenuBarMode(rawValue: raw) else { return }
        monitor.menuBarMode = mode
    }

    @objc
    private func setNoiseThreshold(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.tag, forKey: "noiseWordThreshold")
    }

    @objc
    private func setTrailFontSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        UserDefaults.standard.set(raw, forKey: "trailFontSize")
    }

    @objc
    private func toggleLiveWindow() {
        if statsWindow.isVisible {
            statsWindow.orderOut(nil)
        } else {
            positionStatsWindowIfNeeded()
            statsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func rebuildMenu() {
        statusMenu.removeAllItems()

        let globalHeader = NSMenuItem(title: monitor.compactGlobalSummary, action: nil, keyEquivalent: "")
        globalHeader.isEnabled = false
        statusMenu.addItem(globalHeader)

        let sessionsItem = NSMenuItem(title: "Sessions: \(monitor.formattedGlobalSessionCount)", action: nil, keyEquivalent: "")
        sessionsItem.isEnabled = false
        statusMenu.addItem(sessionsItem)

        let lastSessionItem = NSMenuItem(
            title: monitor.metrics.lastSession.isEmpty ? "Last Session: -" : "Last Session: \(monitor.formattedLastSessionWPM) WPM",
            action: nil,
            keyEquivalent: ""
        )
        lastSessionItem.isEnabled = false
        statusMenu.addItem(lastSessionItem)

        let accuracyItem = NSMenuItem(title: "Global Accuracy: \(monitor.formattedGlobalAverageAccuracy)", action: nil, keyEquivalent: "")
        accuracyItem.isEnabled = false
        statusMenu.addItem(accuracyItem)

        let consistencyItem = NSMenuItem(title: "Global Consistency: \(monitor.formattedGlobalAverageConsistency)", action: nil, keyEquivalent: "")
        consistencyItem.isEnabled = false
        statusMenu.addItem(consistencyItem)
        statusMenu.addItem(.separator())

        let activityItem = NSMenuItem(title: monitor.activityDescription, action: nil, keyEquivalent: "")
        activityItem.isEnabled = false
        statusMenu.addItem(activityItem)

        let displayModeMenu = NSMenu()
        for mode in MenuBarMode.allCases {
            let item = NSMenuItem(title: mode.rawValue, action: #selector(setMenuBarMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = monitor.menuBarMode == mode ? .on : .off
            displayModeMenu.addItem(item)
        }
        let displayModeItem = NSMenuItem(title: "Menu Bar Shows", action: nil, keyEquivalent: "")
        displayModeItem.submenu = displayModeMenu
        statusMenu.addItem(displayModeItem)

        let currentTrailSize = TrailFontSize(rawValue: UserDefaults.standard.string(forKey: "trailFontSize") ?? "") ?? .small
        let trailSizeMenu = NSMenu()
        for size in TrailFontSize.allCases {
            let item = NSMenuItem(title: size.rawValue, action: #selector(setTrailFontSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            item.state = currentTrailSize == size ? .on : .off
            trailSizeMenu.addItem(item)
        }
        let trailSizeItem = NSMenuItem(title: "Trail Font Size", action: nil, keyEquivalent: "")
        trailSizeItem.submenu = trailSizeMenu
        statusMenu.addItem(trailSizeItem)

        let storedThreshold = UserDefaults.standard.integer(forKey: "noiseWordThreshold")
        let currentThreshold = storedThreshold > 0 ? storedThreshold : TypingMetricsEngine.defaultNoiseThreshold
        let noiseMenu = NSMenu()
        for value in 1...20 {
            let item = NSMenuItem(title: "\(value) words", action: #selector(setNoiseThreshold(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = currentThreshold == value ? .on : .off
            noiseMenu.addItem(item)
        }
        let noiseItem = NSMenuItem(title: "Noise Threshold", action: nil, keyEquivalent: "")
        noiseItem.submenu = noiseMenu
        statusMenu.addItem(noiseItem)

        let liveWindowItem = NSMenuItem(
            title: statsWindow.isVisible ? "Hide Live Window" : "Show Live Window",
            action: #selector(toggleLiveWindow),
            keyEquivalent: "l"
        )
        liveWindowItem.target = self
        statusMenu.addItem(liveWindowItem)

        let checkItem = NSMenuItem(title: "Check Accessibility", action: #selector(checkAccessibility), keyEquivalent: "")
        checkItem.target = self
        statusMenu.addItem(checkItem)

        if monitor.permissionState != .granted {
            let settingsItem = NSMenuItem(title: "Open Accessibility Settings", action: #selector(openAccessibilitySettings), keyEquivalent: "")
            settingsItem.target = self
            statusMenu.addItem(settingsItem)
        }

        statusMenu.addItem(.separator())

        let resetItem = NSMenuItem(title: "Reset Stats", action: #selector(TypingMonitorService.resetStats), keyEquivalent: "r")
        resetItem.target = monitor
        statusMenu.addItem(resetItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(TypingMonitorService.quit), keyEquivalent: "q")
        quitItem.target = monitor
        statusMenu.addItem(quitItem)
    }

    private func configureStatsWindow() {
        statsWindow.title = "awf"
        statsWindow.titlebarAppearsTransparent = true
        statsWindow.isOpaque = false
        statsWindow.backgroundColor = .clear
        statsWindow.level = .floating
        statsWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        statsWindow.isReleasedWhenClosed = false
        statsWindow.contentMinSize = NSSize(width: 180, height: 80)
        statsWindow.setFrameAutosaveName("awf.StatsWindow")

        let controller = NSHostingController(rootView: FloatingStatsView(monitor: monitor))
        statsController = controller
        statsWindow.contentViewController = controller
    }

    private func positionStatsWindowIfNeeded() {
        guard statsWindow.frame.origin == .zero,
              let button = statusItem.button,
              let screen = button.window?.screen ?? NSScreen.main else { return }

        let buttonFrame = button.window?.convertToScreen(button.frame) ?? .zero
        let windowSize = statsWindow.frame.size
        let x = max(screen.visibleFrame.minX + 8, min(buttonFrame.maxX - windowSize.width, screen.visibleFrame.maxX - windowSize.width - 8))
        let y = buttonFrame.minY - windowSize.height - 6
        statsWindow.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
