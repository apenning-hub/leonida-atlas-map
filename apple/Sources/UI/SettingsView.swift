import SwiftUI

/// How the chat answers, with the keys and models behind each choice, and what this app is.
struct SettingsView: View {
    var atlas: AtlasModel
    @Environment(\.dismiss) private var dismiss
    @State private var s = ChatSettings.shared
    @State private var mlx = MLXManager.shared
    @State private var anthropicKey = ""
    @State private var openaiKey = ""
    @State private var testing = false
    @State private var result: (ok: Bool, text: String)?
    @State private var confirm: MLXModel?
    @AppStorage(MapStyle.key) private var mapStyle = MapStyle.game.rawValue
    @AppStorage(MapOverlay.outlinesKey) private var areaOutlines = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Map style", selection: $mapStyle) { ForEach(MapStyle.allCases) { Text($0.title).tag($0.rawValue) } }
                    MapKey(style: MapStyle(rawValue: mapStyle) ?? .game)
                    Toggle("Area Outlines", isOn: $areaOutlines)
                } header: { Text("Map") } footer: { Text("Game Map is the in-game map. Atlas Drawn is our own map, drawn from open data. On both, buildings you can enter stand out in a darker or warmer colour. Both follow light and dark appearance. Area Outlines shows the borders of counties and neighbourhoods as fine dots.") }
                Section {
                    ForEach(EngineKind.allCases) { k in engineRow(k) }
                } header: { Text("How it answers") } footer: { Text("Distances, drive times, “nearest” and missables are always worked out on your device, whichever you pick.") }

                switch s.kind {
                case .quick: EmptyView()
                case .apple: appleSection
                case .anthropic: anthropicSection
                case .openai: openaiSection
                case .local: localSection
                }
                aboutSection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { anthropicKey = s.anthropicKey ?? ""; openaiKey = s.openaiKey ?? ""; mlx.refresh() }
            .onChange(of: s.kind) { _, _ in result = nil; atlas.chat.resetEngines() }
        }
        #if os(macOS)
        .frame(width: 580, height: 720)
        #endif
        .confirmationDialog(confirm.map { "Download \($0.name)?" } ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { m in
            Button("Download \(m.sizeText)") { s.localModel = m.id; mlx.download(m) }
            Button("Cancel", role: .cancel) {}
        } message: { m in
            Text("This downloads about \(m.sizeText) from Hugging Face and keeps it on this device. It uses your data connection, so Wi-Fi is best. You can delete it here at any time.")
        }
    }

    // MARK: engines

    private func engineRow(_ k: EngineKind) -> some View {
        let picked = s.kind == k
        return Button { s.kind = k } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: k.symbol).font(.title3).frame(width: 28).foregroundStyle(picked ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    ButtonRow { Text(k.title).font(.body.weight(.semibold)); if k == .quick { Text("Works now").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2).background(.green.opacity(0.2), in: Capsule()).foregroundStyle(Theme.good) } }
                    Text(k.about).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(k.costAndPrivacy).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(picked ? Color.accentColor : .secondary)
            }
            .padding(.vertical, 4).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
    }

    private var appleSection: some View {
        let a = AppleBackend.availability
        return Section("Apple Intelligence") {
            Label(a.message, systemImage: a.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(a.ok ? Theme.good : Theme.warn)
            if !a.ok { Text("Until it’s available, questions are answered with Quick answers.").font(.callout).foregroundStyle(.secondary) }
        }
    }

    private var anthropicSection: some View {
        Section {
            SecureField("API key (sk-ant-…)", text: $anthropicKey).textContentType(.password).autocorrectionDisabled().onSubmit(saveAnthropic)
            Picker("Model", selection: $s.anthropicModel) { ForEach(ChatSettings.anthropicModels, id: \.0) { Text($0.1).tag($0.0) } }
            HStack {
                Button("Save Key") { saveAnthropic() }.disabled(anthropicKey.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                if s.hasAnthropicKey { Button("Remove Key", role: .destructive) { anthropicKey = ""; s.setAnthropicKey("") ; result = nil } }
            }
            testRow { await AnthropicBackend.test(key: anthropicKey, model: s.anthropicModel) }
            Link("Get a key from console.anthropic.com", destination: URL(string: "https://console.anthropic.com/settings/keys")!).font(.callout)
        } header: { Text("Claude") } footer: {
            Text(s.hasAnthropicKey ? "A key is saved in your Keychain. It’s only ever sent to api.anthropic.com." : "Paste a key from your own Anthropic account. It’s kept in your Keychain, never in the app’s settings, and only sent to api.anthropic.com.")
        }
    }
    private func saveAnthropic() { s.setAnthropicKey(anthropicKey); result = nil }

    private var openaiSection: some View {
        Section {
            Picker("Service", selection: Binding(get: { s.openaiPreset }, set: { id in if let p = ChatSettings.presets.first(where: { $0.id == id }) { s.applyPreset(p); result = nil } })) {
                ForEach(ChatSettings.presets) { Text($0.name).tag($0.id) }
            }
            LabeledContent("Address") {
                TextField("https://…/v1", text: $s.openaiBase).multilineTextAlignment(.trailing).autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
            }
            SecureField(s.preset.needsKey ? "API key" : "API key (optional)", text: $openaiKey).textContentType(.password).autocorrectionDisabled().onSubmit { s.setOpenAIKey(openaiKey) }
            LabeledContent("Model") {
                TextField("model name", text: $s.openaiModel).multilineTextAlignment(.trailing).autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            testRow { s.setOpenAIKey(openaiKey); return await OpenAIBackend.test(base: s.openaiBase, key: openaiKey, model: s.openaiModel, needsKey: s.preset.needsKey) }
        } header: { Text("OpenAI-compatible") } footer: {
            #if os(iOS)
            Text("The model must support tool calling. Ollama and LM Studio run on a computer: on an iPhone or iPad use that computer’s address, like http://192.168.1.20:11434/v1, and allow Local Network access when asked. Keys are kept in your Keychain.")
            #else
            Text("The model must support tool calling. For Ollama or LM Studio, start the server first. Keys are kept in your Keychain.")
            #endif
        }
    }

    /// A "Test connection" button and what came of it.
    private func testRow(_ run: @escaping () async -> String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if s.kind == .anthropic { s.setAnthropicKey(anthropicKey) }
                testing = true; result = nil
                Task { let e = await run(); testing = false; result = e == nil ? (true, "Connected. It works.") : (false, e!) ; if e == nil { atlas.chat.resetEngines() } }
            } label: { HStack { Text("Test Connection"); if testing { ProgressView().controlSize(.small) } } }
                .disabled(testing)
            if let r = result { Label(r.text, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill").font(.callout).foregroundStyle(r.ok ? Theme.good : .red).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var localSection: some View {
        Section {
            if !MLXModels.supported {
                Label(MLXModels.unsupportedText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
            } else {
                Text("This device has \(MLXModels.memoryText) of memory. Nothing downloads until you choose a model and confirm.").font(.callout).foregroundStyle(.secondary)
                ForEach(MLXModels.all) { m in localRow(m) }
            }
        } header: { Text("On-device models") } footer: {
            Text("Small models are good at putting search results into a sentence, not at open-ended questions. Places are found first, then the model words the answer.")
        }
    }

    private func localRow(_ m: MLXModel) -> some View {
        let st = mlx.state(m.id), using = s.localModel == m.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.name).font(.body.weight(.semibold))
                Text(m.sizeText).font(.caption).foregroundStyle(.secondary)
                if m.id == MLXModels.recommended.id { Text("Recommended").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2).background(.blue.opacity(0.15), in: Capsule()).foregroundStyle(.blue) }
                Spacer()
                if using, st == .ready { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
            Text(m.note).font(.callout).foregroundStyle(.secondary)
            switch st {
            case .absent: Button("Download…") { confirm = m }.buttonStyle(.bordered)
            case .downloading(let f):
                ProgressView(value: f) { Text("Downloading \(Int(f * 100))%").font(.caption) }
                Button("Cancel", role: .cancel) { mlx.cancel(m.id) }.buttonStyle(.bordered)
            case .ready:
                HStack {
                    if !using { Button("Use This One") { s.localModel = m.id; atlas.chat.resetEngines() }.buttonStyle(.borderedProminent) }
                    Button("Delete", role: .destructive) { mlx.delete(m.id) }.buttonStyle(.bordered)
                }
            case .failed(let why):
                Label(why, systemImage: "xmark.octagon.fill").font(.callout).foregroundStyle(.red)
                Button("Try Again") { confirm = m }.buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: about

    private var aboutSection: some View {
        Section("About") {
            Text("Unofficial fan project. Not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.").font(.callout)
            VStack(alignment: .leading, spacing: 4) {
                Text("Data credits").font(.callout.weight(.semibold))
                Text("Places and roads: Open GTA 6 Map (github.com/fbritoferreira/gta6), CC BY 4.0.\nDistrict outlines and landmarks: gtadb.org.\nGame map tiles: gtadb.org, CC BY 4.0 (images of Rockstar Games' in-game map; Rockstar owns the underlying art).\nMissables: compiled from public guides, CC BY 4.0, with sources linked on each entry.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Show the Welcome Again") { dismiss(); atlas.showWelcome = true }
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        }
    }
}

/// Three short pages the first time the app opens.
struct WelcomeView: View {
    var atlas: AtlasModel
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private let pages: [(symbol: String, title: String, text: String)] = [
        ("sparkles", "Ask anything", "Type a question like “where are the gun shops?” or “what can I miss in Chapter 1?” and the places get pinned on the map."),
        ("mappin.and.ellipse", "Tap pins, tick things off", "Tap a pin for details. Mark what you’ve found, follow routes, and track your progress toward 100%. Darker buildings are ones you can enter: the map key is in Settings."),
        ("bolt.fill", "Choose how it answers", ""),
    ]

    var body: some View {
        VStack(spacing: 0) {
            let p = pages[page]
            GeometryReader { g in
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: p.symbol).font(.system(size: 56)).foregroundStyle(Color.accentColor).frame(height: 70).symbolEffect(.bounce, value: page).accessibilityHidden(true)
                        Text(p.title).font(.largeTitle.bold()).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        if page < 2 { Text(p.text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center) } else { engineText }
                    }
                    .padding(.horizontal, 28).padding(.vertical, 24).frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, minHeight: g.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .id(page).transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            HStack(spacing: 8) { ForEach(0..<3, id: \.self) { Circle().fill(page == $0 ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 8, height: 8) } }.accessibilityElement().accessibilityLabel("Page \(page + 1) of 3").padding(.vertical, 12)
            VStack(spacing: 10) {
                Button { next() } label: { Text(page < 2 ? "Continue" : "Get Started").font(.headline).frame(maxWidth: .infinity, minHeight: 36) }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                if page == 2 { Button("Choose Another Way…") { finish(); atlas.showSettings = true }.controlSize(.large) }
                else { Button { finish() } label: { Text("Skip").finger() }.controlSize(.large).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: 420).padding(.horizontal, 28).padding(.bottom, 24)
        }
        .animation(.snappy, value: page)
        #if os(macOS)
        .frame(width: 520, height: 520)
        #endif
        .interactiveDismissDisabled()
    }

    private var engineText: some View {
        let apple = ChatSettings.shared.kind == .apple
        return VStack(spacing: 12) {
            Text("Quick answers work right now, on your device, with nothing to set up.").font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if apple { Label("Apple Intelligence is on, so loose questions are understood too.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good).multilineTextAlignment(.center) }
            Text("You can switch to Claude, OpenAI, your own server, or a downloaded on-device model any time in Settings.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func next() { if page < 2 { page += 1 } else { finish() } }
    private func finish() { UserDefaults.standard.set(true, forKey: "welcomed"); atlas.showWelcome = false; dismiss() }
}
