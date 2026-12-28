import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    @Published private(set) var configuration: AIConfiguration
    @Published private(set) var apiKey: String
    @Published var isTesting = false
    @Published var testMessage: String?
    /// 先用内置词表规则翻译，未命中的再交给 AI。
    @Published var useRuleDictionary: Bool {
        didSet { UserDefaults.standard.set(useRuleDictionary, forKey: Self.ruleKey) }
    }

    private static let ruleKey = "FCPXLocalizer.useRuleDictionary"
    private let configurationURL: URL

    /// 配置与密钥保存在同一个本地文件里，不经过系统钥匙串，避免每次启动都弹授权。
    private struct Persisted: Codable {
        var configuration: AIConfiguration
        var apiKey: String
    }

    init(configurationURL: URL? = nil) {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FCPXLocalizer", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.configurationURL = configurationURL ?? directory.appendingPathComponent("settings.json")

        if let data = try? Data(contentsOf: self.configurationURL) {
            if let persisted = try? JSONDecoder().decode(Persisted.self, from: data) {
                self.configuration = persisted.configuration
                self.apiKey = persisted.apiKey
            } else if let legacy = try? JSONDecoder().decode(AIConfiguration.self, from: data) {
                self.configuration = legacy
                self.apiKey = ""
            } else {
                self.configuration = AIConfiguration()
                self.apiKey = ""
            }
        } else {
            self.configuration = AIConfiguration()
            self.apiKey = ""
        }
        self.useRuleDictionary = UserDefaults.standard.object(forKey: Self.ruleKey) as? Bool ?? true
    }

    func save(configuration: AIConfiguration, apiKey: String) throws {
        self.configuration = configuration
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let persisted = Persisted(configuration: configuration, apiKey: self.apiKey)
        let data = try encoder.encode(persisted)
        try data.write(to: configurationURL, options: .atomic)
        // 仅本人可读写
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationURL.path)
        testMessage = nil
    }
}
