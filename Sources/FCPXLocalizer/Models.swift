import Foundation

enum PluginSource: String, Codable, CaseIterable, Sendable {
    case user
    case system

    var title: String {
        switch self {
        case .user: return "用户插件"
        case .system: return "系统插件"
        }
    }

    var rootURL: URL {
        switch self {
        case .user:
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Movies/Motion Templates.localized", isDirectory: true)
        case .system:
            return URL(fileURLWithPath: "/Library/Application Support/Final Cut Pro/Templates.localized", isDirectory: true)
        }
    }
}

enum PluginType: String, Codable, CaseIterable, Sendable {
    case titles
    case effects
    case generators
    case transitions
    case compositions

    var folderName: String {
        switch self {
        case .titles: return "Titles.localized"
        case .effects: return "Effects.localized"
        case .generators: return "Generators.localized"
        case .transitions: return "Transitions.localized"
        case .compositions: return "Compositions.localized"
        }
    }

    var title: String {
        switch self {
        case .titles: return "字幕"
        case .effects: return "效果"
        case .generators: return "发生器"
        case .transitions: return "转场"
        case .compositions: return "合成"
        }
    }

    var icon: String {
        switch self {
        case .titles: return "textformat"
        case .effects: return "wand.and.stars"
        case .generators: return "square.on.square"
        case .transitions: return "arrow.left.arrow.right"
        case .compositions: return "square.stack.3d.up"
        }
    }
}

enum EntryKind: String, Codable, CaseIterable, Sendable {
    case plugin
    case group
    case template
    case parameter

    var title: String {
        switch self {
        case .plugin: return "插件名称"
        case .group: return "分组名称"
        case .template: return "模板名称"
        case .parameter: return "发布参数"
        }
    }

    var shortTitle: String {
        switch self {
        case .plugin: return "插件"
        case .group: return "分组"
        case .template: return "模板"
        case .parameter: return "参数"
        }
    }

    var icon: String {
        switch self {
        case .plugin: return "puzzlepiece.extension"
        case .group: return "folder"
        case .template: return "rectangle.on.rectangle"
        case .parameter: return "slider.horizontal.3"
        }
    }
}

enum TranslationOrigin: String, Codable, Sendable {
    case none
    case memory
    case rule
    case ai
    case manual

    var title: String {
        switch self {
        case .none: return "待翻译"
        case .memory: return "记忆"
        case .rule: return "词表"
        case .ai: return "AI"
        case .manual: return "手动"
        }
    }
}

struct TranslationOccurrence: Hashable, Codable, Sendable {
    let path: String
    let pluginPath: String
    let source: PluginSource
    let type: PluginType
    var categoryName: String = ""
}

struct TranslationEntry: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let kind: EntryKind
    let original: String
    var translated: String
    var origin: TranslationOrigin
    var occurrences: [TranslationOccurrence]
    /// 原文是否仍含需要翻译的英文；false 表示本身已是中文。
    var needsTranslation: Bool

    init(kind: EntryKind, original: String, occurrence: TranslationOccurrence) {
        self.id = TextRules.makeKey(kind: kind, original: original)
        self.kind = kind
        self.original = original
        self.translated = ""
        self.origin = .none
        self.occurrences = [occurrence]
        self.needsTranslation = TextRules.needsTranslation(original)
    }

    /// 本身已是中文，只做展示，不参与翻译与写入。
    var isAlreadyChinese: Bool { !needsTranslation }

    var cleanTranslation: String {
        translated.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var validationIssue: String? {
        let value = cleanTranslation
        guard !value.isEmpty else { return nil }
        if kind != .parameter, value.contains(where: { $0 == "/" || $0 == ":" || $0 == "\n" || $0 == "\r" }) {
            return "目录名称不能包含 /、: 或换行"
        }
        if value == original { return "译文与原文相同" }
        return nil
    }

    var isReady: Bool {
        needsTranslation && !cleanTranslation.isEmpty && cleanTranslation != original
            && validationIssue == nil && !occurrences.isEmpty
    }
}

