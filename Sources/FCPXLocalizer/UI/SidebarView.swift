import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.black.opacity(0.06), lineWidth: 1))
                        .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                        .frame(width: 38, height: 38)
                    // 与 Dock 应用图标保持一致：白底圆角方块 + 黑线地球
                    let globeSize: CGFloat = 22
                    let ink = Color(red: 0.10, green: 0.10, blue: 0.10)
                    Circle()
                        .stroke(ink, lineWidth: 1.5)
                        .frame(width: globeSize, height: globeSize)
                    Ellipse()
                        .stroke(ink, lineWidth: 1.35)
                        .frame(width: 7.4, height: globeSize)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: globeSize / 2))
                        path.addLine(to: CGPoint(x: globeSize, y: globeSize / 2))
                    }
                    .stroke(ink, style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
                    .frame(width: globeSize, height: globeSize)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("FCPX 汉化")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("LOCALIZATION STUDIO")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(AppTheme.tertiaryText)
                        .tracking(0.7)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 30)

            VStack(spacing: 5) {
                ForEach(AppSection.allCases, id: \.self) { section in
                    SidebarButton(
                        title: section.title,
                        icon: section.icon,
                        selected: store.section == section,
                        badge: badge(for: section)
                    ) {
                        store.section = section
                    }
                }
            }
            .padding(.horizontal, 12)

            sidebarTitle("插件来源")
                .padding(.top, 28)

            VStack(spacing: 4) {
                SourceButton(title: "全部插件", icon: "square.stack", count: Set(store.plugins.map(\.pluginPath)).count,
                             selected: store.selectedSource == nil) {
                    store.selectedSource = nil
                    store.selectedType = nil
                    store.selectedCategory = nil
                    store.focusedPlugin = nil
                    store.section = .workspace
                }
                ForEach(PluginSource.allCases, id: \.self) { source in
                    SourceButton(
                        title: source.title,
                        icon: source == .user ? "person.crop.circle" : "internaldrive",
                        count: Set(store.plugins.filter { $0.source == source }.map(\.pluginPath)).count,
                        selected: store.selectedSource == source
                    ) {
                        store.selectedSource = source
                        store.selectedType = nil
                        store.selectedCategory = nil
                        store.focusedPlugin = nil
                        store.section = .workspace
                    }
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            Button { store.showSettings = true } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(aiConfigured ? AppTheme.green.opacity(0.12) : Color.orange.opacity(0.12))
                            .frame(width: 30, height: 30)
                        Image(systemName: aiConfigured ? "checkmark" : "key")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(aiConfigured ? AppTheme.green : .orange)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(aiConfigured ? "AI 已就绪" : "配置 AI")
                            .font(.system(size: 12, weight: .semibold))
                        Text(aiConfigured ? store.settings.configuration.model : "连接兼容接口")
                            .font(.system(size: 10))
                            .foregroundColor(AppTheme.tertiaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(AppTheme.tertiaryText)
                }
                .padding(12)
                .background(Color.white.opacity(0.82))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.divider, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)

            Text("原生 Swift · 本地安全备份")
                .font(.system(size: 9))
                .foregroundColor(AppTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 14)
        }
        .background(Color(red: 0.976, green: 0.979, blue: 0.987))
    }

    private var aiConfigured: Bool {
        store.settings.configuration.isValid
            && (store.settings.configuration.isLocal || !store.settings.apiKey.isEmpty)
    }

    private func sidebarTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(AppTheme.tertiaryText)
            .padding(.horizontal, 22)
            .padding(.bottom, 8)
    }

    private func badge(for section: AppSection) -> String? {
        switch section {
        case .workspace: return nil
        case .memory: return store.memoryRecords.isEmpty ? nil : "\(store.memoryRecords.count)"
        case .backups: return store.backupOperations.filter { !$0.restored }.isEmpty ? nil : "\(store.backupOperations.filter { !$0.restored }.count)"
        }
    }
}

private struct SidebarButton: View {
    let title: String
    let icon: String
    let selected: Bool
    let badge: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(AppTheme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.05))
                        .clipShape(Capsule())
                }
            }
            .foregroundColor(selected ? AppTheme.primary : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(selected ? AppTheme.primary.opacity(0.09) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SourceButton: View {
    let title: String
    let icon: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(selected ? AppTheme.primary : AppTheme.secondaryText)
                    .frame(width: 17)
                Text(title)
                    .font(.system(size: 12, weight: selected ? .medium : .regular))
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(AppTheme.tertiaryText)
            }
            .foregroundColor(selected ? AppTheme.primary : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(selected ? AppTheme.primary.opacity(0.07) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }
}
