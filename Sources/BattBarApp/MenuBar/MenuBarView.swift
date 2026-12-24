import BattBarCore
import SwiftUI

struct MenuBarView: View {
    let viewModel: AppViewModel

    var body: some View {
        let shown = viewModel.shownDevices
        let style = viewModel.config.menuBar.style

        HStack(spacing: style == .pill ? 5 : 7) {
            if shown.isEmpty {
                Image(systemName: "battery.100")
                    .font(.system(size: 13, weight: .medium))
                    .symbolRenderingMode(.monochrome)
            } else {
                ForEach(shown) { device in
                    MenuBarDeviceChip(
                        device: device,
                        style: style,
                        displayName: viewModel.displayName(for: device),
                        symbolName: viewModel.iconSymbol(for: device),
                        isLow: viewModel.isLowForMenuBar(device),
                        isReconnecting: viewModel.isReconnecting
                    )
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct MenuBarDeviceChip: View {
    let device: BatteryDeviceState
    let style: MenuBarStyle
    let displayName: String
    let symbolName: String
    let isLow: Bool
    let isReconnecting: Bool

    private var isOnline: Bool { device.reading.online != false }
    private var isCharging: Bool { isOnline && device.reading.charging == true }
    private var percent: Int? { device.displayPercent }

    private var percentText: String {
        guard isOnline, let percent else { return "--" }
        return "\(percent)%"
    }

    private var tintColor: Color {
        if isLow { return Color(nsColor: .systemRed) }
        if isCharging { return Color(nsColor: .systemGreen) }
        return .primary
    }

    private var chipOpacity: Double {
        if !isOnline { return 0.44 }
        if isReconnecting { return 0.52 }
        return 1.0
    }

    var body: some View {
        content
            .foregroundStyle(tintColor)
            .opacity(chipOpacity)
            .help(DeviceIcons.tooltipText(for: device, displayName: displayName))
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .nativeMinimal:
            HStack(spacing: 3) {
                Image(systemName: symbolName)
                    .font(.system(size: 12, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                Text(percentText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                }
            }
        case .pill:
            HStack(spacing: 3) {
                Image(systemName: symbolName)
                    .font(.system(size: 11, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                Text(percentText)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(pillBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(pillBorder, lineWidth: 0.75))
        case .bar:
            HStack(spacing: 3) {
                Image(systemName: symbolName)
                    .font(.system(size: 11.5, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                miniBar
                Text(percentText)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                }
            }
        case .stacked:
            VStack(spacing: 0.5) {
                Image(systemName: symbolName)
                    .font(.system(size: 9.5, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                Text(percentText)
                    .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                    .lineLimit(1)
            }
            .frame(minWidth: 24)
        }
    }

    private var miniBar: some View {
        let ratio = isOnline ? max(0, min(1, Double(percent ?? 0) / 100.0)) : 0
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(tintColor.opacity(0.85), lineWidth: 1)
                .frame(width: 17, height: 7)
            RoundedRectangle(cornerRadius: 1)
                .fill(tintColor)
                .frame(width: max(0, 13 * ratio), height: 3.5)
                .padding(.leading, 2)
        }
    }

    private var pillBackground: Color {
        if isLow { return Color(nsColor: .systemRed).opacity(0.12) }
        if isCharging { return Color(nsColor: .systemGreen).opacity(0.14) }
        return Color.primary.opacity(0.06)
    }

    private var pillBorder: Color {
        if isLow { return Color(nsColor: .systemRed).opacity(0.28) }
        if isCharging { return Color(nsColor: .systemGreen).opacity(0.28) }
        return Color.primary.opacity(0.1)
    }
}
