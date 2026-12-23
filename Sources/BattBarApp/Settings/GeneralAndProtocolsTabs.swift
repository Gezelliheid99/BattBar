import BattBarCore
import SwiftUI

// MARK: - Tab 2: 通用与提醒

struct GeneralTab: View {
    let viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                groupCard {
                    settingsRow(
                        title: "开机自启",
                        subtitle: viewModel.loginItemMessage ?? "登录 macOS 后自动驻留状态栏（默认关闭）。"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.config.general.launchAtLogin },
                            set: { viewModel.setLaunchAtLogin($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }

                    Divider().opacity(0.5)

                    settingsRow(
                        title: "睡眠唤醒自动刷新",
                        subtitle: "唤醒后自动重新发现接收器并刷新蓝牙设备电量。"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.config.general.wakeAutoRefresh },
                            set: { viewModel.setWakeAutoRefresh($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }

                    Divider().opacity(0.5)

                    settingsRow(
                        title: "轮询间隔",
                        subtitle: "平衡电量更新及时性与后台功耗。"
                    ) {
                        Picker("", selection: Binding(
                            get: { viewModel.config.general.pollIntervalSeconds },
                            set: { viewModel.setPollInterval($0) }
                        )) {
                            Text("每 30 秒").tag(30)
                            Text("每 60 秒（推荐）").tag(60)
                            Text("每 2 分钟").tag(120)
                            Text("每 5 分钟").tag(300)
                        }
                        .labelsHidden()
                        .frame(width: 152)
                    }
                }

                groupCard {
                    settingsRow(
                        title: "低电量通知",
                        subtitle: "任一在线设备低于阈值时发送系统通知。"
                    ) {
                        HStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Slider(
                                    value: Binding(
                                        get: { Double(viewModel.config.alerts.lowBatteryThreshold) },
                                        set: { viewModel.setLowBatteryThreshold(Int($0.rounded())) }
                                    ),
                                    in: 5...40,
                                    step: 1
                                )
                                .frame(width: 112)

                                Text("\(viewModel.config.alerts.lowBatteryThreshold)%")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .frame(width: 34, alignment: .trailing)
                            }
                            .disabled(!viewModel.config.alerts.lowBatteryEnabled)
                            .opacity(viewModel.config.alerts.lowBatteryEnabled ? 1.0 : 0.4)

                            Toggle("", isOn: Binding(
                                get: { viewModel.config.alerts.lowBatteryEnabled },
                                set: { viewModel.setLowBatteryEnabled($0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }

                    Divider().opacity(0.5)

                    settingsRow(
                        title: "状态栏低电量高亮",
                        subtitle: "低于阈值时以静态红色显示图标与数字，避免持续闪烁打扰。"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.config.menuBar.lowBatteryHighlight },
                            set: { viewModel.setLowBatteryHighlight($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }

                    Divider().opacity(0.5)

                    settingsRow(
                        title: "每次放电周期仅提醒一次",
                        subtitle: "避免同一低电量设备重复弹窗，重新充电后自动重置。"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.config.alerts.notifyOncePerDischarge },
                            set: { viewModel.setNotifyOncePerDischarge($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }

                    Divider().opacity(0.5)

                    settingsRow(
                        title: "充电中静音",
                        subtitle: "设备正在充电时不触发低电量提醒与状态栏告警色。"
                    ) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.config.alerts.muteWhileCharging },
                            set: { viewModel.setMuteWhileCharging($0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                }
            }
        }
    }

    private func groupCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

// MARK: - Tab 3: 设备与协议

struct ProtocolsTab: View {
    let viewModel: AppViewModel
    @State private var probeExpanded: Bool = false

    private let probeCommands: [String] = [
        "battbar-probe list --json",
        "battbar-probe inspect --device 24ae:1417 --watch 15 --json",
        "battbar-probe send --device 24ae:1417 --report-id 0x06 --hex \"00\" --confirm-write",
        "battbar-probe test ~/.config/battbar/protocols/rapoo-hid.json"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                statusBanner
                if !viewModel.unmatchedDevices.isEmpty {
                    unmatchedDevicesCard
                }
                protocolList
                probeAccordion
            }
        }
    }

    private var statusBanner: some View {
        let deviceCount = viewModel.devices.count
        let invalidCount = viewModel.protocols.filter { $0.error != nil }.count
        let summaryTitle = invalidCount > 0
            ? "已识别 \(deviceCount) 台设备 · \(invalidCount) 个协议包异常"
            : "已识别 \(deviceCount) 台设备 · \(viewModel.protocols.count) 个协议已载入"

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle)
                    .font(.system(size: 13, weight: .bold))
                Text("内置支持 Apple 与标准蓝牙设备，外部声明式 JSON 协议支持手动重载。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 7) {
                Button("重新加载协议") {
                    viewModel.reloadProtocols()
                }
                Button("打开协议目录") {
                    viewModel.openProtocolsDirectory()
                }
                Button("导入剪贴板 JSON") {
                    viewModel.importProtocolFromClipboard()
                }
                Button("导入协议 JSON") {
                    viewModel.importProtocolJSON()
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }

    private var unmatchedDevicesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .systemOrange))
                Text("未适配设备一键采集")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Text("\(viewModel.unmatchedDevices.count) 台")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ForEach(viewModel.unmatchedDevices, id: \.deviceId) { device in
                let isCapturing = viewModel.capturingDeviceKey == device.deviceId
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.product?.isEmpty == false ? device.product! : device.vidPidHex)
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(device.vidPidHex) · \(device.deviceId)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.captureAndCopyAdaptationPrompt(for: device)
                    } label: {
                        HStack(spacing: 5) {
                            if isCapturing {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("采集中…")
                            } else {
                                Text("采集信息并复制给 AI")
                            }
                        }
                    }
                    .controlSize(.small)
                    .disabled(viewModel.capturingDeviceKey != nil)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(nsColor: .systemOrange).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .systemOrange).opacity(0.28), lineWidth: 0.8))
    }

    private var protocolList: some View {
        VStack(spacing: 7) {
            if viewModel.protocols.isEmpty {
                Text("暂无已加载协议。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                ForEach(viewModel.protocols) { proto in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(proto.displayName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                protocolBadge(for: proto)
                            }
                            Text(proto.error ?? protocolSubtitle(proto))
                                .font(.system(size: 11))
                                .foregroundStyle(proto.error != nil ? Color(nsColor: .systemRed) : .secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        if proto.error == nil {
                            Toggle("", isOn: Binding(
                                get: { !viewModel.config.protocols.disabledIds.contains(proto.id) },
                                set: { viewModel.toggleProtocol(id: proto.id, enabled: $0) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
                }
            }
        }
    }

    private func protocolBadge(for proto: LoadedProtocolInfo) -> some View {
        let label: String
        let color: Color
        if proto.error != nil {
            label = "异常"
            color = Color(nsColor: .systemRed)
        } else if proto.status == "draft" {
            label = "待校准"
            color = Color(nsColor: .systemOrange)
        } else if proto.tier == .builtIn {
            label = "内置"
            color = Color(nsColor: .systemGreen)
        } else {
            label = "已就绪"
            color = Color(nsColor: .systemGreen)
        }
        return Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func protocolSubtitle(_ proto: LoadedProtocolInfo) -> String {
        let tierText = proto.tier == .builtIn ? "内置驱动" : "外部 JSON 协议"
        if let path = proto.sourcePath {
            return "\(tierText) · \(URL(fileURLWithPath: path).lastPathComponent)"
        }
        return "\(tierText) · ID: \(proto.id)"
    }

    private var probeAccordion: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    probeExpanded.toggle()
                }
            } label: {
                HStack {
                    Text("开发者与 AI 探测工具 (battbar-probe)")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(probeExpanded ? "收起 ▴" : "展开 4 个命令 ▾")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if probeExpanded {
                VStack(spacing: 6) {
                    ForEach(probeCommands, id: \.self) { cmd in
                        HStack(spacing: 10) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                Text(cmd)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(white: 0.9))
                                    .textSelection(.enabled)
                            }
                            Button("复制") {
                                viewModel.copyToClipboard(cmd)
                            }
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.08, green: 0.1, blue: 0.14), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8))
    }
}
