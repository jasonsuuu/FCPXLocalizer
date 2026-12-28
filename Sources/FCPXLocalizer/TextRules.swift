import Foundation

enum TextRules {
    static let templateExtensions: Set<String> = ["moti", "moef", "motn", "motr"]
    static let protectedFolderNames: Set<String> = [
        "media", "media files", "assets", "images", "movies", "audio", "sounds",
        "smoke footages", "avatars", "textures", "footage"
    ]

    private static let passthroughTokens: Set<String> = [
        "fcpx", "fcp", "hud", "vcr", "tv", "ui", "rgb", "hsv", "hdr", "sdr",
        "vr", "ar", "usb", "gif", "png", "jpg", "jpeg", "pdf", "dvd", "vhs",
        "led", "lcd", "4k", "8k", "hd", "uhd", "fps", "dpi", "mm", "cm", "px",
        "motionvfx", "alex4d", "mspy", "mreveler", "emul8", "max", "qr"
    ]

    static func normalized(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func makeKey(kind: EntryKind, original: String) -> String {
        kind.rawValue + ":" + normalized(original).lowercased()
    }

    static func containsCJK(_ value: String) -> Bool {
        value.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
    }

    static func isSeparator(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        for scalar in trimmed.unicodeScalars {
            if (0xFE00...0xFE0F).contains(scalar.value) || (0x200B...0x200D).contains(scalar.value) {
                continue
            }
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                return false
            }
        }
        return true
    }

    /// 只取连续的拉丁字母段，避免中文与 X/Y/Z 等坐标轴字母粘连时被算成一个待译词。
    private static func latinWords(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "[A-Za-z]+") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            return String(text[range])
        }
    }

    static func needsTranslation(_ value: String) -> Bool {
        let text = normalized(value)
        guard !text.isEmpty, !isSeparator(text) else { return false }
        if text.range(of: #"^[0-9A-Fa-f-]{20,}$"#, options: .regularExpression) != nil { return false }
        if text.allSatisfy({ $0.isNumber || $0 == " " || $0 == "_" || $0 == "-" || $0 == "." }) { return false }

        let latinWords = Self.latinWords(in: text).filter { word in
            if passthroughTokens.contains(word.lowercased()) { return false }
            if word == word.uppercased(), word.count <= 5 { return false }
            return word.count > 1
        }
        return !latinWords.isEmpty
    }

    static func isProtectedFolder(_ name: String) -> Bool {
        protectedFolderNames.contains(normalized(name).lowercased())
    }

    /// 目录显示名：FxFactory 风格的 `xxx.localized` 包，显示名不含后缀。
    static func displayBase(_ name: String) -> String {
        let suffix = localizedSuffix(name)
        guard !suffix.isEmpty else { return name }
        return String(name.dropLast(suffix.count))
    }

    /// 需要保留的 `.localized` 后缀，重命名时必须原样带回，否则插件会被 FCPX 忽略。
    static func localizedSuffix(_ name: String) -> String {
        name.lowercased().hasSuffix(".localized") ? String(name.suffix(".localized".count)) : ""
    }

    static func isFxFactoryDirectory(_ url: URL, fileManager: FileManager = .default) -> Bool {
        if url.lastPathComponent.lowercased().hasSuffix(".localized") { return true }
        if fileManager.fileExists(atPath: url.appendingPathComponent(".fxfactory.plist").path) { return true }
        return fileManager.fileExists(atPath: url.appendingPathComponent(".localized/en.strings").path)
    }

    static func sanitizedFileName(_ value: String) -> String {
        normalized(value).replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
    }
}
