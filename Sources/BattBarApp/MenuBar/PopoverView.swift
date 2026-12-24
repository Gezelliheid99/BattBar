import AppKit
import BattBarCore
import SwiftUI

struct PopoverView: View {
    let viewModel: AppViewModel
    let onOpenSettings: () -> Void
    let onQuit: () -> Void
    var onPreferredSizeChanged: () -> Void = {}
    var onMeasuredHeight: (CGFloat) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: StatusPanelController.cornerRadius, style: .continuous)

        VStack(spacing: 0) {
            header
            if !viewModel.hasInputMonitoringAccess {
                permissionBanner
            }
            if viewModel.isReconnecting {
                reconnectBanner
            }
            deviceList
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                .frame(height: 0.75)
                .padding(.horizontal, 14)
            footer
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { onMeasuredHeight(proxy.size.height) }
                    .onChange(of: proxy.size.height) { _, newHeight in
                        onMeasuredHeight(newHeight)
                    }
            }
        )
        .frame(width: StatusPanelController.panelWidth, alignment: .top)
        .background {
            if colorScheme == .dark {
                shape.inset(by: 0.5).fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.14, blue: 0.17).opacity(0.78),
                            Color(red: 0.09, green: 0.11, blue: 0.14).opacity(0.82)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                shape.inset(by: 0.5).fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.78),
                            Color.white.opacity(0.72)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .background {
            StatusPanelBackdrop(cornerRadius: StatusPanelController.cornerRadius)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay {
            if colorScheme == .dark {
                shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
            } else {
                ZStack {
                    shape.strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                    shape.inset(by: 0.8).strokeBorder(Color.white.opacity(0.72), lineWidth: 0.9)
                }
            }
        }
        .clipShape(shape)
        .onChange(of: viewModel.expandedDeviceId) { _, _ in
            onPreferredSizeChanged()
        }
        .onChange(of: viewModel.popoverDevices.count) { _, _ in
            onPreferredSizeChanged()
        }
        .onChange(of: viewModel.hasInputMonitoringAccess) { _, _ in
            onPreferredSizeChanged()
        }
        .onChange(of: viewModel.isReconnecting) { _, _ in
            onPreferredSizeChanged()
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("BattBar")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(HarborPanelInk.title)
                Text("\(viewModel.onlinePopoverCount) 在线")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(HarborPanelInk.muted)
            }
            Spacer()
            Button {
                viewModel.refreshNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5, weight: .semibold))
                    .rotationEffect(.degrees(viewModel.isRefreshing ? 360 : 0))
                    .animation(
                        viewModel.isRefreshing ? .linear(duration: 0.72) : .default,
                        value: viewModel.isRefreshing
                    )
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
                        )
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(HarborPanelInk.text)
            .help("手动刷新电量")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var permissionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 12, weight: .semibold))
            Text("需要开启「输入监控」权限以读取 2.4G 键鼠电量")
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("前往授权") {
                viewModel.requestInputMonitoringPermission()
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(nsColor: .systemOrange))
            .controlSize(.mini)
        }
        .foregroundStyle(Color(nsColor: .systemOrange))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .systemOrange).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .systemOrange).opacity(0.32), lineWidth: 0.8))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var reconnectBanner: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.mini)
            Text("正在唤醒重连 2.4G 与蓝牙设备…")
                .font(.system(size: 11, weight: .medium))
            Spacer()
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.8))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var deviceList: some View {
        let visible = viewModel.popoverDevices
        let content = deviceListContent(visible: visible)

        return Group {
            if visible.count > 6 {
                ScrollView {
                    content
                }
                .frame(height: 380)
            } else {
                content
            }
        }
    }

    private func deviceListContent(visible: [BatteryDeviceState]) -> some View {
        let groups: [DeviceTransport] = [.usb24g, .bluetooth, .system]

        return VStack(alignment: .leading, spacing: 2) {
            if viewModel.devices.isEmpty {
                VStack(spacing: 8) {
                    Text("正在自动扫描已连接设备…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(HarborPanelInk.text)
                    Button("立即刷新") {
                        viewModel.refreshNow()
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else if visible.isEmpty {
                Text("所有设备均在「隐藏」栏")
                    .font(.system(size: 11.5))
                    .foregroundStyle(HarborPanelInk.text)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                ForEach(groups, id: \.self) { transport in
                    let items = visible.filter { $0.transport == transport }
                    if !items.isEmpty {
                        HStack {
                            Text(DeviceIcons.transportGroupTitle(for: transport))
                            Spacer()
                            Text("\(items.count)")
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(HarborPanelInk.muted)
                        .padding(.horizontal, 6)
                        .padding(.top, 8)
                        .padding(.bottom, 3)

                        ForEach(items) { device in
                            PopoverDeviceRow(
                                device: device,
                                displayName: viewModel.displayName(for: device),
                                symbolName: viewModel.iconSymbol(for: device),
                                isLow: viewModel.isLowForAlert(device),
                                isExpanded: viewModel.expandedDeviceId == device.deviceId,
                                onToggleExpand: {
                                    if viewModel.expandedDeviceId == device.deviceId {
                                        viewModel.expandedDeviceId = nil
                                    } else {
                                        viewModel.expandedDeviceId = device.deviceId
                                    }
                                    onPreferredSizeChanged()
                                }
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var footer: some View {
        HStack {
            Button(action: onOpenSettings) {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .medium))
                    Text("设置")
                        .font(.system(size: 12, weight: .semibold))
                    Text("⌘,")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(HarborPanelInk.muted)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(HarborPanelInk.text)

            Spacer()

            Menu {
                Button("重新加载协议") {
                    viewModel.reloadProtocols()
                }
                Button("关于 BattBar") {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "BattBar",
                        .applicationVersion: "1.0.0",
                        .credits: NSAttributedString(string: "轻量原生 macOS 无线外设电量状态栏工具")
                    ])
                }
                Divider()
                Button("退出 BattBar") {
                    onQuit()
                }
                .keyboardShortcut("q", modifiers: .command)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HarborPanelInk.text)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("更多操作")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

private struct PopoverDeviceRow: View {
    let device: BatteryDeviceState
    let displayName: String
    let symbolName: String
    let isLow: Bool
    let isExpanded: Bool
    let onToggleExpand: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var isOnline: Bool { device.reading.online != false }
    private var isCharging: Bool { isOnline && device.reading.charging == true }
    private var percent: Int? { device.displayPercent }

    private var barColor: Color {
        if isCharging { return Color(nsColor: .systemGreen) }
        if isLow { return Color(nsColor: .systemRed) }
        if let percent, percent < 40 { return Color(nsColor: .systemOrange) }
        return Color(nsColor: .systemGreen)
    }

    private var hasEarbudColumns: Bool {
        guard isOnline, let earbuds = device.earbuds else { return false }
        return earbuds.leftPercent != nil || earbuds.rightPercent != nil || earbuds.casePercent != nil
    }

    private var iconBackground: Color {
        if isLow { return Color(nsColor: .systemRed).opacity(0.13) }
        if isCharging && !hasEarbudColumns { return Color(nsColor: .systemGreen).opacity(0.15) }
        return colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055)
    }

    private var iconForeground: Color {
        if isLow { return Color(nsColor: .systemRed) }
        if isCharging && !hasEarbudColumns { return Color(nsColor: .systemGreen) }
        return HarborPanelInk.title
    }

    private var rowBackground: Color {
        if isLow { return Color(nsColor: .systemRed).opacity(0.09) }
        return .clear
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(spacing: 8) {
                    Image(systemName: symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(iconForeground)
                        .frame(width: 24, height: 24)
                        .background(iconBackground, in: RoundedRectangle(cornerRadius: 7))

                    Text(displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(HarborPanelInk.title)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if let earbuds = device.earbuds, hasEarbudColumns {
                        HStack(spacing: 6) {
                            earbudTriColumns(earbuds)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(HarborPanelInk.muted)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        }
                    } else {
                        HStack(spacing: 6) {
                            miniProgressBar
                            percentReadout
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(HarborPanelInk.muted)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                technicalDrawer
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 10))
        .opacity(isOnline ? 1.0 : 0.56)
    }

    private func earbudTriColumns(_ earbuds: EarbudBattery) -> some View {
        var slots: [(label: String, percent: Int?, charging: Bool?)] = []
        if earbuds.leftPercent != nil || earbuds.rightPercent != nil {
            slots.append(("L", earbuds.leftPercent, earbuds.leftCharging))
            slots.append(("R", earbuds.rightPercent, earbuds.rightCharging))
        }
        if earbuds.casePercent != nil {
            slots.append(("盒", earbuds.casePercent, earbuds.caseCharging))
        }

        return HStack(spacing: 8) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                earbudMiniColumn(label: slot.label, percent: slot.percent, charging: slot.charging)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func earbudMiniColumn(label: String, percent: Int?, charging: Bool?) -> some View {
        let slotCharging = isOnline && charging == true
        let ratio = max(0, min(1, Double(percent ?? 0) / 100.0))
        let fill: Color = {
            if slotCharging { return Color(nsColor: .systemGreen) }
            guard let percent else { return HarborPanelInk.muted }
            if percent < 20 { return Color(nsColor: .systemRed) }
            if percent < 40 { return Color(nsColor: .systemOrange) }
            return Color(nsColor: .systemGreen)
        }()

        return VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                Text(percent.map(String.init) ?? "--")
                    .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(HarborPanelInk.title)
                if percent != nil {
                    Text("%")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(HarborPanelInk.muted)
                }
            }
            .lineLimit(1)

            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(HarborPanelInk.muted)
                if slotCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(Color(nsColor: .systemGreen))
                }
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(HarborPanelInk.track)
                        .frame(width: 18, height: 3)
                    Capsule()
                        .fill(fill)
                        .frame(width: 18 * ratio, height: 3)
                }
            }
            .lineLimit(1)
        }
        .frame(width: 44, alignment: .trailing)
    }

    private var miniProgressBar: some View {
        let ratio = isOnline ? max(0, min(1, Double(percent ?? 0) / 100.0)) : 0
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(HarborPanelInk.track)
                .frame(width: 34, height: 4)
            Capsule()
                .fill(barColor)
                .frame(width: 34 * ratio, height: 4)
        }
    }

    @ViewBuilder
    private var percentReadout: some View {
        if !isOnline {
            Text("离线")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HarborPanelInk.muted)
                .frame(minWidth: 34, alignment: .trailing)
        } else if let percent {
            HStack(spacing: 1.5) {
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                }
                Text("\(percent)%")
                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(
                isLow ? Color(nsColor: .systemRed) : (isCharging ? Color(nsColor: .systemGreen) : HarborPanelInk.title)
            )
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 36, alignment: .trailing)
        } else {
            Text("读取中…")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(HarborPanelInk.muted)
                .frame(minWidth: 44, alignment: .trailing)
        }
    }

    private var technicalDrawer: some View {
        VStack(spacing: 3) {
            drawerLine("设备 ID", device.deviceId)
            drawerLine("VID:PID", device.vidPidHex ?? device.transport.rawValue.uppercased())
            drawerLine("协议层级", "\(device.protocolId ?? "--")（\(DeviceIcons.protocolTierLabel(for: device.protocolTier))）")
            drawerLine("更新时间", DeviceIcons.relativeAgeString(from: device.updatedAt))
            if let note = device.statusNote, !note.isEmpty {
                drawerLine("备注", note)
            }
        }
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(HarborPanelInk.text)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.07), lineWidth: 0.7)
        )
        .padding(.leading, 32)
        .padding(.top, 6)
    }

    private func drawerLine(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
                .foregroundStyle(HarborPanelInk.muted)
            Spacer()
            Text(value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
