import SwiftUI
import WatchKit

struct WatchRootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    @State private var activeIndex = 0
    @State private var visibleCompactIDs: [String] = []
    @State private var showingMenu = false
    @State private var showingAccounts = false
    @State private var showingSearch = false
    @State private var showingCollections = false
    @State private var collectionsInitialTab: WatchCollectionTab = .saved
    @State private var showingCompose = false
    @State private var selectedPostID: String?
    @State private var zoomGallery: PhotoGalleryItem?
    @State private var didAutoLaunchWeb = false

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }
    private var showProgressBar: Bool { store.settings.viewStyle == .bigCard && !store.visiblePosts.isEmpty }

    private var activePostID: String? {
        let items = store.visiblePosts
        guard !items.isEmpty else { return nil }
        if store.settings.viewStyle == .bigCard { return items.indices.contains(activeIndex) ? items[activeIndex].id : nil }
        return visibleCompactIDs.first ?? items.first?.id
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            feedContent.padding(.top, showProgressBar ? 34 : 30)

            VStack(spacing: 3) {
                topChromeBar
                if showProgressBar { WatchProgressBar(current: activeIndex + 1, total: store.visiblePosts.count, accent: accent) }
                if let toast = store.toastMessage {
                    toastPill(toast, isError: store.toastIsError).transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toastMessage)
        .task {
            if store.settings.hasLiveNativeSource {
                await store.refreshFeed()
            } else if store.settings.launchMode == .liveWeb, !didAutoLaunchWeb {
                didAutoLaunchWeb = true
                if let url = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    webLauncher.open(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                }
            }
        }
        .task(id: activePostID) {
            guard let postID = activePostID, !store.isRead(postID) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            store.markAsRead(postID: postID)
        }
        .onChange(of: store.visiblePosts.count) { _, newCount in
            if newCount == 0 { activeIndex = 0 }
            else if activeIndex >= newCount && !(store.hasMorePages && activeIndex == newCount) { activeIndex = max(0, newCount - 1) }
        }
        .onChange(of: store.activeAccountID) { _, _ in activeIndex = 0; visibleCompactIDs = [] }
        .onChange(of: store.activeChannel.id) { _, _ in activeIndex = 0; visibleCompactIDs = [] }
        .onChange(of: activeIndex) { _, idx in
            store.prefetchMedia(around: idx)
            if store.hasMorePages && idx >= max(0, store.visiblePosts.count - 2) { Task { await store.loadMoreIfNeeded() } }
        }
        .sheet(isPresented: $showingMenu) {
            WatchMenuSheet(
                canJumpToTop: activeIndex > 0,
                onOpenCompose: { presentAfterMenu { showingCompose = true } },
                onOpenAccounts: { presentAfterMenu { showingAccounts = true } },
                onOpenSearch: { presentAfterMenu { showingSearch = true } },
                onOpenCollections: { tab in collectionsInitialTab = tab; presentAfterMenu { showingCollections = true } },
                onJumpToTop: { presentAfterMenu { withAnimation(.easeOut(duration: 0.2)) { activeIndex = 0 } } }
            )
        }
        .sheet(isPresented: $showingAccounts) { WatchAccountSheet() }
        .sheet(isPresented: $showingSearch) { WatchSearchSheet() }
        .sheet(isPresented: $showingCollections) { WatchCollectionsView(initialTab: collectionsInitialTab) }
        .sheet(isPresented: $showingCompose) { QuickComposeWatchSheet() }
        .sheet(item: Binding(postID: $selectedPostID)) { PostDetailWatchView(postID: $0.id) }
        .sheet(item: $zoomGallery) { ZoomablePhotoSheet(urls: $0.urls, initialIndex: $0.initialIndex, caption: $0.caption) }
    }

    private func presentAfterMenu(_ action: @escaping () -> Void) {
        showingMenu = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: action)
    }

    // MARK: - Top Chrome

    private var topChromeBar: some View {
        HStack(spacing: 5) {
            Button { WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); showingMenu = true } label: {
                HStack(spacing: 4) {
                    if store.isLoading { ProgressView().scaleEffect(0.52).frame(width: 11.5, height: 11.5) }
                    else { BrandMarkView(size: 11.5) }
                    Text(store.activeChannel.title).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8).frame(minHeight: 23)
                .background(Capsule().fill(WatchPalette.surface).overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)))
            }
            .buttonStyle(.plain).accessibilityLabel("Feeds, compose, and settings")

            Spacer(minLength: 3)

            Button { WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); showingAccounts = true } label: {
                WatchAvatar(text: store.activeAccount.badgeInitial, colorHex: store.activeAccount.colorHex, size: 23, bordered: true)
            }
            .buttonStyle(.plain).accessibilityLabel("Switch account, current \(store.activeAccount.label)")

            Button { WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); showingSearch = true } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92)).frame(width: 23, height: 23)
                    .background(Circle().fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain).accessibilityLabel("Watch-only search")
        }
        .padding(.horizontal, 7).padding(.top, 2)
    }

    private func toastPill(_ text: String, isError: Bool) -> some View {
        Button { store.dismissToast() } label: {
            HStack(spacing: 5) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .font(.system(size: 9.5, weight: .bold)).foregroundStyle(isError ? WatchPalette.nsfwRed : accent)
                Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white)
                    .lineLimit(2).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 9).padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(isError ? Color(red: 0.35, green: 0.08, blue: 0.08).opacity(0.95) : Color(white: 0.14).opacity(0.95))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            )
        }
        .buttonStyle(.plain).padding(.horizontal, 8)
    }

    // MARK: - Feed Content

    @ViewBuilder
    private var feedContent: some View {
        let items = store.visiblePosts
        if items.isEmpty {
            emptyState
        } else if store.settings.viewStyle == .bigCard {
            TabView(selection: $activeIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, post in
                    postCard(post, isActive: idx == activeIndex).tag(idx)
                }
                if store.hasMorePages { loadMoreButton(fullPage: true).tag(items.count) }
            }
            .tabViewStyle(.verticalPage)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    let activeCompactID = visibleCompactIDs.first ?? items.first?.id
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, post in
                        postCard(post, isActive: post.id == activeCompactID)
                            .onAppear {
                                if !visibleCompactIDs.contains(post.id) { visibleCompactIDs.append(post.id) }
                                store.prefetchMedia(around: idx)
                                if store.hasMorePages && idx >= items.count - 2 { Task { await store.loadMoreIfNeeded() } }
                            }
                            .onDisappear { visibleCompactIDs.removeAll { $0 == post.id } }
                    }
                    if store.hasMorePages { loadMoreButton(fullPage: false).padding(.vertical, 6) }
                }
                .padding(.horizontal, 4).padding(.bottom, 12)
            }
        }
    }

    private func postCard(_ post: SocialPost, isActive: Bool) -> some View {
        PostCardView(
            post: post, isActive: isActive, isRead: store.isRead(post.id), isQueued: store.isQueued(post.id),
            settings: store.settings, onLike: { store.toggleLike(postID: post.id) },
            onDownvote: { store.toggleDownvote(postID: post.id) }, onRepost: { store.toggleRepost(postID: post.id) },
            onBookmark: { store.toggleBookmark(postID: post.id) }, onQueue: { store.toggleQueue(postID: post.id) },
            onOpenDetail: { selectedPostID = post.id },
            onOpenPhoto: { zoomGallery = PhotoGalleryItem(urls: $0, initialIndex: $1, caption: $2) }
        )
    }

    @ViewBuilder
    private func loadMoreButton(fullPage: Bool) -> some View {
        VStack(spacing: 8) {
            if store.isLoadingMore {
                ProgressView()
                if fullPage { Text("Loading more...").font(.caption2).foregroundStyle(.secondary) }
            } else {
                Button { Task { await store.loadMoreIfNeeded() } } label: {
                    Label(fullPage ? "Load More Posts" : "Load More", systemImage: "arrow.down.circle.fill")
                        .font((fullPage ? Font.footnote : Font.caption).weight(.semibold))
                }
                .tint(accent)
            }
        }
    }

    private var emptyState: some View {
        let caughtUp = store.settings.hideReadPosts && !store.posts.isEmpty
        return VStack(spacing: 8) {
            Image(systemName: caughtUp ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.system(size: caughtUp ? 28 : 24, weight: .semibold)).foregroundStyle(caughtUp ? accent : .secondary)
            Text(caughtUp ? "All Caught Up" : "No matching posts").font(.footnote.weight(.bold)).foregroundStyle(.white)
            if caughtUp { Text("\(store.postsReadToday) read today").font(.system(size: 10.5)).foregroundStyle(.secondary) }

            VStack(spacing: 6) {
                Button {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    if !caughtUp { store.settings.mediaOnly = false; store.settings.hideReposts = false; store.settings.mutedKeywords = [] }
                    store.settings.hideReadPosts = false
                    store.persistAndSync(immediate: true)
                } label: {
                    Text(caughtUp ? "Show Read Posts" : "Reset Filters").font(.caption.weight(.semibold))
                        .foregroundStyle(accentForeground).frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(Capsule().fill(accent))
                }
                .buttonStyle(.plain)

                if caughtUp {
                    Button { WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); Task { await store.refreshFeed() } } label: {
                        Label("Refresh", systemImage: "arrow.clockwise").font(.caption.weight(.medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 5).background(Capsule().fill(Color(white: 0.15)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Calm, Scannable Watch Menu

private struct WatchMenuSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    let canJumpToTop: Bool
    let onOpenCompose, onOpenAccounts, onOpenSearch, onJumpToTop: () -> Void
    let onOpenCollections: (WatchCollectionTab) -> Void
    @State private var newChannelText = ""

    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            heroTile("safari", title: "Live Web", fill: accent, fg: accentForeground) {
                                if let url = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                                    dismiss()
                                    webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                                }
                            }
                            heroTile("square.and.pencil", title: "Compose", fill: WatchPalette.surface, fg: .white) {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); onOpenCompose()
                            }
                        }
                        HStack(spacing: 6) {
                            deckPill("bookmark.fill", title: "Saved", count: store.savedPosts.count) {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); onOpenCollections(.saved)
                            }
                            deckPill("clock.fill", title: "Queue", count: store.queuedPosts.count) {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); onOpenCollections(.queue)
                            }
                        }
                        HStack(spacing: 6) {
                            Text("\(store.postsReadToday) read today").font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary).monospacedDigit()
                            Spacer(minLength: 2)
                            if canJumpToTop {
                                miniIcon("arrow.up.to.line", label: "Jump to top") {
                                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); onJumpToTop()
                                }
                            }
                            miniIcon("arrow.clockwise", label: "Refresh feed") {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled); dismiss()
                                Task { await store.refreshFeed() }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2))
                    .listRowBackground(Color.clear)
                }

                Section("Feeds") {
                    ForEach(store.channels) { ch in
                        Button { dismiss(); Task { await store.refreshFeed(channel: ch) } } label: {
                            HStack {
                                Label(ch.title, systemImage: ch.symbolName).font(.footnote.weight(.medium))
                                Spacer()
                                if ch.id == store.activeChannel.id {
                                    Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(accent)
                                }
                            }
                        }
                    }
                    HStack {
                        TextField(AppBrand.inputPlaceholder, text: $newChannelText)
                            .font(.caption).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button {
                            if let parsed = AppBrand.parseChannelInput(newChannelText) {
                                store.addChannel(parsed); newChannelText = ""; dismiss()
                                Task { await store.refreshFeed(channel: parsed) }
                            }
                        } label: { Image(systemName: "plus.circle.fill").foregroundStyle(accent) }
                        .buttonStyle(.plain)
                        .disabled(newChannelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Add feed")
                    }
                }

                Section("Accent · \(store.settings.accentPreset.label)") {
                    HStack(spacing: 0) {
                        ForEach(AppAccentPreset.allCases) { preset in
                            let selected = store.settings.accentPreset == preset
                            Button {
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                                store.settings.accentPreset = preset
                            } label: {
                                ZStack {
                                    Circle().fill(preset.color).frame(width: 17, height: 17)
                                    if selected { Circle().strokeBorder(.white, lineWidth: 1.5).frame(width: 22, height: 22) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 26)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(preset.label) accent")
                            .accessibilityAddTraits(selected ? .isSelected : .isButton)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2))
                    .listRowBackground(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.surfaceSoft))
                }

                Section("Display & Playback") {
                    Picker("Layout", selection: $store.settings.viewStyle) { ForEach(FeedViewStyle.allCases) { Text($0.label).tag($0) } }.font(.footnote)
                    Picker("Text Size", selection: $store.settings.textSize) { ForEach(FeedTextSize.allCases) { Text($0.label).tag($0) } }.font(.footnote)
                    if AppBrand.platformName == "Reddit" {
                        Picker("Sort By", selection: $store.settings.sortOrder) { ForEach(FeedSortOrder.allCases) { Text($0.label).tag($0) } }
                            .font(.footnote)
                            .onChange(of: store.settings.sortOrder) { _, _ in if store.settings.hasLiveNativeSource { Task { await store.refreshFeed() } } }
                    }
                    Toggle("Auto-Play Video", isOn: $store.settings.autoPlayVideos).font(.footnote)
                    Toggle("Muted Start", isOn: $store.settings.mutedByDefault).font(.footnote)
                    Toggle("Hide Read", isOn: $store.settings.hideReadPosts).font(.footnote)
                    Toggle("Blur NSFW/Spoiler", isOn: $store.settings.blurSensitiveMedia).font(.footnote)
                    Toggle("Media Only", isOn: $store.settings.mediaOnly).font(.footnote)
                    if AppBrand.platformName == "X" { Toggle("Hide Reposts", isOn: $store.settings.hideReposts).font(.footnote) }
                    Toggle("Haptics", isOn: $store.settings.hapticsEnabled).font(.footnote)
                }

                Section("More") {
                    Button(action: onOpenAccounts) {
                        HStack(spacing: 7) {
                            WatchAvatar(text: store.activeAccount.badgeInitial, colorHex: store.activeAccount.colorHex, size: 18)
                            Text(store.activeAccount.label).font(.footnote.weight(.medium))
                            Spacer()
                            Text("Switch").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Button(action: onOpenSearch) { Label("Watch Search", systemImage: "magnifyingglass").font(.footnote) }
                    Picker("Launch Mode", selection: $store.settings.launchMode) { ForEach(WatchLaunchMode.allCases) { Text($0.label).tag($0) } }.font(.footnote)
                    Picker("Media Quality", selection: $store.settings.mediaQuality) { ForEach(MediaQualityMode.allCases) { Text($0.label).tag($0) } }.font(.footnote)
                    Button { store.markAllRead(); WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled) } label: {
                        Label(store.unreadCount > 0 ? "Mark All Read (\(store.unreadCount))" : "Mark All Read", systemImage: "checkmark.circle").font(.caption)
                    }
                    Button { store.clearReadHistory(); WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled) } label: {
                        Label("Clear Read History", systemImage: "arrow.counterclockwise").font(.caption).foregroundStyle(.secondary)
                    }
                    Button { store.clearMediaAndFeedCache(); WatchHaptic.play(.success, enabled: store.settings.hapticsEnabled) } label: {
                        Label("Clear Cache (\(WatchImageCache.shared.formattedDiskUsage()))", systemImage: "trash").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
            .onChange(of: store.settings) { _, _ in store.persistAndSync(immediate: false) }
        }
    }

    private func heroTile(_ symbol: String, title: String, fill: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(fg).frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
    }

    private func deckPill(_ symbol: String, title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(accent)
                Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 1)
                Text("\(count)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(WatchPalette.surfaceSoft))
        }
        .buttonStyle(.plain)
    }

    private func miniIcon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                .frame(width: 22, height: 22).background(Circle().fill(WatchPalette.surface))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}

