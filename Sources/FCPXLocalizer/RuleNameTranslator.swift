//
//  TemplateNameTranslator.swift
//  TemmplatesArchive
//
//  插件（模板）名称的汉化引擎
//
//  与「发布参数」汉化不同，这里翻译的是模板目录名，例如
//      Segment Out  →  分段出场
//      Title 01     →  标题 01
//      mVideoWall   →  视频墙
//  改名的落地由 BatchRenameService 完成（重命名目录 + 内部 .motn/.moti）。
//

import Foundation

final class TemplateNameTranslator {

    static let shared = TemplateNameTranslator()
    private init() { loadMemory() }

    // MARK: - 用户记忆（手动改过的名字，下次优先使用）

    private var memory: [String: String] = [:]
    /// 记忆的小写索引：逐词 / camelCase / 复数拆分时也要优先命中用户词库，
    /// 否则「Abstract 01」这种带编号的名字会绕过记忆直接落到内置词典。
    private var memoryIndex: [String: String] = [:]

    private var memoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
            .appendingPathComponent("TemplatesArchive", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("name-translations.json")
    }

    private func loadMemory() {
        guard let data = try? Data(contentsOf: memoryURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            rebuildMemoryIndex()
            return
        }
        memory = dict
        rebuildMemoryIndex()
    }

    private func rebuildMemoryIndex() {
        var m: [String: String] = [:]
        for (k, v) in memory { m[k.lowercased()] = v }
        memoryIndex = m
    }

    /// 先查用户词库，再查内置词典，最后借「发布参数」那本更大的词典
    /// （模板名词典只有几百条，Opacity / Position / Cursor 这类常用词要靠参数词典兜底）
    private func lookupUser(_ s: String) -> String? {
        if let v = memoryIndex[s.lowercased()], !v.isEmpty { return v }
        if let v = Self.lookup(s) { return v }
        if let v = MotionTemplateLocalizer.lookup(s), !v.isEmpty { return v }
        return nil
    }

    /// 词库页面保存后调用，让单例立刻用上新词
    func reloadMemory() {
        memory = [:]
        loadMemory()
    }

    private func saveMemory() {
        rebuildMemoryIndex()
        guard let data = try? JSONEncoder().encode(memory) else { return }
        try? data.write(to: memoryURL)
    }

    /// 记住用户手动输入的名字
    func remember(original: String, chinese: String) {
        let key = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = chinese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !value.isEmpty, value != key else { return }
        memory[key] = value
        saveMemory()
    }

    /// 批量记住
    func rememberAll(_ pairs: [(original: String, chinese: String)]) {
        var changed = false
        for p in pairs {
            let key = p.original.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = p.chinese.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty, value != key, memory[key] != value else { continue }
            memory[key] = value
            changed = true
        }
        if changed { saveMemory() }
    }

    // MARK: - 翻译入口

    /// 名字里是否还残留英文单词（连续 ≥2 个拉丁字母），用于识别「半汉化」
    static func hasResidualLatin(_ s: String) -> Bool {
        // 复用带品牌词白名单的判定：Alex4D / HUD / VCR / 8mm 这种不算没译完
        MotionTemplateLocalizer.hasUntranslatedLatinWords(s)
    }

    /// 名称里是否还有「值得翻译」的英文词。
    /// 纯品牌 / 纯编号 / 纯单位（m16mm 01、171 motionVFX mSPY）算没有，不该列进待汉化。
    static func hasTranslatableWord(_ s: String) -> Bool {
        for raw in s.split(whereSeparator: { !$0.isLetter }) {
            let w = String(raw)
            if w.count <= 1 { continue }
            if MotionTemplateLocalizer.containsCJK(w) { continue }
            if MotionTemplateLocalizer.isPassthroughToken(w) { continue }
            if w == w.uppercased() { continue }     // HUD / VCR / FCPX
            return true
        }
        return false
    }

