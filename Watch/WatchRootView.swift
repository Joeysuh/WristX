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
    @State private var showingCompose = false
    @State private var selectedPostID: String?
    @State private var zoomPhoto: PhotoURLItem?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            feedContent
                .padding(.top, 31)

            VStack(spacing: 4) {
                topChromeBar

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
            }
        }
        .onChange(of: store.visiblePosts.count) { _, newCount in
            if activeIndex >= newCount {
                activeIndex = max(0, newCount - 1)
            }
        }
        .onChange(of: store.activeAccountID) { _, _ in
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
                onOpenAccounts: {
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { showingAccounts = true }
                },
                onOpenSearch: {
                    showingMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { showingSearch = true }
                }
            )
        }
        .sheet(isPresented: $showingAccounts) {
            WatchAccountSheet()
        }
        .sheet(isPresented: $showingSearch) {
            WatchSearchSheet()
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
        .sheet(item: $zoomPhoto) { photo in
            ZoomablePhotoSheet(url: photo.url, caption: photo.caption)
        }
    }

    private func toastPill(_ text: String, isError: Bool) -> some View {
        Button {
            store.dismissToast()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isError ? Color(red: 1.0, green: 0.45, blue: 0.45) : AppBrand.accentColor)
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
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(AppBrand.accentColor))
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
            VStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("No matching posts")
                    .font(.footnote.weight(.semibold))
                Button("Reset Filters") {
                    store.settings.mediaOnly = false
                    store.settings.hideReposts = false
                    store.settings.mutedKeywords = []
                    store.persistAndSync(immediate: true)
                }
                .font(.caption)
                .tint(AppBrand.accentColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.settings.viewStyle == .bigCard {
            TabView(selection: $activeIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, post in
                    PostCardView(
                        post: post,
                        isActive: index == activeIndex,
                        settings: store.settings,
                        onLike: { store.toggleLike(postID: post.id) },
                        onDownvote: { store.toggleDownvote(postID: post.id) },
                        onRepost: { store.toggleRepost(postID: post.id) },
                        onBookmark: { store.toggleBookmark(postID: post.id) },
                        onOpenDetail: { selectedPostID = post.id },
                        onOpenPhoto: { url, caption in zoomPhoto = PhotoURLItem(url: url, caption: caption) }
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
                            .tint(AppBrand.accentColor)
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
                            settings: store.settings,
                            onLike: { store.toggleLike(postID: post.id) },
                            onDownvote: { store.toggleDownvote(postID: post.id) },
                            onRepost: { store.toggleRepost(postID: post.id) },
                            onBookmark: { store.toggleBookmark(postID: post.id) },
                            onOpenDetail: { selectedPostID = post.id },
                            onOpenPhoto: { url, caption in zoomPhoto = PhotoURLItem(url: url, caption: caption) }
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
                        .tint(AppBrand.accentColor)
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

    let onOpenAccounts: () -> Void
    let onOpenSearch: () -> Void

    @State private var newChannelText = ""
    @State private var selectedSavedPostID: String?

    var body: some View {
        NavigationStack {
            List {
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
                            .foregroundStyle(AppBrand.accentColor)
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
                                        .foregroundStyle(AppBrand.accentColor)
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
                                .foregroundStyle(AppBrand.accentColor)
                        }
                        .buttonStyle(.plain)
                        .disabled(newChannelText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Add feed")
                    }
                }

                Section("Quality of Life") {
                    Picker("Layout", selection: $store.settings.viewStyle) {
                        ForEach(FeedViewStyle.allCases) { style in
                            Text(style.label).tag(style)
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
                    if AppBrand.platformName == "X" {
                        Toggle("Hide Reposts", isOn: $store.settings.hideReposts)
                            .font(.footnote)
                    }
                    Toggle("Haptic Clicks", isOn: $store.settings.hapticsEnabled)
                        .font(.footnote)
                }

                if !store.savedPosts.isEmpty {
                    Section("Saved Offline (\(store.savedPosts.count))") {
                        ForEach(store.savedPosts) { post in
                            Button {
                                selectedSavedPostID = post.id
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(post.title ?? post.body)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(2)
                                    Text(post.author)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.removeSavedPost(at: offsets)
                        }
                    }
                }

                Section("Storage") {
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
            .sheet(item: Binding(
                get: { selectedSavedPostID.map { PostSelection(id: $0) } },
                set: { selectedSavedPostID = $0?.id }
            )) { sel in
                PostDetailWatchView(postID: sel.id)
            }
        }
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
                .tint(AppBrand.accentColor)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || remaining < 0 || isPosting)
            }
            .navigationTitle("New Post")
        }
    }
}
