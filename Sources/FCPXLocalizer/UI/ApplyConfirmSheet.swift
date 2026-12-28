import SwiftUI

struct ApplyConfirmSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(AppTheme.primary.opacity(0.10))
                        .frame(width: 54, height: 54)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundColor(AppTheme.primary)
                }
                Text("应用汉化")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("将应用 \(store.selectedReadyEntries.count) 个词条，影响 \(store.affectedLocationCount) 个位置")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
            }
            .padding(.top, 26)
            .padding(.bottom, 22)

            VStack(spacing: 9) {
                optionButton(
                    title: "备份并应用",
                    subtitle: "先在本地生成完整备份，之后可一键还原",
                    icon: "externaldrive.badge.checkmark",
                    tint: AppTheme.primary,
                    filled: true
                ) {
                    store.confirmApply()
                }

                optionButton(
                    title: "直接应用",
                    subtitle: "不创建备份，写入后无法还原",
                    icon: "bolt.fill",
                    tint: .orange,
                    filled: false
                ) {
                    store.applyDirectly()
                }

                Button("取消") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .frame(width: 396)
        .background(AppTheme.background)
        .preferredColorScheme(.light)
    }

    private func optionButton(
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        filled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(filled ? Color.white.opacity(0.20) : tint.opacity(0.10))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(filled ? .white : tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(filled ? .white : .primary)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(filled ? Color.white.opacity(0.82) : AppTheme.tertiaryText)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(filled ? AppTheme.primary : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(filled ? Color.clear : AppTheme.divider, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.isBusy)
    }
}
