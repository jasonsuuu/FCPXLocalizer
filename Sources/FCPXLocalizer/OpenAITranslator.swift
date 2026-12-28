import Foundation

enum AIError: LocalizedError {
    case invalidConfiguration
    case missingAPIKey
    case badResponse
    case invalidJSON(String)
    case http(Int, String)

    /// 模型返回内容无法解析时，可安全地用更小批次重试。
    var isParseFailure: Bool {
        if case .invalidJSON = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "请检查 AI 接口地址和模型名称"
        case .missingAPIKey: return "请先在 AI 设置中填写 API Key"
        case .badResponse: return "AI 接口返回了无法识别的响应"
        case .invalidJSON(let preview):
            let text = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return "模型没有按要求返回 JSON，请重试或更换模型" }
            return "模型返回的内容不是可解析的 JSON。原始响应片段：\n" + String(text.prefix(200))
        case .http(let code, let body):
            if code == 401 || code == 403 { return "API Key 无效或没有权限（HTTP \(code)）" }
            if code == 429 { return "请求过于频繁或额度不足（HTTP 429）" }
            let message = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return "AI 接口返回 HTTP \(code)" + (message.isEmpty ? "" : "：\(message)")
        }
    }
}

struct OpenAITranslator: Sendable {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func translate(
        entries: [TranslationEntry],
        configuration: AIConfiguration,
        apiKey: String,
        splitDepth: Int = 0,
        allowSplit: Bool = true
    ) async throws -> [String: String] {
        guard configuration.isValid, let endpoint = configuration.endpoint else {
            throw AIError.invalidConfiguration
        }
        guard configuration.isLocal || !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.missingAPIKey
        }
        guard !entries.isEmpty else { return [:] }

        do {
            return try await perform(
                entries: entries,
                endpoint: endpoint,
                configuration: configuration,
                apiKey: apiKey
            )
        } catch let error as AIError where error.isParseFailure {
            // 整批无法解析时，拆成两半分别重试，避免个别条目拖垮整批。
            guard allowSplit, splitDepth < 3, entries.count > 1 else { throw error }
            let middle = entries.count / 2
            async let first = translate(
                entries: Array(entries[..<middle]),
                configuration: configuration,
                apiKey: apiKey,
                splitDepth: splitDepth + 1
            )
            async let second = translate(
                entries: Array(entries[middle...]),
                configuration: configuration,
                apiKey: apiKey,
                splitDepth: splitDepth + 1
            )
            var merged = try await first
            merged.merge(try await second) { current, _ in current }
            return merged
        }
    }

    private func perform(
        entries: [TranslationEntry],
        endpoint: URL,
        configuration: AIConfiguration,
        apiKey: String
    ) async throws -> [String: String] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }

        let items = entries.enumerated().map { index, entry in
            TranslationPayload(id: String(index + 1), text: entry.original)
        }
        let systemPrompt = """
        你是 Final Cut Pro 与 Apple Motion 的专业简体中文本地化译者。
        将输入中的插件名、类别名、分组名和发布参数名翻译成自然、简洁、符合 FCPX 中文界面习惯的简体中文。
        规则：
        1. 只返回 JSON 数组，每项格式为 {"id":"原输入 id","translation":"译文"}，不要 Markdown，不要解释。
        2. 每一项都必须返回，id 必须原样保留，不得合并、遗漏或新增。
        3. 保留原有数字、编号、占位符、尺寸、品牌名和产品前缀，例如 motionVFX、mTitle、Alex4D、4K。
        4. 已有中文保留，只翻译残留英文。译文不要加引号、句号或原文没有的解释。
        5. 插件名称应简短自然；发布参数采用行业术语，例如 Opacity=不透明度，Position=位置，Scale=缩放。
        6. 无法确定的专有名词保留原文，不要臆造品牌中文名。
        """
        var userPrompt = "请翻译以下内容：\n" + (try encodeJSON(items))
        if !configuration.terminology.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            userPrompt += "\n\n术语要求：\n" + configuration.terminology.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let body = ChatRequest(
            model: configuration.model.trimmingCharacters(in: .whitespacesAndNewlines),
            messages: [
                ChatMessage(role: "system", content: systemPrompt),
                ChatMessage(role: "user", content: userPrompt)
            ]
        )
        request.httpBody = try JSONEncoder().encode(body)

        var lastError: Error?
        for attempt in 0..<3 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
                guard (200..<300).contains(http.statusCode) else {
                    let text = String(data: data, encoding: .utf8) ?? ""
                    let error = AIError.http(http.statusCode, String(text.prefix(360)))
                    if http.statusCode == 429 || http.statusCode >= 500 {
                        lastError = error
                        if attempt < 2 {
                            try await Task.sleep(nanoseconds: UInt64(600_000_000 * (1 << attempt)))
                            continue
                        }
                    }
                    throw error
                }
                let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
                guard let content = decoded.choices.first?.message.content else { throw AIError.badResponse }
                return try AIResponseParser.parse(content: content, entries: entries)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                if attempt < 2, isRetryable(error) {
                    try await Task.sleep(nanoseconds: UInt64(600_000_000 * (1 << attempt)))
                    continue
                }
                throw error
            }
        }
        throw lastError ?? AIError.badResponse
    }

    private func isRetryable(_ error: Error) -> Bool {
        if error is URLError { return true }
        return false
    }

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try JSONEncoder().encode(value)
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}

