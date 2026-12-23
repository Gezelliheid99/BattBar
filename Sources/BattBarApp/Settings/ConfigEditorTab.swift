import SwiftUI

struct ConfigEditorTab: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("~/.config/battbar/config.json")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)

                if viewModel.jsonDirty {
                    Text("有未应用的修改")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .systemOrange))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color(nsColor: .systemOrange).opacity(0.14), in: Capsule())
                }

                Spacer()

                HStack(spacing: 7) {
                    Button("还原") {
                        viewModel.revertJsonDraft()
                    }
                    .disabled(!viewModel.jsonDirty && viewModel.jsonError == nil)

                    Button("在 Finder 中显示") {
                        viewModel.revealConfigInFinder()
                    }

                    Button("外部编辑器打开") {
                        viewModel.openConfigInExternalEditor()
                    }

                    Button("应用 JSON") {
                        viewModel.applyJsonDraft()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .controlSize(.small)
            }

            TextEditor(
                text: Binding(
                    get: { viewModel.jsonDraft },
                    set: { viewModel.updateJsonDraft($0) }
                )
            )
            .font(.system(size: 11.5, design: .monospaced))
            .scrollContentBackground(.hidden)
            .foregroundStyle(Color(white: 0.9))
            .padding(10)
            .background(Color(red: 0.08, green: 0.1, blue: 0.14), in: RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(
                        viewModel.jsonError != nil
                            ? Color(nsColor: .systemRed).opacity(0.6)
                            : Color.primary.opacity(0.14),
                        lineWidth: 1
                    )
            )
            .frame(maxHeight: .infinity)

            if let error = viewModel.jsonError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                    Text(error)
                        .font(.system(size: 11, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .foregroundStyle(Color(nsColor: .systemRed))
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(Color(nsColor: .systemRed).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .systemRed).opacity(0.28), lineWidth: 0.8))
            }
        }
    }
}
