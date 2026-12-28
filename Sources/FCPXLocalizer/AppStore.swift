import AppKit
import Foundation

enum AppSection: String, CaseIterable {
    case workspace
    case memory
    case backups

    var title: String {
        switch self {
        case .workspace: return "汉化工作台"
        case .memory: return "翻译记忆"
        case .backups: return "备份与还原"
        }
    }

    var icon: String {
        switch self {
        case .workspace: return "character.textbox"
        case .memory: return "book.closed"
        case .backups: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published var section: AppSection = .workspace
    @Published private(set) var plugins: [PluginRecord] = []
    @Published private(set) var entries: [TranslationEntry] = []
    @Published private(set) var memoryRecords: [MemoryRecord] = []
    @Published private(set) var backupOperations: [BackupOperation] = []

    @Published var selectedSource: PluginSource? = .user
    @Published var selectedType: PluginType?
    @Published var selectedKind: EntryKind?
    @Published var searchText = ""
    @Published var showExisting = false
    @Published var selectedCategory: String?
    @Published var focusedPlugin: String?
    @Published var selectedIDs: Set<String> = []
    @Published var memorySelection: Set<String> = []

    @Published private(set) var isScanning = false
    @Published private(set) var isTranslating = false
    @Published private(set) var isApplying = false
    @Published private(set) var isRestoring = false
    @Published var progress = 0.0
    @Published var statusMessage = "正在准备扫描插件…"
    @Published var errorMessage: String?
    @Published var showSettings = false
    @Published var showApplyConfirmation = false
    @Published var operationToRestore: BackupOperation?

    let settings: SettingsStore
    private let scanner: PluginScanner
    private let memory: TranslationMemory
    private let applier: LocalizationApplier
    private let translator = OpenAITranslator()
    private var scanTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?

    init(
        scanner: PluginScanner = PluginScanner(),
        memory: TranslationMemory = TranslationMemory(),
        applier: LocalizationApplier = LocalizationApplier(),
        settings: SettingsStore? = nil
    ) {
        self.scanner = scanner
        self.memory = memory
        self.applier = applier
        self.settings = settings ?? SettingsStore()
    }

    var isBusy: Bool { isScanning || isTranslating || isApplying || isRestoring }

    var filteredPlugins: [PluginRecord] {
        plugins.filter { plugin in
            (selectedSource == nil || plugin.source == selectedSource)
                && (selectedType == nil || plugin.type == selectedType)
        }
    }

    /// 当前范围内涉及的插件数量（一款插件只算一次）。
    var filteredPluginCount: Int {
        Set(filteredPlugins.map(\.pluginPath)).count
    }

    var filteredEntries: [TranslationEntry] {
        scopedEntries.filter { showExisting || !$0.isAlreadyChinese }
    }

    /// 只按来源/分类/搜索过滤，不受“显示中文”开关影响。
    private var scopedEntries: [TranslationEntry] {
        entries.filter { entry in
            guard matchesScope(entry) else { return false }
            if let selectedKind, entry.kind != selectedKind { return false }
            if let selectedCategory, !entry.occurrences.contains(where: { $0.categoryName == selectedCategory }) {
                return false
            }
            if let focusedPlugin, !entry.occurrences.contains(where: { $0.pluginPath == focusedPlugin }) {
                return false
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                return entry.original.localizedCaseInsensitiveContains(query)
                    || entry.translated.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    /// 当前来源与分类下、按媒体类型分组后的插件（一款插件只出现一次）。
    var pluginGroups: [(name: String, plugins: [PluginRecord])] {
        let scoped = plugins.filter { plugin in
            (selectedSource == nil || plugin.source == selectedSource)
                && (selectedType == nil || plugin.type == selectedType)
                && (selectedCategory == nil || plugin.categoryName == selectedCategory)
        }
        var seen = Set<String>()
        let unique = scoped.filter { seen.insert($0.pluginPath).inserted }
        let grouped = Dictionary(grouping: unique, by: \.categoryName)
        return grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { ($0, grouped[$0] ?? []) }
    }

    var categoryNames: [String] {
        Array(Set(plugins.filter { plugin in
            (selectedSource == nil || plugin.source == selectedSource)
                && (selectedType == nil || plugin.type == selectedType)
        }.map(\.categoryName))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var pendingCount: Int {
        filteredEntries.filter { $0.needsTranslation && !$0.isReady }.count
    }

    var existingCount: Int {
        scopedEntries.filter(\.isAlreadyChinese).count
    }

    var readyCount: Int { filteredEntries.filter(\.isReady).count }

    func translatableIDs(forPlugin path: String) -> Set<String> {
        Set(filteredEntries.filter {
            $0.needsTranslation && $0.occurrences.contains(where: { $0.pluginPath == path })
        }.map(\.id))
    }

    func togglePlugin(_ path: String) {
        let ids = translatableIDs(forPlugin: path)
        guard !ids.isEmpty else { return }
        if ids.isSubset(of: selectedIDs) {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }

    /// 单次遍历算出每款插件的词条数、待翻译数，以及已全选的插件集合。
    /// 只按来源与类型统计，不受内容类型、分类、搜索等表格筛选影响，避免数字来回跳动。
    func pluginStats() -> (stats: [String: PluginEntryStats], selected: Set<String>) {
        var result: [String: PluginEntryStats] = [:]
        for entry in entries where matchesScope(entry) {
            for path in Set(entry.occurrences.map(\.pluginPath)) {
                var stat = result[path] ?? PluginEntryStats()
                stat.total += 1
                if entry.needsTranslation {
                    stat.selectableIDs.insert(entry.id)
                    if !entry.isReady { stat.pending += 1 }
                }
                result[path] = stat
            }
        }
        let selected = Set(result.compactMap { path, stat -> String? in
            !stat.selectableIDs.isEmpty && stat.selectableIDs.isSubset(of: selectedIDs) ? path : nil
        })
        return (result, selected)
    }

    var selectedReadyEntries: [TranslationEntry] {
        filteredEntries.filter { selectedIDs.contains($0.id) && $0.isReady }.map(scoped)
    }

    var affectedLocationCount: Int {
        selectedReadyEntries.reduce(0) { $0 + $1.occurrences.count }
    }

    func occurrenceCount(for entry: TranslationEntry) -> Int {
        scoped(entry).occurrences.count
    }

    func scan() {
        guard !isApplying && !isRestoring else { return }
        scanTask?.cancel()
        translationTask?.cancel()
        isTranslating = false
        isScanning = true
        progress = 0
        statusMessage = "正在扫描模板与发布参数…"
        scanTask = Task {
            let snapshot = await scanner.scan()
            guard !Task.isCancelled else { return }
            let translatedEntries = await memory.applyingMemory(to: snapshot.entries)
            plugins = snapshot.plugins
            entries = reconcileWithRules(translatedEntries)
            selectedIDs = []
            focusedPlugin = nil
            if let category = selectedCategory, !snapshot.plugins.contains(where: { $0.categoryName == category }) {
                selectedCategory = nil
            }
            await refreshAuxiliaryData()
            isScanning = false
            statusMessage = "已发现 \(plugins.count) 个插件、\(entries.filter(\.needsTranslation).count) 个待处理词条"
            if !snapshot.warnings.isEmpty {
                statusMessage += " · 跳过 \(snapshot.warnings.count) 个异常文件"
            }
        }
    }

    func selectAllVisible() {
        selectedIDs.formUnion(filteredEntries.filter(\.needsTranslation).map(\.id))
    }

    /// 只选当前筛选结果中已具备译文的词条。
    func selectReadyVisible() {
        selectedIDs = Set(filteredEntries.filter(\.isReady).map(\.id))
    }

    /// 只选当前筛选结果中还没翻译的词条。
    func selectPendingVisible() {
        selectedIDs = Set(filteredEntries.filter { $0.needsTranslation && !$0.isReady }.map(\.id))
    }

    /// 对当前筛选结果做反选，范围外的选择保持不变。
    func invertVisibleSelection() {
        let visible = Set(filteredEntries.map(\.id))
        let selectedVisible = selectedIDs.intersection(visible)
        selectedIDs.subtract(visible)
        selectedIDs.formUnion(visible.subtracting(selectedVisible))
    }

    func clearSelection() {
        selectedIDs = []
    }

    func updateTranslation(id: String, value: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].translated = value
        entries[index].origin = .manual
        if entries[index].isReady { selectedIDs.insert(id) }
    }

    func commitManualTranslation(id: String) {
        guard let entry = entries.first(where: { $0.id == id }), entry.isReady else { return }
        Task {
            await memory.remember([entry])
            await refreshMemory()
        }
    }

    func translate() {
        guard !isBusy, settings.configuration.isValid else {
            if !settings.configuration.isValid { showSettings = true }
            return
        }
        let visible = filteredEntries
        let visibleSelection = visible.filter { selectedIDs.contains($0.id) }
        let base = visibleSelection.isEmpty ? visible : visibleSelection
        var candidates = base.filter { $0.needsTranslation && !$0.isReady }
        guard !candidates.isEmpty else {
            statusMessage = visibleSelection.isEmpty ? "当前内容都已完成翻译" : "所选内容都已完成翻译"
            return
        }

        var ruleHits = 0
        if settings.useRuleDictionary {
            let result = applyRuleTranslations(to: candidates)
            ruleHits = result.hit
            candidates = result.remaining
        }
        guard !candidates.isEmpty else {
            statusMessage = "内置词表已译好 \(ruleHits) 个词条，可直接应用"
            return
        }
        guard settings.configuration.isLocal || !settings.apiKey.isEmpty else {
            showSettings = true
            errorMessage = "请先配置 API Key，或使用本地 Ollama 服务。"
            return
        }

        selectedIDs.formUnion(candidates.map(\.id))
        isTranslating = true
        progress = 0
        statusMessage = ruleHits > 0
            ? "词表已匹配 \(ruleHits) 个，剩余 \(candidates.count) 个交给 AI…"
            : "正在准备 \(candidates.count) 个词条…"
        let batches = makeBatches(candidates, size: settings.configuration.batchSize)
        let configuration = settings.configuration
        let apiKey = settings.apiKey
        translationTask = Task {
            await runTranslation(batches: batches, configuration: configuration, apiKey: apiKey)
        }
    }

    func cancelTranslation() {
        translationTask?.cancel()
        statusMessage = "正在停止翻译…"
    }

    func confirmApply() {
        applySelection(createBackup: true)
    }

    func applyDirectly() {
        applySelection(createBackup: false)
    }

    private func applySelection(createBackup: Bool) {
        let targets = selectedReadyEntries
        guard !targets.isEmpty, !isBusy else { return }
        showApplyConfirmation = false
        isApplying = true
        statusMessage = createBackup ? "正在备份并写入汉化内容…" : "正在直接写入汉化内容…"
        progress = 0
        Task {
            let report = await applier.apply(entries: targets, createBackup: createBackup)
            isApplying = false
            if report.changedParameters > 0 || report.renamedItems > 0 {
                statusMessage = createBackup
                    ? "已修改 \(report.changedParameters) 个参数、\(report.renamedItems) 个名称，并创建可还原备份"
                    : "已直接写入 \(report.changedParameters) 个参数、\(report.renamedItems) 个名称（未备份）"
                await memory.remember(targets)
            } else {
                statusMessage = "没有可写入的内容"
            }
            if !report.errors.isEmpty {
                errorMessage = "部分项目未完成：\n\n" + report.errors.prefix(12).joined(separator: "\n")
            }
            await refreshAuxiliaryData()
            scan()
        }
    }

    func restore(_ operation: BackupOperation) {
        guard !isBusy else { return }
        operationToRestore = nil
        isRestoring = true
        statusMessage = "正在还原这次汉化操作…"
        Task {
            do {
                let errors = try await applier.restore(operationID: operation.id)
                statusMessage = errors.isEmpty ? "还原完成" : "还原完成，但部分项目需要检查"
                if !errors.isEmpty { errorMessage = errors.joined(separator: "\n") }
            } catch {
                errorMessage = "还原失败：\(error.localizedDescription)"
                statusMessage = "还原失败"
            }
            isRestoring = false
            await refreshAuxiliaryData()
            scan()
        }
    }

    func deleteSelectedMemory() {
        guard !memorySelection.isEmpty else { return }
        let ids = memorySelection
        Task {
            await memory.delete(ids: ids)
            memorySelection = []
            await refreshMemory()
        }
    }

    func reveal(_ entry: TranslationEntry) {
        guard let occurrence = scoped(entry).occurrences.first else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: occurrence.path)])
    }

    func testConnection(configuration: AIConfiguration, apiKey: String) {
        guard !settings.isTesting else { return }
        settings.isTesting = true
        settings.testMessage = "正在请求模型…"
        let sample = TranslationEntry(
            kind: .parameter,
            original: "Bokeh Colorization",
            occurrence: TranslationOccurrence(path: "/tmp", pluginPath: "/tmp", source: .user, type: .effects)
        )
        Task {
            do {
                let result = try await translator.translate(entries: [sample], configuration: configuration, apiKey: apiKey)
                settings.testMessage = "连接成功 · \(result[sample.id] ?? "已收到译文")"
            } catch {
                settings.testMessage = error.localizedDescription
            }
            settings.isTesting = false
        }
    }

    private func runTranslation(
        batches: [[TranslationEntry]],
        configuration: AIConfiguration,
        apiKey: String
    ) async {
        let total = batches.reduce(0) { $0 + $1.count }
        var completed = 0
        var skipped = 0
        var failures: [String] = []
        var positions = Dictionary(uniqueKeysWithValues: entries.indices.map { (entries[$0].id, $0) })
        let translator = self.translator

        await withTaskGroup(of: TranslationBatchResult.self) { group in
            var nextBatch = 0
            var active = 0

            func enqueueNext() {
                guard nextBatch < batches.count else { return }
                let batch = batches[nextBatch]
                nextBatch += 1
                active += 1
                group.addTask {
                    do {
                        let values = try await translator.translate(
                            entries: batch,
                            configuration: configuration,
                            apiKey: apiKey
                        )
                        return TranslationBatchResult(batch: batch, values: values, error: nil)
                    } catch {
                        return TranslationBatchResult(batch: batch, values: [:], error: error.localizedDescription)
                    }
                }
            }

            while active < configuration.concurrency && nextBatch < batches.count { enqueueNext() }
            while let result = await group.next() {
                active -= 1
                completed += result.batch.count
                if Task.isCancelled { break }

                if let error = result.error {
                    failures.append(error)
                } else {
                    var learned: [TranslationEntry] = []
                    for (id, value) in result.values {
                        guard let index = positions[id] else { continue }
                        entries[index].translated = value
                        entries[index].origin = .ai
                        learned.append(entries[index])
                    }
                    skipped += max(0, result.batch.count - result.values.count)
                    await memory.remember(learned)
                }
                progress = total == 0 ? 0 : Double(completed) / Double(total)
                statusMessage = "AI 翻译中 · \(min(completed, total)) / \(total)"
                if !Task.isCancelled && nextBatch < batches.count { enqueueNext() }
            }
            group.cancelAll()
        }

        isTranslating = false
        await refreshMemory()
        if Task.isCancelled {
            statusMessage = "翻译已停止，已完成的译文和记忆已保留"
        } else if failures.isEmpty {
            statusMessage = skipped > 0
                ? "翻译完成 · \(completed - skipped) 个已更新，\(skipped) 个模型未给出译文"
                : "翻译完成 · \(completed) 个词条已处理"
        } else {
            statusMessage = "翻译完成 · \(failures.count) 个批次失败"
            errorMessage = failures.prefix(5).joined(separator: "\n")
        }
        positions.removeAll()
    }

    /// 用词表统一译名：手动改过的保留，其余（含旧的 AI 译文）一律按词表校正。
    private func reconcileWithRules(_ source: [TranslationEntry]) -> [TranslationEntry] {
        guard settings.useRuleDictionary else { return source }
        return source.map { entry in
            guard entry.needsTranslation, entry.origin != .manual else { return entry }
            guard let value = TemplateNameTranslator.shared.translate(entry.original),
                  !value.isEmpty, value != entry.original else { return entry }
            guard entry.cleanTranslation != value else { return entry }
            var copy = entry
            copy.translated = value
            copy.origin = .rule
            return copy
        }
    }

    /// 用内置词典与组合规则先翻译一批，返回命中数与剩余需 AI 处理的词条。
    private func applyRuleTranslations(to candidates: [TranslationEntry]) -> (hit: Int, remaining: [TranslationEntry]) {
        let positions = Dictionary(uniqueKeysWithValues: entries.indices.map { (entries[$0].id, $0) })
        var remaining: [TranslationEntry] = []
        var hit = 0
        for entry in candidates {
            guard let value = TemplateNameTranslator.shared.translate(entry.original),
                  !value.isEmpty, value != entry.original,
                  let index = positions[entry.id] else {
                remaining.append(entry)
                continue
            }
            entries[index].translated = value
            entries[index].origin = .rule
            selectedIDs.insert(entry.id)
            hit += 1
        }
        return (hit, remaining)
    }

    private func makeBatches(_ candidates: [TranslationEntry], size: Int) -> [[TranslationEntry]] {
        let chunkSize = max(1, min(size, 60))
        var batches: [[TranslationEntry]] = []
        for kind in EntryKind.allCases {
            let values = candidates.filter { $0.kind == kind }
            var offset = 0
            while offset < values.count {
                batches.append(Array(values[offset..<min(offset + chunkSize, values.count)]))
                offset += chunkSize
            }
        }
        return batches
    }

    private func matchesScope(_ entry: TranslationEntry) -> Bool {
        entry.occurrences.contains { occurrence in
            (selectedSource == nil || occurrence.source == selectedSource)
                && (selectedType == nil || occurrence.type == selectedType)
        }
    }

    private func scoped(_ entry: TranslationEntry) -> TranslationEntry {
        var copy = entry
        copy.occurrences = entry.occurrences.filter { occurrence in
            (selectedSource == nil || occurrence.source == selectedSource)
                && (selectedType == nil || occurrence.type == selectedType)
                && (selectedCategory == nil || occurrence.categoryName == selectedCategory)
                && (focusedPlugin == nil || occurrence.pluginPath == focusedPlugin)
        }
        return copy
    }

    private func refreshAuxiliaryData() async {
        async let records = memory.all()
        async let operations = applier.operations()
        memoryRecords = await records
        backupOperations = await operations
    }

    private func refreshMemory() async {
        memoryRecords = await memory.all()
    }
}

struct PluginEntryStats: Sendable {
    var total = 0
    var pending = 0
    var selectableIDs: Set<String> = []
}

private struct TranslationBatchResult: Sendable {
    let batch: [TranslationEntry]
    let values: [String: String]
    let error: String?
}
