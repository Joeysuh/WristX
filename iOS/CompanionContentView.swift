import SwiftUI

struct CompanionContentView: View {
    @EnvironmentObject private var store: AppStore

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var newQuickReply = ""
    @State private var phoneSearchInput = ""
    @State private var showingAddAccount = false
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
                                Text(AppBrand.appName)
                                    .font(.headline)
                                Text("v2.2")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(AppBrand.accentColor.opacity(0.18)))
                                    .foregroundStyle(AppBrand.accentColor)
                            }
                            Text("Free standalone Watch client with multi-account switching and strictly separate Watch vs iPhone searches.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    Button {
                        store.persistAndSync(immediate: true)
                    } label: {
                        HStack {
                            Label("Sync Accounts & Settings to Watch", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(store.syncStatus)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(store.syncStatus == "Synced" ? .green : .secondary)
                        }
                    }
                    .tint(AppBrand.accentColor)
                }

                // Multi-Account Switcher & Profile Manager
                Section {
                    ForEach(store.accounts) { account in
                        let isActive = account.id == store.activeAccountID
                        Button {
                            store.switchAccount(to: account.id)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: account.colorHex))
                                        .frame(width: 30, height: 30)
                                    Text(account.badgeInitial)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(account.label)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(account.handle) · \(account.modeLabel)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(AppBrand.accentColor)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }
                        for id in ids {
                            store.deleteAccount(id: id)
                        }
                    }

                    Button {
                        showingAddAccount = true
                    } label: {
                        Label("Add Account Profile", systemImage: "person.badge.plus")
                    }
                    .tint(AppBrand.accentColor)
                } header: {
                    Text("Accounts (Tap to Switch)")
                } footer: {
                    Text("Each account keeps its own bookmarks, feed cache, optional feed URL/token, and isolated private web session option.")
                }

                // iPhone-Only Search (strictly isolated from Apple Watch!)
                Section {
                    HStack {
                        TextField("Search \(AppBrand.platformName) on iPhone...", text: $phoneSearchInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit {
                                store.recordLocalSearch(phoneSearchInput)
                            }

                        if let url = AppBrand.searchWebURL(query: phoneSearchInput),
                           !phoneSearchInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Link(destination: url) {
                                Text("Go")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .simultaneousGesture(TapGesture().onEnded {
                                store.recordLocalSearch(phoneSearchInput)
                            })
                            .buttonStyle(.borderedProminent)
                            .tint(AppBrand.accentColor)
                        }
                    }

                    ForEach(store.localSearches) { entry in
                        HStack {
                            Image(systemName: "iphone")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let url = AppBrand.searchWebURL(query: entry.query) {
                                Link(entry.query, destination: url)
                                    .foregroundStyle(.primary)
                            } else {
                                Text(entry.query)
                            }
                        }
                    }
                    .onDelete { offsets in
                        store.removeLocalSearch(at: offsets)
                    }

                    if !store.localSearches.isEmpty {
                        Button(role: .destructive) {
                            store.clearLocalSearches()
                        } label: {
                            Label("Clear iPhone Search History", systemImage: "trash")
                        }
                    }
                } header: {
                    Text("iPhone Search (Separate from Watch)")
                } footer: {
                    Text("iPhone searches are stored only on this iPhone for \(store.activeAccount.label) and are never synced with Apple Watch searches.")
                }

                // Active Account Feed Source (Free Live Web / Custom JSON / Optional API Token)
                Section {
                    Toggle("Isolated Private Web Session", isOn: Binding(
                        get: { store.activeAccount.ephemeralWebSession },
                        set: { newVal in
                            let acc = store.activeAccount
                            store.updateActiveAccount(
                                label: acc.label,
                                handle: acc.handle,
                                colorHex: acc.colorHex,
                                ephemeralWebSession: newVal
                            )
                        }
                    ))

                    TextField("Custom JSON Feed URL (free, optional)", text: $store.settings.customFeedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField(AppBrand.apiTokenPlaceholder, text: $store.settings.apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await store.testAPIConnection() }
                    } label: {
                        HStack {
                            Label("Test Native Feed Connection", systemImage: "bolt.horizontal.circle")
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
                    Text("\(store.activeAccount.label) — Feed Source")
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
                    Toggle("Stay Signed In (Main Live Web)", isOn: $store.settings.staySignedInWeb)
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
                    Section("Saved from Watch — \(store.activeAccount.label) (\(store.savedPosts.count))") {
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
            .sheet(isPresented: $showingAddAccount) {
                AddAccountSheet()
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

private struct AddAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var label = ""
    @State private var handle = ""
    @State private var selectedHex = AccountProfile.paletteHexes[2]
    @State private var customFeedURL = ""
    @State private var apiToken = ""
    @State private var ephemeralWeb = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Account Name (e.g. Alt, Work)", text: $label)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/username (optional)", text: $handle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack(spacing: 10) {
                        Text("Badge Color")
                        Spacer()
                        ForEach(AccountProfile.paletteHexes, id: \.self) { hex in
                            Button {
                                selectedHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: selectedHex == hex ? 2.5 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Toggle("Isolated Private Web Session", isOn: $ephemeralWeb)
                    TextField("Custom JSON Feed URL (optional)", text: $customFeedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    SecureField(AppBrand.apiTokenPlaceholder, text: $apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Turn on Isolated Private Web Session for alt/guest accounts so Live Web logins never collide with your primary account.")
                }
            }
            .navigationTitle("Add Account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        store.addAccount(
                            label: label,
                            handle: handle,
                            colorHex: selectedHex,
                            apiToken: apiToken,
                            customFeedURL: customFeedURL,
                            ephemeralWebSession: ephemeralWeb
                        )
                        dismiss()
                    }
                    .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
