import AppKit
import QuartzCore
import SwiftUI

final class BattBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Native backdrop sibling leaving hosted SwiftUI controls crisp on top of Liquid Glass.
struct StatusPanelBackdrop: NSViewRepresentable {
    let cornerRadius: CGFloat

    init(cornerRadius: CGFloat = 22) {
        self.cornerRadius = cornerRadius
    }

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            #if compiler(>=6.2)
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            return glass
            #else
            if let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
                let glass = glassClass.init()
                glass.setValue(cornerRadius, forKey: "cornerRadius")
                return glass
            }
            #endif
        }
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        return effect
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

enum HarborPanelInk {
    static let title = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.969, green: 0.976, blue: 0.984, alpha: 1) // #F7F9FB
            : NSColor(red: 0.071, green: 0.106, blue: 0.137, alpha: 1) // #121B23
    })

    static let text = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.847, green: 0.882, blue: 0.910, alpha: 1) // #D8E1E8
            : NSColor(red: 0.208, green: 0.263, blue: 0.322, alpha: 1) // #354352
    })

    static let muted = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.757, green: 0.812, blue: 0.847, alpha: 1) // #C1CFD8
            : NSColor(red: 0.278, green: 0.329, blue: 0.388, alpha: 1) // #475463
    })

    static let track = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(red: 0.639, green: 0.737, blue: 0.757, alpha: 0.24)
            : NSColor(red: 0.251, green: 0.329, blue: 0.341, alpha: 0.16)
    })
}

/// Borderless, non-activating Liquid Glass panel anchored directly below the menu bar status item.
@MainActor
final class StatusPanelController: NSWindowController, NSWindowDelegate {
    private let panelWindow: BattBarPanel
    private let viewModel: AppViewModel
    private let hostingController: NSHostingController<PopoverView>
    private var hostingView: NSView { hostingController.view }
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var outsideMonitor: Any?
    private var localMonitor: Any?
    private var hideWorkItem: DispatchWorkItem?
    private nonisolated(unsafe) var resignObserver: NSObjectProtocol?
    private nonisolated(unsafe) var screenObserver: NSObjectProtocol?
    private weak var anchorButton: NSStatusBarButton?
    private var sessionIsOpen = false
    private var resizeScheduled = false
    private var measuredContentHeight: CGFloat?

    static let panelWidth: CGFloat = 332
    static let cornerRadius: CGFloat = 22
    private static let maxPanelHeight: CGFloat = 540
    private static let entranceDuration: CFTimeInterval = 0.22
    private static let exitDuration: CFTimeInterval = 0.15
    private static let entranceScale: CGFloat = 0.965
    private static let exitScale: CGFloat = 0.978
    private static let motionCurve = CAMediaTimingFunction(controlPoints: 0.18, 0.92, 0.26, 1)

    var isShown: Bool { sessionIsOpen && panelWindow.isVisible }

    init(
        viewModel: AppViewModel,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit

        let initialSize = NSSize(width: Self.panelWidth, height: 240)
        let placeholder = PopoverView(
            viewModel: viewModel,
            onOpenSettings: {},
            onQuit: {},
            onPreferredSizeChanged: {},
            onMeasuredHeight: { _ in }
        )
        let controller = NSHostingController(rootView: placeholder)
        controller.sizingOptions = []
        let hosting = controller.view
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        self.hostingController = controller

        let panel = BattBarPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovable = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.contentView = Self.makeSurface(content: hosting, size: initialSize)
        self.panelWindow = panel

        super.init(window: panel)
        panel.delegate = self

        // Rebind closures now that self is initialized.
        controller.rootView = makePopoverView()

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss(animated: false)
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleResize()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    // MARK: - Surface

    private static func makeSurface(content: NSView, size: NSSize) -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.autoresizingMask = [.width, .height]
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        return container
    }

    // MARK: - Motion

    private func surfaceTransform(scale: CGFloat, layer: CALayer) -> CATransform3D {
        let x = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let y = ((layer.isGeometryFlipped ? 0 : 1) - layer.anchorPoint.y) * layer.bounds.height
        var transform = CATransform3DIdentity
        transform = CATransform3DTranslate(transform, x, y, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        transform = CATransform3DTranslate(transform, -x, -y, 0)
        return transform
    }

    private func applySurfaceScale(_ scale: CGFloat, animated: Bool, duration: CFTimeInterval) {
        guard let layer = panelWindow.contentView?.layer else { return }
        let from = animated ? (layer.presentation()?.transform ?? layer.transform) : layer.transform
        let target = surfaceTransform(scale: scale, layer: layer)
        layer.removeAnimation(forKey: "surfaceScale")

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = target
        CATransaction.commit()

        guard animated, !CATransform3DEqualToTransform(from, target) else { return }
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: target)
        animation.duration = duration
        animation.timingFunction = Self.motionCurve
        layer.add(animation, forKey: "surfaceScale")
    }

    // MARK: - Layout

