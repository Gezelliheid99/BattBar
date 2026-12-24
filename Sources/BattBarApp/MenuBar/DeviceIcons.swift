import BattBarCore
import Foundation
import SwiftUI

enum DeviceIcons {
    static func symbolName(for category: DeviceCategory, override iconName: String? = nil) -> String {
        if let iconName, !iconName.isEmpty {
            switch iconName.lowercased() {
            case "keyboard": return "keyboard"
            case "mouse": return "computermouse"
            case "airpods", "earbuds": return "airpodspro"
            case "laptop": return "laptopcomputer"
            case "headphones": return "headphones"
            case "trackpad": return "rectangle.and.hand.point.up.left"
            case "gamepad": return "gamecontroller"
            default:
                if NSImage(systemSymbolName: iconName, accessibilityDescription: nil) != nil {
                    return iconName
                }
            }
        }
        switch category {
        case .keyboard: return "keyboard"
        case .mouse: return "computermouse"
        case .earbuds: return "airpodspro"
        case .headphones: return "headphones"
        case .laptop: return "laptopcomputer"
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .gamepad: return "gamecontroller"
        case .accessory: return "battery.100"
        }
    }

    static func transportGroupTitle(for transport: DeviceTransport) -> String {
        switch transport {
        case .usb24g: return "2.4G 无线"
        case .bluetooth: return "蓝牙"
        case .system: return "本机与 Apple"
        }
    }

    static func protocolTierLabel(for tier: ProtocolTier?) -> String {
        switch tier {
        case .builtIn: return "内置驱动"
        case .jsonPack: return "外部 JSON"
        case nil: return "未匹配"
        }
    }

    static func relativeAgeString(from date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 5 { return "刚刚" }
        if elapsed < 60 { return "\(elapsed)s 前" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        return "\(hours) 小时前"
    }

    static func tooltipText(for device: BatteryDeviceState, displayName: String) -> String {
        if let earbuds = device.earbuds, device.reading.online != false {
            var parts: [String] = []
            if let l = earbuds.leftPercent {
                parts.append("左 \(l)%\(earbuds.leftCharging == true ? "⚡" : "")")
            }
            if let r = earbuds.rightPercent {
                parts.append("右 \(r)%\(earbuds.rightCharging == true ? "⚡" : "")")
            }
            if let c = earbuds.casePercent {
                parts.append("盒 \(c)%\(earbuds.caseCharging == true ? "⚡" : "")")
            }
            if !parts.isEmpty {
                return "\(displayName)：\(parts.joined(separator: " · "))"
            }
        }
        if device.reading.online == false {
            return "\(displayName)：离线"
        }
        if let pct = device.displayPercent {
            let suffix = device.reading.charging == true ? "（充电中）" : ""
            return "\(displayName)：\(pct)%\(suffix)"
        }
        return "\(displayName)：--"
    }

    static func menuBarEstimatedWidth(deviceCount: Int, style: MenuBarStyle) -> Int {
        guard deviceCount > 0 else { return 24 }
        let perItem: Int
        switch style {
        case .nativeMinimal: perItem = 47
        case .pill: perItem = 56
        case .bar: perItem = 66
        case .stacked: perItem = 30
        }
        return deviceCount * perItem + (deviceCount - 1) * 6
    }

    static func isMenuBarWidthWarning(deviceCount: Int, style: MenuBarStyle) -> Bool {
        deviceCount >= 3 || menuBarEstimatedWidth(deviceCount: deviceCount, style: style) > 180
    }
}

enum LaneKey: String, CaseIterable, Identifiable, Sendable {
    case shown
    case popover
    case hidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shown: return "常驻状态栏"
        case .popover: return "仅下拉面板"
        case .hidden: return "隐藏"
        }
    }

    var shortLabel: String {
        switch self {
        case .shown: return "常驻"
        case .popover: return "面板"
        case .hidden: return "隐藏"
        }
    }
}
