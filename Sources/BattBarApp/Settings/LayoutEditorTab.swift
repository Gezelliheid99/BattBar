import BattBarCore
import SwiftUI
import UniformTypeIdentifiers

struct LayoutEditorTab: View {
    let viewModel: AppViewModel
    @State private var draggedDeviceId: String?
    @State private var dropTargetLane: LaneKey?
    @State private var dropTargetIndex: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            lanesGrid
        }
    }

    private var topBar: some View {
        let count = viewModel.shownDevices.count
        let style = viewModel.config.menuBar.style
        let estPx = DeviceIcons.menuBarEstimatedWidth(deviceCount: count, style: style)
        let ratio = min(1.0, Double(estPx) / 180.0)
        let warn = DeviceIcons.isMenuBarWidthWarning(deviceCount: count, style: style)

        return HStack(spacing: 12) {
            HStack(spacing: 5) {
                ForEach(MenuBarStyle.allCases, id: \.self) { option in
                    let isSelected = style == option
                    Button {
                        viewModel.setMenuBarStyle(option)
                    } label: {
                        Text(styleTitle(option))
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .foregroundStyle(isSelected ? Color.white : Color.secondary)
                            .background(
                                isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Text("状态栏宽度预估")
                    .font(.system(size: 11.5))
                    .foregroundStyle(warn ? Color(nsColor: .systemOrange) : .secondary)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.1))
                        .frame(width: 72, height: 5)
                    Capsule()
                        .fill(warn ? Color(nsColor: .systemOrange) : Color(nsColor: .systemGreen))
                        .frame(width: 72 * ratio, height: 5)
                }

                Text(warn ? "约 \(estPx)px（偏宽，易挤占刘海）" : "约 \(estPx)px / 建议 ≤ 180px")
                    .font(.system(size: 11.5, weight: warn ? .semibold : .medium).monospacedDigit())
                    .foregroundStyle(warn ? Color(nsColor: .systemOrange) : .secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
    }

    private var lanesGrid: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(LaneKey.allCases) { lane in
                laneColumn(for: lane)
            }
        }
    }

    private func laneColumn(for lane: LaneKey) -> some View {
        let items = viewModel.devices(in: lane)
        let isHighlighted = dropTargetLane == lane

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lane.title)
                    .font(.system(size: 12, weight: .bold))
                Spacer()
                Text("\(items.count)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.09), in: Capsule())
            }
            .padding(.horizontal, 3)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Divider().opacity(0.6)
            }

            ScrollView {
                VStack(spacing: 6) {
                    if items.isEmpty && !(dropTargetLane == lane) {
                        Text("拖拽设备至此栏")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 34)
                    } else {
                        ForEach(Array(items.enumerated()), id: \.element.deviceId) { index, device in
                            if dropTargetLane == lane && dropTargetIndex == index {
                                insertionLine
                            }

                            SnugDeviceCard(
                                device: device,
                                lane: lane,
                                viewModel: viewModel,
                                isDragging: draggedDeviceId == device.deviceId,
                                onDragStart: {
                                    draggedDeviceId = device.deviceId
                                }
                            )
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: CardDropDelegate(
                                    targetLane: lane,
                                    targetIndex: index,
                                    draggedDeviceId: $draggedDeviceId,
                                    dropTargetLane: $dropTargetLane,
                                    dropTargetIndex: $dropTargetIndex,
                                    onMove: { id, destLane, destIndex in
                                        viewModel.moveDevice(id, to: destLane, insertIndex: destIndex)
                                    }
                                )
                            )
                        }
                        if dropTargetLane == lane && dropTargetIndex == items.count {
                            insertionLine
                        }
                    }

                    // Bottom drop zone for appending inside the lane
                    Color.clear
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .contentShape(Rectangle())
                        .onDrop(
                            of: [UTType.plainText],
                            delegate: CardDropDelegate(
                                targetLane: lane,
                                targetIndex: items.count,
                                draggedDeviceId: $draggedDeviceId,
                                dropTargetLane: $dropTargetLane,
                                dropTargetIndex: $dropTargetIndex,
                                onMove: { id, destLane, destIndex in
                                    viewModel.moveDevice(id, to: destLane, insertIndex: destIndex)
                                }
                            )
                        )
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, minHeight: 360, maxHeight: .infinity, alignment: .top)
        .background(
            isHighlighted ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isHighlighted ? Color.accentColor : Color.primary.opacity(0.14),
                    style: StrokeStyle(lineWidth: 1.3, dash: [4, 3])
                )
        )
        .onDrop(
            of: [UTType.plainText],
            delegate: CardDropDelegate(
                targetLane: lane,
                targetIndex: items.count,
                draggedDeviceId: $draggedDeviceId,
                dropTargetLane: $dropTargetLane,
                dropTargetIndex: $dropTargetIndex,
                onMove: { id, destLane, destIndex in
                    viewModel.moveDevice(id, to: destLane, insertIndex: destIndex)
                }
            )
        )
    }

    private var insertionLine: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 2.5)
            .padding(.horizontal, 2)
    }

    private func styleTitle(_ style: MenuBarStyle) -> String {
        switch style {
        case .nativeMinimal: return "原生极简"
        case .pill: return "轻胶囊"
        case .bar: return "电量条"
        case .stacked: return "图标堆叠"
        }
    }
}

