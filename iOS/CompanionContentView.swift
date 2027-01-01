import SwiftUI
import UIKit

enum CompanionTab: Hashable {
    case feed
    case accounts
    case library
    case studio
}

struct CompanionContentView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var selectedTab: CompanionTab = .feed

    private var readableAccent: Color {
        if colorScheme == .light && store.settings.accentPreset == .monochrome {
            return .primary
        }
        return store.settings.resolvedAccent
    }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                CompanionFeedPreviewView(
                    onOpenStudio: { selectedTab = .studio },
                    onOpenAccounts: { selectedTab = .accounts }
                )
                .tabItem {
                    Label("Feed", systemImage: "newspaper.fill")
                }
                .tag(CompanionTab.feed)

                AccountsTabView(readableAccent: readableAccent)
                    .tabItem {
                        Label("Accounts", systemImage: "person.2.circle.fill")
                    }
                    .tag(CompanionTab.accounts)

                LibraryTabView(readableAccent: readableAccent)
                    .tabItem {
                        Label("Library", systemImage: "bookmark.fill")
                    }
                    .badge(store.queuedPosts.count)
                    .tag(CompanionTab.library)

                WatchStudioTabView(readableAccent: readableAccent)
                    .tabItem {
                        Label("Watch Studio", systemImage: "applewatch")
                    }
                    .tag(CompanionTab.studio)
            }

            if let toast = store.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: store.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.toastIsError ? Color.orange : readableAccent)
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture {
                    store.dismissToast()
                }
            }
        }
        .tint(readableAccent)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.toastMessage)
        .onChange(of: store.settings) { _, _ in
            store.persistAndSync(immediate: false)
        }
        .onContinueUserActivity("com.wrist.viewpost") { activity in
            selectedTab = .feed
            if let url = activity.webpageURL {
                openURL(url)
            }
        }
    }
}

// MARK: - Tab 2: Accounts & Isolated iPhone Search

private struct AccountsTabView: View {
    @EnvironmentObject private var store: AppStore
    let readableAccent: Color

    @State private var phoneSearchInput = ""
    @State private var showingAddAccount = false

    private var trimmedQuery: String {
        phoneSearchInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchedLoadedPosts: [SocialPost] {
        guard !trimmedQuery.isEmpty else { return [] }
        return Array(store.searchCachedPosts(query: trimmedQuery).prefix(8))
    }

    var body: some View {
        NavigationStack {
            List {
                // Multi-Account Profile Switcher
                Section {
                    ForEach(store.accounts) { account in
                        let isActive = account.id == store.activeAccountID
                        let savedNum = store.savedCount(for: account.id)
                        let searchNum = store.searchHistoryCount(for: account.id)

                        Button {
                            triggerHaptic(.light)
                            store.switchAccount(to: account.id)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: account.colorHex))
                                        .frame(width: 38, height: 38)
                                    Text(account.badgeInitial)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isActive ? readableAccent : Color.clear,
                                            lineWidth: 2
                                        )
                                        .padding(-3)
                                )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(account.label)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        Text(account.modeLabel)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(
                                                Capsule()
                                                    .fill(
                                                        account.hasLiveNativeSource
                                                            ? readableAccent.opacity(0.15)
                                                            : Color(.tertiarySystemFill)
                                                    )
                                            )
                                            .foregroundStyle(
                                                account.hasLiveNativeSource ? readableAccent : Color.secondary
                                            )
                                    }

                                    Text(account.handle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    HStack(spacing: 10) {
                                        Label("\(savedNum) saved", systemImage: "bookmark")
                                        Label("\(searchNum) iPhone searches", systemImage: "magnifyingglass")
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 6)

                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(readableAccent)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .deleteDisabled(store.accounts.count <= 1)
                    }
                    .onDelete { offsets in
                        let ids = offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }
                        for id in ids {
                            store.deleteAccount(id: id)
                        }
                    }

                    Button {
                        triggerHaptic(.light)
                        showingAddAccount = true
                    } label: {
                        Label("Add Account Profile", systemImage: "plus.circle.fill")
                            .font(.body.weight(.medium))
                            .foregroundStyle(readableAccent)
                    }
                } header: {
                    Text("Account Profiles (Tap to Switch)")
                } footer: {
                    Text("Each account keeps its own saved posts, Watch offline queue, feed cache, optional feed URL or API token, and isolated private web session option.")
                }