enum AIResponseParser {
    private static let textKeys = ["translation", "zh", "zh_cn", "zhcn", "中文", "译文", "text", "result", "value", "translated", "output"]
    private static let idKeys = ["id", "index", "i", "n", "no", "编号", "序号"]
    private static let originalKeys = ["original", "source", "input", "原文", "en"]

    static func parse(content: String, entries: [TranslationEntry]) throws -> [String: String] {
        let cleaned = clean(content)
        guard let data = cleaned.data(using: .utf8) else { throw AIError.invalidJSON(content) }

        if let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            var byID: [String: String] = [:]
            var byOriginal: [String: String] = [:]
            collect(root, byID: &byID, byOriginal: &byOriginal, depth: 0)

            var result = mapByID(byID, entries: entries)
            if result.isEmpty { result = mapByOriginal(byOriginal, entries: entries) }
            if result.isEmpty, let array = root as? [Any] {
                let strings = array.compactMap { $0 as? String }
                if strings.count == entries.count {
                    for (index, text) in strings.enumerated() { result[entries[index].id] = text }
                }
            }
            // 合法的 JSON：即使没有可用译文（模型认为无需翻译）也不算格式错误，
            // 直接返回空结果，由调用方统计“模型未给出译文”。
            return sanitize(result, entries: entries)
        }

