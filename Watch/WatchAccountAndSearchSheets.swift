import SwiftUI
import WatchKit

struct WatchAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var newLabel = ""
    @State private var newHandle = ""
    @State private var newIsPrivateWeb = false
    @State private var accountBeingEdited: AccountProfile?

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }
    private var canCreate: Bool { !newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WatchPrimaryListButton(title: "Sign In on Watch", symbol: "person.badge.key.fill", minHeight: 42, accent: accent, accentForeground: accentForeground) {
                        if let url = URL(string: AppBrand.loginWebURLString) {
                            dismiss()
                            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                        }
                    }
                } footer: {
                    Text(store.shouldUseEphemeralWebSession
                         ? "Private session is on (Watch cookies are cleared when closed)."
                         : "Sign in once on Watch to stay signed in. Apple keeps iPhone Safari and Watch web logins separate.")
                }

                if !store.accounts.isEmpty {
                    Section("Saved Profiles") {
                        ForEach(store.accounts) { account in
                            Button {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                                store.switchAccount(to: account.id)
                                dismiss()
                                if account.hasLiveNativeSource { Task { await store.refreshFeed() } }
                            } label: {
                                HStack(spacing: 8) {
                                    WatchAvatar(text: account.badgeInitial, colorHex: account.colorHex, size: 24)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(account.label)
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(Color.white)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                        Text(accountSubtitle(account))
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color.secondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                    }
                                    Spacer(minLength: 2)
                                    if account.id == store.activeAccountID {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.footnote)
                                            .foregroundStyle(accent)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .onDelete { offsets in
                            offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }
                                .forEach { store.deleteAccount(id: $0) }
                        }
                    }
                }

                if let active = store.activeAccount {
                    Section("Active Profile") {
                        Button {
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            accountBeingEdited = active
                        } label: {
                            Label("Edit \(active.label)", systemImage: "pencil").font(.footnote)
                        }
                        Toggle("Private Session", isOn: Binding(
                            get: { active.ephemeralWebSession },
                            set: { value in
                                store.updateActiveAccount(label: active.label, handle: active.handle, colorHex: active.colorHex, ephemeralWebSession: value)
                            }
                        ))
                        .font(.footnote)
                    }
                }

                Section("Add Profile (Optional)") {
                    TextField("Profile Name", text: $newLabel).font(.caption)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/user (optional)", text: $newHandle)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Private Session", isOn: $newIsPrivateWeb).font(.caption)
                    Button {
                        let colorHex = AccountProfile.paletteHexes[store.accounts.count % AccountProfile.paletteHexes.count]
                        store.addAccount(label: newLabel, handle: newHandle, colorHex: colorHex, ephemeralWebSession: newIsPrivateWeb)
                        WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                        newLabel = ""
                        newHandle = ""
                        newIsPrivateWeb = false
                        dismiss()
                    } label: {
                        Label("Add & Switch", systemImage: "plus.circle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(canCreate ? accent : Color.secondary)
                    }
                    .disabled(!canCreate)
                }
            }
            .navigationTitle("Accounts")
            .sheet(item: $accountBeingEdited) { EditAccountWatchSheet(account: $0) }
        }
    }

    private func accountSubtitle(_ account: AccountProfile) -> String {
        let handle = account.handle.trimmed
        return handle.isEmpty ? account.modeLabel : "\(handle) · \(account.modeLabel)"
    }
}

private struct EditAccountWatchSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var label: String
    @State private var handle: String
    @State private var colorHex: String
    @State private var isPrivateWeb: Bool

    init(account: AccountProfile) {
        _label = State(initialValue: account.label)
        _handle = State(initialValue: account.handle)
        _colorHex = State(initialValue: account.colorHex)
        _isPrivateWeb = State(initialValue: account.ephemeralWebSession)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Account Name", text: $label).font(.caption)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/user (optional)", text: $handle)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Badge Color") {
                    WatchSwatchGrid(
                        items: AccountProfile.paletteHexes,
                        color: { Color(hex: $0) },
                        isSelected: { colorHex.caseInsensitiveCompare($0) == .orderedSame },
                        label: { "Color \($0)" },
                        onSelect: { hex in
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            colorHex = hex
                        }
                    )
                }
                Section {
                    Toggle("Private Session", isOn: $isPrivateWeb).font(.footnote)
                }
                WatchPrimaryListButton(title: "Save Changes", minHeight: 38, accent: store.settings.resolvedAccent, accentForeground: store.settings.resolvedAccentForeground) {
                    store.updateActiveAccount(label: label, handle: handle, colorHex: colorHex, ephemeralWebSession: isPrivateWeb)
                    WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                    dismiss()
                }
            }
            .navigationTitle("Edit Account")
        }
    }
}

private enum WatchSearchFilter: String, CaseIterable, Identifiable {
    case all = "All", photos = "Photos", videos = "Videos", saved = "Saved"
    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .all: "line.3.horizontal.decrease"
        case .photos: "photo"
        case .videos: "play.rectangle.fill"
        case .saved: "bookmark.fill"
        }
    }
}

