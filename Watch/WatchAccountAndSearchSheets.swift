import SwiftUI
import WatchKit

struct WatchAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var newLabel = ""
    @State private var newHandle = ""
    @State private var newIsPrivateWeb = true

    private var canCreate: Bool { !newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section("Switch Account") {
                    ForEach(store.accounts) { account in
                        Button {
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            store.switchAccount(to: account.id); dismiss()
                            if account.hasLiveNativeSource { Task { await store.refreshFeed() } }
                        } label: {
                            HStack(spacing: 8) {
                                WatchAvatar(text: account.badgeInitial, colorHex: account.colorHex, size: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.label).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text("\(account.handle) · \(account.modeLabel)").font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                                    Text("\(store.savedCount(for: account.id)) saved · \(store.searchHistoryCount(for: account.id)) searches")
                                        .font(.system(size: 9)).foregroundStyle(.secondary.opacity(0.85)).lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                if account.id == store.activeAccountID {
                                    Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(store.settings.resolvedAccent)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }.forEach { store.deleteAccount(id: $0) }
                    }
                }

                Section {
                    Button {
                        if let url = URL(string: AppBrand.loginWebURLString) {
                            dismiss()
                            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                        }
                    } label: {
                        Label("Sign In / Switch Web Login", systemImage: "person.badge.key.fill")
                            .font(.footnote.weight(.medium)).foregroundStyle(store.settings.resolvedAccent)
                    }
                } footer: {
                    Text(store.activeAccount.ephemeralWebSession
                         ? "\(store.activeAccount.label) uses an isolated private web session."
                         : "\(store.activeAccount.label) keeps its Live Web sign-in on Watch.")
                }

                Section("Add Profile") {
                    TextField("Name (e.g. Work)", text: $newLabel).font(.caption)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/user (optional)", text: $newHandle)
                        .font(.caption).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Private Web Session", isOn: $newIsPrivateWeb).font(.caption)
                    Button {
                        let colorHex = AccountProfile.paletteHexes[store.accounts.count % AccountProfile.paletteHexes.count]
                        store.addAccount(label: newLabel, handle: newHandle, colorHex: colorHex, ephemeralWebSession: newIsPrivateWeb)
                        WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                        newLabel = ""; newHandle = ""; dismiss()
                    } label: {
                        Label("Create & Switch", systemImage: "plus.circle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(canCreate ? store.settings.resolvedAccent : .secondary)
                    }
                    .tint(store.settings.resolvedAccent).disabled(!canCreate)
                }
            }
            .navigationTitle("Accounts")
        }
    }
}

private enum WatchSearchFilter: String, CaseIterable, Identifiable {
    case all = "All", photos = "Photos", videos = "Videos", saved = "Saved"
    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .all: return "line.3.horizontal.decrease"
        case .photos: return "photo"
        case .videos: return "play.rectangle.fill"
        case .saved: return "bookmark.fill"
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

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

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

    private var deduplicatedPool: [SocialPost] {
        var seen = Set<String>()
        return (store.posts + store.savedPosts + store.queuedPosts).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Dictate or type search...", text: $query)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onSubmit { runSearch(query) }
                    if !trimmedQuery.isEmpty {
                        Button { runSearch(trimmedQuery) } label: {
                            HStack {
                                Label(store.settings.hasLiveNativeSource ? "Search Native Feed" : "Search Live \(AppBrand.platformName)", systemImage: "magnifyingglass")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(store.settings.resolvedAccent)
                                Spacer()
                                if isSearching { ProgressView().scaleEffect(0.65) }
                            }
                        }
                        if store.settings.hasLiveNativeSource {
                            Button { openWebSearch(trimmedQuery) } label: {
                                Label("Open in Live Web", systemImage: "safari").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button {
                            if let parsed = AppBrand.parseChannelInput(trimmedQuery) {
                                store.addChannel(parsed); store.recordLocalSearch(trimmedQuery)
                                WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled); dismiss()
                                Task { await store.refreshFeed(channel: parsed) }
                            }
                        } label: { Label("Pin as Watch Feed", systemImage: "pin.fill").font(.caption) }
                    }
                } footer: {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").font(.system(size: 8.5))
                        Text("Watch-only (\(store.activeAccount.label)) · Private from iPhone")
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(WatchSearchFilter.allCases) { filter in
                                WatchFilterPill(title: filter.rawValue, symbol: filter.symbolName, isSelected: activeFilter == filter,
                                                accent: store.settings.resolvedAccent, accentForeground: store.settings.resolvedAccentForeground) {
                                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); activeFilter = filter
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2))
                    .listRowBackground(Color.clear)
                }

                if !displayedMatches.isEmpty {
                    Section("\(activeFilter == .all ? "Matches" : activeFilter.rawValue) (\(displayedMatches.count))") {
                        ForEach(displayedMatches.prefix(12)) { post in
                            Button { selectedPostID = post.id } label: {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    Text(post.title ?? post.body).font(.caption.weight(.medium)).lineLimit(2)
                                    HStack(spacing: 4) {
                                        if post.videoURL != nil || !post.allImageURLs.isEmpty {
                                            Image(systemName: post.videoURL != nil ? "play.rectangle.fill" : "photo")
                                                .font(.system(size: 8.5)).foregroundStyle(store.settings.resolvedAccent)
                                        }
                                        if post.isBookmarked {
                                            Image(systemName: "bookmark.fill").font(.system(size: 8.5)).foregroundStyle(.secondary)
                                        }
                                        Text("\(post.community ?? post.author) · \(post.relativeTime)")
                                            .font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                } else if activeFilter != .all {
                    Section(activeFilter.rawValue) {
                        HStack {
                            Text("No \(activeFilter.rawValue.lowercased()) matches").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Show All") { WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); activeFilter = .all }
                                .font(.caption2.weight(.semibold)).foregroundStyle(store.settings.resolvedAccent).buttonStyle(.plain)
                        }
                    }
                }

                if !store.localSearches.isEmpty {
                    Section("Watch Recent (\(store.localSearches.count))") {
                        ForEach(store.localSearches) { entry in
                            Button { query = entry.query; runSearch(entry.query) } label: {
                                Label(entry.query, systemImage: "clock.arrow.circlepath").font(.caption).lineLimit(1)
                            }
                        }
                        .onDelete { store.removeLocalSearch(at: $0) }
                        Button(role: .destructive) {
                            store.clearLocalSearches(); WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        } label: { Label("Clear Watch History", systemImage: "trash").font(.caption) }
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

    private func runSearch(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        store.recordLocalSearch(clean)
        if store.settings.hasLiveNativeSource {
            lastLiveQuery = clean; isSearching = true
            Task { liveResults = await store.runLiveNativeSearch(query: clean); isSearching = false }
        } else {
            openWebSearch(clean)
        }
    }

    private func openWebSearch(_ q: String) {
        store.recordLocalSearch(q)
        guard let url = AppBrand.searchWebURL(query: q) else { return }
        dismiss()
        webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
    }
}