        // 兜底：整段不是合法 JSON（被截断、夹杂广告或多段数组）时，逐个抢救合法对象。
        let salvaged = sanitize(mapByID(salvageObjects(in: cleaned), entries: entries), entries: entries)
        guard !salvaged.isEmpty else { throw AIError.invalidJSON(content) }
        return salvaged
    }

    private static func salvageObjects(in text: String) -> [String: String] {
        let nsText = text as NSString
        guard let regex = try? NSRegularExpression(pattern: "\\{[^{}]*\\}") else { return [:] }
        var output: [String: String] = [:]
        for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            let fragment = nsText.substring(with: match.range)
            guard let data = fragment.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let value = textValue(dict) else { continue }
            if let id = idValue(dict) {
                output[id] = value
            } else if let original = firstString(dict, keys: originalKeys) {
                output[original] = value
            }
        }
        return output
    }

    // MARK: - 结构遍历

    private static func collect(
        _ node: Any,
        byID: inout [String: String],
        byOriginal: inout [String: String],
        depth: Int
    ) {
        guard depth < 6 else { return }

        if let dict = node as? [String: Any] {
            for key in ["translations", "data", "result", "results", "items", "list"] {
                if let nested = dict[key], !(nested is String) {
                    collect(nested, byID: &byID, byOriginal: &byOriginal, depth: depth + 1)
                }
            }
            if let text = textValue(dict) {
                if let id = idValue(dict) {
                    byID[id] = text
                }
                if let original = firstString(dict, keys: originalKeys) {
                    byOriginal[original] = text
                }
                return
            }
            for (key, value) in dict {
                if let text = textValue(value) {
                    if Int(key.trimmingCharacters(in: .whitespaces)) != nil {
                        byID[key] = text
                    } else {
                        byOriginal[key] = text
                    }
                } else if value is [Any] || value is [String: Any] {
                    collect(value, byID: &byID, byOriginal: &byOriginal, depth: depth + 1)
                }
            }
            return
        }

        if let array = node as? [Any] {
            for element in array {
                collect(element, byID: &byID, byOriginal: &byOriginal, depth: depth + 1)
            }
        }
    }

    private static func textValue(_ node: Any) -> String? {
        if let string = node as? String { return string }
        guard let dict = node as? [String: Any] else { return nil }
        for key in textKeys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
        }
        if let nested = dict["translation"], let text = textValue(nested) { return text }
        return nil
    }

    private static func idValue(_ dict: [String: Any]) -> String? {
        for key in idKeys {
            if let value = dict[key] as? String { return value.trimmingCharacters(in: .whitespaces) }
            if let value = dict[key] as? Int { return String(value) }
            if let value = dict[key] as? Double { return String(Int(value)) }
        }
        return nil
    }

    private static func firstString(_ dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
        }
        return nil
    }

    // MARK: - 映射与清洗

    private static func mapByID(_ values: [String: String], entries: [TranslationEntry]) -> [String: String] {
        var output: [String: String] = [:]
        for (key, text) in values {
            let digits = key.trimmingCharacters(in: .whitespaces).filter(\.isNumber)
            guard let index = Int(digits), entries.indices.contains(index - 1) else { continue }
            output[entries[index - 1].id] = text
        }
        return output
    }

    private static func mapByOriginal(_ values: [String: String], entries: [TranslationEntry]) -> [String: String] {
        var lookup: [String: TranslationEntry] = [:]
        for entry in entries {
            lookup[TextRules.normalized(entry.original).lowercased()] = entry
        }
        var output: [String: String] = [:]
        for (key, text) in values {
            if let entry = lookup[TextRules.normalized(key).lowercased()] {
                output[entry.id] = text
            }
        }
        return output
    }

    private static func sanitize(_ values: [String: String], entries: [TranslationEntry]) -> [String: String] {
        let entryMap = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        var result: [String: String] = [:]
        for (id, rawValue) in values {
            guard let entry = entryMap[id] else { continue }
            var value = stripWatermark(rawValue)
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = value.first, "\"'「」".contains(first), value.count > 1 { value.removeFirst() }
            while let last = value.last, "\"'「」".contains(last), value.count > 1 { value.removeLast() }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value != entry.original else { continue }
            result[id] = value
        }
        return result
    }

    /// 部分中转服务会在译文尾部拼接自己的域名，这里只清理明显的网址尾巴。
    private static func stripWatermark(_ value: String) -> String {
        let pattern = #"\s*[-–—]\s*(?:https?://)?(?:www\.)?[\w-]+\.(?:com|net|cn|org|cc|top|io|me|vip|xyz|app)\S*\s*$"#
        guard let range = value.range(of: pattern, options: .regularExpression) else { return value }
        let trimmed = String(value[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? value : trimmed
    }

    private static func clean(_ content: String) -> String {
        var value = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("```"), let newline = value.firstIndex(of: "\n") {
            value = String(value[value.index(after: newline)...])
            if let end = value.range(of: "```", options: .backwards) {
                value = String(value[..<end.lowerBound])
            }
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.hasPrefix("[") && !value.hasPrefix("{") {
            if let start = value.firstIndex(where: { $0 == "[" || $0 == "{" }) {
                let closing: Character = value[start] == "[" ? "]" : "}"
                if let end = value.lastIndex(of: closing), start < end {
                    value = String(value[start...end])
                }
            }
        }
        return value
    }
}

private struct TranslationPayload: Encodable {
    let id: String
    let text: String
}

private struct ChatRequest: Encodable {
    let model: String
    let temperature = 0.2
    let stream = false
    let max_tokens = 4096
    let messages: [ChatMessage]
}

private struct ChatMessage: Encodable {
    let role: String
    let content: String
}

private struct ChatResponse: Decodable {
    let choices: [Choice]

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let content: String
    }
}
