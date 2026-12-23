import AppKit
import BattBarCore
import Foundation
import SwiftUI

@MainActor
final class InputMonitoringGuidePanelController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let onRelaunch: () -> Void
    private let onReRequestAccess: () -> Void

    init(
        onRelaunch: @escaping () -> Void,
        onReRequestAccess: @escaping () -> Void
    ) {
        self.onRelaunch = onRelaunch
        self.onReRequestAccess = onReRequestAccess
        super.init()
    }

    func show() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 392),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "开启「输入监控」权限"
        newWindow.level = .normal
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self

        let view = InputMonitoringGuideView(
            onOpenInFinder: {
                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            },
            onRelaunch: { [weak self] in
                self?.onRelaunch()
            },
            onResetTCC: { [weak self] in
                self?.resetListenEventAndReopen()
            },
            onDragEnded: { [weak self] in
                self?.hideAndFocusSystemSettings()
            }
        )
        newWindow.contentViewController = NSHostingController(rootView: view)

        // Position slightly left of center so System Settings remains easy to drag into.
        if let screen = NSScreen.main?.visibleFrame {
            let x = max(screen.minX + 40, screen.midX - 420)
            let y = screen.midY - 140
            newWindow.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            newWindow.center()
        }

        self.window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        if let obj = notification.object as? NSWindow, obj === window {
            window = nil
        }
    }

    private func hideAndFocusSystemSettings() {
        close()
        NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .first?
            .activate(options: [.activateAllWindows])
    }

    private func resetListenEventAndReopen() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.battbar.app"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ListenEvent", bundleID]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()

        onReRequestAccess()
    }
}

private struct InputMonitoringGuideView: View {
    let onOpenInFinder: () -> Void
    let onRelaunch: () -> Void
    let onResetTCC: () -> Void
    let onDragEnded: () -> Void

    @State private var resetFeedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("拖放完成授权（无需在访达中查找）")
                    .font(.system(size: 13.5, weight: .bold))
                Text("macOS 要求「输入监控」权限以读取 2.4G 无线键鼠电量。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            DraggableAppBundleView(bundleURL: Bundle.main.bundleURL, onDragEnded: onDragEnded)
                .frame(height: 82)

            VStack(alignment: .leading, spacing: 8) {
                stepRow(
                    number: "1",
                    title: "将上方 BattBar.app 卡片拖入「输入监控」列表",
                    detail: "按住卡片不放，直接拖到系统设置的列表中松开即可。"
                )
                stepRow(
                    number: "2",
                    title: "打开开关，必要时允许「退出并重新打开」",
                    detail: "点击后 BattBar 会自动重新启动；也可点击下方按钮手动重启。"
                )
            }

            if let resetFeedback {
                Text(resetFeedback)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(nsColor: .systemGreen))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .systemGreen).opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            }

            HStack(spacing: 8) {
                Button("在 Finder 中打开", action: onOpenInFinder)
                Spacer()
                Button("已完成授权，立即重启 BattBar", action: onRelaunch)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.regular)

            Divider().opacity(0.5)

            HStack {
                Spacer()
                Button("已勾选仍无权限？重置授权记录") {
                    onResetTCC()
                    resetFeedback = "已重置 BattBar 的输入监控记录，请重新拖入并开启开关。"
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(number)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor, in: Circle())
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct DraggableAppBundleView: NSViewRepresentable {
    let bundleURL: URL
    let onDragEnded: () -> Void

    func makeNSView(context: Context) -> DraggableAppCardNSView {
        let view = DraggableAppCardNSView(bundleURL: bundleURL)
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: DraggableAppCardNSView, context: Context) {
        nsView.bundleURL = bundleURL
        nsView.onDragEnded = onDragEnded
    }
}

private final class DraggableAppCardNSView: NSView, NSDraggingSource {
    var bundleURL: URL
    var onDragEnded: (() -> Void)?
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private var mouseDownEvent: NSEvent?

    init(bundleURL: URL) {
        self.bundleURL = bundleURL
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSCursor.openHand.set()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        NSCursor.closedHand.set()
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
        if isHovered {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startEvent = mouseDownEvent else { return }
        let dx = event.locationInWindow.x - startEvent.locationInWindow.x
        let dy = event.locationInWindow.y - startEvent.locationInWindow.y
        guard hypot(dx, dy) >= 4 else { return }

        let item = NSDraggingItem(pasteboardWriter: bundleURL as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: bundleURL.path)
        icon.size = NSSize(width: 52, height: 52)
        let dragOrigin = convert(startEvent.locationInWindow, from: nil)
        let dragFrame = NSRect(x: dragOrigin.x - 26, y: dragOrigin.y - 26, width: 52, height: 52)
        item.setDraggingFrame(dragFrame, contents: icon)

        mouseDownEvent = nil
        beginDraggingSession(with: [item], event: startEvent, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        NSCursor.arrow.set()
        onDragEnded?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let cardRect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: cardRect, xRadius: 12, yRadius: 12)

        let bg = isHovered ? NSColor.controlAccentColor.withAlphaComponent(0.11) : NSColor.controlAccentColor.withAlphaComponent(0.06)
        bg.setFill()
        path.fill()

        let stroke = isHovered ? NSColor.controlAccentColor.withAlphaComponent(0.75) : NSColor.controlAccentColor.withAlphaComponent(0.45)
        stroke.setStroke()
        path.lineWidth = 1.5
        path.setLineDash([5, 4], count: 2, phase: 0)
        path.stroke()

        let icon = NSWorkspace.shared.icon(forFile: bundleURL.path)
        let iconSize: CGFloat = 46
        let iconRect = NSRect(x: 16, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
        icon.draw(in: iconRect)

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .bold),
            .foregroundColor: NSColor.labelColor
        ]
        let title = bundleURL.lastPathComponent as NSString
        title.draw(at: NSPoint(x: 74, y: bounds.midY + 4), withAttributes: titleAttrs)

        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let hint = "按住此卡片，直接拖到系统设置「输入监控」列表中" as NSString
        hint.draw(at: NSPoint(x: 74, y: bounds.midY - 16), withAttributes: hintAttrs)
    }
}
