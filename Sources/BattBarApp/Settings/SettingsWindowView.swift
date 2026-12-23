import SwiftUI

struct SettingsWindowView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            tabBarHeader
            Divider().opacity(0.6)
            ZStack(alignment: .bottom) {
                Group {
                    switch viewModel.selectedTab {
                    case .layout:
                        LayoutEditorTab(viewModel: viewModel)
                    case .general:
                        GeneralTab(viewModel: viewModel)
                    case .protocols:
                        ProtocolsTab(viewModel: viewModel)
                    case .config:
                        ConfigEditorTab(viewModel: viewModel)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                if let toast = viewModel.statusToast {
                    toastBanner(toast, isError: viewModel.statusToastIsError)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: viewModel.statusToast)
        }
        .frame(width: 780, height: 580)
        .background(.windowBackground)
    }

    private var tabBarHeader: some View {
        HStack {
            Spacer()
            HStack(spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    let isActive = viewModel.selectedTab == tab
                    Button {
                        viewModel.selectedTab = tab
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isActive ? Color.primary : Color.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                isActive ? Color(nsColor: .controlBackgroundColor) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .shadow(color: isActive ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
            Spacer()
        }
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.025))
    }

    private func toastBanner(_ text: String, isError: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
        }
        .foregroundStyle(isError ? Color(nsColor: .systemRed) : Color(nsColor: .systemGreen))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                (isError ? Color(nsColor: .systemRed) : Color(nsColor: .systemGreen)).opacity(0.32),
                lineWidth: 0.8
            )
        )
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
}
