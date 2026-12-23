import AppKit
import BattBarCore
import SwiftUI
import UserNotifications

@main
struct BattBarAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var statusHostingView: NSHostingView<MenuBarView>?
    private var statusPanel: StatusPanelController!
    private var settingsWindow: NSWindow?
    private var authGuideController: InputMonitoringGuidePanelController?
    private var wakeObserver: NSObjectProtocol?
    private var sigtermSource: DispatchSourceSignal?
    private var explicitUserQuit = false
    private var awaitingAuthReopenUntil: Date?
    private var relaunchScheduled = false
    private var viewModel: AppViewModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel = AppViewModel()
        viewModel.onMenuBarLayoutChange = { [weak self] in
            self?.updateStatusItemLayout()
        }
        viewModel.onLowBatteryAlert = { [weak self] event in
            self?.postLowBatteryNotification(event)
        }
        viewModel.onRequestOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }
        viewModel.onRequestClosePopover = { [weak self] in
            self?.closePopover()
        }
        viewModel.onRequestOpenAuthGuide = { [weak self] in
            self?.openInputMonitoringGuidePanel()
        }

        setupStatusItem()
        setupPopover()
        setupWakeObserver()
        setupSigtermHandler()
        requestNotificationAuthorizationIfBundled()
        viewModel.start()

        if CommandLine.arguments.contains("--show-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, let button = self.statusItem.button else { return }
                self.statusPanel.show(relativeTo: button)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        scheduleRelaunchIfNeeded()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        sigtermSource?.cancel()
        sigtermSource = nil
        authGuideController?.close()
        viewModel.stop()
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }

        let hosting = NSHostingView(rootView: MenuBarView(viewModel: viewModel))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        button.subviews.forEach { $0.removeFromSuperview() }
        button.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: button.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: button.bottomAnchor)
        ])
        self.statusHostingView = hosting

        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusItemLayout()
    }

    private func updateStatusItemLayout() {
        guard let hosting = statusHostingView else { return }
        hosting.rootView = MenuBarView(viewModel: viewModel)
        hosting.layoutSubtreeIfNeeded()
        let width = max(28, ceil(hosting.fittingSize.width))
        statusItem.length = width
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        let isRightClick = event.type == .rightMouseUp || event.modifierFlags.contains(.control)
        if isRightClick {
            showContextMenu(anchor: sender)
        } else {
            togglePopover(sender)
        }
    }

    private func showContextMenu(anchor: NSStatusBarButton) {
        let menu = NSMenu()
        let refreshItem = NSMenuItem(title: "刷新电量", action: #selector(contextRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 BattBar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        anchor.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func contextRefresh() {
        viewModel.refreshNow()
    }

    // MARK: - Status Panel (Liquid Glass)

    private func setupPopover() {
        statusPanel = StatusPanelController(
            viewModel: viewModel,
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onQuit: { [weak self] in
                self?.quitApp()
            }
        )
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        statusPanel.toggle(relativeTo: sender)
    }

    private func closePopover() {
        statusPanel.hide()
    }

    // MARK: - Settings Window

    @objc func openSettingsWindow() {
        closePopover()

        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "BattBar 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: SettingsWindowView(viewModel: viewModel))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settingsWindow {
            settingsWindow = nil
        }
    }

    // MARK: - System Wake

    private func setupWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.viewModel.handleSystemWake()
            }
        }
    }

    // MARK: - Notifications

    private var isBundledApp: Bool {
        Bundle.main.bundleURL.path.hasSuffix(".app")
    }

    private func requestNotificationAuthorizationIfBundled() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func postLowBatteryNotification(_ event: LowBatteryAlertEvent) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = "BattBar 低电量提醒"
        content.body = "\(event.deviceName) 当前电量仅剩 \(event.percent)%（低于 \(event.threshold)% 阈值）。"
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "battbar.low.\(event.deviceId)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Auth Guide & Reliable Relaunch

    private func openInputMonitoringGuidePanel() {
        awaitingAuthReopenUntil = Date().addingTimeInterval(600)
        if authGuideController == nil {
            authGuideController = InputMonitoringGuidePanelController(
                onRelaunch: { [weak self] in
                    self?.relaunchAppNow()
                },
                onReRequestAccess: { [weak self] in
                    self?.awaitingAuthReopenUntil = Date().addingTimeInterval(600)
                    self?.viewModel.engine.requestInputMonitoringPermission()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            )
        }
        authGuideController?.show()
    }

    private func setupSigtermHandler() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.scheduleRelaunchIfNeeded()
            NSApp.terminate(nil)
        }
        source.resume()
        self.sigtermSource = source
    }

    private func scheduleRelaunchIfNeeded(force: Bool = false) {
        guard !relaunchScheduled else { return }
        guard isBundledApp else { return }
        let withinAuthWindow = awaitingAuthReopenUntil.map { $0 > Date() } ?? false
        guard force || (!explicitUserQuit && withinAuthWindow) else { return }

        relaunchScheduled = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; sleep 0.25; pgrep -x BattBar >/dev/null || /usr/bin/open \"$2\"",
            "--",
            String(getpid()),
            Bundle.main.bundleURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    func relaunchAppNow() {
        explicitUserQuit = false
        scheduleRelaunchIfNeeded(force: true)
        NSApp.terminate(nil)
    }

    // MARK: - Quit

    @objc private func quitApp() {
        explicitUserQuit = true
        NSApp.terminate(nil)
    }
}
