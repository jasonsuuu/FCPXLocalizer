import Foundation

enum TemplateError: LocalizedError {
    case unsupportedEncoding(String)
    case invalidTemplate(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedEncoding(let path): return "无法识别文件编码：\(path)"
        case .invalidTemplate(let path): return "模板内容无法解析：\(path)"
        }
    }
}

enum TemplateEngine {
    static func read(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        throw TemplateError.unsupportedEncoding(url.lastPathComponent)
    }

    static func parameterNames(in text: String) -> [String] {
        let nsText = text as NSString
        var result: [String] = []
        var seen = Set<String>()
        for match in targetMatches(in: text) {
            let raw = nsText.substring(with: match.range(at: 1))
            let name = unescapeXML(raw)
            if seen.insert(name).inserted { result.append(name) }
        }
        return result
    }

    static func replacingParameters(in text: String, translations: [String: String]) -> (text: String, count: Int) {
        guard !translations.isEmpty else { return (text, 0) }
        let nsText = text as NSString
        let matches = targetMatches(in: text)
        let output = NSMutableString(string: text)
        var count = 0

        for match in matches.reversed() {
            let range = match.range(at: 1)
            let raw = nsText.substring(with: range)
            let original = unescapeXML(raw)
            guard let translated = translations[original], translated != original else { continue }
            let escaped = escapeXML(translated)
            guard escaped != raw else { continue }
            output.replaceCharacters(in: range, with: escaped)
            count += 1
        }
        return (output as String, count)
    }

    static func replacingTheme(in text: String, matching names: Set<String>, newName: String) -> (text: String, changed: Bool) {
        let candidates = Set(names.map { normalizedTheme($0) })
        guard !candidates.isEmpty else { return (text, false) }
        var remainder = Substring(text)
        var output = ""
        var changed = false

        while let open = remainder.range(of: "<theme>"),
              let close = remainder.range(of: "</theme>", range: open.upperBound..<remainder.endIndex) {
            output += remainder[remainder.startIndex..<open.upperBound]
            let value = String(remainder[open.upperBound..<close.lowerBound])
            if candidates.contains(normalizedTheme(value)) {
                output += escapeXML(newName)
                if value != newName { changed = true }
            } else {
                output += value
            }
            remainder = remainder[close.lowerBound...]
        }
        output += remainder
        return (output, changed)
    }

    static func templateFiles(in directory: URL, fileManager: FileManager = .default) -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator {
            if TextRules.templateExtensions.contains(url.pathExtension.lowercased()) {
                files.append(url)
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    static func directTemplateFiles(in directory: URL, fileManager: FileManager = .default) -> [URL] {
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { TextRules.templateExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
    }

    static func writePreservingAttributes(_ text: String, to url: URL) throws {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let data = text.data(using: .utf8) else { throw TemplateError.invalidTemplate(url.path) }
        try data.write(to: url, options: .atomic)
        if let permissions = attributes?[.posixPermissions] {
            try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        }
    }

    static func escapeXML(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func unescapeXML(_ value: String) -> String {
        value.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func normalizedTheme(_ value: String) -> String {
        TextRules.normalized(unescapeXML(value)).lowercased()
    }

    private static func targetMatches(in text: String) -> [NSTextCheckingResult] {
        let range = NSRange(text.startIndex..., in: text)
        guard let blocks = try? NSRegularExpression(
            pattern: #"<publishSettings\b[^>]*>[\s\S]*?</publishSettings>"#,
            options: [.caseInsensitive]
        ), let targets = try? NSRegularExpression(
            pattern: #"<target\b[^>]*?\bname\s*=\s*[\"']([^\"']*)[\"']"#,
            options: [.caseInsensitive]
        ) else { return [] }

        var result: [NSTextCheckingResult] = []
        for block in blocks.matches(in: text, range: range) {
            result.append(contentsOf: targets.matches(in: text, range: block.range))
        }
        return result
    }
}