private struct SnugDeviceCard: View {
    let device: BatteryDeviceState
    let lane: LaneKey
    let viewModel: AppViewModel
    let isDragging: Bool
    let onDragStart: () -> Void

    @State private var isHovered: Bool = false
    @State private var aliasText: String = ""

    private var isOnline: Bool { device.reading.online != false }
    private var isLow: Bool { viewModel.isLowForAlert(device) }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Text("⋮⋮")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.tertiary)

                Image(systemName: viewModel.iconSymbol(for: device))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                TextField("设备名称", text: $aliasText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .onSubmit {
                        viewModel.setDeviceAlias(device.deviceId, alias: aliasText)
                    }
                    .onChange(of: aliasText) { _, newValue in
                        if newValue != viewModel.displayName(for: device) {
                            viewModel.setDeviceAlias(device.deviceId, alias: newValue)
                        }
                    }

                if isHovered {
                    Image(systemName: "pencil")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }

                Text(isOnline ? (device.displayPercent.map { "\($0)%" } ?? "--") : "离线")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(isLow ? Color(nsColor: .systemRed) : .secondary)
            }

            if isHovered {
                HStack(spacing: 4) {
                    Spacer()
                    ForEach(LaneKey.allCases.filter { $0 != lane }) { target in
                        Button(target.shortLabel) {
                            viewModel.moveDevice(device.deviceId, to: target)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.6))
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(isHovered ? Color.accentColor.opacity(0.4) : Color.primary.opacity(0.1), lineWidth: 0.8)
        )
        .opacity(isDragging ? 0.42 : 1.0)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onAppear {
            aliasText = viewModel.displayName(for: device)
        }
        .onChange(of: viewModel.config.devices[device.deviceId]?.alias) { _, _ in
            let current = viewModel.displayName(for: device)
            if aliasText != current {
                aliasText = current
            }
        }
        .onDrag {
            onDragStart()
            return NSItemProvider(object: device.deviceId as NSString)
        }
    }
}

private struct CardDropDelegate: DropDelegate {
    let targetLane: LaneKey
    let targetIndex: Int
    @Binding var draggedDeviceId: String?
    @Binding var dropTargetLane: LaneKey?
    @Binding var dropTargetIndex: Int?
    let onMove: (String, LaneKey, Int) -> Void

    func dropEntered(info: DropInfo) {
        dropTargetLane = targetLane
        dropTargetIndex = targetIndex
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetLane == targetLane && dropTargetIndex == targetIndex {
            dropTargetLane = nil
            dropTargetIndex = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        let localId = draggedDeviceId
        dropTargetLane = nil
        dropTargetIndex = nil
        draggedDeviceId = nil

        if let id = localId {
            onMove(id, targetLane, targetIndex)
            return true
        }

        guard let provider = info.itemProviders(for: [UTType.plainText]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String else { return }
            Task { @MainActor in
                onMove(id, targetLane, targetIndex)
            }
        }
        return true
    }
}
