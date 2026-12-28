import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var baseURL: String
    @State private var model: String
    @State private var apiKey: String
    @State private var terminology: String
    @State private var batchSize: Int
    @State private var concurrency: Int
    @State private var preset: String
    @State private var saveError: String?

    init(store: AppStore) {
        self.store = store
        let configuration = store.settings.configuration
        _baseURL = State(initialValue: configuration.baseURL)
        _model = State(initialValue: configuration.model)
        _apiKey = State(initialValue: store.settings.apiKey)
        _terminology = State(initialValue: configuration.terminology)
        _batchSize = State(initialValue: configuration.batchSize)
        _concurrency = State(initialValue: configuration.concurrency)
        let currentPreset = AIConfiguration.presets.first {
            $0.baseURL == configuration.baseURL && $0.model == configuration.model
        }?.name ?? "自定义"
        _preset = State(initialValue: currentPreset)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(LinearGradient(colors: [AppTheme.primary, AppTheme.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                    Image(systemName: "sparkles")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI 翻译设置")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("兼容 OpenAI Chat Completions 接口")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.secondaryText)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 21))
                        .foregroundColor(AppTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
            .padding(24)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 13) {
                        sectionTitle("服务提供商", icon: "network")
                        Picker("服务商", selection: $preset) {
                            ForEach(AIConfiguration.presets, id: \.name) { item in
                                Text(item.name).tag(item.name)
                            }
                            Text("自定义").tag("自定义")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .onChange(of: preset) { value in
                            if let selected = AIConfiguration.presets.first(where: { $0.name == value }) {
                                baseURL = selected.baseURL
                                model = selected.model
                            }
                        }

                        settingsField(title: "接口地址", hint: "可填写 Base URL 或完整的 /chat/completions 地址") {
                            TextField("https://api.example.com/v1", text: $baseURL)
                                .textFieldStyle(.plain)
                        }
                        settingsField(title: "模型", hint: "例如 deepseek-chat、qwen-plus、gpt-4o-mini") {
                            TextField("模型名称", text: $model)
                                .textFieldStyle(.plain)
                        }
                        settingsField(title: "API Key", hint: "仅保存在本机配置文件（仅本人可读），不会弹钥匙串授权；本地 Ollama 可留空") {
                            SecureField("sk-••••••••••••••••", text: $apiKey)
                                .textFieldStyle(.plain)
                        }
                    }
                    .settingsCard()

                    VStack(alignment: .leading, spacing: 14) {
                        sectionTitle("性能与术语", icon: "slider.horizontal.3")
                        Toggle(isOn: Binding(
                            get: { store.settings.useRuleDictionary },
                            set: { store.settings.useRuleDictionary = $0 }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("优先使用内置词表")
                                    .font(.system(size: 12, weight: .medium))
                                Text("先用本地词典与组合规则翻译，未命中的词条才交给 AI，更省额度且译名统一")
                                    .font(.system(size: 10))
                                    .foregroundColor(AppTheme.tertiaryText)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        HStack(spacing: 20) {
                            Stepper(value: $concurrency, in: 1...8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("并发请求  \(concurrency)")
                                        .font(.system(size: 12, weight: .medium))
                                    Text("建议 3–4，过高可能触发限流")
                                        .font(.system(size: 10))
                                        .foregroundColor(AppTheme.tertiaryText)
                                }
                            }
                            Stepper(value: $batchSize, in: 8...60, step: 4) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("每批词条  \(batchSize)")
                                        .font(.system(size: 12, weight: .medium))
                                    Text("按内容类型分批，减少遗漏")
                                        .font(.system(size: 10))
                                        .foregroundColor(AppTheme.tertiaryText)
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 7) {
                            Text("术语与翻译偏好")
                                .font(.system(size: 12, weight: .medium))
                            TextEditor(text: $terminology)
                                .font(.system(size: 12))
                                .frame(height: 90)
                                .padding(5)
                                .background(AppTheme.background)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.divider))
                        }
                    }
                    .settingsCard()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button {
                                store.testConnection(configuration: draftConfiguration, apiKey: apiKey)
                            } label: {
                                Label("测试当前配置", systemImage: "bolt")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(store.settings.isTesting)
                            if store.settings.isTesting {
                                ProgressView().scaleEffect(0.7)
                            }
                            Spacer()
                        }
                        if let message = store.settings.testMessage {
                            Text(message)
                                .font(.system(size: 11))
                                .foregroundColor(message.hasPrefix("连接成功") ? AppTheme.green : AppTheme.secondaryText)
                                .textSelection(.enabled)
                        }
                    }

                    if let saveError {
                        Text(saveError)
                            .font(.system(size: 11))
                            .foregroundColor(.red)
                    }
                }
                .padding(24)
            }

            Divider()
            HStack {
                Text("配置与翻译内容仅发送至你指定的服务")
                    .font(.system(size: 10))
                    .foregroundColor(AppTheme.tertiaryText)
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                Button("保存设置") { save() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(20)
        }
        .frame(width: 650, height: 720)
        .background(AppTheme.background)
        .preferredColorScheme(.light)
    }

    private var draftConfiguration: AIConfiguration {
        AIConfiguration(
            baseURL: baseURL,
            model: model,
            terminology: terminology,
            batchSize: batchSize,
            concurrency: concurrency
        )
    }

    private func save() {
        do {
            try store.settings.save(configuration: draftConfiguration, apiKey: apiKey)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.primary)
    }

    private func settingsField<Content: View>(
        title: String,
        hint: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
            content()
                .padding(.horizontal, 11)
                .frame(height: 35)
                .background(AppTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.divider))
            Text(hint)
                .font(.system(size: 10))
                .foregroundColor(AppTheme.tertiaryText)
        }
    }
}

private extension View {
    func settingsCard() -> some View {
        padding(18)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(AppTheme.divider))
    }
}
