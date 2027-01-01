import SwiftUI
import WatchKit

struct WatchAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var newLabel = ""
    @State private var newHandle = ""
    @State private var newIsPrivateWeb = true

    private var canCreateAccount: Bool {
        !newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Switch Account") {
                    ForEach(store.accounts) { account in
                        let isActive = account.id == store.activeAccountID
                        Button {
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                            store.switchAccount(to: account.id)
                            dismiss()
                            if account.hasLiveNativeSource {
                                Task { await store.refreshFeed() }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: account.colorHex))
                                        .frame(width: 24, height: 24)
                                    Text(account.badgeInitial)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(account.label)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text("\(account.handle) · \(account.modeLabel)")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text("\(store.savedCount(for: account.id)) saved · \(store.searchHistoryCount(for: account.id)) Watch searches")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary.opacity(0.85))
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 2)

                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.footnote)
                                        .foregroundStyle(store.settings.resolvedAccent)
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
                }

                Section {
                    Button {
                        if let url = URL(string: AppBrand.loginWebURLString) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                webLauncher.open(
                                    url: url,
                                    ephemeral: store.shouldUseEphemeralWebSession,
                                    hapticsEnabled: store.settings.hapticsEnabled
                                )
                            }
                        }
                    } label: {
                        Label("Sign In / Switch Web Login", systemImage: "person.badge.key.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(store.settings.resolvedAccent)
                    }
                } footer: {
                    Text(store.activeAccount.ephemeralWebSession
                         ? "\(store.activeAccount.label) uses an isolated private web session so cookies never mix with Main."
                         : "\(store.activeAccount.label) keeps its Live Web sign-in on Watch. Switch to Alt or Guest for an isolated session.")
                }

                Section("Add Profile on Watch") {
                    TextField("Name (e.g. Work)", text: $newLabel)
                        .font(.caption)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/user (optional)", text: $newHandle)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Private Web Session", isOn: $newIsPrivateWeb)
                        .font(.caption)
                    Button {
                        let colorIdx = store.accounts.count % AccountProfile.paletteHexes.count
                        store.addAccount(
                            label: newLabel,
                            handle: newHandle,
                            colorHex: AccountProfile.paletteHexes[colorIdx],
                            ephemeralWebSession: newIsPrivateWeb
                        )
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                        newLabel = ""
                        newHandle = ""
                        dismiss()
                    } label: {
                        Label("Create & Switch", systemImage: "plus.circle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(canCreateAccount ? store.settings.resolvedAccent : .secondary)
                    }
                    .tint(store.settings.resolvedAccent)
                    .disabled(!canCreateAccount)
                }
            }
            .navigationTitle("Accounts")
        }
    }
}

