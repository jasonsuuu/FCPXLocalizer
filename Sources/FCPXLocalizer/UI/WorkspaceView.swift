import SwiftUI

struct WorkspaceView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                HStack(alignment: .center) {
                    PageHeader(title: "汉化工作台", subtitle: "让 Final Cut Pro 的每一个名字都自然地说中文")
                    Spacer()
                    Button { store.scan() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(store.isBusy)
                    .help("重新扫描")

                    if store.isTranslating {
                        Button { store.cancelTranslation() } label: {
                            Label("停止翻译", systemImage: "stop.circle")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button { store.translate() } label: {
                            Label(translateButtonTitle, systemImage: "sparkles")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(store.isBusy || store.filteredEntries.isEmpty)
                    }
                }

                HStack(spacing: 14) {
                    StatCard(
                        title: "已发现模板",
                        value: "\(store.filteredPlugins.count)",
                        detail: "来自 \(store.filteredPluginCount) 款插件",
                        icon: "rectangle.on.rectangle"
                    )
                    StatCard(
                        title: "等待翻译",
                        value: "\(store.pendingCount)",
                        detail: "个去重词条",
                        icon: "text.bubble",
                        tint: AppTheme.purple
                    )
                    StatCard(
                        title: "已是中文",
                        value: "\(store.existingCount)",
                        detail: "个无需处理",
                        icon: "character.book.closed",
                        tint: .orange
                    )
                    StatCard(
                        title: "译文就绪",
                        value: "\(store.readyCount)",
                        detail: "个可应用",
                        icon: "checkmark.circle",
                        tint: AppTheme.green
                    )
                }

                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(AppTheme.tertiaryText)
                        TextField("搜索原文或译文", text: $store.searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                        if !store.searchText.isEmpty {
                            Button { store.searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(AppTheme.tertiaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.divider))

                    Picker("类型", selection: $store.selectedKind) {
                        Text("全部内容").tag(EntryKind?.none)
                        ForEach(EntryKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(EntryKind?.some(kind))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 118)

                    Picker("分类", selection: $store.selectedCategory) {
                        Text("全部分类").tag(String?.none)
                        ForEach(store.categoryNames, id: \.self) { name in
                            Text(name).tag(String?.some(name))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 132)

                    Toggle(isOn: $store.showExisting) {
                        Text("显示中文")
                            .font(.system(size: 11))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("把本身已经是中文的条目也列出来，方便核对")

                    Spacer(minLength: 4)

                    Menu {
                        Button("全选待翻译（\(store.filteredEntries.filter(\.needsTranslation).count)）") {
                            store.selectAllVisible()
                        }
                        Button("只选待翻译（\(store.pendingCount)）") {
                            store.selectPendingVisible()
                        }
                        Button("只选已就绪（\(store.readyCount)）") {
                            store.selectReadyVisible()
                        }
                        Divider()
                        Button("反选") { store.invertVisibleSelection() }
                        Button("清空选择") { store.clearSelection() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checklist")
                                .font(.system(size: 11, weight: .medium))
                            Text(store.selectedIDs.isEmpty ? "批量选择" : "已选 \(store.selectedIDs.count)")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AppTheme.divider))
                    .disabled(store.filteredEntries.isEmpty)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 20)

            HStack(spacing: 14) {
                if !store.plugins.isEmpty {
                    pluginPanel
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(AppTheme.divider))

                    if store.isScanning && store.plugins.isEmpty {
                        VStack(spacing: 15) {
                            ProgressView()
                                .scaleEffect(0.9)
                            Text("正在快速扫描插件与参数")
                                .font(.system(size: 15, weight: .medium))
                            Text("文件解析在后台并发执行，不会阻塞界面")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                    } else if store.plugins.isEmpty {
                        EmptyState(
                            icon: "square.stack.3d.up.slash",
                            title: "还没有发现 Motion 模板",
                            message: "将插件放入“影片/Motion Templates.localized”后重新扫描，或检查系统插件目录权限。",
                            buttonTitle: "重新扫描",
                            action: store.scan
                        )
                    } else if store.filteredEntries.isEmpty {
                        EmptyState(
                            icon: "checkmark.seal",
                            title: emptyTitle,
                            message: emptyMessage,
                            buttonTitle: store.showExisting || !store.searchText.isEmpty ? nil : "显示已是中文的内容",
                            action: store.showExisting || !store.searchText.isEmpty ? nil : { store.showExisting = true }
                        )
                    } else {
                        table
                            .padding(8)
                    }
                }
            }
            .padding(.horizontal, 26)

            footer
                .padding(.horizontal, 26)
                .padding(.vertical, 16)
        }
    }

    private var emptyTitle: String {
        if !store.searchText.isEmpty { return "没有匹配的词条" }
        if store.focusedPlugin != nil { return "这款插件没有待处理词条" }
        return store.showExisting ? "这里没有可显示的内容" : "这里已经没有待汉化内容"
    }

    private var emptyMessage: String {
        if !store.searchText.isEmpty { return "试试其他关键词，或清除搜索条件。" }
        if store.focusedPlugin != nil { return "在左侧换一款插件，或点击“全部插件”查看所有结果。" }
        return "当前来源中的插件名称和发布参数已经是中文。可以打开“显示中文”核对已有译文。"
    }

    private var pluginPanel: some View {
        let index = store.pluginStats()
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("按插件选择")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(store.filteredPlugins.count)")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundColor(AppTheme.tertiaryText)
            }
            .padding(.horizontal, 13)
            .padding(.top, 13)
            .padding(.bottom, 9)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    Button { store.focusedPlugin = nil } label: {
                        HStack(spacing: 7) {
                            Image(systemName: store.focusedPlugin == nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                                .font(.system(size: 12))
                                .foregroundColor(store.focusedPlugin == nil ? AppTheme.primary : AppTheme.tertiaryText)
                            Text("全部插件")
                                .font(.system(size: 11, weight: store.focusedPlugin == nil ? .semibold : .regular))
                                .foregroundColor(store.focusedPlugin == nil ? AppTheme.primary : .primary)
                            Spacer()
                            Text("\(store.filteredPluginCount)")
                                .font(.system(size: 9, design: .rounded))
                                .foregroundColor(AppTheme.tertiaryText)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(store.focusedPlugin == nil ? AppTheme.primary.opacity(0.08) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 6)

                    ForEach(store.pluginGroups, id: \.name) { group in
                        Text(group.name)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(AppTheme.tertiaryText)
                            .padding(.horizontal, 15)
                            .padding(.top, 11)
                            .padding(.bottom, 3)
                        ForEach(group.plugins) { plugin in
                            PluginRow(
                                plugin: plugin,
                                stats: index.stats[plugin.pluginPath] ?? PluginEntryStats(),
                                isSelected: index.selected.contains(plugin.pluginPath)
                            )
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .frame(width: 234)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(AppTheme.divider))
    }

    private var table: some View {
        Table(store.filteredEntries, selection: $store.selectedIDs) {
            TableColumn("原文") { entry in
                OriginalEntryCell(entry: entry)
            }
            .width(min: 220, ideal: 310)

            TableColumn("中文译文") { entry in
                TranslationEditorCell(entry: entry)
            }
            .width(min: 230, ideal: 330)

            TableColumn("类型") { entry in
                KindBadge(kind: entry.kind)
            }
            .width(min: 72, ideal: 80, max: 95)

            TableColumn("位置") { entry in
                Text("\(store.occurrenceCount(for: entry))")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(AppTheme.secondaryText)
            }
            .width(min: 44, ideal: 50, max: 60)

            TableColumn("状态") { entry in
                Text(entry.isAlreadyChinese ? "已是中文" : entry.origin.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(entry.isAlreadyChinese ? AppTheme.tertiaryText : originColor(entry.origin))
            }
            .width(min: 60, ideal: 66, max: 78)
        }
        .tableStyle(.inset)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if store.isBusy {
                ProgressView()
                    .scaleEffect(0.65)
                    .frame(width: 18, height: 18)
            } else {
                Circle()
                    .fill(store.readyCount > 0 ? AppTheme.green : AppTheme.tertiaryText)
                    .frame(width: 7, height: 7)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(store.statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Text(store.selectedIDs.isEmpty ? "可按住 ⌘ 或 ⇧ 多选词条" : "已选择 \(store.selectedIDs.count) 个词条")
                    .font(.system(size: 10))
                    .foregroundColor(AppTheme.tertiaryText)
            }
            if store.isTranslating {
                ProgressView(value: store.progress)
                    .frame(width: 110)
            }
            Spacer()
            if !store.selectedReadyEntries.isEmpty {
                Text("\(store.selectedReadyEntries.count) 个词条 · \(store.affectedLocationCount) 个位置")
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.secondaryText)
                Button {
                    store.showApplyConfirmation = true
                } label: {
                    Label("应用所选汉化", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(store.isBusy)
            }
        }
        .frame(minHeight: 36)
    }

    private var translateButtonTitle: String {
        let visibleSelection = store.filteredEntries.contains { store.selectedIDs.contains($0.id) }
        return visibleSelection ? "翻译所选" : "翻译全部"
    }

    private func originColor(_ origin: TranslationOrigin) -> Color {
        switch origin {
        case .none: return AppTheme.tertiaryText
        case .memory: return AppTheme.purple
        case .rule: return .orange
        case .ai: return AppTheme.primary
        case .manual: return AppTheme.green
        }
    }
}

private struct OriginalEntryCell: View {
    @EnvironmentObject private var store: AppStore
    let entry: TranslationEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.original)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .help(entry.original)
            if let path = entry.occurrences.first?.pluginPath {
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .font(.system(size: 10))
                    .foregroundColor(AppTheme.tertiaryText)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 5)
        .contextMenu {
            Button("在访达中显示") { store.reveal(entry) }
        }
    }
}

private struct TranslationEditorCell: View {
    @EnvironmentObject private var store: AppStore
    let entry: TranslationEntry
    @State private var draft: String
    @FocusState private var focused: Bool

    init(entry: TranslationEntry) {
        self.entry = entry
        _draft = State(initialValue: entry.translated)
    }

    var body: some View {
        HStack(spacing: 7) {
            if entry.isAlreadyChinese {
                Text("已是中文，无需处理")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.tertiaryText)
                Spacer(minLength: 0)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.green.opacity(0.55))
            } else {
                TextField("等待 AI 翻译", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($focused)
                    .onSubmit(commit)
                    .onChange(of: focused) { isFocused in
                        if !isFocused { commit() }
                    }
                    .onChange(of: entry.translated) { value in
                        if value != draft { draft = value }
                    }
                if let issue = entry.validationIssue {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                        .help(issue)
                } else if entry.isReady {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.green.opacity(0.75))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(focused ? AppTheme.primary.opacity(0.035) : AppTheme.background.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(focused ? AppTheme.primary.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .padding(.vertical, 3)
    }

    private func commit() {
        guard draft != entry.translated else { return }
        store.updateTranslation(id: entry.id, value: draft)
        store.commitManualTranslation(id: entry.id)
    }
}

private struct PluginRow: View {
    @EnvironmentObject private var store: AppStore
    let plugin: PluginRecord
    let stats: PluginEntryStats
    let isSelected: Bool

    var body: some View {
        let focused = store.focusedPlugin == plugin.pluginPath

        HStack(spacing: 7) {
            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 12))
                .foregroundColor(isSelected ? AppTheme.primary : AppTheme.tertiaryText)
                .contentShape(Rectangle())
                .onTapGesture { store.togglePlugin(plugin.pluginPath) }
                .help(isSelected ? "取消选择这款插件" : "选择这款插件的全部待翻译词条")

            Text(plugin.pluginName)
                .font(.system(size: 11, weight: focused ? .semibold : .regular))
                .foregroundColor(focused ? AppTheme.primary : .primary)
                .lineLimit(1)
                .help(plugin.pluginName)

            Spacer(minLength: 2)

            if stats.total > 0 {
                if stats.pending > 0 {
                    Text("\(stats.pending) / \(stats.total)")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundColor(AppTheme.purple)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(AppTheme.purple.opacity(0.10))
                        .clipShape(Capsule())
                        .help("待翻译 \(stats.pending) 个，共 \(stats.total) 个词条")
                } else {
                    HStack(spacing: 3) {
                        Text("\(stats.total)")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .foregroundColor(AppTheme.tertiaryText)
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(AppTheme.green.opacity(0.7))
                    }
                    .help("共 \(stats.total) 个词条，均已处理")
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(focused ? AppTheme.primary.opacity(0.07) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onTapGesture { store.focusedPlugin = focused ? nil : plugin.pluginPath }
        .padding(.horizontal, 6)
    }
}