    /// 是否需要/可以翻译。
    /// 纯中文（已译完）、纯数字、分隔符返回 false；
    /// 「半汉化」（Arrange 不透明度 In 这种还夹着英文的）仍然算可翻译。
    func isTranslatable(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        if MotionTemplateLocalizer.isSeparator(t) { return false }
        // FxFactory 的容器目录 / UUID 目录，不能改名
        if t.lowercased().hasSuffix(".localized") { return false }
        if t.range(of: "^[0-9A-Fa-f-]{20,}$", options: .regularExpression) != nil { return false }
        // 纯编号（01 / 010 / 2）
        if t.allSatisfy({ $0.isNumber || $0 == " " || $0 == "_" || $0 == "-" || $0 == "." }) { return false }
        if MotionTemplateLocalizer.containsCJK(t) {
            // 中文名里还留着英文才值得处理；纯中文直接跳过
            return Self.hasResidualLatin(t)
        }
        // 纯品牌 / 纯编号（m16mm 01、mSPY）没什么可翻的
        return Self.hasTranslatableWord(t)
    }

    /// 翻译一个模板名称。返回 nil 表示无法自动翻译（需人工填写）
    func translate(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isTranslatable(trimmed) else { return nil }

        if let m = memory[trimmed], !m.isEmpty { return m }
        if let m = memoryIndex[trimmed.lowercased()], !m.isEmpty { return m }
        if let e = Self.exactNames[trimmed] { return e }
        guard let composed = compose(trimmed) else { return nil }
        let cleaned = Self.tidySpacing(composed)
        // 必须真的出现中文，且与原串不同；否则不算译出来
        // （防止 X-Reveal_1 → "X Reveal 1" 这种只把下划线换成空格的假翻译）
        guard cleaned != trimmed, MotionTemplateLocalizer.containsCJK(cleaned) else { return nil }
        return cleaned
    }

    // MARK: - 组合翻译

