//
//  MotionTemplateLocalizer.swift
//  TemmplatesArchive
//
//  Motion 模板「发布参数」汉化引擎
//
//  原理：FCPX 检查器中显示的发布参数名，来自模板本体文件
//  （.moti / .moef / .motn / .motr，均为 XML）中的：
//      <publishSettings>
//          <target object="..." channel="..." name="Build In"/>
//      </publishSettings>
//  改这里的 name 属性即可改变 FCPX 面板显示的名称。
//  修改只替换属性值，不动其它任何字节，保证文件仍能被 Motion/FCPX 正常解析。
//

import Foundation

// MARK: - 发布参数模型

struct PublishedParameter: Identifiable, Hashable {
    let id = UUID()
    /// 在文件中的序号（第几个 <target name="...">）
    let index: Int
    /// 模板文件路径
    let filePath: String
    /// 原始名称（英文或已汉化）
    var originalName: String
    /// 编辑后的名称
    var localizedName: String

    var isModified: Bool { originalName != localizedName }
    /// 已经是中文或者无需翻译（分隔符 / 空）
    var isChineseOrSeparator: Bool {
        MotionTemplateLocalizer.containsCJK(originalName) || MotionTemplateLocalizer.isSeparator(originalName)
    }
}

// MARK: - 错误

enum TemplateLocalizeError: LocalizedError {
    case templateNotFound(String)
    case unsupportedFile(String)
    case parseFailed(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .templateNotFound(let p): return "未在插件目录中找到模板文件：\(p)"
        case .unsupportedFile(let f): return "不支持的模板格式：\(f)"
        case .parseFailed(let m): return "解析模板失败：\(m)"
        case .writeFailed(let m): return "写入模板失败：\(m)"
        }
    }
}

// MARK: - 汉化引擎

final class MotionTemplateLocalizer {

    static let shared = MotionTemplateLocalizer()
    private init() {
        loadUserDictionary()
    }


    static func containsCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    /// 品牌名 / 单位 / 技术缩写：翻译时可以原样保留，也不算「没翻完」
    static let passthroughLatinTokens: Set<String> = [
        // 品牌 / 插件厂牌
        "alex", "alex4d", "motionvfx", "mspy", "mreveler", "mrevealer", "emul8",
        "hud", "vcr", "tv", "fcp", "fcpx", "apple", "adobe", "mstoryboard",
        "mfilm", "mframed", "max", "qr", "spy",
        // 单位 / 技术缩写
        "mm", "cm", "px", "fps", "dpi", "k", "hd", "uhd", "rgb", "hsv",
        "ui", "vr", "ar", "usb", "gif", "png", "jpg", "jpeg", "pdf",
        "dvd", "vhs", "led", "lcd", "plasma", "sdr", "hdr"
    ]

    /// 品牌词 / 单位（720p、16mm、4k 这类数值+单位也算）
    static func isPassthroughToken(_ w: String) -> Bool {
        if passthroughLatinTokens.contains(w.lowercased()) { return true }
        if w.range(of: #"^\d+[A-Za-z]{1,3}$"#, options: .regularExpression) != nil { return true }
        return false
    }

    /// 是否还残留「像英文单词」的内容（3 个以上字母且不是全大写缩写，如 HUD / RGB / 4K）
    private static let latinWordRegex = try? NSRegularExpression(pattern: "[A-Za-z]{3,}")

    static func hasUntranslatedLatinWords(_ s: String) -> Bool {
        guard let regex = latinWordRegex else { return false }
        let range = NSRange(s.startIndex..., in: s)
        for m in regex.matches(in: s, range: range) {
            guard let r = Range(m.range, in: s) else { continue }
            let word = String(s[r])
            if word != word.uppercased() {
                if Self.isPassthroughToken(word) { continue }   // Alex4D / motionVFX / 8mm
                return true
            }
        }
        return false
    }

    /// 模板里常用分隔线作为视觉分组，例如 ━━━━━━━━ / ________ / ⎼⎼⎼⎼ / 〰️〰️
    /// 判定标准：不含任何字母或数字（必须跳过 U+FE0F 这类变体选择符，
    ///  Foundation 的 CharacterSet.alphanumerics 会把它误判为字母）
    static func isSeparator(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return true }
        for sc in t.unicodeScalars {
            if (0xFE00...0xFE0F).contains(sc.value) { continue }   // 变体选择符
            if (0x200B...0x200D).contains(sc.value) { continue }   // 零宽字符
            if CharacterSet.letters.contains(sc) || CharacterSet.decimalDigits.contains(sc) {
                return false
            }
        }
        return true
    }

    static func escapeXML(_ s: String) -> String {
        var r = s.replacingOccurrences(of: "&", with: "&amp;")
        r = r.replacingOccurrences(of: "<", with: "&lt;")
        r = r.replacingOccurrences(of: ">", with: "&gt;")
        r = r.replacingOccurrences(of: "\"", with: "&quot;")
        return r
    }