struct PluginRecord: Identifiable, Hashable, Codable, Sendable {
    /// 模板所在目录
    let path: String
    let name: String
    /// 插件根目录（类型目录下的一级文件夹）
    let pluginPath: String
    let pluginName: String
    let source: PluginSource
    let type: PluginType
    /// 媒体类型中文名，如「字幕」「效果」
    let categoryName: String
    let groupPath: String?
    let templateFiles: [String]
    let isFxFactory: Bool

    var id: String { path }

    var displayName: String { TextRules.displayBase(name) }
}

struct ScanSnapshot: Sendable {
    var plugins: [PluginRecord]
    var entries: [TranslationEntry]
    var warnings: [String]

    static let empty = ScanSnapshot(plugins: [], entries: [], warnings: [])
}

struct AIConfiguration: Codable, Equatable, Sendable {
    var baseURL = "https://api.deepseek.com/v1"
    var model = "deepseek-chat"
    var terminology = "Bokeh=散景；Drop Zone=拖放区；Lower Third=下三分之一；保留 motionVFX、mTitle 等品牌前缀"
    var batchSize = 24
    var concurrency = 4

    static let presets: [(name: String, baseURL: String, model: String)] = [
        ("DeepSeek", "https://api.deepseek.com/v1", "deepseek-chat"),
        ("通义千问", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus"),
        ("硅基流动", "https://api.siliconflow.cn/v1", "Qwen/Qwen2.5-7B-Instruct"),
        ("OpenAI", "https://api.openai.com/v1", "gpt-4o-mini"),
        ("本地 Ollama", "http://127.0.0.1:11434/v1", "qwen2.5:7b")
    ]

    var endpoint: URL? {
        var value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        guard !value.isEmpty else { return nil }
        if !value.hasSuffix("/chat/completions") { value += "/chat/completions" }
        return URL(string: value)
    }

    var isLocal: Bool {
        guard let host = endpoint?.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    var isValid: Bool {
        endpoint != nil && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && batchSize > 0 && concurrency > 0
    }
}

struct MemoryRecord: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let kind: EntryKind
    let original: String
    var translation: String
    var updatedAt: Date
    /// 记录这条译文的来源，用于判断可否被词表覆盖（手动译文最高优先）。
    var origin: TranslationOrigin

    private enum CodingKeys: String, CodingKey { case id, kind, original, translation, updatedAt, origin }

    init(
        id: String,
        kind: EntryKind,
        original: String,
        translation: String,
        updatedAt: Date,
        origin: TranslationOrigin
    ) {
        self.id = id
        self.kind = kind
        self.original = original
        self.translation = translation
        self.updatedAt = updatedAt
        self.origin = origin
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        // 旧版本的「类别」类型已并入插件，遇到无法识别的类型按模板处理。
        let rawKind = try container.decode(String.self, forKey: .kind)
        kind = EntryKind(rawValue: rawKind) ?? .template
        original = try container.decode(String.self, forKey: .original)
        translation = try container.decode(String.self, forKey: .translation)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        // 旧数据没有来源字段，按 AI 处理，允许被词表统一。
        origin = try container.decodeIfPresent(TranslationOrigin.self, forKey: .origin) ?? .ai
    }
}

struct FileBackup: Codable, Sendable {
    let originalPath: String
    let backupPath: String
}

struct RenameRecord: Codable, Sendable {
    let oldPath: String
    let newPath: String
}

struct BackupOperation: Identifiable, Codable, Sendable {
    let id: String
    let date: Date
    let summary: String
    var files: [FileBackup]
    var renames: [RenameRecord]
    var restored: Bool
}

struct ApplyReport: Sendable {
    var changedFiles = 0
    var changedParameters = 0
    var renamedItems = 0
    var errors: [String] = []
    var operationID: String?
}
