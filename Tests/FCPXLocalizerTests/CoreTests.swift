import XCTest
@testable import FCPXLocalizer

final class CoreTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FCPXLocalizerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testPublishedParameterReplacementIsScopedAndEscaped() {
        let xml = """
        <template>
          <target name="Outside Value"/>
          <publishSettings>
            <target object="1" name="Blur Amount"/>
          </publishSettings>
          <publishSettings>
            <target object="2" name='Title Color'/>
          </publishSettings>
        </template>
        """
        XCTAssertEqual(TemplateEngine.parameterNames(in: xml), ["Blur Amount", "Title Color"])
        let replaced = TemplateEngine.replacingParameters(
            in: xml,
            translations: ["Blur Amount": "模糊 & 强度", "Title Color": "标题颜色", "Outside Value": "错误"]
        )
        XCTAssertEqual(replaced.count, 2)
        XCTAssertTrue(replaced.text.contains("name=\"模糊 &amp; 强度\""))
        XCTAssertTrue(replaced.text.contains("name='标题颜色'"))
        XCTAssertTrue(replaced.text.contains("name=\"Outside Value\""))
    }

    func testTextRulesSkipIdentifiersAndSeparators() {
        XCTAssertTrue(TextRules.needsTranslation("Drop Zone 01"))
        XCTAssertTrue(TextRules.needsTranslation("模糊 Amount"))
        XCTAssertTrue(TextRules.needsTranslation("标题 2nd 颜色"))
        XCTAssertFalse(TextRules.needsTranslation("━━━━━━"))
        XCTAssertFalse(TextRules.needsTranslation("0123"))
        XCTAssertFalse(TextRules.needsTranslation("6D6F5A5B-1234-1234-1234-123456789ABC"))
        XCTAssertFalse(TextRules.needsTranslation("HUD"))
        // 中文文案里仅含 X/Y/Z 坐标轴字母时无需再翻译
        XCTAssertFalse(TextRules.needsTranslation("左括号Y位置"))
        XCTAssertFalse(TextRules.needsTranslation("右括号y位置"))
        XCTAssertFalse(TextRules.needsTranslation("括号右Y位置"))
        XCTAssertFalse(TextRules.needsTranslation("括号左X位置"))
        XCTAssertFalse(TextRules.needsTranslation("中心Z位置"))
    }

    func testAIParserAcceptsFencedJSONAndNumericIDs() throws {
        let occurrence = TranslationOccurrence(path: "/tmp/a", pluginPath: "/tmp", source: .user, type: .effects)
        let first = TranslationEntry(kind: .parameter, original: "Opacity", occurrence: occurrence)
        let second = TranslationEntry(kind: .parameter, original: "Position", occurrence: occurrence)
        let content = "```json\n[{\"id\":1,\"translation\":\"不透明度\"},{\"id\":\"2\",\"translation\":\"位置\"}]\n```"
        let result = try AIResponseParser.parse(content: content, entries: [first, second])
        XCTAssertEqual(result[first.id], "不透明度")
        XCTAssertEqual(result[second.id], "位置")
    }

    func testAIParserAcceptsAlternativeShapes() throws {
        let occurrence = TranslationOccurrence(path: "/tmp/a", pluginPath: "/tmp", source: .user, type: .effects)
        let first = TranslationEntry(kind: .parameter, original: "Opacity", occurrence: occurrence)
        let second = TranslationEntry(kind: .parameter, original: "Position", occurrence: occurrence)
        let entries = [first, second]

        // 数字键对象
        let numericKeys = try AIResponseParser.parse(content: "{\"1\":\"不透明度\",\"2\":\"位置\"}", entries: entries)
        XCTAssertEqual(numericKeys[first.id], "不透明度")
        XCTAssertEqual(numericKeys[second.id], "位置")

        // 包裹对象 + 别名字段
        let envelope = try AIResponseParser.parse(
            content: "{\"translations\":[{\"id\":1,\"zh\":\"不透明度\"},{\"id\":\"2\",\"text\":\"位置\"}]}",
            entries: entries
        )
        XCTAssertEqual(envelope[first.id], "不透明度")
        XCTAssertEqual(envelope[second.id], "位置")

        // 按原文为键
        let keyedByOriginal = try AIResponseParser.parse(
            content: "{\"Opacity\":\"不透明度\",\"Position\":\"位置\"}",
            entries: entries
        )
        XCTAssertEqual(keyedByOriginal[first.id], "不透明度")
        XCTAssertEqual(keyedByOriginal[second.id], "位置")

        // 顺序返回的纯字符串数组
        let positional = try AIResponseParser.parse(content: "[\"不透明度\",\"位置\"]", entries: entries)
        XCTAssertEqual(positional[first.id], "不透明度")
        XCTAssertEqual(positional[second.id], "位置")
    }

    func testAIParserReportsRawContentWhenUnparseable() {
        let occurrence = TranslationOccurrence(path: "/tmp/a", pluginPath: "/tmp", source: .user, type: .effects)
        let entry = TranslationEntry(kind: .parameter, original: "Opacity", occurrence: occurrence)
        XCTAssertThrowsError(
            try AIResponseParser.parse(content: "1. 不透明度\n2. 位置", entries: [entry])
        ) { error in
            guard case .invalidJSON(let preview) = error as? AIError else {
                return XCTFail("应抛出 invalidJSON，实际：\(error)")
            }
            XCTAssertTrue(preview.contains("不透明度"))
        }
    }

    func testRuleTranslatorProducesConsistentChineseNames() {
        XCTAssertEqual(TemplateNameTranslator.shared.translate("mTitle Glitch 22"), "标题故障 22")
        XCTAssertEqual(TemplateNameTranslator.shared.translate("Zoom In"), "放大")
        // 纯品牌 / 缩写不该被瞎翻
        XCTAssertNil(TemplateNameTranslator.shared.translate("motionVFX"))
        XCTAssertNil(TemplateNameTranslator.shared.translate("HUD"))
        XCTAssertNil(TemplateNameTranslator.shared.translate("01"))
        // 已全中文的不再处理
        XCTAssertNil(TemplateNameTranslator.shared.translate("标题-故障"))
    }

    func testAIParserSalvagesTruncatedResponse() {
        let occurrence = TranslationOccurrence(path: "/tmp/a", pluginPath: "/tmp", source: .user, type: .effects)
        let first = TranslationEntry(kind: .parameter, original: "Light Spread", occurrence: occurrence)
        let second = TranslationEntry(kind: .parameter, original: "Opacity", occurrence: occurrence)
        let truncated = "[{\"id\":\"1\",\"translation\":\"光晕范围 - www.myssc.net\"},{\"id\":\"2\",\"transl"
        let result = try? AIResponseParser.parse(content: truncated, entries: [first, second])
        XCTAssertEqual(result?[first.id], "光晕范围", "应抢救出完整对象并清掉中转水印")
    }

    func testMemoryRoundTrip() async throws {
        let file = temporaryDirectory.appendingPathComponent("memory.json")
        let occurrence = TranslationOccurrence(path: "/tmp/a", pluginPath: "/tmp", source: .user, type: .effects)
        var entry = TranslationEntry(kind: .parameter, original: "Opacity", occurrence: occurrence)
        entry.translated = "不透明度"
        entry.origin = .manual
        let first = TranslationMemory(fileURL: file)
        await first.remember([entry])
        let second = TranslationMemory(fileURL: file)
        let records = await second.all()
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.translation, "不透明度")
    }

    func testDirectPluginIsNotTreatedAsGroup() async throws {
        let root = temporaryDirectory.appendingPathComponent("Motion Templates.localized", isDirectory: true)
        let plugin = root.appendingPathComponent("Titles.localized/Category/Direct Plugin", isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        try "<template><publishSettings><target name=\"Opacity\"/></publishSettings></template>"
            .write(to: plugin.appendingPathComponent("Direct Plugin.moti"), atomically: true, encoding: .utf8)

        let scanner = PluginScanner(roots: [
            .user: root,
            .system: temporaryDirectory.appendingPathComponent("Missing")
        ])
        let snapshot = await scanner.scan()
        XCTAssertNil(snapshot.plugins.first?.groupPath)
        XCTAssertFalse(snapshot.entries.contains { $0.kind == .group })
        XCTAssertTrue(snapshot.entries.contains { $0.kind == .plugin && $0.original == "Category" })
        XCTAssertTrue(snapshot.entries.contains { $0.kind == .template && $0.original == "Direct Plugin" })
    }

    func testLocalizedBundleIsScannedAndKeepsSuffixOnRename() async throws {
        let root = temporaryDirectory.appendingPathComponent("Motion Templates.localized", isDirectory: true)
        let vendor = root.appendingPathComponent("Compositions.localized/Decode.localized", isDirectory: true)
        let bundle = vendor.appendingPathComponent("Decode-Lower Third.localized", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let template = bundle.appendingPathComponent("Decode-Lower Third.motn")
        try "<template><publishSettings><target name=\"Opacity\"/></publishSettings></template>"
            .write(to: template, atomically: true, encoding: .utf8)

        let scanner = PluginScanner(roots: [.user: root, .system: temporaryDirectory.appendingPathComponent("Missing")])
        let snapshot = await scanner.scan()
        XCTAssertEqual(snapshot.plugins.count, 1)
        XCTAssertTrue(
            snapshot.entries.contains { $0.kind == .template && $0.original == "Decode-Lower Third" },
            "以 .localized 结尾的模板包名应可翻译，且原文不含后缀"
        )

        var target = try XCTUnwrap(snapshot.entries.first { $0.kind == .template })
        target.translated = "解码-下三分之一"
        target.origin = .manual
        let applier = LocalizationApplier(backupRoot: temporaryDirectory.appendingPathComponent("Backups"))
        let report = await applier.apply(entries: [target])
        XCTAssertTrue(report.errors.isEmpty, report.errors.joined(separator: "\n"))

        let renamed = vendor.appendingPathComponent("解码-下三分之一.localized", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path), "重命名后必须保留 .localized 后缀")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.appendingPathComponent("解码-下三分之一.motn").path))

        let errors = try await applier.restore(operationID: try XCTUnwrap(report.operationID))
        XCTAssertTrue(errors.isEmpty, errors.joined(separator: "\n"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: template.path))
    }

    func testDirectApplyWritesWithoutBackupRecord() async throws {
        let root = temporaryDirectory.appendingPathComponent("Motion Templates.localized", isDirectory: true)
        let plugin = root.appendingPathComponent("Effects.localized/Category/Glow", isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        let template = plugin.appendingPathComponent("Glow.moef")
        try "<template><publishSettings><target name=\"Blur Amount\"/></publishSettings></template>"
            .write(to: template, atomically: true, encoding: .utf8)

        let scanner = PluginScanner(roots: [.user: root, .system: temporaryDirectory.appendingPathComponent("Missing")])
        let snapshot = await scanner.scan()
        var parameter = try XCTUnwrap(snapshot.entries.first { $0.original == "Blur Amount" })
        parameter.translated = "模糊强度"
        parameter.origin = .manual

        let applier = LocalizationApplier(backupRoot: temporaryDirectory.appendingPathComponent("Backups"))
        let report = await applier.apply(entries: [parameter], createBackup: false)
        XCTAssertEqual(report.changedParameters, 1)
        XCTAssertNil(report.operationID, "直接应用不应生成备份记录")
        XCTAssertTrue(try String(contentsOf: template, encoding: .utf8).contains("模糊强度"))

        let operations = await applier.operations()
        XCTAssertTrue(operations.isEmpty)
    }

    func testScanApplyAndRestore() async throws {
        let root = temporaryDirectory.appendingPathComponent("Motion Templates.localized", isDirectory: true)
        let plugin = root.appendingPathComponent("Titles.localized/Basic Titles/Group/Title 01", isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        let template = plugin.appendingPathComponent("Title 01.moti")
        let xml = """
        <template>
          <theme>Group</theme>
          <publishSettings><target object="1" name="Blur Amount"/></publishSettings>
        </template>
        """
        try xml.write(to: template, atomically: true, encoding: .utf8)

        let scanner = PluginScanner(roots: [
            .user: root,
            .system: temporaryDirectory.appendingPathComponent("Missing")
        ])
        let snapshot = await scanner.scan()
        XCTAssertEqual(snapshot.plugins.count, 1)
        XCTAssertTrue(snapshot.entries.contains { $0.kind == .parameter && $0.original == "Blur Amount" })
        XCTAssertTrue(snapshot.entries.contains { $0.kind == .template && $0.original == "Title 01" })

        let translations: [EntryKind: String] = [
            .parameter: "模糊强度",
            .template: "标题 01",
            .group: "字幕分组",
            .plugin: "基础字幕"
        ]
        let targets = snapshot.entries.map { entry in
            var copy = entry
            copy.translated = translations[entry.kind] ?? ""
            copy.origin = .manual
            return copy
        }
        let backupRoot = temporaryDirectory.appendingPathComponent("Backups", isDirectory: true)
        let applier = LocalizationApplier(backupRoot: backupRoot)
        let report = await applier.apply(entries: targets)
        XCTAssertEqual(report.changedParameters, 1)
        XCTAssertTrue(report.errors.isEmpty, report.errors.joined(separator: "\n"))
        XCTAssertNotNil(report.operationID)

        let localizedPlugin = root.appendingPathComponent("Titles.localized/基础字幕/字幕分组/标题 01", isDirectory: true)
        let localizedTemplate = localizedPlugin.appendingPathComponent("标题 01.moti")
        XCTAssertTrue(FileManager.default.fileExists(atPath: localizedTemplate.path))
        let localizedText = try String(contentsOf: localizedTemplate, encoding: .utf8)
        XCTAssertTrue(localizedText.contains("name=\"模糊强度\""))
        XCTAssertTrue(localizedText.contains("<theme>字幕分组</theme>"))

        let errors = try await applier.restore(operationID: try XCTUnwrap(report.operationID))
        XCTAssertTrue(errors.isEmpty, errors.joined(separator: "\n"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: template.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: localizedPlugin.path))
        let restoredText = try String(contentsOf: template, encoding: .utf8)
        XCTAssertTrue(restoredText.contains("name=\"Blur Amount\""))
        XCTAssertTrue(restoredText.contains("<theme>Group</theme>"))
    }
}