private enum WatchSearchFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case photos = "Photos"
    case videos = "Videos"
    case saved = "Saved"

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

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayedMatches: [SocialPost] {
        let needle = trimmedQuery.lowercased()
        if needle.isEmpty {
            switch activeFilter {
            case .all:
                return []
            case .photos:
                return deduplicatedPool.filter { !$0.allImageURLs.isEmpty && $0.videoURL == nil }
            case .videos:
                return deduplicatedPool.filter { $0.videoURL != nil }
            case .saved:
                return store.savedPosts
            }
        }

        switch activeFilter {
        case .all:
            return baseQueryMatches
        case .photos:
            return baseQueryMatches.filter { !$0.allImageURLs.isEmpty && $0.videoURL == nil }
        case .videos:
            return baseQueryMatches.filter { $0.videoURL != nil }
        case .saved:
            let savedIDs = Set(store.savedPosts.map(\.id))
            var seen = Set<String>()
            var combined: [SocialPost] = []
            for post in store.savedPosts {
                guard seen.insert(post.id).inserted else { continue }
                if matchesQuery(post, needle: needle) {
                    combined.append(post)
                }
            }
            for post in liveResults where post.isBookmarked || savedIDs.contains(post.id) {
                guard seen.insert(post.id).inserted else { continue }
                combined.append(post)
            }
            return combined
        }
    }

    private var baseQueryMatches: [SocialPost] {
        if !liveResults.isEmpty { return liveResults }
        return store.searchCachedPosts(query: trimmedQuery)
    }

    private var deduplicatedPool: [SocialPost] {
        var seen = Set<String>()
        var combined: [SocialPost] = []
        for post in store.posts + store.savedPosts + store.queuedPosts {
            if seen.insert(post.id).inserted {
                combined.append(post)
            }
        }
        return combined
    }

    private var matchesSectionTitle: String {
        if activeFilter == .all {
            return "Matches (\(displayedMatches.count))"
        }
        return "\(activeFilter.rawValue) (\(displayedMatches.count))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Dictate or type search...", text: $query)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            runSearch(query)
                        }

                    if !trimmedQuery.isEmpty {
                        Button {
                            runSearch(trimmedQuery)
                        } label: {
                            HStack {
                                Label(
                                    store.settings.hasLiveNativeSource ? "Search Native Feed" : "Search Live \(AppBrand.platformName)",
                                    systemImage: "magnifyingglass"
                                )
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(store.settings.resolvedAccent)
                                Spacer()
                                if isSearching {
                                    ProgressView().scaleEffect(0.65)
                                }
                            }
                        }
                        .tint(store.settings.resolvedAccent)

                        if store.settings.hasLiveNativeSource {
                            Button {
                                openWebSearch(trimmedQuery)
                            } label: {
                                Label("Open in Live Web", systemImage: "safari")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            if let parsed = AppBrand.parseChannelInput(trimmedQuery) {
                                store.addChannel(parsed)
                                store.recordLocalSearch(trimmedQuery)
                                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                                dismiss()
                                Task { await store.refreshFeed(channel: parsed) }
                            }
                        } label: {
                            Label("Pin as Watch Feed", systemImage: "pin.fill")
                                .font(.caption)
                        }
                    }
                } footer: {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                        Text("Watch-only search (\(store.activeAccount.label)) · Separate from iPhone")
                    }
                }

                // Compact horizontal filter pills
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(WatchSearchFilter.allCases) { filter in
                                let isSelected = activeFilter == filter
                                Button {
                                    if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                                    activeFilter = filter
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: filter.symbolName)
                                            .font(.system(size: 8.5, weight: .semibold))
                                        Text(filter.rawValue)
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .foregroundStyle(isSelected ? store.settings.resolvedAccentForeground : .white.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? store.settings.resolvedAccent : Color(white: 0.16))
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : .isButton)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2))
                    .listRowBackground(Color.clear)
                }

                if !displayedMatches.isEmpty {
                    Section(matchesSectionTitle) {
                        ForEach(displayedMatches.prefix(12)) { post in
                            Button {
                                selectedPostID = post.id
                            } label: {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    Text(post.title ?? post.body)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(2)
                                    HStack(spacing: 4) {
                                        if post.videoURL != nil {
                                            Image(systemName: "play.rectangle.fill")
                                                .font(.system(size: 8.5))
                                                .foregroundStyle(store.settings.resolvedAccent)
                                        } else if !post.allImageURLs.isEmpty {
                                            Image(systemName: "photo")
                                                .font(.system(size: 8.5))
                                                .foregroundStyle(store.settings.resolvedAccent)
                                        }
                                        if post.isBookmarked {
                                            Image(systemName: "bookmark.fill")
                                                .font(.system(size: 8.5))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text("\(post.community ?? post.author) · \(post.relativeTime)")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                } else if activeFilter != .all {
                    Section(activeFilter.rawValue) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No \(activeFilter.rawValue.lowercased()) matches")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button {
                                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                                activeFilter = .all
                            } label: {
                                Text("Show All")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(store.settings.resolvedAccent)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                }

                if !store.localSearches.isEmpty {
                    Section("Watch Recent (\(store.localSearches.count))") {
                        ForEach(store.localSearches) { entry in
                            Button {
                                query = entry.query
                                runSearch(entry.query)
                            } label: {
                                HStack {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(entry.query)
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.removeLocalSearch(at: offsets)
                        }

                        Button(role: .destructive) {
                            store.clearLocalSearches()
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                        } label: {
                            Label("Clear Watch History", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Search")
            .onChange(of: query) { _, _ in
                if trimmedQuery != lastLiveQuery {
                    liveResults = []
                }
            }
            .sheet(item: Binding(
                get: { selectedPostID.map { SearchPostSelection(id: $0) } },
                set: { selectedPostID = $0?.id }
            )) { sel in
                PostDetailWatchView(postID: sel.id)
            }
        }
    }

    private func matchesQuery(_ post: SocialPost, needle: String) -> Bool {
        let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased()
        return haystack.contains(needle)
    }

    private func runSearch(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
        store.recordLocalSearch(clean)

        if store.settings.hasLiveNativeSource {
            lastLiveQuery = clean
            isSearching = true
            Task {
                liveResults = await store.runLiveNativeSearch(query: clean)
                isSearching = false
            }
        } else {
            openWebSearch(clean)
        }
    }

    private func openWebSearch(_ q: String) {
        store.recordLocalSearch(q)
        guard let url = AppBrand.searchWebURL(query: q) else { return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            webLauncher.open(
                url: url,
                ephemeral: store.shouldUseEphemeralWebSession,
                hapticsEnabled: store.settings.hapticsEnabled
            )
        }
    }
}

private struct SearchPostSelection: Identifiable {
    let id: String
}
