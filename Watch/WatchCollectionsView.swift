import SwiftUI
import WatchKit

enum WatchCollectionTab: String, CaseIterable, Identifiable {
    case saved = "Saved", queue = "Queue"
    var id: String { rawValue }
}

struct WatchCollectionsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedTab: WatchCollectionTab
    @State private var activeIndex = 0
    @State private var selectedPostID: String?
    @State private var zoomGallery: PhotoGalleryItem?

    init(initialTab: WatchCollectionTab = .saved) { _selectedTab = State(initialValue: initialTab) }

    private var currentPosts: [SocialPost] { selectedTab == .saved ? store.savedPosts : store.queuedPosts }
    private var activePostID: String? { currentPosts.indices.contains(activeIndex) ? currentPosts[activeIndex].id : nil }
    private var deckSettings: WatchQOLSettings { var copy = store.settings; copy.viewStyle = .bigCard; return copy }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            VStack(spacing: 4) {
                switcherBar
                if currentPosts.count > 1 {
                    WatchProgressBar(current: activeIndex + 1, total: currentPosts.count, accent: store.settings.resolvedAccent)
                }
                deckContent.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { prefetchDeckMedia(around: activeIndex) }
        .onChange(of: selectedTab) { _, _ in activeIndex = 0; prefetchDeckMedia(around: 0) }
        .onChange(of: currentPosts.count) { _, n in activeIndex = n == 0 ? 0 : min(activeIndex, n - 1) }
        .onChange(of: activeIndex) { _, idx in prefetchDeckMedia(around: idx) }
        .task(id: activePostID) {
            guard let postID = activePostID, !store.isRead(postID) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            store.markAsRead(postID: postID)
        }
        .sheet(item: Binding(postID: $selectedPostID)) { PostDetailWatchView(postID: $0.id) }
        .sheet(item: $zoomGallery) { ZoomablePhotoSheet(urls: $0.urls, initialIndex: $0.initialIndex, caption: $0.caption) }
    }

    private var switcherBar: some View {
        HStack(spacing: 4) {
            WatchFilterPill(title: "Saved (\(store.savedPosts.count))", symbol: "bookmark.fill", isSelected: selectedTab == .saved,
                            accent: store.settings.resolvedAccent, accentForeground: store.settings.resolvedAccentForeground, expand: true) { switchTab(.saved) }
            WatchFilterPill(title: "Queue (\(store.queuedPosts.count))", symbol: "clock.fill", isSelected: selectedTab == .queue,
                            accent: store.settings.resolvedAccent, accentForeground: store.settings.resolvedAccentForeground, expand: true) { switchTab(.queue) }
        }
        .padding(2.5)
        .background(Capsule().fill(WatchPalette.surface).overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)))
        .padding(.horizontal, 8).padding(.top, 2)
    }

    @ViewBuilder
    private var deckContent: some View {
        let items = currentPosts
        if items.isEmpty {
            let isSaved = selectedTab == .saved
            let otherTab: WatchCollectionTab = isSaved ? .queue : .saved
            let otherCount = isSaved ? store.queuedPosts.count : store.savedPosts.count
            VStack(spacing: 7) {
                Image(systemName: isSaved ? "bookmark" : "clock").font(.system(size: 24, weight: .semibold)).foregroundStyle(store.settings.resolvedAccent)
                Text(isSaved ? "No Saved Posts" : "Queue Empty").font(.footnote.weight(.bold)).foregroundStyle(.white)
                Text(isSaved ? "Bookmark posts on Watch or iPhone to read offline." : "Long-press bookmark on any card to queue it for later.")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10)
                if otherCount > 0 {
                    Button { switchTab(otherTab) } label: {
                        Text("View \(otherTab.rawValue) (\(otherCount))").font(.caption2.weight(.semibold))
                            .foregroundStyle(store.settings.resolvedAccentForeground)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(store.settings.resolvedAccent))
                    }
                    .buttonStyle(.plain).padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TabView(selection: $activeIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, post in
                    PostCardView(
                        post: post, isActive: idx == activeIndex, isRead: store.isRead(post.id), isQueued: store.isQueued(post.id),
                        settings: deckSettings, onLike: { store.toggleLike(postID: post.id) },
                        onDownvote: { store.toggleDownvote(postID: post.id) }, onRepost: { store.toggleRepost(postID: post.id) },
                        onBookmark: { store.toggleBookmark(postID: post.id) }, onQueue: { store.toggleQueue(postID: post.id) },
                        onOpenDetail: { selectedPostID = post.id },
                        onOpenPhoto: { zoomGallery = PhotoGalleryItem(urls: $0, initialIndex: $1, caption: $2) }
                    )
                    .tag(idx)
                }
            }
            .id(selectedTab).tabViewStyle(.verticalPage)
        }
    }

    private func switchTab(_ tab: WatchCollectionTab) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        withAnimation(.easeOut(duration: 0.18)) { selectedTab = tab }
    }

    private func prefetchDeckMedia(around index: Int) {
        let items = currentPosts
        guard !items.isEmpty else { return }
        let lower = max(0, index), upper = min(items.count - 1, index + 2)
        guard lower <= upper else { return }
        let urls = items[lower...upper].flatMap(\.allImageURLs)
        if !urls.isEmpty { WatchImageCache.shared.prefetch(urls: urls, maxPixelSize: store.settings.mediaQuality.cardImageMaxPixels) }
    }
}