// MARK: - Quick Compose Sheet

private struct QuickComposeWatchSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ""
    @State private var destination = ""
    @State private var isPosting = false

    private var remaining: Int { (AppBrand.platformName == "X" ? 280 : 300) - draft.count }
    private var canSubmit: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && remaining >= 0 && !isPosting }

    var body: some View {
        NavigationStack {
            Form {
                if AppBrand.platformName == "Reddit" {
                    Section {
                        TextField("r/subreddit (optional)", text: $destination)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Section {
                    TextField("Dictate or type...", text: $draft)
                } footer: {
                    HStack {
                        Text("As \(store.activeAccount.label)")
                        Spacer()
                        Text("\(remaining)").monospacedDigit().foregroundStyle(remaining < 0 ? .red : .secondary)
                    }
                }
                Button(isPosting ? "Posting..." : "Post Now") {
                    Task {
                        isPosting = true
                        if store.settings.hasLiveNativeSource {
                            let ok = await store.submitNewPost(text: draft, destination: destination)
                            isPosting = false
                            WatchHaptic.play(ok ? .success : .failure, enabled: store.settings.hapticsEnabled)
                            if ok { dismiss() }
                        } else if let url = AppBrand.composeWebURL(text: draft, destination: destination) {
                            isPosting = false; dismiss()
                            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                        }
                    }
                }
                .foregroundStyle(canSubmit ? store.settings.resolvedAccent : .secondary)
                .tint(store.settings.resolvedAccent).disabled(!canSubmit)
            }
            .navigationTitle("New Post")
        }
    }
}
