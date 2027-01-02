import SwiftUI
import WatchKit

struct WatchRootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    @State private var visiblePostIDs: Set<String> = []
    @State private var showingMenu = false
    @State private var showingAccounts = false
    @State private var showingSearch = false
    @State private var showingCollections = false
    @State private var collectionsInitialTab: WatchCollectionTab = .saved
    @State private var showingCompose = false
    @State private var showingAddFeed = false
    @State private var selectedPostID: String?
    @State private var zoomGallery: PhotoGalleryItem?
    @State private var menuTransitionTask: Task<Void, Never>?

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }
    private var activePostID: String? {
        store.visiblePosts.first { visiblePostIDs.contains($0.id) }?.id ?? store.visiblePosts.first?.id
    }

    var body: some View {
        NavigationStack {
            nativeFeedList
                .navigationTitle(store.activeChannel.title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            showingMenu = true
                        } label: {
                            Image(systemName: "line.3.horizontal").font(.system(size: 13, weight: .semibold))
                        }
                        .accessibilityLabel("Feeds and settings")
                    }
                }
        }
        .task {
            if store.posts.isEmpty && !store.isLoading {
                await store.refreshFeed()
            }
        }
        .task(id: activePostID) {
            guard let postID = activePostID, !store.isRead(postID) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            store.markAsRead(postID: postID)
        }
        .onChange(of: store.activeAccountID) { _, _ in visiblePostIDs.removeAll() }
        .onChange(of: store.activeChannel.id) { _, _ in visiblePostIDs.removeAll() }
        .onDisappear { menuTransitionTask?.cancel() }
        .sheet(isPresented: $showingMenu) {
            WatchMenuSheet(
                onOpenCompose: { presentAfterMenu { showingCompose = true } },
                onOpenAccounts: { presentAfterMenu { showingAccounts = true } },
                onOpenSearch: { presentAfterMenu { showingSearch = true } },
                onOpenAddFeed: { presentAfterMenu { showingAddFeed = true } },
                onOpenCollections: { tab in
                    collectionsInitialTab = tab
                    presentAfterMenu { showingCollections = true }
                }
            )
        }
        .sheet(isPresented: $showingAccounts) { WatchAccountSheet() }
        .sheet(isPresented: $showingSearch) { WatchSearchSheet() }
        .sheet(isPresented: $showingCollections) { WatchCollectionsView(initialTab: collectionsInitialTab) }
        .sheet(isPresented: $showingCompose) { QuickComposeWatchSheet() }
        .sheet(isPresented: $showingAddFeed) { PinFeedWatchSheet() }
        .sheet(item: Binding(postID: $selectedPostID)) { PostDetailWatchView(postID: $0.id) }
        .sheet(item: $zoomGallery) { ZoomablePhotoSheet(urls: $0.urls, initialIndex: $0.initialIndex, caption: $0.caption) }
    }

    private func presentAfterMenu(_ action: @escaping () -> Void) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        showingMenu = false
        menuTransitionTask?.cancel()
        menuTransitionTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    // MARK: - Inline Feedback Banner (Never Overlaps System Clock)

    @ViewBuilder
    private var statusBannerSection: some View {
        if let err = webLauncher.lastError {
            bannerRow(symbol: "exclamationmark.triangle.fill", tint: WatchPalette.nsfwRed, text: err, bg: Color(red: 0.34, green: 0.08, blue: 0.08), showClose: true) {
                webLauncher.clearError()
            }
        } else if let toast = store.toastMessage {
            bannerRow(
                symbol: store.toastIsError ? "exclamationmark.triangle.fill" : "info.circle.fill",
                tint: store.toastIsError ? WatchPalette.nsfwRed : accent,
                text: toast,
                bg: store.toastIsError ? Color(red: 0.34, green: 0.08, blue: 0.08) : WatchPalette.surface,
                showClose: false
            ) { store.dismissToast() }
        }
    }

    private func bannerRow(symbol: String, tint: Color, text: String, bg: Color, showClose: Bool, action: @escaping () -> Void) -> some View {
        Section {
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
                    Text(text).font(.caption2).foregroundStyle(Color.white).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 2)
                    if showClose { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.secondary) }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bg))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Native Watch Feed

    private var nativeFeedList: some View {
        let items = store.visiblePosts
        let currentActiveID = activePostID
        return List {
            Section {
                HStack(spacing: 5) {
                    headerActionButton(symbol: "magnifyingglass", title: "Search", fg: accentForeground, bg: accent, loading: false) {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        showingSearch = true
                    }
                    headerActionButton(symbol: "arrow.clockwise", title: "Refresh", fg: Color.white, bg: WatchPalette.surface, loading: store.isLoading) {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        Task { await store.refreshFeed() }
                    }
                    .disabled(store.isLoading)
                }
                .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                .listRowBackground(Color.clear)
            }

            statusBannerSection

            if items.isEmpty {
                nativeEmptySection
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, post in
                    PostCardView(
                        post: post,
                        isActive: post.id == currentActiveID,
                        isRead: store.isRead(post.id),
                        isQueued: store.isQueued(post.id),
                        settings: store.settings,
                        onLike: { store.toggleLike(postID: post.id) },
                        onDownvote: { store.toggleDownvote(postID: post.id) },
                        onRepost: { store.toggleRepost(postID: post.id) },
                        onBookmark: { store.toggleBookmark(postID: post.id) },
                        onQueue: { store.toggleQueue(postID: post.id) },
                        onOpenDetail: { selectedPostID = post.id },
                        onOpenPhoto: { zoomGallery = PhotoGalleryItem(urls: $0, initialIndex: $1, caption: $2) }
                    )
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .onAppear {
                        visiblePostIDs.insert(post.id)
                        store.prefetchMedia(around: idx)
                        if store.hasMorePages && idx >= items.count - 2 {
                            Task { await store.loadMoreIfNeeded() }
                        }
                    }
                    .onDisappear { visiblePostIDs.remove(post.id) }
                }

                if store.hasMorePages {
                    Section {
                        if store.isLoadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
                        } else {
                            Button { Task { await store.loadMoreIfNeeded() } } label: {
                                Label("Load More Posts", systemImage: "arrow.down.circle.fill")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(accent)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    showingMenu = true
                } label: {
                    Label("Settings & Feeds", systemImage: "slider.horizontal.3").font(.footnote.weight(.medium))
                }
            }
        }
    }

    private func headerActionButton(symbol: String, title: String, fg: Color, bg: Color, loading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if loading { ProgressView().scaleEffect(0.6) }
                else { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
                Text(title).font(.system(size: 10.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(fg)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(bg))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var nativeEmptySection: some View {
        let caughtUp = store.settings.hideReadPosts && !store.posts.isEmpty
        let needsPhoneSync = store.posts.isEmpty
        return Section {
            VStack(spacing: 8) {
                if store.isLoading {
                    ProgressView()
                    Text("Syncing from iPhone...").font(.caption).foregroundStyle(Color.secondary)
                } else if needsPhoneSync {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("Sign In on iPhone")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.white)
                    Text("Open \(AppBrand.appName) on iPhone and sign in to \(AppBrand.platformName). Your real feed syncs here automatically.")
                        .font(.caption2)
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        Task { await store.refreshFeed() }
                    } label: {
                        Text("Sync from iPhone")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentForeground)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Image(systemName: caughtUp ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(caughtUp ? accent : Color.secondary)
                    Text(caughtUp ? "All Caught Up" : "No Matching Posts").font(.footnote.weight(.bold)).foregroundStyle(Color.white)
                    if caughtUp {
                        Text("\(store.postsReadToday) read today").font(.caption2).foregroundStyle(Color.secondary)
                    }
                    Button {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        if !caughtUp {
                            store.settings.mediaOnly = false
                            store.settings.hideReposts = false
                            store.settings.mutedKeywords = []
                        }
                        store.settings.hideReadPosts = false
                        store.persistAndSync(immediate: true)
                    } label: {
                        Text(caughtUp ? "Show Read Posts" : "Reset Filters")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentForeground)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .listRowBackground(Color.clear)
        }
    }
}

// MARK: - Settings, Feeds & Accent Sheet

private struct WatchMenuSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    let onOpenCompose, onOpenAccounts, onOpenSearch, onOpenAddFeed: () -> Void
    let onOpenCollections: (WatchCollectionTab) -> Void

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 6) {
                        menuTile("magnifyingglass", title: "Search", fill: accent, fg: accentForeground, action: onOpenSearch)
                        menuTile("square.and.pencil", title: "Compose", fill: WatchPalette.surface, fg: Color.white, action: onOpenCompose)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    .listRowBackground(Color.clear)

                    HStack(spacing: 6) {
                        countTile("bookmark.fill", title: "Saved", count: store.savedPosts.count) { onOpenCollections(.saved) }
                        countTile("clock.fill", title: "Queue", count: store.queuedPosts.count) { onOpenCollections(.queue) }
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section("Pinned Feeds") {
                    ForEach(store.channels) { ch in
                        Button {
                            store.activeChannel = ch
                            dismiss()
                            Task { await store.refreshFeed(channel: ch) }
                        } label: {
                            HStack {
                                Label(ch.title, systemImage: ch.symbolName).font(.footnote.weight(.medium)).lineLimit(1)
                                Spacer()
                                if ch.id == store.activeChannel.id {
                                    Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(accent)
                                }
                            }
                        }
                    }
                    Button(action: onOpenAddFeed) {
                        Label("Pin Feed", systemImage: "plus.circle.fill").font(.footnote.weight(.medium)).foregroundStyle(accent)
                    }
                }

                Section("Accent · \(store.settings.accentPreset.label)") {
                    WatchSwatchGrid(
                        items: Array(AppAccentPreset.allCases),
                        color: { $0.color },
                        isSelected: { store.settings.accentPreset == $0 },
                        label: { "\($0.label) accent" },
                        onSelect: { preset in
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            store.settings.accentPreset = preset
                        }
                    )
                }

                Section("Feed & Playback") {
                    Toggle("Haptics", isOn: $store.settings.hapticsEnabled).font(.footnote)
                    Picker("Text Size", selection: $store.settings.textSize) {
                        ForEach(FeedTextSize.allCases) { Text($0.label).tag($0) }
                    }.font(.footnote)
                    if !AppBrand.isMicroblog {
                        Picker("Sort By", selection: $store.settings.sortOrder) {
                            ForEach(FeedSortOrder.allCases) { Text($0.label).tag($0) }
                        }
                        .font(.footnote)
                        .onChange(of: store.settings.sortOrder) { _, _ in
                            Task { await store.refreshFeed() }
                        }
                    }
                    Picker("Media Quality", selection: $store.settings.mediaQuality) {
                        ForEach(MediaQualityMode.allCases) { Text($0.label).tag($0) }
                    }.font(.footnote)
                    Toggle("Auto-Play Video", isOn: $store.settings.autoPlayVideos).font(.footnote)
                    Toggle("Muted Start", isOn: $store.settings.mutedByDefault).font(.footnote)
                    Toggle("Hide Read", isOn: $store.settings.hideReadPosts).font(.footnote)
                    Toggle("Blur NSFW/Spoiler", isOn: $store.settings.blurSensitiveMedia).font(.footnote)
                    Toggle("Media Only", isOn: $store.settings.mediaOnly).font(.footnote)
                    if AppBrand.isMicroblog {
                        Toggle("Hide Reposts", isOn: $store.settings.hideReposts).font(.footnote)
                    }
                }

                Section("Account & Tools") {
                    Button(action: onOpenAccounts) {
                        HStack(spacing: 7) {
                            if let active = store.activeAccount {
                                WatchAvatar(text: active.badgeInitial, colorHex: active.colorHex, size: 18)
                                Text(active.label).font(.footnote.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text(active.isSignedInAccount ? "Synced" : "Switch").font(.caption2).foregroundStyle(active.isSignedInAccount ? Color.green : Color.secondary)
                            } else {
                                Image(systemName: "person.crop.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                                Text("Account Status").font(.footnote.weight(.medium)).lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                    Button(action: onOpenSearch) {
                        Label("Watch Search", systemImage: "magnifyingglass").font(.footnote)
                    }
                    Button {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        dismiss()
                        Task { await store.refreshFeed() }
                    } label: {
                        Label("Refresh Feed", systemImage: "arrow.clockwise").font(.caption)
                    }
                    Button {
                        store.markAllRead()
                        WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                    } label: {
                        Label(store.unreadCount > 0 ? "Mark All Read (\(store.unreadCount))" : "Mark All Read", systemImage: "checkmark.circle").font(.caption)
                    }
                    if !store.readPostIDs.isEmpty {
                        Button {
                            store.clearReadHistory()
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        } label: {
                            Label("Clear Read History", systemImage: "arrow.counterclockwise").font(.caption).foregroundStyle(Color.secondary)
                        }
                    }
                    Button {
                        store.clearMediaAndFeedCache()
                        WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                    } label: {
                        Label("Clear Cache (\(WatchImageCache.shared.formattedDiskUsage()))", systemImage: "trash").font(.caption).foregroundStyle(Color.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .onChange(of: store.settings) { _, _ in store.persistAndSync(immediate: false) }
        }
    }

    private func menuTile(_ symbol: String, title: String, fill: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 10.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func countTile(_ symbol: String, title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(accent)
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 1)
                Text("\(count)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(WatchPalette.surfaceSoft))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pin Feed Sheet

private struct PinFeedWatchSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    private var parsedChannel: FeedChannel? { AppBrand.parseChannelInput(input) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(AppBrand.inputPlaceholder, text: $input)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: { Text(AppBrand.inputHint) }

                WatchPrimaryListButton(
                    title: "Pin & Load",
                    enabled: parsedChannel != nil,
                    accent: store.settings.resolvedAccent,
                    accentForeground: store.settings.resolvedAccentForeground
                ) {
                    guard let channel = parsedChannel else { return }
                    store.addChannel(channel)
                    store.activeChannel = channel
                    WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled)
                    dismiss()
                    Task { await store.refreshFeed(channel: channel) }
                }
            }
            .navigationTitle("Pin Feed")
        }
    }
}

// MARK: - Quick Compose Sheet

private struct QuickComposeWatchSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ""
    @State private var destination = ""
    @State private var isPosting = false

    private var remaining: Int { 300 - draft.count }
    private var canSubmit: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && remaining >= 0 && !isPosting }

    var body: some View {
        NavigationStack {
            Form {
                if !AppBrand.isMicroblog {
                    Section {
                        TextField("r/subreddit (e.g. r/technology)", text: $destination)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                Section {
                    TextField("Dictate or type...", text: $draft)
                } footer: {
                    HStack {
                        Text(store.activeAccount.map { "As \($0.label)" } ?? "Sends draft to iPhone").lineLimit(1).minimumScaleFactor(0.85)
                        Spacer()
                        Text("\(remaining)").monospacedDigit().foregroundStyle(remaining < 0 ? Color.red : Color.secondary)
                    }
                }
                WatchPrimaryListButton(
                    title: isPosting ? "Saving..." : "Send Draft to iPhone",
                    enabled: canSubmit,
                    accent: store.settings.resolvedAccent,
                    accentForeground: store.settings.resolvedAccentForeground
                ) {
                    Task {
                        isPosting = true
                        let ok = await store.submitNewPost(text: draft, destination: destination)
                        isPosting = false
                        WatchHaptic.play(ok ? .success : .failure, enabled: store.settings.hapticsEnabled)
                        if ok { dismiss() }
                    }
                }
            }
            .navigationTitle("New Post")
        }
    }
}