                // iPhone-Only Search (Strictly separate from Apple Watch)
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(readableAccent)
                        Text("iPhone-only history (\(store.activeAccount.label)) · Never synced to Apple Watch")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        TextField("Search \(AppBrand.platformName) on iPhone...", text: $phoneSearchInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                store.recordLocalSearch(phoneSearchInput)
                            }

                        if !phoneSearchInput.isEmpty {
                            Button {
                                phoneSearchInput = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }

                        if !trimmedQuery.isEmpty,
                           let webURL = AppBrand.searchWebURL(query: trimmedQuery) {
                            Link(destination: webURL) {
                                Label("Web", systemImage: "safari")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(store.settings.resolvedAccent))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(
                                                store.settings.accentPreset == .monochrome ? Color.primary.opacity(0.18) : Color.clear,
                                                lineWidth: 0.7
                                            )
                                    )
                                    .foregroundStyle(store.settings.resolvedAccentForeground)
                            }
                            .buttonStyle(.borderless)
                            .simultaneousGesture(TapGesture().onEnded {
                                store.recordLocalSearch(trimmedQuery)
                            })
                        }
                    }

                    // Instant filter results from loaded posts
                    if !trimmedQuery.isEmpty {
                        if matchedLoadedPosts.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("No loaded posts match \"\(trimmedQuery)\". Tap Web above to search live.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        } else {
                            ForEach(matchedLoadedPosts) { post in
                                let queued = store.isQueued(post.id)
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(post.title ?? post.body)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        Text("\(post.community ?? post.author) · \(post.relativeTime)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer(minLength: 6)

                                    HStack(spacing: 8) {
                                        Button {
                                            triggerHaptic(.medium)
                                            store.toggleQueue(postID: post.id)
                                        } label: {
                                            Image(systemName: queued ? "clock.badge.checkmark.fill" : "clock.badge.plus")
                                                .font(.subheadline)
                                                .foregroundStyle(queued ? readableAccent : Color.secondary)
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel(queued ? "Remove from Watch Queue" : "Send to Watch Queue")

                                        if let url = post.webURL {
                                            Link(destination: url) {
                                                Image(systemName: "arrow.up.right.square")
                                                    .font(.subheadline)
                                                    .foregroundStyle(readableAccent)
                                            }
                                            .buttonStyle(.borderless)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }

                    // Recent iPhone-only search entries
                    ForEach(store.localSearches) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: "iphone")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Button {
                                phoneSearchInput = entry.query
                            } label: {
                                Text(entry.query)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.borderless)

                            if let url = AppBrand.searchWebURL(query: entry.query) {
                                Link(destination: url) {
                                    Image(systemName: "safari")
                                        .font(.subheadline)
                                        .foregroundStyle(readableAccent)
                                }
                                .buttonStyle(.borderless)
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
                    Text("iPhone Search — Separate from Watch")
                } footer: {
                    Text("Typing filters loaded posts immediately. Tap Web to open live \(AppBrand.platformName) search. History stays strictly on this iPhone.")
                }
            }
            .navigationTitle("Accounts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        triggerHaptic(.light)
                        showingAddAccount = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                    .accessibilityLabel("Add Account Profile")
                }
            }
            .sheet(isPresented: $showingAddAccount) {
                AddAccountSheet()
            }
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard store.settings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Tab 3: Library (Saved Offline & Watch Queue)

private enum LibrarySegment: String, CaseIterable, Identifiable {
    case saved = "saved"
    case queue = "queue"

    var id: String { rawValue }
}

private struct LibraryTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let readableAccent: Color

    @State private var segment: LibrarySegment = .saved
    @State private var searchQuery = ""

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredSaved: [SocialPost] {
        filterPosts(store.savedPosts)
    }

    private var filteredQueued: [SocialPost] {
        filterPosts(store.queuedPosts)
    }

    private func filterPosts(_ source: [SocialPost]) -> [SocialPost] {
        guard !trimmedSearch.isEmpty else { return source }
        return source.filter { post in
            let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "") \(post.flairText ?? "")".lowercased()
            return haystack.contains(trimmedSearch)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Library Section", selection: $segment) {
                        Text("Saved Offline (\(store.savedPosts.count))")
                            .tag(LibrarySegment.saved)
                        Text("Watch Queue (\(store.queuedPosts.count))")
                            .tag(LibrarySegment.queue)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if segment == .saved {
                    if filteredSaved.isEmpty {
                        Section {
                            emptyStateView(
                                title: trimmedSearch.isEmpty ? "No Saved Posts" : "No Matches",
                                systemImage: trimmedSearch.isEmpty ? "bookmark" : "magnifyingglass",
                                description: trimmedSearch.isEmpty
                                    ? "Bookmark posts on your iPhone or Apple Watch to read them offline under \(store.activeAccount.label)."
                                    : "No saved posts match \"\(searchQuery)\"."
                            )
                            .listRowBackground(Color.clear)
                        }
                    } else {
                        Section {
                            ForEach(filteredSaved) { post in
                                LibraryPostRow(
                                    post: post,
                                    mode: .saved,
                                    readableAccent: readableAccent,
                                    onHaptic: triggerHaptic
                                )
                            }
                            .onDelete(perform: deleteFilteredSaved)
                        } header: {
                            Text("\(store.activeAccount.label) · Saved Offline")
                        }
                    }
                } else {
                    if filteredQueued.isEmpty {
                        Section {
                            emptyStateView(
                                title: trimmedSearch.isEmpty ? "Watch Queue is Empty" : "No Matches",
                                systemImage: trimmedSearch.isEmpty ? "applewatch" : "magnifyingglass",
                                description: trimmedSearch.isEmpty
                                    ? "Tap the Watch button on any card in the Feed tab to queue posts for instant offline reading on your Apple Watch."
                                    : "No queued posts match \"\(searchQuery)\"."
                            )
                            .listRowBackground(Color.clear)
                        }
                    } else {
                        Section {
                            ForEach(filteredQueued) { post in
                                LibraryPostRow(
                                    post: post,
                                    mode: .queue,
                                    readableAccent: readableAccent,
                                    onHaptic: triggerHaptic
                                )
                            }
                            .onDelete(perform: deleteFilteredQueued)
                        } header: {
                            Text("\(store.activeAccount.label) · Synced to Apple Watch")
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: segment == .saved ? "Filter saved posts..." : "Filter Watch queue..."
            )
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if speech.speakingPostID != nil {
                        Button {
                            speech.stop()
                        } label: {
                            Label("Stop Audio", systemImage: "stop.circle.fill")
                        }
                    }

                    Button {
                        triggerHaptic(.light)
                        store.persistAndSync(immediate: true)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .accessibilityLabel("Sync Library to Apple Watch")
                }
            }
        }
    }

    private func emptyStateView(title: String, systemImage: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(description)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func deleteFilteredSaved(at offsets: IndexSet) {
        let idsToRemove = Set(offsets.compactMap { filteredSaved.indices.contains($0) ? filteredSaved[$0].id : nil })
        let realOffsets = IndexSet(store.savedPosts.enumerated().compactMap { idsToRemove.contains($0.element.id) ? $0.offset : nil })
        store.removeSavedPost(at: realOffsets)
    }

    private func deleteFilteredQueued(at offsets: IndexSet) {
        let idsToRemove = Set(offsets.compactMap { filteredQueued.indices.contains($0) ? filteredQueued[$0].id : nil })
        let realOffsets = IndexSet(store.queuedPosts.enumerated().compactMap { idsToRemove.contains($0.element.id) ? $0.offset : nil })
        store.removeQueuedPost(at: realOffsets)
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard store.settings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

private struct LibraryPostRow: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared

    let post: SocialPost
    let mode: LibrarySegment
    let readableAccent: Color
    let onHaptic: (UIImpactFeedbackGenerator.FeedbackStyle) -> Void

    private var thumbnailURL: URL? {
        post.imageURL ?? post.allImageURLs.first
    }

    private var isSpeaking: Bool {
        speech.isSpeaking(postID: post.id)
    }

    private var isQueued: Bool {
        store.isQueued(post.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let thumbURL = thumbnailURL {
                    ZStack {
                        Color(.tertiarySystemFill)
                            .frame(width: 62, height: 62)
                            .overlay {
                                CachedAsyncImage(url: thumbURL, maxPixelSize: 220, contentMode: .fill)
                                    .blur(radius: (post.isSensitive && store.settings.blurSensitiveMedia) ? 10 : 0)
                            }
                            .clipped()

                        if post.isSensitive && store.settings.blurSensitiveMedia {
                            Image(systemName: "eye.slash.fill")
                                .font(.caption)
                                .foregroundStyle(.white)
                                .padding(5)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(post.title ?? post.body)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if let title = post.title, !title.isEmpty, !post.body.isEmpty, post.body != title {
                        Text(post.body)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        Text(post.community ?? post.author)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(post.relativeTime)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                // 1-tap Read Aloud
                Button {
                    onHaptic(.light)
                    speech.toggleSpeak(postID: post.id, text: post.speakableSummary)
                } label: {
                    Label(
                        isSpeaking ? "Stop" : "Listen",
                        systemImage: isSpeaking ? "stop.circle.fill" : "speaker.wave.2"
                    )
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(isSpeaking ? readableAccent.opacity(0.16) : Color(.tertiarySystemFill))
                    )
                    .foregroundStyle(isSpeaking ? readableAccent : Color.primary)
                }
                .buttonStyle(.borderless)

                // 1-tap Move / Sync between Saved & Watch Queue
                if mode == .saved {
                    Button {
                        onHaptic(.medium)
                        store.toggleQueue(postID: post.id)
                    } label: {
                        Label(
                            isQueued ? "In Queue" : "To Queue",
                            systemImage: isQueued ? "clock.badge.checkmark.fill" : "applewatch"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isQueued ? store.settings.resolvedAccent : Color(.tertiarySystemFill))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    isQueued && store.settings.accentPreset == .monochrome ? Color.primary.opacity(0.18) : Color.clear,
                                    lineWidth: 0.7
                                )
                        )
                        .foregroundStyle(isQueued ? store.settings.resolvedAccentForeground : Color.primary)
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button {
                        onHaptic(.light)
                        store.toggleBookmark(postID: post.id)
                    } label: {
                        Label(
                            post.isBookmarked ? "Saved" : "To Saved",
                            systemImage: post.isBookmarked ? "bookmark.fill" : "bookmark"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(post.isBookmarked ? readableAccent.opacity(0.16) : Color(.tertiarySystemFill))
                        )
                        .foregroundStyle(post.isBookmarked ? readableAccent : Color.primary)
                    }
                    .buttonStyle(.borderless)
                }

                Spacer(minLength: 4)

                // 1-tap Native ShareLink
                if let url = post.webURL {
                    ShareLink(item: url, subject: Text(post.title ?? post.author), message: Text(post.speakableSummary)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(readableAccent)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Tab 4: Watch Studio

private struct WatchStudioTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let readableAccent: Color

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var newQuickReply = ""
    @State private var channelError: String?
    @State private var cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
    @State private var showingBackupSheet = false
    @State private var showingResetConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                // Live Mini Apple Watch OLED Preview Card
                Section {
                    WatchOLEDPreviewCard(readableAccent: readableAccent, onSyncNow: {
                        triggerHaptic(.medium)
                        store.persistAndSync(immediate: true)
                    })
                    .listRowInsets(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                }

                // Theme & Launch
                Section("Theme & Launch") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Accent Theme")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text(store.settings.accentPreset.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(AppAccentPreset.allCases) { preset in
                                    let selected = store.settings.accentPreset == preset
                                    Button {
                                        triggerHaptic(.light)
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                            store.settings.accentPreset = preset
                                        }
                                    } label: {
                                        VStack(spacing: 5) {
                                            ZStack {
                                                Circle()
                                                    .fill(preset.color)
                                                    .frame(width: 34, height: 34)
                                                    .overlay(
                                                        Circle()
                                                            .strokeBorder(
                                                                preset == .monochrome ? Color.primary.opacity(0.24) : Color.black.opacity(0.08),
                                                                lineWidth: 0.9
                                                            )
                                                    )

                                                if selected {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption.weight(.bold))
                                                        .foregroundStyle(preset.foregroundOnAccent)
                                                }
                                            }
                                            .padding(3)
                                            .overlay(
                                                Circle()
                                                    .strokeBorder(
                                                        selected
                                                            ? (preset == .monochrome ? Color.primary : preset.color)
                                                            : Color.clear,
                                                        lineWidth: 2
                                                    )
                                            )

                                            Text(preset.label)
                                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                                .foregroundStyle(selected ? Color.primary : Color.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 56)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.vertical, 4)

                    Picker("Watch Launch Mode", selection: $store.settings.launchMode) {
                        ForEach(WatchLaunchMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }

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
                        ForEach(FeedTextSize.allCases) { size in
                            Text(size.label).tag(size)
                        }
                    }

                    Picker("Media Bandwidth", selection: $store.settings.mediaQuality) {
                        ForEach(MediaQualityMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                }

                // Feed Source for Active Account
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

                    TextField("Custom Feed URL (Free RSS / Atom / JSON Feed)", text: $store.settings.customFeedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Text("Free presets:")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach([
                                ("NASA News", "https://www.nasa.gov/rss/dyn/breaking_news.rss"),
                                ("Hacker News", "https://hnrss.org/frontpage"),
                                ("TechCrunch", "https://techcrunch.com/feed/")
                            ], id: \.0) { name, url in
                                Button {
                                    triggerHaptic(.light)
                                    store.settings.customFeedURL = url
                                    store.persistAndSync(immediate: true)
                                    Task {
                                        await store.refreshFeed()
                                    }
                                } label: {
                                    Text(name)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule().fill(
                                                store.settings.customFeedURL == url
                                                    ? readableAccent.opacity(0.18)
                                                    : Color(.tertiarySystemFill)
                                            )
                                        )
                                        .foregroundStyle(
                                            store.settings.customFeedURL == url ? readableAccent : Color.primary
                                        )
                                }
                                .buttonStyle(.plain)
                            }

                            if !store.settings.customFeedURL.isEmpty {
                                Button {
                                    triggerHaptic(.light)
                                    store.settings.customFeedURL = ""
                                    store.persistAndSync(immediate: true)
                                } label: {
                                    Text("Clear")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(Color.red.opacity(0.14)))
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    SecureField(AppBrand.apiTokenPlaceholder, text: $store.settings.apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        triggerHaptic(.light)
                        Task { await store.testAPIConnection() }
                    } label: {
                        HStack {
                            Label("Test Live Connection", systemImage: "bolt.horizontal.circle")
                                .foregroundStyle(readableAccent)
                            Spacer()
                            if store.isTestingConnection {
                                ProgressView()
                            } else if let result = store.lastTestResult {
                                Text("\(result.latencyMs) ms")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(result.ok ? Color.green : Color.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule()
                                            .fill((result.ok ? Color.green : Color.orange).opacity(0.14))
                                    )
                            }
                        }
                    }
                    .disabled(store.isTestingConnection)

                    if let result = store.lastTestResult {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(result.ok ? Color.green : Color.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.summary)
                                    .font(.caption)
                                    .foregroundStyle(result.ok ? Color.primary : Color.secondary)
                                Text("Response latency: \(result.latencyMs) ms")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("\(store.activeAccount.label) — Feed Source")
                } footer: {
                    Text(AppBrand.apiSetupHint)
                }

                // QOL & Privacy Toggles
                Section("QOL & Privacy") {
                    Toggle("Auto-Play Videos", isOn: $store.settings.autoPlayVideos)
                    Toggle("Muted by Default", isOn: $store.settings.mutedByDefault)
                    Toggle("Media Only (Photos & Videos)", isOn: $store.settings.mediaOnly)
                    Toggle("Hide Read Posts", isOn: $store.settings.hideReadPosts)
                    Toggle("Blur Spoilers & NSFW", isOn: $store.settings.blurSensitiveMedia)
                    if AppBrand.platformName == "X" {
                        Toggle("Hide Reposts", isOn: $store.settings.hideReposts)
                    }
                    Toggle("Haptic Clicks", isOn: $store.settings.hapticsEnabled)
                    Toggle("Stay Signed In (Main Live Web)", isOn: $store.settings.staySignedInWeb)
                }

                // Pinned Watch Feeds
                Section("Pinned Watch Feeds") {
                    HStack {
                        TextField(AppBrand.inputPlaceholder, text: $newChannelInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") {
                            addChannel()
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(colorScheme == .light && store.settings.accentPreset == .monochrome ? Color.white : store.settings.resolvedAccentForeground)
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
                                .foregroundStyle(readableAccent)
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

                // Watch Quick Replies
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
                        .buttonStyle(.borderless)
                        .foregroundStyle(readableAccent)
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

                // Muted Keywords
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
                        .buttonStyle(.borderless)
                        .foregroundStyle(readableAccent)
                        .disabled(newMuteWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    ForEach(store.settings.mutedKeywords, id: \.self) { word in
                        Label(word, systemImage: "speaker.slash")
                            .font(.subheadline)
                    }
                    .onDelete { offsets in
                        for idx in offsets.sorted(by: >) where store.settings.mutedKeywords.indices.contains(idx) {
                            store.settings.mutedKeywords.remove(at: idx)
                        }
                        store.persistAndSync(immediate: false)
                    }
                }

                // Backup & Storage
                Section {
                    Button {
                        triggerHaptic(.light)
                        showingBackupSheet = true
                    } label: {
                        HStack {
                            Label("Export / Import JSON Backup", systemImage: "arrow.up.arrow.down.circle")
                                .foregroundStyle(readableAccent)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Button {
                        triggerHaptic(.light)
                        store.clearReadHistory()
                    } label: {
                        HStack {
                            Label("Clear Read History", systemImage: "eye.slash")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(store.readPostIDs.isEmpty ? "Empty" : "\(store.readPostIDs.count) read")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        triggerHaptic(.light)
                        store.clearMediaAndFeedCache()
                        cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
                    } label: {
                        HStack {
                            Label("Clear Media Cache", systemImage: "internaldrive")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(cacheUsageLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button(role: .destructive) {
                        showingResetConfirmation = true
                    } label: {
                        Label("Reset Defaults", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Backup & Storage")
                } footer: {
                    Text("JSON backups include accounts, Watch settings, pinned feeds, saved posts, and Watch queue. Device-local iPhone & Watch searches are never included.")
                }
            }
            .navigationTitle("Watch Studio")
            .onAppear {
                cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
            }
            .sheet(isPresented: $showingBackupSheet) {
                BackupRestoreSheet(readableAccent: readableAccent)
            }
            .alert("Reset Defaults?", isPresented: $showingResetConfirmation) {
                Button("Reset", role: .destructive) {
                    store.resetDefaults()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This resets Watch settings, accounts, pinned feeds, and iPhone search history back to factory defaults.")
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

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard store.settings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Live Mini Apple Watch OLED Preview Card

private struct WatchOLEDPreviewCard: View {
    @EnvironmentObject private var store: AppStore
    let readableAccent: Color
    let onSyncNow: () -> Void

    private var watchAccent: Color {
        store.settings.resolvedAccent
    }

    private var watchAccentForeground: Color {
        store.settings.resolvedAccentForeground
    }

    private var previewTitleFontSize: CGFloat {
        switch store.settings.textSize {
        case .compact: return 8.5
        case .regular: return 9.5
        case .large: return 11.0
        }
    }

    private var previewBodyFontSize: CGFloat {
        switch store.settings.textSize {
        case .compact: return 7.5
        case .regular: return 8.5
        case .large: return 9.5
        }
    }

    private var syncBadgeColor: Color {
        switch store.syncStatus {
        case "Synced": return .green
        case "Ready": return readableAccent
        case "Sync pending": return .orange
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 16) {
            // Miniature Apple Watch Hardware + Live Pitch-Black OLED Display
            ZStack(alignment: .trailing) {
                // Digital Crown + Side Button hardware nubs
                VStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.45), Color(white: 0.25)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 4.5, height: 22)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color(white: 0.30))
                        .frame(width: 3.5, height: 28)
                }
                .offset(x: 4, y: -6)

                // Outer Metallic Watch Case
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.22), Color(white: 0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 126, height: 154)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.0)
                    )
                    .overlay {
                        // True Pitch-Black OLED Screen
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color.black)
                            .padding(6)
                            .overlay {
                                miniWatchScreenContent
                                    .padding(11)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .shadow(color: .black.opacity(0.24), radius: 8, y: 4)
            }
            .padding(.trailing, 2)

            // Right Side: Live Identity, Sync Status Badge & Sync Now Button
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(AppBrand.appName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("v3.0")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(readableAccent.opacity(0.16)))
                        .foregroundStyle(readableAccent)
                }

                // Active Account Pill
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: store.activeAccount.colorHex))
                        .frame(width: 16, height: 16)
                        .overlay(
                            Text(store.activeAccount.badgeInitial)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                        )
                    Text("\(store.activeAccount.label) · \(store.activeAccount.modeLabel)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // Live Watch Sync Badge
                HStack(spacing: 6) {
                    Circle()
                        .fill(syncBadgeColor)
                        .frame(width: 7, height: 7)
                    Text(store.syncStatus)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(syncBadgeColor)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(syncBadgeColor.opacity(0.13)))

                Text("\(store.queuedPosts.count) queued · \(store.postsReadToday) read today")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Button(action: onSyncNow) {
                    Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(store.settings.resolvedAccent)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    store.settings.accentPreset == .monochrome ? Color.primary.opacity(0.18) : Color.clear,
                                    lineWidth: 0.75
                                )
                        )
                        .foregroundStyle(store.settings.resolvedAccentForeground)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    private var miniWatchScreenContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Watch Top Status Bar
            HStack(spacing: 4) {
                BrandMarkView(size: 9)

                Circle()
                    .fill(Color(hex: store.activeAccount.colorHex))
                    .frame(width: 11, height: 11)
                    .overlay(
                        Text(store.activeAccount.badgeInitial)
                            .font(.system(size: 6, weight: .bold))
                            .foregroundStyle(.white)
                    )

                Spacer()

                Text("10:09")
                    .font(.system(size: 8, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
            }

            // Channel / Launch Mode Pill
            HStack(spacing: 3) {
                Image(systemName: store.settings.launchMode == .liveWeb ? "safari.fill" : store.activeChannel.symbolName)
                    .font(.system(size: 6.5, weight: .bold))
                Text(store.settings.launchMode == .liveWeb ? "Live Web" : store.activeChannel.title)
                    .font(.system(size: 7.5, weight: .bold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(watchAccent))
            .foregroundStyle(watchAccentForeground)

            // Dynamic Feed Layout Preview (Big Cards vs Compact)
            if store.settings.viewStyle == .bigCard {
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [watchAccent.opacity(0.55), Color(white: 0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(height: 36)
                        .overlay(alignment: .bottomLeading) {
                            HStack(spacing: 3) {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 6))
                                Text(store.settings.mediaQuality == .dataSaver ? "Saver" : "HD")
                                    .font(.system(size: 6, weight: .semibold))
                            }
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(4)
                        }

                    Text(AppBrand.platformName == "Reddit" ? "Top discussion thread" : "Live headline card")
                        .font(.system(size: previewTitleFontSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text("Tap card or spin Crown")
                        .font(.system(size: previewBodyFontSize))
                        .foregroundStyle(Color(white: 0.65))
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        Image(systemName: AppBrand.platformName == "Reddit" ? "arrow.up" : "heart.fill")
                            .foregroundStyle(watchAccent)
                        Image(systemName: "speaker.wave.2")
                            .foregroundStyle(Color(white: 0.65))
                        Image(systemName: "bookmark.fill")
                            .foregroundStyle(watchAccent)
                    }
                    .font(.system(size: 7.5, weight: .semibold))
                    .padding(.top, 1)
                }
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(white: 0.11))
                )
            } else {
                VStack(spacing: 4) {
                    compactMiniRow(
                        title: AppBrand.platformName == "Reddit" ? "r/technology" : "@SpaceX",
                        subtitle: "Compact OLED row"
                    )
                    compactMiniRow(
                        title: AppBrand.platformName == "Reddit" ? "r/apple" : "@NASA",
                        subtitle: "Fast Crown scroll"
                    )
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func compactMiniRow(title: String, subtitle: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(watchAccent)
                .frame(width: 2.5, height: 22)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: previewTitleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: previewBodyFontSize))
                    .foregroundStyle(Color(white: 0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(white: 0.11))
        )
    }
}

// MARK: - Add Account Sheet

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
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .opacity(selectedHex == hex ? 1 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Toggle("Isolated Private Web Session", isOn: $ephemeralWeb)
                    TextField("Custom Feed URL (Free RSS / Atom / JSON)", text: $customFeedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    SecureField(AppBrand.apiTokenPlaceholder, text: $apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Turn on Isolated Private Web Session for alt or guest accounts so Live Web logins never collide with your primary account.")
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

// MARK: - Backup & Restore Sheet (JSON Export / Import)

private struct BackupRestoreSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let readableAccent: Color

    @State private var exportedJSON = ""
    @State private var copiedConfirmation = false
    @State private var importInput = ""
    @State private var importStatusMessage: String?
    @State private var importSucceeded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.subheadline)
                            .foregroundStyle(readableAccent)
                        Text("Backups include accounts, Watch settings, pinned feeds, saved posts, and Watch queue. Device-local iPhone and Apple Watch search histories are strictly excluded.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }

                Section("Export Backup") {
                    Button {
                        let json = store.exportBackupJSON()
                        exportedJSON = json
                        UIPasteboard.general.string = json
                        copiedConfirmation = true
                    } label: {
                        HStack {
                            Label(
                                copiedConfirmation ? "Copied Backup JSON" : "Copy Backup JSON to Clipboard",
                                systemImage: copiedConfirmation ? "checkmark.circle.fill" : "doc.on.doc"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(copiedConfirmation ? Color.green : readableAccent)
                            Spacer()
                        }
                    }

                    if !exportedJSON.isEmpty {
                        ScrollView {
                            Text(exportedJSON)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 110)
                    }
                }

                Section {
                    Button {
                        if let clipboard = UIPasteboard.general.string, !clipboard.isEmpty {
                            importInput = clipboard
                            importStatusMessage = nil
                        } else {
                            importSucceeded = false
                            importStatusMessage = "Clipboard does not contain text."
                        }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard")
                            .foregroundStyle(readableAccent)
                    }

                    TextEditor(text: $importInput)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 120)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    Button {
                        let ok = store.importBackupJSON(importInput)
                        importSucceeded = ok
                        if ok {
                            importStatusMessage = "Backup restored and synced to Apple Watch."
                        } else {
                            importStatusMessage = "Invalid backup JSON. Paste a valid \(AppBrand.appName) backup."
                        }
                    } label: {
                        Label("Restore Backup", systemImage: "arrow.down.doc.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(readableAccent)
                    }
                    .disabled(importInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let importStatusMessage {
                        HStack(spacing: 8) {
                            Image(systemName: importSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(importSucceeded ? Color.green : Color.orange)
                            Text(importStatusMessage)
                                .font(.caption)
                                .foregroundStyle(importSucceeded ? Color.primary : Color.secondary)
                        }
                    }
                } header: {
                    Text("Import / Restore Backup")
                } footer: {
                    Text("Restoring replaces current accounts, Watch settings, feeds, saved posts, and Watch queue while keeping device-local search histories private.")
                }
            }
            .navigationTitle("Backup & Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                exportedJSON = store.exportBackupJSON()
            }
        }
    }
}
