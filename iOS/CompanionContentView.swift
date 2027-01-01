import SwiftUI

struct CompanionContentView: View {
    @EnvironmentObject private var store: AppStore

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var newQuickReply = ""
    @State private var channelError: String?
    @State private var cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppBrand.platformName == "X" ? Color.black : AppBrand.accentColor)
                                .frame(width: 44, height: 44)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                                )
                            BrandMarkView(size: 24)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("\(AppBrand.appName)")
                                    .font(.headline)
                                Text("v2.1")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(AppBrand.accentColor.opacity(0.18)))
                                    .foregroundStyle(AppBrand.accentColor)
                            }
                            Text("Zero-URL-bar native Watch client. Settings, feeds, quick replies, and saved posts sync automatically.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    Button {
                        store.persistAndSync(immediate: true)
                    } label: {
                        HStack {
                            Label("Sync Now to Apple Watch", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(store.syncStatus)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(store.syncStatus == "Synced" ? .green : .secondary)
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

                    Button {
                        Task { await store.testAPIConnection() }
                    } label: {
                        HStack {
                            Label("Test Live Connection", systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if store.isTestingConnection {
                                ProgressView()
                            }
                        }
                    }
                    .tint(AppBrand.accentColor)
                    .disabled(store.isTestingConnection)

                    if let result = store.lastTestResult {
                        HStack(spacing: 8) {
                            Image(systemName: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(result.ok ? .green : .orange)
                            Text(result.summary)
                                .font(.caption)
                                .foregroundStyle(result.ok ? .primary : .secondary)
                        }
                    }
                } header: {
                    Text(AppBrand.apiTokenTitle)
                } footer: {
                    Text(AppBrand.apiSetupHint)
                }

                Section("Watch Display & Performance") {
                    Picker("Feed Style", selection: $store.settings.viewStyle) {
                        ForEach(FeedViewStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }

                    if AppBrand.platformName == "Reddit" {
                        Picker("Default Sort", selection: $store.settings.sortOrder) {
                            ForEach(FeedSortOrder.allCases) { order in
                                Text(order.label).tag(order)
                            }
                        }
                    }

                    Picker("Text Size", selection: $store.settings.textSize) {
                        ForEach(FeedTextSize.allCases) { sz in
                            Text(sz.label).tag(sz)
                        }
                    }

                    Picker("Media Bandwidth", selection: $store.settings.mediaQuality) {
                        ForEach(MediaQualityMode.allCases) { mode in
                            Text(mode.label).tag(mode)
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

                Section("Watch Quick Replies") {
                    HStack {
                        TextField("Add 1-tap Watch reply...", text: $newQuickReply)
                        Button("Add") {
                            let clean = newQuickReply.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty && !store.settings.quickReplies.contains(clean) {
                                store.settings.quickReplies.append(clean)
                                store.persistAndSync(immediate: false)
                            }
                            newQuickReply = ""
                        }
                        .disabled(newQuickReply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    ForEach(store.settings.quickReplies, id: \.self) { phrase in
                        Label(phrase, systemImage: "text.bubble")
                            .font(.subheadline)
                    }
                    .onDelete { offsets in
                        for idx in offsets.sorted(by: >) where store.settings.quickReplies.indices.contains(idx) {
                            store.settings.quickReplies.remove(at: idx)
                        }
                        if store.settings.quickReplies.isEmpty {
                            store.settings.quickReplies = WatchQOLSettings.defaultQuickReplies
                        }
                        store.persistAndSync(immediate: false)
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
                                store.persistAndSync(immediate: false)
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
                        store.persistAndSync(immediate: false)
                    }
                }

                if !store.savedPosts.isEmpty {
                    Section("Saved from Watch (\(store.savedPosts.count))") {
                        ForEach(store.savedPosts) { post in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(post.title ?? post.body)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(2)
                                    Text("\(post.community ?? post.author) · \(post.relativeTime)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 6)
                                if let url = post.webURL {
                                    ShareLink(item: url) {
                                        Image(systemName: "square.and.arrow.up")
                                            .foregroundStyle(AppBrand.accentColor)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.removeSavedPost(at: offsets)
                        }
                    }
                }

                Section("Storage & Reset") {
                    Button {
                        store.clearMediaAndFeedCache()
                        cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
                    } label: {
                        HStack {
                            Label("Clear Media Cache", systemImage: "internaldrive")
                            Spacer()
                            Text(cacheUsageLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button(role: .destructive) {
                        store.resetDefaults()
                    } label: {
                        Label("Reset Watch Settings & Feeds", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
            .onAppear {
                cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
            }
            .onChange(of: store.settings) { _, _ in
                store.persistAndSync(immediate: false)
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
