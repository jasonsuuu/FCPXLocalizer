# FCPX 汉化（FCPXLocalizer）

一款 macOS 原生工具，用于把 **Final Cut Pro / Apple Motion 插件模板**（含 `.localized` 目录名与模板内发布参数）批量汉化为简体中文。内置专业词表与翻译记忆，可选接入 OpenAI 兼容 API 补齐未命中词条；写入前自动备份，支持一键还原。

## 功能特性

- **全面扫描**：扫描用户与系统级 Motion Templates，覆盖字幕、效果、发生器、转场、合成五类插件，提取插件名、分组名、模板名与发布参数（`<publishSettings>` 内的名称，不误改普通 XML 节点）。
- **三层翻译策略**：翻译记忆 → 内置词表规则 → AI 翻译。手动修改的译文优先级最高，不会被词表覆盖。
- **智能过滤**：自动跳过 UUID、纯数字、分隔符、全大写缩写及已是中文的内容；按来源、媒体类型、分类、插件、关键词筛选，支持全选 / 反选 / 仅选待译 / 仅选已译。
- **安全写入**：应用前展示变更清单与影响位置数；自动备份原始文件与目录重命名记录到 `~/Library/Application Support/FCPXLocalizer/Backups/`，可在「备份与还原」中一键回滚。
- **本地隐私**：API Key 与配置保存在本机 `~/Library/Application Support/FCPXLocalizer/settings.json`（权限 `0600`），不经过系统钥匙串弹窗，也不会上传到任何第三方中转服务；AI 请求直接发往你配置的接口。

## 界面预览

| 汉化工作台 | AI 设置 | 备份与还原 | 翻译记忆 |
|---|---|---|---|
| ![汉化工作台](Screenshots/01-汉化工作台.png) | ![AI 设置](Screenshots/02-AI设置.png) | ![备份与还原](Screenshots/03-备份与还原.png) | ![翻译记忆](Screenshots/04-翻译记忆.png) |

| 按插件选择 | 显示已是中文 | 词表翻译 | 词表统一 |
|---|---|---|---|
| ![按插件选择](Screenshots/05-按插件选择.png) | ![显示已是中文](Screenshots/06-显示已是中文.png) | ![词表翻译](Screenshots/07-词表翻译.png) | ![词表统一](Screenshots/08-词表统一.png) |

| 应用确认 | 插件分组 | 插件计数 | 批量选择 |
|---|---|---|---|
| ![应用确认](Screenshots/09-应用确认.png) | ![插件分组](Screenshots/10-插件分组.png) | ![插件计数](Screenshots/11-插件计数.png) | ![批量选择](Screenshots/12-批量选择.png) |

## 安装

### 方式一：下载 Release（推荐）

前往 [Releases](../../releases/latest) 下载 `FCPXLocalizer-*-macOS-universal.zip`，解压后把 `FCPX 汉化.app` 拖到「应用程序」即可。支持 Apple Silicon 与 Intel 的 Universal 二进制，最低 macOS 12。

应用使用 ad-hoc 签名，首次打开若被 Gatekeeper 拦截，可右键点击应用 →「打开」，或在终端执行：

```bash
xattr -cr "/Applications/FCPX 汉化.app"
```

### 方式二：从源码构建

需要 macOS 12+ 与 Swift 5.9+（Xcode 命令行工具）：

```bash
git clone https://github.com/jasonsuuu/FCPXLocalizer.git
cd FCPXLocalizer

# 运行测试
swift test

# 构建 Universal Release 并打包为 dist/FCPX 汉化.app
./Scripts/build_app.sh

# 构建并直接安装到 ~/Applications
./Scripts/build_app.sh --install
```

## 使用流程

1. **扫描**：启动后自动扫描 `~/Movies/Motion Templates.localized` 与 `/Library/Application Support/Final Cut Pro/Templates.localized`，列出所有可汉化词条。
2. **翻译**：
   - 只使用内置词表时无需任何配置，点击「AI 翻译」/ `⌘ Return` 即可先由词表批量命中；
   - 剩余词条可接入 OpenAI 兼容接口（在「AI 设置」中选预设或自定义 Base URL / Model / 术语表 / 批量大小 / 并发数，填入 API Key 后点击「测试连接」）；
   - 本地 [Ollama](https://ollama.com/) 服务无需 API Key，默认 `http://127.0.0.1:11434/v1`。
3. **校对**：在表格中直接修改译文，勾选需要应用的词条；重复出现的原文会自动合并，一次修改同步到所有插件位置。
4. **应用**：点击「应用」，确认变更清单后执行目录重命名与发布参数替换；每次操作都会生成备份记录。
5. **还原**：如结果不满意，到「备份与还原」选中对应记录即可撤销当时的重命名与参数写入。

> 内置预设：DeepSeek、通义千问、硅基流动、OpenAI、本地 Ollama。若希望完全离线，只用内置词表 + 手动编辑即可。

## 快捷键

| 快捷键 | 功能 |
|---|---|
| `⌘ R` | 重新扫描 |
| `⌘ Return` | 翻译（词表 + AI） |
| `⌘ ,` | 打开 AI 设置 |

## 项目结构

```text
FCPXLocalizer/
├── Package.swift                  # SwiftPM 配置（macOS 12+）
├── Sources/FCPXLocalizer/
│   ├── AppStore.swift             # 状态与业务流程
│   ├── PluginScanner.swift        # 模板目录与发布参数扫描
│   ├── TemplateEngine.swift       # XML 参数解析与转义替换
│   ├── TextRules.swift            # 文本筛选规则
│   ├── RuleDictionary.swift / RuleNameTranslator.swift  # 内置词表
│   ├── TranslationMemory.swift    # 翻译记忆
│   ├── OpenAITranslator.swift     # OpenAI 兼容 API 客户端
│   ├── LocalizationApplier.swift  # 重命名、写入与备份还原
│   ├── SettingsStore.swift / Models.swift
│   └── UI/                        # SwiftUI 界面
├── Tests/FCPXLocalizerTests/      # 单元测试
├── Scripts/build_app.sh           # Universal 构建与打包脚本
├── Scripts/make_icon.swift        # 应用图标生成
├── Resources/FCPXLocalizer.entitlements
└── Screenshots/                   # 界面截图
```

## 注意事项

- 汉化会直接重命名本机模板目录并修改 `.motionTemplate` 等模板文件中的发布参数名称；操作前建议先关闭 Final Cut Pro / Motion，并确认已生成备份。
- 使用第三方 AI 接口时，待翻译的插件名称与参数文本会发送到你配置的服务器，请按自身隐私要求选择服务商或本地 Ollama。

## 许可证

本项目采用 [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) 开源协议。若以网络服务形式提供本软件的修改版本，需按协议向用户提供对应源代码。