struct WatchSearchSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var lastLiveQuery = ""
    @State private var activeFilter: WatchSearchFilter = .all
    @State private var liveResults: [SocialPost] = []
    @State private var isSearching = false
    @State private var selectedPostID: String?

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var deduplicatedPool: [SocialPost] {
        var seen = Set<String>()
        return (store.posts + store.savedPosts + store.queuedPosts).filter { seen.insert($0.id).inserted }
    }

    private var displayedMatches: [SocialPost] {
        let needle = trimmedQuery.lowercased()
        let base: [SocialPost] = needle.isEmpty
            ? (activeFilter == .all ? [] : deduplicatedPool)
            : (liveResults.isEmpty ? store.searchCachedPosts(query: trimmedQuery) : liveResults)
        switch activeFilter {
        case .all: return base
        case .photos: return base.filter { !$0.allImageURLs.isEmpty && $0.videoURL == nil }
        case .videos: return base.filter { $0.videoURL != nil }
        case .saved:
            guard !needle.isEmpty else { return store.savedPosts }
            let savedIDs = Set(store.savedPosts.map(\.id))
            var seen = Set<String>()
            return (store.savedPosts.filter { matches($0, needle: needle) }
                    + liveResults.filter { $0.isBookmarked || savedIDs.contains($0.id) })
                .filter { seen.insert($0.id).inserted }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Dictate or type...", text: $query)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { runPrimarySearch(trimmedQuery) }

                    WatchPrimaryListButton(
                        title: trimmedQuery.isEmpty ? "Browse Live \(AppBrand.platformName)" : "Search Live \(AppBrand.platformName)",
                        symbol: "magnifyingglass",
                        minHeight: 42,
                        accent: accent,
                        accentForeground: accentForeground
                    ) { openWebSearch(trimmedQuery) }

                    if !trimmedQuery.isEmpty && store.settings.hasLiveNativeSource {
                        Button { runNativeSearch(trimmedQuery) } label: {
                            HStack {
                                Label("Search Native Feed", systemImage: "text.magnifyingglass").font(.footnote.weight(.medium))
                                Spacer()
                                if isSearching { ProgressView().scaleEffect(0.65) }
                            }
                        }
                    }

                    if !trimmedQuery.isEmpty {
                        Button { pinQueryAsFeed(trimmedQuery) } label: {
                            Label("Pin as Watch Feed", systemImage: "pin.fill").font(.caption)
                        }
                    }
                } footer: {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").font(.system(size: 8.5))
                        Text("Watch-only · Never synced to iPhone")
                    }
                }

                if !store.localSearches.isEmpty {
                    Section("Watch Recent (\(store.localSearches.count))") {
                        ForEach(store.localSearches) { entry in
                            Button {
                                query = entry.query
                                runPrimarySearch(entry.query)
                            } label: {
                                Label(entry.query, systemImage: "clock.arrow.circlepath")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                        .onDelete { store.removeLocalSearch(at: $0) }

                        Button(role: .destructive) {
                            store.clearLocalSearches()
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        } label: {
                            Label("Clear Watch History", systemImage: "trash").font(.caption)
                        }
                    }
                }

                if !deduplicatedPool.isEmpty || !liveResults.isEmpty {
                    Section {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 2), spacing: 5) {
                            ForEach(WatchSearchFilter.allCases) { filter in
                                WatchFilterPill(
                                    title: filter.rawValue,
                                    symbol: filter.symbolName,
                                    isSelected: activeFilter == filter,
                                    accent: accent,
                                    accentForeground: accentForeground,
                                    expand: true
                                ) {
                                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                                    activeFilter = filter
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                        .listRowBackground(Color.clear)
                    }

                    if !displayedMatches.isEmpty {
                        Section("\(activeFilter == .all ? "Saved & Queued Matches" : activeFilter.rawValue) (\(displayedMatches.count))") {
                            ForEach(displayedMatches.prefix(12)) { post in
                                Button { openMatch(post) } label: {
                                    WatchPostSummaryRow(post: post, accent: accent)
                                }
                            }
                        }
                    } else if activeFilter != .all {
                        Section(activeFilter.rawValue) {
                            Button("Show All") {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                                activeFilter = .all
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                        }
                    }
                }
            }
            .navigationTitle("Search")
            .onChange(of: query) { _, _ in if trimmedQuery != lastLiveQuery { liveResults = [] } }
            .sheet(item: Binding(postID: $selectedPostID)) { PostDetailWatchView(postID: $0.id) }
        }
    }

    private func matches(_ post: SocialPost, needle: String) -> Bool {
        "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased().contains(needle)
    }

    private func pinQueryAsFeed(_ q: String) {
        guard let parsed = AppBrand.parseChannelInput(q) else { return }
        store.addChannel(parsed)
        store.activeChannel = parsed
        store.recordLocalSearch(q)
        WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
        if store.settings.hasLiveNativeSource {
            dismiss()
            Task { await store.refreshFeed(channel: parsed) }
        } else if let url = parsed.webURL {
            dismiss()
            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
        }
    }

    private func runPrimarySearch(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if store.settings.hasLiveNativeSource { runNativeSearch(clean) }
        else { openWebSearch(clean) }
    }

    private func runNativeSearch(_ clean: String) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        lastLiveQuery = clean
        isSearching = true
        Task {
            let results = await store.runLiveNativeSearch(query: clean)
            guard lastLiveQuery == clean else { return }
            isSearching = false
            if trimmedQuery == clean { liveResults = results }
        }
    }

    private func openWebSearch(_ q: String) {
        if !q.isEmpty { store.recordLocalSearch(q) }
        guard let url = AppBrand.searchWebURL(query: q) else { return }
        dismiss()
        webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
    }

    private func openMatch(_ post: SocialPost) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        if post.isWebOnlyItem, let url = post.webURL {
            dismiss()
            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
        } else {
            selectedPostID = post.id
        }
    }
}