    private func makePopoverView() -> PopoverView {
        PopoverView(
            viewModel: viewModel,
            onOpenSettings: onOpenSettings,
            onQuit: onQuit,
            onPreferredSizeChanged: { [weak self] in
                self?.scheduleResize()
            },
            onMeasuredHeight: { [weak self] height in
                guard let self, height > 0 else { return }
                let previous = self.measuredContentHeight ?? 0
                if abs(height - previous) > 0.5 {
                    self.measuredContentHeight = height
                    self.scheduleResize()
                }
            }
        )
    }

    private func measuredHeight(maxHeight: CGFloat) -> CGFloat {
        hostingView.layoutSubtreeIfNeeded()
        let swiftUIHeight = ceil(hostingController.sizeThatFits(in: NSSize(width: Self.panelWidth, height: maxHeight)).height)
        let measured = ceil(measuredContentHeight ?? 0)
        let best = (measured > 100 && measured <= maxHeight) ? max(swiftUIHeight, measured) : swiftUIHeight
        return max(140, min(best, maxHeight))
    }

    private func anchoredFrame(relativeTo button: NSStatusBarButton) -> NSRect? {
        guard let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return nil }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = screen.visibleFrame
        let inset: CGFloat = 8
        let maxHeight = min(Self.maxPanelHeight, max(140, visible.height - 2 * inset))
        let width = Self.panelWidth
        let height = measuredHeight(maxHeight: maxHeight)
        let left = visible.minX + inset
        let right = max(left, visible.maxX - width - inset)
        let x = min(max(buttonRect.midX - width / 2, left), right)
        let top = buttonRect.minY - inset
        let y = max(visible.minY + inset, min(top - height, visible.maxY - inset - height))
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func applyFrameLockstep(_ frame: NSRect) {
        panelWindow.setFrame(frame, display: false, animate: false)
        if let container = panelWindow.contentView {
            container.frame = NSRect(origin: .zero, size: frame.size)
            hostingView.frame = container.bounds
            container.layoutSubtreeIfNeeded()
        }
        panelWindow.invalidateShadow()
    }

    func scheduleResize() {
        guard sessionIsOpen, !resizeScheduled else { return }
        resizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeScheduled = false
            guard self.sessionIsOpen, let button = self.anchorButton,
                  let frame = self.anchoredFrame(relativeTo: button),
                  frame != self.panelWindow.frame else { return }
            self.applyFrameLockstep(frame)
        }
    }

    // MARK: - Show / Hide

    func toggle(relativeTo button: NSStatusBarButton) {
        if isShown {
            hide()
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton) {
        guard !isShown else { return }
        if hideWorkItem != nil { finishHiding() }
        viewModel.refreshPermissionStatus()
        viewModel.refreshOnPopoverOpen()
        hostingController.rootView = makePopoverView()
        hostingView.layoutSubtreeIfNeeded()
        guard let frame = anchoredFrame(relativeTo: button) else { return }
        anchorButton = button
        sessionIsOpen = true
        applyFrameLockstep(frame)

        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        applySurfaceScale(animate ? Self.entranceScale : 1, animated: false, duration: 0)
        panelWindow.alphaValue = animate ? 0 : 1
        panelWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sessionIsOpen else { return }
            self.scheduleResize()
        }
        guard sessionIsOpen else { return }

        if animate {
            applySurfaceScale(1, animated: true, duration: Self.entranceDuration)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.entranceDuration
                context.timingFunction = Self.motionCurve
                panelWindow.animator().alphaValue = 1
            }
        }
        installMonitors()
    }

    func hide() {
        dismiss(animated: true)
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss(animated: false)
    }

    private func dismiss(animated: Bool) {
        guard sessionIsOpen else { return }
        sessionIsOpen = false
        removeMonitors()
        guard animated, panelWindow.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishHiding()
            return
        }
        applySurfaceScale(Self.exitScale, animated: true, duration: Self.exitDuration)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.exitDuration
            context.timingFunction = Self.motionCurve
            panelWindow.animator().alphaValue = 0
        }
        let work = DispatchWorkItem { [weak self] in self?.finishHiding() }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.exitDuration + 0.02, execute: work)
    }

    private func finishHiding() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        panelWindow.orderOut(nil)
        panelWindow.alphaValue = 1
        applySurfaceScale(1, animated: false, duration: 0)
        anchorButton = nil
    }

    // MARK: - Event Monitors

    private func installMonitors() {
        removeMonitors()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            let point = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self, self.isShown else { return }
                if self.isPointInStatusItem(point) || self.panelWindow.frame.contains(point) { return }
                self.hide()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask.union(.keyDown)) { [weak self] event in
            guard let self, self.isShown else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53, self.panelWindow.isKeyWindow else { return event }
                self.hide()
                return nil
            }
            if self.isPointInStatusItem(NSEvent.mouseLocation) { return event }
            if event.window !== self.panelWindow { self.hide() }
            return event
        }
    }

    private func removeMonitors() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        outsideMonitor = nil
        localMonitor = nil
    }

    private func isPointInStatusItem(_ point: NSPoint) -> Bool {
        guard let button = anchorButton, let window = button.window else { return false }
        return window.convertToScreen(button.convert(button.bounds, to: nil)).contains(point)
    }
}
