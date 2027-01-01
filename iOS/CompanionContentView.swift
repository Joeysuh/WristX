import SwiftUI

struct CompanionContentView: View {
    @EnvironmentObject private var store: AppStore

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var channelError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("\(AppBrand.appName) for Apple Watch", systemImage: "applewatch")
                            .font(.headline)
                        Text("Configure your native zero-URL-bar Watch feed, API credentials, muted keywords, and layout preferences here. Everything syncs directly to your Apple Watch.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    Button {
                        store.persistAndSync()
                    } label: {
                        HStack {
                            Label("Sync to Apple Watch", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(store.syncStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(AppBrand.accentColor)
                }

                Section {
                    SecureField(AppBrand.apiTokenPlaceholder, text: $store.settings.apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Custom JSON Feed URL (optional)", text: $store.settings.customFeedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text(AppBrand.apiTokenTitle)
                } footer: {
                    Text(AppBrand.apiSetupHint)
                }

                Section("Watch Display & Playback") {
                    Picker("Feed Style", selection: $store.settings.viewStyle) {
                        ForEach(FeedViewStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }

                    Picker("Text Size", selection: $store.settings.textSize) {
                        ForEach(FeedTextSize.allCases) { sz in
                            Text(sz.label).tag(sz)
                        }
                    }

                    Toggle("Auto-Play Videos", isOn: $store.settings.autoPlayVideos)
                    Toggle("Muted by Default", isOn: $store.settings.mutedByDefault)
                    Toggle("Media Only (Photos & Videos)", isOn: $store.settings.mediaOnly)
                    if AppBrand.platformName == "X" {
                        Toggle("Hide Reposts", isOn: $store.settings.hideReposts)
                    }
                    Toggle("Haptic Clicks", isOn: $store.settings.hapticsEnabled)
                    Toggle("Stay Signed In (Live Web Fallback)", isOn: $store.settings.staySignedInWeb)
                }

                Section("Pinned Watch Feeds") {
                    HStack {
                        TextField(AppBrand.inputPlaceholder, text: $newChannelInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") {
                            addChannel()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppBrand.accentColor)
                        .disabled(newChannelInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let channelError {
                        Text(channelError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    ForEach(store.channels) { ch in
                        HStack(spacing: 12) {
                            Image(systemName: ch.symbolName)
                                .foregroundStyle(AppBrand.accentColor)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ch.title)
                                    .font(.body.weight(.medium))
                                Text(ch.webURLString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onDelete { offsets in
                        store.deleteChannels(at: offsets)
                    }
                }

                Section("Muted Keywords") {
                    HStack {
                        TextField("Hide posts containing...", text: $newMuteWord)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Mute") {
                            let clean = newMuteWord.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty && !store.settings.mutedKeywords.contains(clean) {
                                store.settings.mutedKeywords.append(clean)
                                store.persistAndSync()
                            }
                            newMuteWord = ""
                        }
                        .disabled(newMuteWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    ForEach(store.settings.mutedKeywords, id: \.self) { word in
                        Text(word)
                    }
                    .onDelete { offsets in
                        for idx in offsets.sorted(by: >) where store.settings.mutedKeywords.indices.contains(idx) {
                            store.settings.mutedKeywords.remove(at: idx)
                        }
                        store.persistAndSync()
                    }
                }

                Section {
                    Button(role: .destructive) {
                        store.resetDefaults()
                    } label: {
                        Label("Reset Watch Settings & Feeds", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
            .onChange(of: store.settings) { _, _ in
                store.persistAndSync()
            }
        }
    }

    private func addChannel() {
        channelError = nil
        guard let parsed = AppBrand.parseChannelInput(newChannelInput) else {
            channelError = "Enter a valid feed name or URL."
            return
        }
        store.addChannel(parsed)
        newChannelInput = ""
    }
}