    static func unescapeXML(_ s: String) -> String {
        var r = s.replacingOccurrences(of: "&quot;", with: "\"")
        r = r.replacingOccurrences(of: "&gt;", with: ">")
        r = r.replacingOccurrences(of: "&lt;", with: "<")
        r = r.replacingOccurrences(of: "&amp;", with: "&")
        return r
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 原子写会换 inode，这里把原文件的权限位补回去（模板常见 666）
    static func writePreservingPermissions(_ content: String, to url: URL) throws {
        let perms = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions]
        try content.write(to: url, atomically: true, encoding: .utf8)
        if let perms = perms {
            try? FileManager.default.setAttributes([.posixPermissions: perms],
                                                   ofItemAtPath: url.path)
        }
    }

    /// 二进制还原也用同一套权限保持逻辑
    static func writePreservingPermissions(_ data: Data, to url: URL) throws {
        let perms = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions]
        try data.write(to: url, options: .atomic)
        if let perms = perms {
            try? FileManager.default.setAttributes([.posixPermissions: perms],
                                                   ofItemAtPath: url.path)
        }
    }

    // MARK: - 词典与翻译

    /// 用户自定义译名（记忆），key 为原始名称
    private var userDictionary: [String: String] = [:]
    /// 同一份用户译名的小写索引，供逐词拼接时优先命中（词库页面改一个单词就生效）
    private static var userOverrides: [String: String] = [:]
    private var dictionaryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
            .appendingPathComponent("TemplatesArchive", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("publish-translations.json")
    }

    private func loadUserDictionary() {
        userDictionary = [:]
        Self.userOverrides = [:]
        guard let data = try? Data(contentsOf: dictionaryURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        userDictionary = dict
        Self.rebuildOverrides(from: dict)
    }

    /// 词库页面保存后调用，让单例立刻用上新词
    func reloadUserDictionary() {
        loadUserDictionary()
    }

    /// 记住一批译文（AI 补译、或用户在对话框里确认过的结果）。
    /// 记进来之后，下次同类参数名直接命中，不再走网络。
    func rememberTranslations(_ map: [String: String]) {
        var changed = false
        for (key, value) in map {
            let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty, !v.isEmpty, v.caseInsensitiveCompare(k) != .orderedSame else { continue }
            if userDictionary[key] != value {
                userDictionary[key] = value
                changed = true
            }
        }
        guard changed, let data = try? JSONEncoder().encode(userDictionary) else { return }
        try? data.write(to: dictionaryURL)
        Self.rebuildOverrides(from: userDictionary)
    }

    private static func rebuildOverrides(from dict: [String: String]) {
        var m: [String: String] = [:]
        for (k, v) in dict { m[k.lowercased()] = v }
        userOverrides = m
    }

    private func saveUserDictionary(from params: [PublishedParameter]) {
        var changed = false
        for p in params where p.isModified {
            // 只记住用户手动改过的译名，自动翻译结果不落盘，
            // 否则以后改进词典也会被旧结果盖住
            let auto = autoTranslate(p.originalName)
            if auto != p.localizedName {
                userDictionary[p.originalName] = p.localizedName
                changed = true
            }
        }
        guard changed, let data = try? JSONEncoder().encode(userDictionary) else { return }
        try? data.write(to: dictionaryURL)
        Self.rebuildOverrides(from: userDictionary)
    }

    /// 翻译单个参数名。返回 nil 表示无需翻译（已是中文 / 分隔符 / 无法识别）
    func translate(_ name: String) -> String? {
        let trimmed = Self.normalizeSpaces(name)
        if Self.isSeparator(trimmed) { return nil }

        // 1. 用户记忆优先
        if let custom = userDictionary[name] { return custom }
        if let custom = userDictionary[trimmed] { return custom }

        return autoTranslate(trimmed)
    }

    /// 纯自动翻译，不查用户记忆（用于判断某条结果是否被用户手动改过）
    func autoTranslate(_ name: String) -> String? {
        let trimmed = Self.normalizeSpaces(name)
        if Self.isSeparator(trimmed) { return nil }

        // 精确词典
        if let hit = Self.lookup(trimmed) { return hit }
        for cand in Self.singularCandidates(trimmed) {
            if let hit = Self.lookup(cand) { return hit }
        }
        // 半汉化名称：只翻译英文部分
        if Self.containsCJK(trimmed) { return translateMixed(trimmed) }
        // 纯英文：组合规则
        if let r = compose(trimmed) { return r }
        // 兜底：处理 "Content_Position"、"Content_Z.Rotation" 这类下划线/点命名
        if trimmed.contains("_") || trimmed.contains(".") {
            let fixed = trimmed
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: ".", with: " ")
            if fixed != trimmed, let r = compose(Self.normalizeSpaces(fixed)) { return r }
        }
        return nil
    }

    /// 折叠空白并去掉首尾空白
    /// 模板里常见 "Clouds  On/Off" 这种双空格，也有 U+00A0 不换行空格这种隐形字符，
    /// 统一按 Unicode 空白切分，否则同一条参数名会因为一个隐形空格查不到词典
    static func normalizeSpaces(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// 简单复数还原：Clouds -> Cloud，Flashes -> Flash，Glitches -> Glitch
    static func singularCandidates(_ word: String) -> [String] {
        guard word.count > 3 else { return [] }
        var out: [String] = []
        if word.hasSuffix("es") { out.append(String(word.dropLast(2))) }
        if word.hasSuffix("s"), !word.hasSuffix("ss") { out.append(String(word.dropLast())) }
        return out
    }

    static func singularize(_ word: String) -> String {
        singularCandidates(word).first ?? word
    }

    /// 处理中英混排的名称，只翻译英文词
    private func translateMixed(_ name: String) -> String? {
        var work = Self.normalizeSpaces(name)
        var suffix = ""
        var changed = false

        // 开关后缀（不区分大小写，兼容 "模糊 On/Off"）
        let lower = work.lowercased()
        if lower.hasSuffix(" on/off") {
            suffix = "开关"
            work = String(work.dropLast(7)).trimmingCharacters(in: .whitespaces)
            changed = true
        } else if lower.hasSuffix("on/off") {
            suffix = "开关"
            work = String(work.dropLast(6)).trimmingCharacters(in: .whitespaces)
            changed = true
        }

        // 尾部 " All"（如 "位置 All"）译作前缀「整体」
        var allPrefix = false
        if work.lowercased().hasSuffix(" all") {
            allPrefix = true
            work = String(work.dropLast(4)).trimmingCharacters(in: .whitespaces)
            changed = true
        }

        let tokens = work.split(separator: " ").map(String.init)
        var out: [String] = []
        for t in tokens {
            if Self.containsCJK(t) { out.append(t); continue }
            if let hit = Self.lookup(t) {
                out.append(hit); changed = true
                continue
            }
            // "X.Position" / "Content_Position" 这类带分隔符的复合词，拆开再试
            if let sub = translateCompoundToken(t) {
                out.append(sub); changed = true
                continue
            }
            out.append(t)
        }
        guard changed else { return nil }

        var result = Self.joinTokens(out)
        if allPrefix { result = "整体" + result }
        if !suffix.isEmpty, let last = result.unicodeScalars.last,
           last.isASCII, CharacterSet.alphanumerics.contains(last) {
            result += " "
        }
        return result + suffix
    }

    /// 中文之间不留空格，中英之间保留一个空格
    static func joinTokens(_ tokens: [String]) -> String {
        var result = ""
        for (idx, piece) in tokens.enumerated() {
            if idx > 0 {
                let curCJK = piece.unicodeScalars.first.map { (0x4E00...0x9FFF).contains($0.value) } ?? false
                let prevCJK = result.unicodeScalars.last.map { (0x4E00...0x9FFF).contains($0.value) } ?? false
                if !(curCJK && prevCJK) { result += " " }
            }
            result += piece
        }
        return result
    }

    /// 词序组合翻译
    private func compose(_ name: String) -> String? {
        var work = Self.normalizeSpaces(name)
        var suffix = ""
        let lower = work.lowercased()

        // 开关后缀（大小写、双空格都要兼容）
        if lower.hasSuffix(" on/off") {
            suffix = "开关"
            work = String(work.dropLast(7)).trimmingCharacters(in: .whitespaces)
        } else if lower.hasSuffix("on/off") {
            suffix = "开关"
            work = String(work.dropLast(6)).trimmingCharacters(in: .whitespaces)
        }

        guard let base = translatePhrase(work), !base.isEmpty else { return nil }
        return base + suffix
    }

    /// 按最长词组匹配的方式逐词翻译
    private func translatePhrase(_ phrase: String) -> String? {
        if let custom = userDictionary[phrase] { return custom }
        if let hit = Self.lookup(phrase) { return hit }

        // 拆分：保留空格分词，纯数字/符号原样保留
        let tokens = phrase.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }

        var out: [String] = []
        var i = 0
        var translatedAny = false
        while i < tokens.count {
            // 尝试 3 / 2 / 1 词的最长匹配
            var matched = false
            for len in stride(from: min(3, tokens.count - i), through: 1, by: -1) {
                let candidate = tokens[i..<(i + len)].joined(separator: " ")
                if let hit = Self.lookup(candidate) {
                    out.append(hit); i += len; matched = true; translatedAny = true
                    break
                }
                // 复数兜底：Clouds -> Cloud / Flashes -> Flash
                var hitPlural = false
                for singular in Self.singularCandidates(candidate) {
                    if let hit = Self.lookup(singular) {
                        out.append(hit); i += len; matched = true; translatedAny = true
                        hitPlural = true
                        break
                    }
                }
                if hitPlural { break }
            }
            if !matched {
                if let sub = translateCompoundToken(tokens[i]) {
                    out.append(sub); translatedAny = true
                } else {
                    out.append(tokens[i])
                }
                i += 1
            }
        }
        guard translatedAny else { return nil }
        return Self.joinTokens(out)
    }

    /// 处理 "X.Position" / "Content_Position" 这类带点或下划线的复合词
    private func translateCompoundToken(_ token: String) -> String? {
        guard token.contains(".") || token.contains("_") else { return nil }
        let parts = token
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ").map(String.init)
        guard parts.count > 1 else { return nil }

        var out: [String] = []
        var hit = false
        for p in parts {
            if let h = Self.lookup(p) ?? Self.singularCandidates(p).compactMap({ Self.lookup($0) }).first {
                out.append(h); hit = true
            } else {
                out.append(p)
            }
        }
        guard hit else { return nil }
        return Self.joinTokens(out)
    }

    // MARK: - 内置词典

    /// 大小写不敏感索引（模板里常见 "FOOTAGE"、"TEXT" 这种全大写）
    private static let exactLowerIndex: [String: String] = Dictionary(
        exactDictionary.map { ($0.key.lowercased(), $0.value) },
        uniquingKeysWith: { first, _ in first })

    private static let wordLowerIndex: [String: String] = Dictionary(
        wordDictionary.map { ($0.key.lowercased(), $0.value) },
        uniquingKeysWith: { first, _ in first })

    /// 统一查词：用户词库 → 短语 → 完整名称 → 大小写不敏感 → 去尾部标点
    static func lookup(_ s: String) -> String? {
        if let v = userOverrides[s.lowercased()] { return v }
        if let v = wordDictionary[s] { return v }
        if let v = exactDictionary[s] { return v }
        let low = s.lowercased()
        if let v = wordLowerIndex[low] ?? exactLowerIndex[low] { return v }

        // "Bright." / "Hold," 这类带尾部标点的
        let trimmed = s.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?"))
        if trimmed != s, !trimmed.isEmpty {
            if let v = wordDictionary[trimmed] ?? exactDictionary[trimmed] { return v }
            let tl = trimmed.lowercased()
            if let v = wordLowerIndex[tl] ?? exactLowerIndex[tl] { return v }
        }
        return nil
    }

    /// 高频完整名称
    static let exactDictionary: [String: String] = [
        // —— 动画 / 构建 ——
        "Build In": "入场构建",
        "Build Out": "出场构建",
        "Animation In": "入场动画",
        "Animation Out": "出场动画",
        "Animation In On/Off": "入场动画开关",
        "Animation Out On/Off": "出场动画开关",
        "Animation In Speed": "入场速度",
        "Animation Out Speed": "出场速度",
        "Animation Speed": "动画速度",
        "Animation Mode": "动画模式",
        "In Duration": "入场时长",
        "Out Duration": "出场时长",
        "In Direction": "入场方向",
        "Out Direction": "出场方向",
        "In Spread": "入场扩散",
        "Out Spread": "出场扩散",
        "In Random Seed": "入场随机种子",
        "Out Random Seed": "出场随机种子",

        // —— 变换 ——
        "Scale All": "整体缩放",
        "Position All": "整体位置",
        "Zoom In On/Off": "放大开关",
        "Content Scale": "内容缩放",
        "Content Position": "内容位置",
        "Content Rotation": "内容旋转",
        "Content Z Rotation": "内容 Z 轴旋转",
        "Content Opacity": "内容不透明度",
        "Content Blending": "内容混合",
        "Content Blend Mode": "内容混合模式",
        "Content Shadow": "内容阴影",
        "Element Scale": "元素缩放",
        "Element Position": "元素位置",
        "Element Rotation": "元素旋转",
        "Mask Mode On/Off": "遮罩模式开关",

        // —— 文本 ——
        "Text": "文本",
        "Title Text": "标题文字",
        "Subtitle Text": "副标题文字",
        "Description Text": "描述文字",
        "Font": "字体",
        "Title Font": "标题字体",
        "Subtitle Font": "副标题字体",
        "Description Font": "描述字体",
        "Size": "大小",
        "Title Size": "标题大小",
        "Subtitle Size": "副标题大小",
        "Description Size": "描述大小",
        "Text Size": "文字大小",
        "Alignment": "对齐",
        "Title Alignment": "标题对齐",
        "Subtitle Alignment": "副标题对齐",
        "Description Alignment": "描述对齐",
        "Text Alignment": "文字对齐",
        "Line Spacing": "行距",
        "Title Line Spacing": "标题行距",
        "Subtitle Line Spacing": "副标题行距",
        "Text Line Spacing": "文字行距",
        "Tracking": "字距",
        "Title Tracking": "标题字距",
        "Subtitle Tracking": "副标题字距",
        "Description Tracking": "描述字距",
        "Text Tracking": "文字字距",
        "Title Offset": "标题位移",
        "Subtitle Offset": "副标题位移",
        "Text Offset": "文字位移",

        // —— 颜色 / 外观 ——
        "Color": "颜色",
        "Title Color": "标题颜色",
        "Subtitle Color": "副标题颜色",
        "Description Color": "描述颜色",
        "Text Color": "文字颜色",
        "Background Color": "背景颜色",
        "BG Color": "背景颜色",
        "Shadow Color": "阴影颜色",
        "Shadow Opacity": "阴影不透明度",
        "Shadow Blur": "阴影模糊",
        "Shadow Distance": "阴影距离",
        "Shadow Angle": "阴影角度",
        "Shadow On/Off": "阴影开关",
        "Outline": "描边",
        "Outline Color": "描边颜色",
        "Outline Width": "描边宽度",
        "Outline Opacity": "描边不透明度",
        "Outline Blur": "描边模糊",
        "Outline Shade": "描边明暗",
        "Face": "表面",
        "Face Color": "表面颜色",
        "Face Shade": "表面明暗",
        "Shade": "明暗",
        "Baseline": "基线",
        "Anchor Point": "锚点",
        "Letter Anchor Point": "字母锚点",
        "Drop Shadow": "投影",
        "Drop Shadow Color": "投影颜色",
        "Fill": "填充",
        "Glow": "发光",
        "Gradient": "渐变",

        // —— 背景 ——
        "Background": "背景",
        "Background Opacity": "背景不透明度",
        "Background On/Off": "背景开关",
        "BG Opacity": "背景不透明度",

        // —— 边框 / 线条 ——
        "Frame Width": "边框宽度",
        "Frame Height": "边框高度",
        "Frame Color": "边框颜色",
        "Frame Opacity": "边框不透明度",
        "Frame On/Off": "边框开关",
        "Line Color": "线条颜色",
        "Line Width": "线条宽度",
        "Line Opacity": "线条不透明度",
        "Line Position": "线条位置",
        "Lines Color": "线条颜色",

        // —— 图像 / 素材 ——
        "Drop Zone": "拖放区",
        "Drop Zone 1": "拖放区 1",
        "Drop Zone 2": "拖放区 2",
        "Drop Zone Pan": "拖放区平移",
        "Access": "权限",
        "Logo Pan": "标志平移",
        "Logo Scale": "标志缩放",

        // —— 效果 ——
        "Blur Amount": "模糊强度",
        "Prism": "棱镜",
        "Prism Angle": "棱镜角度",
        "Prism Amount": "棱镜强度",
        "Prism On/Off": "棱镜开关",
        "Grain": "颗粒",
        "Grain Blending": "颗粒混合",
        "Grain Strength": "颗粒强度",
        "Grain Scale": "颗粒缩放",
        "Grain Saturation": "颗粒饱和度",
        "Grain Brightness": "颗粒亮度",
        "Grain Hue": "颗粒色相",
        "Noise Amount": "噪点强度",
        "Film Dirt": "画面污迹",
        "Film Dirt Opacity": "污迹不透明度",
        "Film Dirt Scale": "污迹缩放",
        "Texture Opacity": "纹理不透明度",
        "Footage Saturation": "素材饱和度",
        "Bar Opacity": "条块不透明度",
        "Opacity": "不透明度",
        "Blend Mode": "混合模式",

        // —— 杂项 ——
        "Title": "标题",
        "Subtitle": "副标题",
        "Description": "描述",
        "Number": "数量",
        "Count": "数量",
        "Random Seed": "随机种子",
        "Fixed Source": "固定源",
        "Publish OSC": "发布 OSC",
        "Canvas Edit": "画布上可编辑",

        // —— 类别级实测补充 ——
        "Fade In/Out": "淡入淡出", "Fade In": "淡入", "Fade Out": "淡出",
        "Animation In/Out": "入场/出场动画", "Remap": "重映射",
        "Gradient Start": "渐变起点", "Gradient End": "渐变终点",
        "Zoom In": "放大", "Zoom Out": "缩小", "Fade In Out": "淡入淡出",
    ]

    /// 单词 / 短语词典（用于组合翻译）
    static let wordDictionary: [String: String] = [
        // 主体
        "Content": "内容", "Title": "标题", "Subtitle": "副标题", "Text": "文字",
        "Description": "描述", "Background": "背景", "BG": "背景", "Image": "图像",
        "Logo": "标志", "Element": "元素", "Frame": "边框", "Border": "边框",
        "Line": "线条", "Lines": "线条", "Shape": "形状", "Layer": "图层",
        "Group": "组", "Object": "对象", "Source": "源", "Target": "目标",
        "Template": "模板", "Preset": "预设", "Animation": "动画", "Effect": "效果",
        "Generator": "发生器", "Transition": "转场", "Comp": "合成", "Mask": "遮罩",
        "Shadow": "阴影", "Outline": "描边", "Glow": "发光", "Fill": "填充",
        "Stroke": "描边", "Gradient": "渐变", "Texture": "纹理", "Grain": "颗粒",
        "Noise": "噪点", "Film Dirt": "画面污迹", "Prism": "棱镜", "Light": "灯光",
        "Blur": "模糊", "Pan": "平移", "Zoom": "缩放", "Warp": "变形",
        "Face": "表面", "Shade": "明暗", "Baseline": "基线", "Anchor Point": "锚点",
        "Point": "点", "Letter": "字母", "Word": "单词", "Character": "字符",
        "Channel": "通道", "Mix": "混合", "Focus": "焦点", "Roll": "滚动",
        "Spin": "旋转", "Slide": "滑动", "Wipe": "擦除", "Fade": "淡入",
        "Flash": "闪光", "Shake": "抖动", "Wiggle": "摆动", "Bounce": "弹跳",
        "Stretch": "拉伸", "Squeeze": "挤压", "Sharpen": "锐化", "Vignette": "暗角",
        "Tint": "色调", "Temperature": "色温", "Edge": "边缘", "Detail": "细节",
        "Grade": "调色", "Look": "风格", "Style": "样式", "Pattern": "图案",

        // 模板名常见词（补录：插件名里高频但参数词典没收录）
        "Camera": "摄像机", "Film": "胶片", "Linear": "线性", "Mark": "标记", "Scene": "场景",
        "Note": "注释", "Glass": "玻璃", "Planet": "星球", "Quote": "语录", "Reel": "胶片盘",
        "Credits": "片尾字幕", "Composition": "构图", "Diagonal": "对角", "Move": "移动", "Rotating": "旋转",
        "Torn": "撕裂", "Triple": "三重", "With": "与", "Blue": "蓝色", "Box": "盒子",
        "Interlude": "过渡", "Letterbox": "遮幅", "Map": "地图", "Pieces": "碎片", "Predefined": "预设",
        "Spray": "喷涂", "Sun": "太阳", "Castle": "城堡", "Barcode": "条形码", "Bird": "鸟",
        "Blink": "闪烁", "Bring": "带入", "Brown": "棕色", "Card": "卡片", "Check": "对勾",
        "Click": "点击", "Closer": "近景", "Code": "代码", "Compare": "对比", "Compass": "指南针",
        "Correction": "校正", "Darkening": "变暗", "Deep": "深", "Detach": "分离", "Distort": "扭曲",
        "Dream": "梦幻", "Dropzone": "拖放区", "Eclipse": "日食", "Entry": "进入", "Extreme": "极限",
        "Fast": "快速", "Filling": "填充", "Fish": "鱼", "Flat": "平面", "Flow": "流动",
        "Forward": "向前", "Fullscreen": "全屏", "Gate": "闸门", "Gift": "礼物", "Graph": "图表",
        "Grass": "草", "Halation": "光晕", "Hinges": "铰链", "Into": "进入", "Item": "项目",
        "Kid": "小孩", "Lean": "倾斜", "Lesson": "课程", "Magnification": "放大", "Malfunction": "故障",
        "Mechanical": "机械", "Aura": "光环", "Balloon": "气球", "Around": "环绕", "Extrude": "挤出",
        "Basic": "基础", "Up": "向上", "Down": "向下", "Boxes": "盒子", "Shadowing": "阴影",
        "Reflect": "反射", "Reflection": "反射", "Shatter": "碎裂", "Crumble": "碎裂", "Peel": "剥开",
        "Unfold": "展开", "Unroll": "展开", "Sliding": "滑动", "Shopping": "购物", "Shelf": "货架",
        "Room": "房间", "Door": "门", "Window": "窗口", "Sky": "天空", "Ocean": "海洋",
        "Trees": "树木", "Leaves": "树叶", "Flower": "花朵", "Butterfly": "蝴蝶",

        // 模板名常见词（第二批：第三方模板包高频名词）
        "Night": "夜晚", "Hot": "热", "Sharp": "锐利", "Shift": "位移", "Sign": "标志",
        "Search": "搜索", "Selection": "选择", "Regular": "常规", "Transform": "变换", "Vision": "视觉",
        "Tools": "工具", "Strip": "条带", "Subtle": "细微", "Palette": "调色板", "Phone": "手机",
        "Picture": "图片", "Pixel": "像素", "Postcard": "明信片", "Puppet": "木偶", "Radar": "雷达",
        "Robot": "机器人", "Ruler": "标尺", "Seam": "接缝", "Tower": "塔", "Walking": "行走",
        "Surge": "涌动", "Ramping": "渐变", "Rearrange": "重排", "Scraps": "碎片", "Overlap": "重叠",
        "Overexposure": "过曝", "Pillars": "立柱", "Pole": "立杆", "Latch": "插销", "Miami": "迈阿密",
        "Antique": "复古", "Area": "区域", "Age": "年龄", "Air": "空气", "Address": "地址",
        "Aggressive": "强烈", "Santa": "圣诞老人", "Twitch": "抖动", "Typo": "错字", "Unbend": "展直",
        "Unfurl": "展开", "Vane": "风向标", "Transmission": "传输", "Chroma": "色度", "Density": "密度",
        "Designer": "设计师", "Diffusion": "扩散", "Epic": "史诗", "Fluorescent": "荧光", "Skintone": "肤色",
        "Sunset": "日落", "Brass": "黄铜", "Enhancement": "增强", "Bronze": "青铜", "Lagoon": "泻湖",
        "Purple": "紫色", "Haze": "雾气", "Noir": "暗黑", "Polarize": "偏振", "Slam": "冲击",
        "Lomo": "洛莫", "Pinky": "粉调", "Diffuse": "柔化", "Softbox": "柔光箱", "Lighting": "打光",
        "Crowd": "人群", "Stadium": "体育场", "Billboard": "广告牌", "Banner": "横幅", "Poster": "海报",
        "Magazine": "杂志", "Newspaper": "报纸", "Ticket": "票券", "Stamp": "邮票", "Folder": "文件夹",
        "Browser": "浏览器", "Desktop": "桌面", "Keyboard": "键盘", "Mouse": "鼠标",

        // 模板名补录（第三批）
        "Rhombus": "菱形", "Opener": "开场", "Closing": "闭合", "Guides": "参考线", "Guide": "参考线",
        "Sequence": "序列",

        // 属性
        "Scale": "缩放", "Position": "位置", "Rotation": "旋转", "Angle": "角度",
        "Opacity": "不透明度", "Color": "颜色", "Size": "大小", "Font": "字体",
        "Alignment": "对齐", "Tracking": "字距", "Line Spacing": "行距",
        "Width": "宽度", "Height": "高度", "Speed": "速度", "Duration": "时长",
        "Direction": "方向", "Mode": "模式", "Amount": "强度", "Strength": "强度",
        "Distance": "距离", "Offset": "位移", "Spread": "扩散", "Seed": "随机种子",
        "Random Seed": "随机种子", "Blend Mode": "混合模式", "Blending": "混合",
        "Saturation": "饱和度", "Brightness": "亮度", "Contrast": "对比度",
        "Hue": "色相", "Exposure": "曝光", "Gamma": "伽马", "Intensity": "强度",
        "Thickness": "粗度", "Radius": "半径", "Softness": "柔和度",
        "Feather": "羽化", "Roundness": "圆角", "Corner Radius": "圆角半径",
        "Roundedness": "圆角", "Rounded": "圆角", "Round": "圆角", "Corner": "转角",
        "Sharpness": "锐度", "Shading": "遮光", "Shade Amount": "遮光强度",
        "Birefringence": "双折射", "Refraction Size": "折射大小",
        "Z Rotation": "Z 轴旋转", "X": "X", "Y": "Y", "Z": "Z",
        "All": "整体", "On/Off": "开关", "Toggle": "开关",

        // 时间 / 修饰
        "In": "入场", "Out": "出场", "Start": "起点", "End": "终点",
        "Ease": "缓动", "Curve": "曲线", "Loop": "循环", "Reverse": "反向",
        "Mirror": "镜像", "Flip": "翻转", "Horizontal": "水平", "Vertical": "垂直",
        "Center": "居中", "Left": "左", "Right": "右", "Top": "上", "Bottom": "下",
        "Drop Zone": "拖放区", "Access": "权限", "Fixed": "固定",
        "Custom": "自定义", "Default": "默认",

        // —— 特效 / 素材通用词 ——
        "Blend": "混合", "Randomize": "随机", "Random": "随机",
        "Cloud": "云", "Clouds": "云", "Caustics": "焦散", "Smoke": "烟雾",
        "Fire": "火焰", "Flame": "火焰", "Water": "水", "Liquid": "液体",
        "Ink": "墨水", "Paint": "绘画", "Brush": "笔刷", "Paintbrush": "笔刷",
        "Paper": "纸张", "Grunge": "污渍", "Dust": "灰尘", "Spark": "火花",
        "Sparks": "火花", "Particle": "粒子", "Particles": "粒子", "Bokeh": "散景",
        "Flare": "光晕", "Lens Flare": "镜头光晕", "Ray": "光线", "Rays": "光线",
        "Streak": "光带", "Streaks": "光带", "Leak": "漏光", "Leaks": "漏光",
        "Halo": "光环", "Bloom": "泛光", "Echo": "回声", "Trail": "拖尾",
        "Ghost": "残影", "Distortion": "变形", "Ripple": "波纹", "Wave": "波浪",
        "Waves": "波浪", "Twist": "扭转", "Bulge": "凸起", "Pixelate": "像素化",
        "Glitch": "故障", "Halftone": "半调", "Kaleidoscope": "万花筒",
        "Repeat": "重复", "Grid": "网格", "Stripe": "条纹", "Stripes": "条纹",
        "Circle": "圆形", "Square": "方形", "Triangle": "三角形", "Star": "星形",
        "Heart": "心形", "Arrow": "箭头", "Burst": "爆发", "Shockwave": "冲击波",
        "Melt": "熔化", "Dissolve": "溶解", "Reveal": "显现", "Push": "推移",
        "Swing": "摆动", "Wobble": "晃动", "Jitter": "抖动", "Elastic": "弹性",
        "Spring": "弹性", "Smooth": "平滑", "Delay": "延迟", "Stagger": "错开",
        "Cycle": "循环", "Threshold": "阈值", "Posterize": "色调分离",
        "Invert": "反转", "Monochrome": "单色", "Sepia": "怀旧", "Duotone": "双色调",
        "Mosaic": "马赛克", "Tile": "平铺", "Highlight": "高光", "Midtone": "中间调",
        "Level": "级别", "Enable": "启用", "Show": "显示", "Hide": "隐藏",
        "Use": "使用", "Type": "类型", "Value": "数值", "Link": "链接",
        "Sync": "同步", "Hold": "保持",

        // —— 按全库频次统计补齐的高频词 ——
        "Clone": "克隆", "Clones": "克隆", "Colorization": "上色", "Colorize": "上色",
        "Header": "主标题", "Marker": "标记", "Icon": "图标", "Inside": "内部",
        "Levels": "色阶", "Rate": "速率", "Cam": "摄像机", "Curl": "卷曲",
        "Overdrive": "过载", "Desaturation": "去饱和", "Solid": "纯色",
        "Caps": "大写", "Extra": "额外", "Burn": "灼烧", "Frames": "帧",
        "List": "列表", "In/Out": "入场/出场", "Numbers": "数字", "Smear": "涂抹",
        "Tape": "磁带", "Segment": "片段", "Rectangle": "矩形", "Bad": "故障",
        "Masks": "遮罩", "Float": "浮动", "Hue/Saturation": "色相/饱和度",
        "Variance": "变化", "Range": "范围", "Dot": "圆点", "Dots": "圆点",
        "Frequency": "频率", "Replicator": "复制器", "Add": "添加", "Inner": "内侧",
        "Movement": "运动", "Margins": "边距", "Caption": "字幕", "Wriggle": "蠕动",
        "Widescreen": "宽银幕", "Info": "信息", "Black": "黑色", "White": "白色",
        "Points": "点", "Cover": "覆盖", "Outer": "外侧", "Cursor": "光标",
        "Scratches": "划痕", "Back": "背面", "Pixellate": "像素化", "Flicker": "闪烁",
        "Date": "日期", "Middle": "中间", "Balance": "平衡", "Midtones": "中间调",
        "Tear": "撕裂", "Length": "长度", "Elements": "元素", "Shapes": "形状",
        "Arrows": "箭头", "Pos": "位置", "Roughness": "粗糙度", "Randomness": "随机度",
        "Refraction": "折射", "Bump": "凹凸", "Indent": "凹陷",
        "Emboss": "浮雕", "Bevel": "斜角",

        // —— 长尾补充 ——
        "Freeze": "冻结", "Pivot": "轴心", "Underwater": "水下",
        "Waviness": "波动", "Doodle": "涂鸦", "Negative": "负片",
        "Hair": "毛发", "Hairs": "毛发", "Avatar": "头像", "Marks": "标记",
        "Zap": "电弧", "Zaps": "电弧", "Dirt": "污渍", "Lens Dirt": "镜头污迹",
        "Bar": "条块", "Bars": "条块", "Alpha": "透明通道", "From": "来自",
        "Up/Down": "上/下", "Left/Right": "左/右", "Top/Bottom": "上/下",
        "Sweep": "扫过", "Mist": "薄雾", "Fog": "雾",
        "Rain": "雨", "Snow": "雪", "Bubble": "气泡", "Bubbles": "气泡",
        "Splash": "飞溅", "Splatter": "泼溅", "Sketch": "素描",
        "Line Art": "线稿", "Neon": "霓虹", "Retro": "复古", "Vintage": "做旧",

        // —— 素材 / 调色补充 ——
        "Footage": "素材", "Boost": "增强", "Static": "静电", "Cross": "十字",
        "Measurement": "测量", "Orientation": "朝向", "Noisiness": "噪点量",
        "Pixels": "像素", "Scaling": "缩放", "Grow": "放大", "Shrink": "缩小",
        "Silhouette": "剪影", "Split": "分割", "Screen": "屏幕", "Grading": "调色",
        "Bright": "亮度", "HUD": "HUD", "Gizmo": "控件",
        "Sensor": "传感器", "Presets": "预设", "Sliders": "滑块",
        "Checkbox": "复选框", "Pointer": "指针", "Name": "名称", "Names": "名称",
        "Timeline": "时间线", "Underline": "下划线", "Price": "价格",
        "Amplitude": "振幅", "Wrinkle": "皱纹", "Sprocket Hole": "齿孔",
        "Glint": "反光", "Flashes": "闪光", "Darken": "变暗", "Falloff": "衰减",
        "Grow/Shrink": "放大/缩小", "Glitches": "故障",
        // 实测补充：类别级扫描时残留的常用词
        "Quantity": "数量", "Remap": "重映射", "Viewer": "查看器", "Edit": "编辑",
        "Affect": "影响", "Index": "索引", "Postion": "位置", "Poistion": "位置",
        "Positon": "位置", "Scalle": "缩放", "and": "与", "To": "到", "Of": "的",
        "Black and White": "黑白", "Black & White": "黑白"
    ]
}