    private func compose(_ raw: String) -> String? {
        var base = raw
        var index = ""
        var copySuffix = ""

        // 结尾的 "copy" / "copy 2" → 副本（先处理，否则数字会被当成编号）
        if let r = base.range(of: #"\s+copy(\s*\d{1,2})?$"#,
                             options: [.regularExpression, .caseInsensitive]) {
            let tail = String(base[r])
                .replacingOccurrences(of: "copy", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespaces)
            copySuffix = tail.isEmpty ? " 副本" : " 副本 \(tail)"
            base = String(base[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }

        // 拆出结尾编号：Background 03 → base=Background, index=03
        if let r = base.range(of: #"\s+\d{1,3}$"#, options: .regularExpression) {
            index = String(base[r]).trimmingCharacters(in: .whitespaces)
            base = String(base[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        // 去掉开头的下划线（部分插件用 "_" 让名字排在前面）
        var prefix = ""
        while base.hasPrefix("_") {
            prefix += "_"
            base = String(base.dropFirst())
        }

        guard !base.isEmpty else { return nil }

        // 整体命中（Add-on / Zoom In / Lower Third 这类）
        if let whole = lookupUser(base) {
            return prefix + whole + (index.isEmpty ? "" : " " + index) + copySuffix
        }
        // "Zoom-In" 这种连字符写法
        if base.contains("-"),
           let whole = lookupUser(base.replacingOccurrences(of: "-", with: " ")) {
            return prefix + whole + (index.isEmpty ? "" : " " + index) + copySuffix
        }

        // 用 " - " 分段，例如 "Blur - Character 01"
        let segments = base
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else { return nil }

        var out: [String] = []
        for seg in segments {
            // 纯编号段（如 "01"）原样保留
            if seg.allSatisfy({ $0.isNumber }) { out.append(seg); continue }
            guard let zh = translateSegment(seg) else { return nil }
            out.append(zh)
        }

        var result = out.joined(separator: " - ")
        if !index.isEmpty { result += " " + index }
        return prefix + result + copySuffix
    }

    /// 收掉「16mm + 胶片」里多余的连接符空格
    static func tidySpacing(_ s: String) -> String {
        var r = s
        for sep in ["+", "/"] {
            r = r.replacingOccurrences(of: " \(sep) ", with: sep)
            r = r.replacingOccurrences(of: "\(sep) ", with: sep)
            r = r.replacingOccurrences(of: " \(sep)", with: sep)
        }
        return r
    }

    /// 翻译一段（不含 " - " 分隔）
    private func translateSegment(_ segment: String) -> String? {
        let tokens = segment
            .replacingOccurrences(of: "+", with: " + ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
        guard !tokens.isEmpty else { return nil }

        var out: [String] = []
        var i = 0
        var translatedAny = false

        while i < tokens.count {
            var matched = false
            for len in stride(from: min(3, tokens.count - i), through: 1, by: -1) {
                let candidate = tokens[i..<(i + len)].joined(separator: " ")
                if let hit = lookupAny(candidate) {
                    out.append(hit)
                    i += len
                    matched = true
                    translatedAny = true
                    break
                }
            }
            if !matched {
                let t = tokens[i]
                // 已经译好的中文片段原样保留，只处理残留英文（半汉化名称走这条路）
                if MotionTemplateLocalizer.containsCJK(t) {
                    out.append(t)
                    i += 1
                    continue
                }
                if Self.canPassThrough(t) {
                    out.append(t)
                } else {
                    // 有词翻不出来就整段放弃，避免出现「分段 Out」这种半成品
                    return nil
                }
                i += 1
            }
        }

        // 整段本来就是中文（半汉化名称的另一半）也算有效内容，
        // 例如「模糊 - Character 01」里的「模糊」段
        let hasChinese = out.contains { MotionTemplateLocalizer.containsCJK($0) }
        guard translatedAny || hasChinese else { return nil }
        return MotionTemplateLocalizer.joinTokens(out)
    }

    /// 允许原样保留的词：缩写、含数字的品牌名、极短词
    private static func canPassThrough(_ t: String) -> Bool {
        if t.count <= 1 { return true }
        if t.contains(where: { $0.isNumber }) { return true }
        if t == t.uppercased(), t.count >= 2 { return true }   // HUD / MAX / 4K
        if t == "&" || t == "+" || t == "/" { return true }
        return false
    }

    /// 查词：整词 → 精确名称 → 复数 → 去厂牌前缀 m → camelCase 拆分 → 连字符拆分
    private func lookupAny(_ word: String) -> String? {
        if let h = lookupUser(word) { return h }

        for singular in MotionTemplateLocalizer.singularCandidates(word) {
            if let h = lookupUser(singular) { return h }
        }

        // "Add-on" / "Zoom-Out" 这类带连字符的：先用空格整体查一次
        if word.contains("-"), word.count > 3 {
            if let h = lookupUser(word.replacingOccurrences(of: "-", with: " ")) { return h }
            let parts = word.split(separator: "-").map(String.init).filter { !$0.isEmpty }
            if parts.count > 1 {
                var pieces: [String] = []
                for p in parts {
                    if let h = lookupAny(p) { pieces.append(h) }
                    else if Self.canPassThrough(p) { pieces.append(p) }
                    else { return nil }
                }
                if !pieces.isEmpty { return MotionTemplateLocalizer.joinTokens(pieces) }
            }
        }

        // 品牌 / 单位原样保留：motionVFX、mSPY、EMUL8 不能被拆成「动态 VFX」「m SPY」
        if MotionTemplateLocalizer.isPassthroughToken(word) { return word }

        // 下面这些改写只对「单个词」有意义，多词短语 / 已含中文的片段不要拆
        let isSingleToken = !word.contains(" ") && !word.contains("\t")
            && !MotionTemplateLocalizer.containsCJK(word)
        guard isSingleToken else { return nil }

        // mTitle / mVideoWall 这类以 m 开头的厂牌前缀
        if word.count > 2, word.hasPrefix("m"),
           let second = word.dropFirst().first, second.isUppercase {
            if let h = lookupAny(String(word.dropFirst())) { return h }
        }

        // camelCase：VideoWall → Video Wall
        let camel = Self.splitCamel(word)
        if camel != word {
            let parts = camel.split(separator: " ").map(String.init)
            var pieces: [String] = []
            for p in parts {
                if let h = lookupUser(p) ?? MotionTemplateLocalizer.singularCandidates(p).compactMap({ lookupUser($0) }).first {
                    pieces.append(h)
                } else if Self.canPassThrough(p) {
                    pieces.append(p)
                } else {
                    return nil
                }
            }
            if !pieces.isEmpty { return MotionTemplateLocalizer.joinTokens(pieces) }
        }
        return nil
    }

    /// VideoWall → Video Wall；Lower3rd 保持不变
    static func splitCamel(_ s: String) -> String {
        var out = ""
        var prevLower = false
        for ch in s {
            if ch.isUppercase {
                if prevLower { out.append(" ") }
                out.append(ch)
                prevLower = false
            } else {
                out.append(ch)
                prevLower = ch.isLowercase
            }
        }
        return out
    }

    /// 大小写不敏感查词
    static func lookup(_ s: String) -> String? {
        if let v = nameDictionary[s] { return v }
        if let v = exactNames[s] { return v }
        let low = s.lowercased()
        return nameLowerIndex[low] ?? exactLowerIndex[low]
    }

    private static let nameLowerIndex: [String: String] = {
        var d: [String: String] = [:]
        for (k, v) in nameDictionary { d[k.lowercased()] = v }
        return d
    }()

    private static let exactLowerIndex: [String: String] = {
        var d: [String: String] = [:]
        for (k, v) in exactNames { d[k.lowercased()] = v }
        return d
    }()

    // MARK: - 精确名称词典（整体优先于逐词组合）

    static let exactNames: [String: String] = [
        "Zoom In": "放大", "Zoom Out": "缩小",
        "Fade In": "淡入", "Fade Out": "淡出", "Fade In Out": "淡入淡出",
        "Lower Third": "下三分之一", "Lower Thirds": "下三分之一",
        "Speech Bubble": "对话气泡", "Call Out": "标注", "Call Outs": "标注",
        "Video Wall": "视频墙", "Film Matte": "胶片遮罩",
        "Black and White": "黑白", "Black & White": "黑白",
        "Add On": "附加组件", "Add-on": "附加组件",
        "In Out": "进出场"
    ]

    // MARK: - 名称词表

    /// 单词/短语词典（比参数词表更贴近模板命名）
    static let nameDictionary: [String: String] = [
        // —— 通用结构 ——
        "Title": "标题", "Titles": "标题", "Text": "文字", "Word": "文字", "Words": "文字",
        "Character": "字符", "Characters": "字符", "Typography": "排版", "Type": "字体",
        "Lower": "下三分之一", "Lowers": "下三分之一", "Lower3rd": "下三分之一",
        "Caption": "字幕", "Captions": "字幕", "Subtitle": "副标题", "Description": "描述",
        "Intro": "片头", "Opener": "开场", "Outro": "片尾", "Ending": "结尾",
        "Transition": "转场", "Transitions": "转场", "Effect": "效果", "Effects": "效果",
        "Generator": "发生器", "Background": "背景", "Backgrounds": "背景",
        "Overlay": "叠加", "Overlays": "叠加", "Element": "元素", "Elements": "元素",
        "Pack": "包", "Packs": "包", "Set": "合集", "Kit": "套件", "Bundle": "套装",
        "Preset": "预设", "Presets": "预设", "Template": "模板", "Templates": "模板",
        "Style": "风格", "Styles": "风格", "Theme": "主题", "Layout": "布局",
        "Animation": "动画", "Animations": "动画", "Animated": "动画",
        // —— 方向 / 位置 ——
        "In": "入场", "Out": "出场", "Up": "向上", "Down": "向下", "Left": "左",
        "Right": "右", "Top": "顶部", "Bottom": "底部", "Center": "居中",
        "Central": "居中", "Middle": "中间", "Side": "侧面", "Around": "环绕",
        "Through": "穿过", "Across": "横穿", "Vertical": "垂直", "Horizontal": "水平",
        "Upper": "上方", "Corner": "边角", "Edge": "边缘", "Inner": "内侧", "Outer": "外侧",
        // —— 动作 / 变形 ——
        "Segment": "分段", "Crawl": "爬行", "Snip": "剪断", "Flap": "翻板",
        "Bisect": "对折", "Chop": "切分", "Dash": "虚线", "Gate": "闸门",
        "Divide": "分割", "Surface": "表面", "Assemble": "组合", "Angle": "角度",
        "Layer": "图层", "Layers": "图层", "Array": "阵列", "Arrive": "抵达",
        "Banner": "横幅", "Bars": "条块", "Blob": "圆块", "Bricks": "砖块",
        "Buck": "弯折", "Display": "展示", "Dissolve": "溶解", "Drift": "漂移",
        "Drop": "下落", "Emerge": "浮现", "Extend": "延伸", "Expand": "扩展",
        "Slide": "滑动", "Slides": "滑动", "Roll": "滚动", "Rotate": "旋转",
        "Rotation": "旋转", "Spin": "旋转", "Twist": "扭转", "Turn": "转向",
        "Flip": "翻转", "Fold": "折叠", "Unfold": "展开", "Open": "打开",
        "Close": "关闭", "Shift": "位移", "Move": "移动", "Push": "推入",
        "Pull": "拉伸", "Swing": "摆动", "Wobble": "摇摆", "Whirl": "回旋",
        "Wave": "波浪", "Fly": "飞入", "Jump": "跳跃", "Fall": "飘落",
        "Wipe": "擦除", "Reveal": "揭示", "Hide": "隐藏", "Show": "显示",
        "Bounce": "弹跳", "Shake": "抖动", "Quake": "震动", "Pop": "弹出",
        "Burst": "迸发", "Flash": "闪光", "Blast": "爆发", "Sparkle": "闪烁",
        "Split": "分割", "Merge": "合并", "Join": "拼接", "Combine": "组合",
        "Morph": "形变", "Transmute": "蜕变", "Melt": "融化", "Dissolve In": "溶入",
        "Pixellate": "像素化", "Pixelate": "像素化", "Smudge": "涂抹",
        "Inflate": "膨胀", "Bulge": "膨胀", "Enlarge": "放大", "Shrink": "缩小",
        "Scale": "缩放", "Zoom": "缩放", "Stretch": "拉伸", "Skew": "倾斜",
        "Wrap": "包裹", "Shroud": "包裹", "Unstick": "剥离", "Peel": "揭开",
        "Scrub": "擦洗", "Swirl": "盘旋", "Spiral": "螺旋", "Spring": "弹动",
        "Float": "漂浮", "Drifting": "漂移", "Glide": "滑行", "Sweep": "扫过",
        "Trace": "描边", "Draw": "绘制", "Sketch": "素描", "Write": "书写",
        "Type On": "打字", "Typing": "打字", "Count": "计数", "Counter": "计数器",
        "Progress": "进度", "Load": "加载", "Loading": "加载", "Refresh": "刷新",
        "Shuffle": "随机", "Randomize": "随机", "Sequence": "序列", "Switch": "切换",
        "Replace": "替换", "Swap": "互换", "Toss": "抛出", "Throw": "抛出",
        "Launch": "发射", "Lift": "升起", "Rise": "升起", "Sink": "下沉",
        "Crash": "撞击", "Impact": "冲击", "Hit": "击打", "Punch": "冲击",
        "Glitch": "故障", "Glitches": "故障", "Distortion": "扭曲", "Warp": "变形",
        "Tear": "撕裂", "Rip": "撕裂", "Shred": "撕碎", "Crack": "裂纹",
        "Burn": "灼烧", "Smoke": "烟雾", "Fog": "雾", "Mist": "薄雾",
        "Ink": "水墨", "Paint": "油漆", "Brush": "笔刷", "Doodle": "涂鸦",
        "Paper": "纸张", "Ruler": "标尺", "Tape": "胶带", "Sticker": "贴纸",
        "Fold Out": "折出", "Peel Off": "揭开",
        // —— 视觉 / 属性 ——
        "Color": "颜色", "Colors": "颜色", "Colour": "颜色", "Gradient": "渐变",
        "Light": "光效", "Lights": "光效", "Shadow": "阴影", "Shadows": "阴影",
        "Shine": "闪光", "Glow": "发光", "Flare": "耀斑", "Prism": "棱镜",
        "Refraction": "折射", "Prism Light": "棱镜光效", "Aberration": "色差",
        "Blur": "模糊", "Sharpen": "锐化", "Grain": "颗粒", "Noise": "噪点",
        "Texture": "纹理", "Pattern": "图案", "Stripes": "条纹", "Line": "线条",
        "Lines": "线条", "Circle": "圆形", "Circular": "圆形", "Square": "方形",
        "Rectangle": "矩形", "Rectangular": "矩形", "Triangular": "三角",
        "Triangles": "三角形", "Diamond": "菱形", "Star": "星形", "Heart": "心形",
        "Arrow": "箭头", "Arrows": "箭头", "Pointer": "指针", "Cross": "十字",
        "Frame": "边框", "Frames": "边框", "Border": "边框", "Box": "盒子",
        "Mask": "遮罩", "Matte": "遮罩板", "Shade": "暗部", "Silhouette": "剪影",
        "Outline": "描边", "Stroke": "笔触", "Fill": "填充", "Filling": "填充",
        "Solid": "纯色", "Transparent": "透明", "Negative": "负片",
        "Blue": "蓝色", "Red": "红色", "Green": "绿色", "Warm": "暖色",
        "Cold": "冷色", "Cool": "冷色", "Dark": "暗色", "Bright": "明亮",
        "Soft": "柔和", "Hard": "硬边", "Dreamy": "梦幻", "Retro": "复古",
        "Vintage": "做旧", "Trendy": "潮流", "Cinematic": "电影感",
        "Blockbuster": "大片", "Hype": "潮酷", "Modern": "现代", "Classic": "经典",
        "Simple": "简约", "Clean": "干净", "Minimal": "极简", "Basic": "基础",
        "Premium": "高级", "Pro": "专业", "Mega": "超级", "Ultra": "极致",
        "Custom": "自定义", "Misc": "杂项", "Extra": "附加", "Bonus": "附加",
        "Feature": "特色", "Features": "特色", "Highlight": "高亮",
        "Graphic": "图形", "Graphics": "图形", "Icon": "图标", "Icons": "图标",
        "Logo": "标志", "Label": "标签", "Tag": "标签", "Mark": "标记",
        "Sticker Pack": "贴纸包", "Avatar": "头像", "Photo": "照片",
        "Image": "图片", "Images": "图片", "Video": "视频", "Media": "媒体",
        "Screen": "屏幕", "Display Screen": "显示屏", "Monitor": "监视器",
        "CCTV": "监控", "Camera": "摄像机", "Film": "胶片", "Movie": "影片",
        "Cinema": "影院", "Footage": "素材", "Clip": "片段",
        // —— 主题 / 场景 ——
        "Wedding": "婚礼", "Birthday": "生日", "Corporate": "商务",
        "Business": "商务", "Sport": "运动", "Sports": "运动", "Music": "音乐",
        "Social": "社交", "Story": "故事", "Stories": "故事", "News": "新闻",
        "Travel": "旅行", "Food": "美食", "Fashion": "时尚", "Tech": "科技",
        "Game": "游戏", "Gaming": "游戏", "Kids": "儿童", "Baby": "宝宝",
        "Holiday": "节日", "Christmas": "圣诞", "Halloween": "万圣节",
        "Party": "派对", "Sale": "促销", "Promo": "宣传", "Ad": "广告",
        "Vlog": "Vlog", "Podcast": "播客", "Interview": "访谈",
        "Documentary": "纪录片", "Trailer": "预告片", "Promo Pack": "宣传包",
        "Event": "活动", "Conference": "会议", "Award": "颁奖",
        "Real Estate": "房产", "Product": "产品", "Brand": "品牌",
        // —— 结构 / 工具 ——
        "HUD": "HUD", "UI": "界面", "Callout": "标注", "Callouts": "标注",
        "Zone": "区域", "Area": "区域", "Block": "区块", "Blocks": "区块",
        "Panel": "面板", "Bar": "条块", "Lineup": "排列", "List": "列表",
        "Grid": "网格", "Stack": "堆叠", "Carousel": "轮播", "Slider": "滑块",
        "Ruler Line": "标尺线", "Placeholder": "占位符", "Placeholders": "占位符",
        "Number": "数字", "Numbers": "数字", "Counter Pack": "计数包",
        "Volume": "音量", "Speed": "速度", "Time": "时间", "Timer": "计时器",
        "Date": "日期", "Clock": "时钟", "Weather": "天气", "Map": "地图",
        "Locator": "定位", "Target": "目标", "Pivot": "轴心", "Gear": "齿轮",
        "Book": "书本", "Leaf": "叶子", "Flower": "花朵", "Cloud": "云",
        "Bubble": "气泡", "Bubbles": "气泡", "Water": "水", "Fire": "火焰",
        "Northern": "极光", "Aurora": "极光", "Galaxy": "星系", "Space": "太空",
        "Abstract": "抽象", "Geometric": "几何", "Multiform": "多样",
        "Kinetic": "动态", "Dynamic": "动态", "Motion": "动态", "Static": "静态",
        "Fast": "快速", "Slow": "慢速", "Quick": "快速", "Smooth": "顺滑",
        "Rough": "粗糙", "Hand": "手绘", "Hand Drawn": "手绘",
        // —— 连接词 ——
        "and": "与", "And": "与", "of": "的", "Of": "的", "the": "的",
        "with": "带", "With": "带", "for": "用于", "For": "用于",
        "Add": "添加", "Addon": "附加组件", "Extra Pack": "附加包",
        "Multiple": "多重", "Multi": "多重", "Double": "双重", "Single": "单个",
        "Two": "双", "Three": "三", "Four": "四", "Halves": "对半",
        "Off": "关闭", "On": "开启", "No": "无", "Free": "自由",
        "Appear": "出现", "Disappear": "消失", "Continuous": "连续",
        "Loop": "循环", "Repeat": "重复", "Infinite": "无限", "Endless": "无限",
        "Zap": "电击", "Flash Pack": "闪光包", "Impact Pack": "冲击包",

        // —— 补充（按实测未译名单）——
        "Action": "动作",
        "Look": "外观",
        "Cue": "提示",
        "Speechbubble": "对话气泡",
        "Speech Bubble": "对话气泡",
        "Board": "板",
        "Car": "汽车",
        "Chart": "图表",
        "Button": "按钮",
        "Chapter": "章节",
        "Cut": "剪切",
        "Swipe": "滑动",
        "Crumple": "揉皱",
        "Dart": "飞镖",
        "Back": "后",
        "Front": "前",
        "Predefined": "预设",
        "Scramble": "打乱",
        "Selection": "选区",
        "Scribble": "涂鸦",
        "Oscillate": "摆动",
        "Slant": "倾斜",
        "Expose": "曝光",
        "Overexpose": "过曝",
        "Straight": "笔直",
        "Rewind": "倒带",
        "Chromatic": "色差",
        "Comic": "漫画",
        "Tile": "平铺",
        "Vignette": "暗角",
        "Revolve": "旋转",
        "Slideshow": "幻灯片",
        "Grade": "调色",
        "Camera Grade": "摄像机调色",
        "Old": "旧",
        "Grow": "生长",
        "Wall": "墙",
        "Stripe": "条纹",
        "Accessory": "配件",
        "Acid": "酸性",
        "Stain": "污渍",
        "Washout": "冲刷",
        "Additional": "附加",
        "Adjust": "调整",
        "Adjustable": "可调",
        "Timing": "时序",
        "Pan": "平移",
        "Tilt": "俯仰",
        "Track": "跟踪",
        "Variation": "变体",
        "Wall Fly": "飞墙",
        "Call": "标注",
        "Black": "黑",
        "White": "白",
        "Grunge": "脏旧",
        "Dust": "尘土",
        "Scratch": "划痕",
        "Leak": "漏光",
        "Light Leak": "漏光",
        "Bokeh": "虚焦",
        "Exposure": "曝光",
        "Contrast": "对比度",
        "Saturation": "饱和度",
        "Filter": "滤镜",
        "Effect Pack": "效果包",
        "Sound": "声音",
        "Audio": "音频",
        "Voice": "人声",
        "Text Message": "文字消息",
        "Chat": "聊天",
        "Subscribe": "订阅",
        "Like": "点赞",
        "Follow": "关注",
        "Share": "分享",
        "Notification": "通知",
        "Popup": "弹窗",
        "Overlay Pack": "叠加包",
        "Transition Pack": "转场包",
        "Title Pack": "标题包",
        "Background Pack": "背景包",
        "Blinds": "百叶窗",
        "Checker": "棋盘",
        "Crooked": "歪斜",
        "Bumping": "碰撞",
        "Chaotic": "混乱",
        "Constant": "恒定",
        "Defocus": "散焦",
        "Slalom": "曲绕",
        "Big Box": "大盒子",
        "Adjustment": "调整",
        "Advanced": "高级",
        "Afterglow": "余晖",
        "Aged": "老旧",
        "Alarm": "闹钟",
        "Curve": "曲线",
        "Alley": "小巷",
        "Altitude": "高度",
        "Ambulance": "救护车",
        "Anamorphic": "变形宽银幕",
        "Twirl": "旋转",
        "Annotation": "注释",
        "Apple": "苹果",
        "Bracket": "括号",
        "Diagram": "图表",
        "Earth": "地球",
        "Equalizer": "均衡器",
        "Fragmentation": "碎裂",
        "Gun": "枪",
        "Jump Cut": "跳切",
        "Blackout": "黑场",
        "Dolly": "推拉",
        "Sledge": "雪橇",
        "Arrange": "排列",
        "Ping": "乒乓",
        "Tree": "树",
        "Column": "柱",
        "Sign": "标牌",
        "Quarters": "四等分",
        "Railway": "铁路",
        "Quantize": "量化",
        "Parallax": "视差",
        "Puzzle": "拼图",
        "Location": "位置",
        "Pong": "乒乓",
        "Door": "门",
        "Apart": "分开",
        "Plane": "平面",
        "Medley": "混合",
        "Lens": "镜头",
        "Textual": "文字",
        "Comicbook": "漫画",
        "Data": "数据",
        "Collapse": "坍缩",
        "Drive": "驱动",
        "Rush": "冲刺",
        "Far": "远",
        "Meter": "仪表",
        "Timeline": "时间线",
        "Channel": "通道",
        "Scrape": "刮擦",
        "Glamour": "魅力",
        "Helicopter": "直升机",
        "Night": "夜晚",
        "Flag": "旗帜",
        "Slit": "裂缝",
        "Jelly": "果冻",
        "Call To Action": "行动号召",
        "To": "到",
        "Bracket Pack": "括号包",
        "Fragmented": "碎裂",
        "Segmented": "分段",
        "Glitter": "闪烁",
        "Spark": "火花",
        "Neon": "霓虹",
        "Smoke Pack": "烟雾包",
        "Fire Pack": "火焰包",
        "Dust Pack": "尘土包",
        "Stain Pack": "污渍包",
        "Hack": "劈开",
        "Lumber": "蹒跚",
        "Mirror": "镜像",
        "Pass By": "掠过",
        "Printer": "打印",
        "Riffle": "翻页",
        "Skip": "跳过",
        "Slab": "平板",
        "Slabs": "平板",
        "Sling": "抛掷",
        "Spread": "扩散",
        "Steal": "掠取",
        "Swivel": "旋转",
        "Translucent": "半透明",
        "Tumble": "翻滚",
        "Somersault": "翻滚",
        "Turnaround": "回转",
        "Condense": "压缩",
        "Pulsate": "脉动",
        "Flicker": "闪烁",
        "Shutter": "快门",
        "Curtain": "幕布",
        "Ins": "入场",
        "Pin": "钉住",
        "Offscreen": "画外",
        "Waveform": "波形",
        "Floor": "地面",
        "Glass": "玻璃",
        "Particle": "粒子",
        "Particles": "粒子",
        "Bronze": "青铜",
        "Lumber Out": "蹒跚出场",
        "Slabs Pack": "平板包",
        "Focus": "对焦",
        "Universal": "通用",
        "Super": "超级",
        "Clear": "清除",
        "Page": "页面",
        "Truck": "货车",
        "Walk": "行走",
        "Windy": "风动",
        "Mouse": "鼠标",
        "Card": "卡片",
    ]
}
