import SwiftUI
import WatchKit

struct WatchRootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    @State private var activeIndex: Int = 0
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

    private var showReadingProgressBar: Bool {
        store.settings.viewStyle == .bigCard && !store.visiblePosts.isEmpty
    }

    private var activePostID: String? {
        let items = store.visiblePosts
        guard !items.isEmpty else { return nil }
        if store.settings.viewStyle == .bigCard {
            guard items.indices.contains(activeIndex) else { return nil }
            return items[activeIndex].id
        } else {
            return visibleCompactIDs.first ?? items.first?.id
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            feedContent
                .padding(.top, showReadingProgressBar ? 35 : 31)

            VStack(spacing: 3) {
                topChromeBar

                if showReadingProgressBar {
                    readingProgressBar
                }

                if let toast = store.toastMessage {
                    toastPill(toast, isError: store.toastIsError)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toastMessage)
        .task {
            if store.settings.hasLiveNativeSource {
                await store.refreshFeed()
            } else if store.settings.launchMode == .liveWeb, !didAutoLaunchWeb {
                didAutoLaunchWeb = true
                let targetURL = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString)
                if let targetURL {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled else { return }
                    webLauncher.open(
                        url: targetURL,
                        ephemeral: store.shouldUseEphemeralWebSession,
                        hapticsEnabled: store.settings.hapticsEnabled
                    )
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
            if newCount == 0 {
                activeIndex = 0
            } else if activeIndex >= newCount && !(store.hasMorePages && activeIndex == newCount) {
                activeIndex = max(0, newCount - 1)
            }
        }
        .onChange(of: store.activeAccountID) { _, _ in
            activeIndex = 0
            visibleCompactIDs = []
        }
        .onChange(of: store.activeChannel.id) { _, _ in
            activeIndex = 0
            visibleCompactIDs = []
        }
        .onChange(of: activeIndex) { _, newIndex in
            store.prefetchMedia(around: newIndex)
            if store.hasMorePages && newIndex >= max(0, store.visiblePosts.count - 2) {
                Task { await store.loadMoreIfNeeded() }
            }
        }
        .sheet(isPresented: $showingMenu) {
            WatchMenuSheet(
                canJumpToTop: activeIndex > 0,
                onOpenAccounts: {
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { showingAccounts = true }
                },
                onOpenSearch: {
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { showingSearch = true }
                },
                onOpenCollections: { tab in
                    collectionsInitialTab = tab
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { showingCollections = true }
                },
                onJumpToTop: {
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            activeIndex = 0
                        }
                    }
                }
            )
        }
        .sheet(isPresented: $showingAccounts) {
            WatchAccountSheet()
        }
        .sheet(isPresented: $showingSearch) {
            WatchSearchSheet()
        }
        .sheet(isPresented: $showingCollections) {
            WatchCollectionsView(initialTab: collectionsInitialTab)
        }
        .sheet(isPresented: $showingCompose) {
            QuickComposeWatchSheet()
        }
        .sheet(item: Binding(
            get: { selectedPostID.map { PostSelection(id: $0) } },
            set: { selectedPostID = $0?.id }
        )) { selection in
            PostDetailWatchView(postID: selection.id)
        }
        .sheet(item: $zoomGallery) { gallery in
            ZoomablePhotoSheet(
                urls: gallery.urls,
                initialIndex: gallery.initialIndex,
                caption: gallery.caption
            )
        }
    }

    private var readingProgressBar: some View {
        let total = max(1, store.visiblePosts.count)
        let current = min(max(1, activeIndex + 1), total)
        let fraction = CGFloat(current) / CGFloat(total)

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(store.settings.resolvedAccent)
                    .frame(width: max(2, geo.size.width * fraction))
                    .animation(.easeOut(duration: 0.22), value: activeIndex)
            }
        }
        .frame(height: 2)
        .padding(.horizontal, 10)
        .accessibilityHidden(true)
    }

    private func toastPill(_ text: String, isError: Bool) -> some View {
        Button {
            store.dismissToast()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isError ? Color(red: 1.0, green: 0.45, blue: 0.45) : store.settings.resolvedAccent)
                Text(text)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isError ? Color(red: 0.35, green: 0.08, blue: 0.08).opacity(0.95) : Color(white: 0.14).opacity(0.95))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private var topChromeBar: some View {
        HStack(spacing: 4) {
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingMenu = true
            } label: {
                HStack(spacing: 4) {
                    if store.isLoading {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 12, height: 12)
                    } else {
                        BrandMarkView(size: 11.5)
                    }
                    Text(store.activeChannel.title)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color(white: 0.14))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Feeds and settings")

            Spacer(minLength: 2)

            // 1-tap Account Switcher badge
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingAccounts = true
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(hex: store.activeAccount.colorHex))
                        .frame(width: 22, height: 22)
                    Text(store.activeAccount.badgeInitial)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch account, current \(store.activeAccount.label)")

            // 1-tap Watch-Only Search
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color(white: 0.15)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Watch-only search")

            // 1-tap Compose
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingCompose = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(store.settings.resolvedAccentForeground)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(store.settings.resolvedAccent))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Compose new post")
        }
        .padding(.horizontal, 7)
        .padding(.top, 2)
    }

    @ViewBuilder
    private var feedContent: some View {
        let items = store.visiblePosts
        if items.isEmpty {
            if store.settings.hideReadPosts && !store.posts.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(store.settings.resolvedAccent)

                    Text("All Caught Up")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)

                    Text("\(store.postsReadToday) read today")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 6) {
                        Button {
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                            store.settings.hideReadPosts = false
                            store.persistAndSync(immediate: true)
                        } label: {
                            Text("Show Read Posts")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(store.settings.resolvedAccentForeground)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(store.settings.resolvedAccent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                            Task { await store.refreshFeed() }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color(white: 0.16)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("No matching posts")
                        .font(.footnote.weight(.semibold))
                    Button {
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                        store.settings.mediaOnly = false
                        store.settings.hideReposts = false
                        store.settings.hideReadPosts = false
                        store.settings.mutedKeywords = []
                        store.persistAndSync(immediate: true)
                    } label: {
                        Text("Reset Filters")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(store.settings.resolvedAccentForeground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(store.settings.resolvedAccent))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if store.settings.viewStyle == .bigCard {
            TabView(selection: $activeIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, post in
                    PostCardView(
                        post: post,
                        isActive: index == activeIndex,
                        isRead: store.isRead(post.id),
                        isQueued: store.isQueued(post.id),
                        settings: store.settings,
                        onLike: { store.toggleLike(postID: post.id) },
                        onDownvote: { store.toggleDownvote(postID: post.id) },
                        onRepost: { store.toggleRepost(postID: post.id) },
                        onBookmark: { store.toggleBookmark(postID: post.id) },
                        onQueue: { store.toggleQueue(postID: post.id) },
                        onOpenDetail: { selectedPostID = post.id },
                        onOpenPhoto: { urls, idx, caption in
                            zoomGallery = PhotoGalleryItem(urls: urls, initialIndex: idx, caption: caption)
                        }
                    )
                    .tag(index)
                }

                if store.hasMorePages {
                    VStack(spacing: 8) {
                        if store.isLoadingMore {
                            ProgressView()
                            Text("Loading more...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Button {
                                Task { await store.loadMoreIfNeeded() }
                            } label: {
                                Label("Load More Posts", systemImage: "arrow.down.circle.fill")
                                    .font(.footnote.weight(.semibold))
                            }
                            .tint(store.settings.resolvedAccent)
                        }
                    }
                    .tag(items.count)
                }
            }
            .tabViewStyle(.verticalPage)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, post in
                        let activeCompactID = visibleCompactIDs.first ?? items.first?.id
                        PostCardView(
                            post: post,
                            isActive: post.id == activeCompactID,
                            isRead: store.isRead(post.id),
                            isQueued: store.isQueued(post.id),
                            settings: store.settings,
                            onLike: { store.toggleLike(postID: post.id) },
                            onDownvote: { store.toggleDownvote(postID: post.id) },
                            onRepost: { store.toggleRepost(postID: post.id) },
                            onBookmark: { store.toggleBookmark(postID: post.id) },
                            onQueue: { store.toggleQueue(postID: post.id) },
                            onOpenDetail: { selectedPostID = post.id },
                            onOpenPhoto: { urls, idx, caption in
                                zoomGallery = PhotoGalleryItem(urls: urls, initialIndex: idx, caption: caption)
                            }
                        )
                        .onAppear {
                            if !visibleCompactIDs.contains(post.id) {
                                visibleCompactIDs.append(post.id)
                            }
                            store.prefetchMedia(around: index)
                            if store.hasMorePages && index >= items.count - 2 {
                                Task { await store.loadMoreIfNeeded() }
                            }
                        }
                        .onDisappear {
                            visibleCompactIDs.removeAll { $0 == post.id }
                        }
                    }

                    if store.hasMorePages {
                        Button {
                            Task { await store.loadMoreIfNeeded() }
                        } label: {
                            if store.isLoadingMore {
                                ProgressView()
                            } else {
                                Label("Load More", systemImage: "arrow.down.circle")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .tint(store.settings.resolvedAccent)
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
            }
        }
    }
}

private struct PostSelection: Identifiable {
    let id: String
}

private struct WatchMenuSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    let canJumpToTop: Bool
    let onOpenAccounts: () -> Void
    let onOpenSearch: () -> Void
    let onOpenCollections: (WatchCollectionTab) -> Void
    let onJumpToTop: () -> Void

    @State private var newChannelText = ""

    var body: some View {
        NavigationStack {
            List {
                // Compact 3-column Reading Stats Banner
                Section {
                    HStack(spacing: 4) {
                        statColumn(
                            value: "\(store.postsReadToday)",
                            label: "Today",
                            valueColor: store.settings.resolvedAccent
                        )

                        Divider()
                            .frame(height: 22)

                        statColumn(
                            value: "\(store.savedPosts.count)",
                            label: "Saved",
                            valueColor: .white
                        )

                        Divider()
                            .frame(height: 22)

                        statColumn(
                            value: "\(store.queuedPosts.count)",
                            label: "Queue",
                            valueColor: .white
                        )
                    }
                    .padding(.vertical, 3)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(white: 0.11))
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        "Reading stats: \(store.postsReadToday) read today, \(store.savedPosts.count) saved, \(store.queuedPosts.count) in queue"
                    )
                }

                Section("Quick Actions") {
                    Button {
                        onOpenAccounts()
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: store.activeAccount.colorHex))
                                    .frame(width: 20, height: 20)
                                Text(store.activeAccount.badgeInitial)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Account: \(store.activeAccount.label)")
                                    .font(.footnote.weight(.semibold))
                                Text("Switch or add profile")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button {
                        onOpenSearch()
                    } label: {
                        Label("Watch-Only Search", systemImage: "magnifyingglass")
                            .font(.footnote.weight(.medium))
                    }

                    Button {
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                        let targetTab: WatchCollectionTab = (store.savedPosts.isEmpty && !store.queuedPosts.isEmpty) ? .queue : .saved
                        onOpenCollections(targetTab)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.footnote)
                                .foregroundStyle(store.settings.resolvedAccent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Saved & Queue Deck")
                                    .font(.footnote.weight(.semibold))
                                Text("\(store.savedPosts.count) saved · \(store.queuedPosts.count) queued")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if canJumpToTop {
                        Button {
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                            onJumpToTop()
                        } label: {
                            Label("Jump to Top", systemImage: "arrow.up.to.line")
                                .font(.footnote.weight(.medium))
                        }
                    }

                    Button {
                        dismiss()
                        Task { await store.refreshFeed() }
                    } label: {
                        Label("Refresh Feed", systemImage: "arrow.clockwise")
                            .font(.footnote.weight(.medium))
                    }

                    Button {
                        let targetURL = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString)
                        if let targetURL {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                webLauncher.open(
                                    url: targetURL,
                                    ephemeral: store.shouldUseEphemeralWebSession,
                                    hapticsEnabled: store.settings.hapticsEnabled
                                )
                            }
                        }
                    } label: {
                        Label("Live \(AppBrand.platformName) Web (Free)", systemImage: "safari")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(store.settings.resolvedAccent)
                    }
                }

                Section("Feeds") {
                    ForEach(store.channels) { channel in
                        Button {
                            dismiss()
                            Task { await store.refreshFeed(channel: channel) }
                        } label: {
                            HStack {
                                Label(channel.title, systemImage: channel.symbolName)
                                    .font(.footnote.weight(.medium))
                                Spacer()
                                if channel.id == store.activeChannel.id {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(store.settings.resolvedAccent)
                                }
                            }
                        }
                    }

                    HStack {
                        TextField(AppBrand.inputPlaceholder, text: $newChannelText)
                            .font(.caption)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            if let parsed = AppBrand.parseChannelInput(newChannelText) {
                                store.addChannel(parsed)
                                newChannelText = ""
                                dismiss()
                                Task { await store.refreshFeed(channel: parsed) }
                            }
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(store.settings.resolvedAccent)
                        }
                        .buttonStyle(.plain)
                        .disabled(newChannelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Add feed")
                    }
                }

                Section("Quality of Life & Appearance") {
                    Picker("Layout", selection: $store.settings.viewStyle) {
                        ForEach(FeedViewStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .font(.footnote)

                    Picker("Accent Color", selection: $store.settings.accentPreset) {
                        ForEach(AppAccentPreset.allCases) { preset in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 10, height: 10)
                                Text(preset.label)
                            }
                            .tag(preset)
                        }
                    }
                    .font(.footnote)

                    Picker("Launch Mode", selection: $store.settings.launchMode) {
                        ForEach(WatchLaunchMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .font(.footnote)

                    if AppBrand.platformName == "Reddit" {
                        Picker("Sort By", selection: $store.settings.sortOrder) {
                            ForEach(FeedSortOrder.allCases) { order in
                                Text(order.label).tag(order)
                            }
                        }
                        .font(.footnote)
                        .onChange(of: store.settings.sortOrder) { _, _ in
                            if store.settings.hasLiveNativeSource {
                                Task { await store.refreshFeed() }
                            }
                        }
                    }

                    Picker("Text Size", selection: $store.settings.textSize) {
                        ForEach(FeedTextSize.allCases) { sz in
                            Text(sz.label).tag(sz)
                        }
                    }
                    .font(.footnote)

                    Picker("Media", selection: $store.settings.mediaQuality) {
                        ForEach(MediaQualityMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .font(.footnote)

                    Toggle("Auto-Play Videos", isOn: $store.settings.autoPlayVideos)
                        .font(.footnote)
                    Toggle("Muted by Default", isOn: $store.settings.mutedByDefault)
                        .font(.footnote)
                    Toggle("Media Only", isOn: $store.settings.mediaOnly)
                        .font(.footnote)
                    Toggle("Hide Read Posts", isOn: $store.settings.hideReadPosts)
                        .font(.footnote)
                    Toggle("Blur Spoilers/NSFW", isOn: $store.settings.blurSensitiveMedia)
                        .font(.footnote)
                    if AppBrand.platformName == "X" {
                        Toggle("Hide Reposts", isOn: $store.settings.hideReposts)
                            .font(.footnote)
                    }
                    Toggle("Haptic Clicks", isOn: $store.settings.hapticsEnabled)
                        .font(.footnote)
                }

                Section("Tools & Storage") {
                    Button {
                        store.markAllRead()
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                    } label: {
                        Label(
                            store.unreadCount > 0 ? "Mark All Read (\(store.unreadCount))" : "Mark All Read",
                            systemImage: "checkmark.circle"
                        )
                        .font(.caption)
                    }

                    Button {
                        store.clearReadHistory()
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                    } label: {
                        Label("Clear Read History", systemImage: "arrow.counterclockwise")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        store.clearMediaAndFeedCache()
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                    } label: {
                        Label("Clear Cache (\(WatchImageCache.shared.formattedDiskUsage()))", systemImage: "trash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
            .onChange(of: store.settings) { _, _ in
                store.persistAndSync(immediate: false)
            }
        }
    }

    private func statColumn(value: String, label: String, valueColor: Color) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 13.5, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct QuickComposeWatchSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ""
    @State private var destination = ""
    @State private var isPosting = false

    private var maxLength: Int { AppBrand.platformName == "X" ? 280 : 300 }
    private var remaining: Int { maxLength - draft.count }
    private var canSubmit: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && remaining >= 0 && !isPosting
    }

    var body: some View {
        NavigationStack {
            Form {
                if AppBrand.platformName == "Reddit" {
                    Section {
                        TextField("r/subreddit (optional)", text: $destination)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    TextField("Dictate or type...", text: $draft)
                } footer: {
                    HStack {
                        Text("As \(store.activeAccount.label)")
                        Spacer()
                        Text("\(remaining)")
                            .monospacedDigit()
                            .foregroundStyle(remaining < 0 ? .red : .secondary)
                    }
                }

                Button(isPosting ? "Posting..." : "Post Now") {
                    Task {
                        isPosting = true
                        if store.settings.hasLiveNativeSource {
                            let ok = await store.submitNewPost(text: draft, destination: destination)
                            isPosting = false
                            if ok {
                                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                                dismiss()
                            } else if store.settings.hapticsEnabled {
                                WKInterfaceDevice.current().play(.failure)
                            }
                        } else if let url = AppBrand.composeWebURL(text: draft, destination: destination) {
                            isPosting = false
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
                }
                .foregroundStyle(canSubmit ? store.settings.resolvedAccent : .secondary)
                .tint(store.settings.resolvedAccent)
                .disabled(!canSubmit)
            }
            .navigationTitle("New Post")
        }
    }
}
