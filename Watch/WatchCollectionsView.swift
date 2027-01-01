import SwiftUI
import WatchKit

enum WatchCollectionTab: String, CaseIterable, Identifiable {
    case saved = "Saved"
    case queue = "Queue"

    var id: String { rawValue }
}

struct WatchCollectionsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var selectedTab: WatchCollectionTab
    @State private var activeIndex: Int = 0
    @State private var selectedPostID: String?
    @State private var zoomGallery: PhotoGalleryItem?

    init(initialTab: WatchCollectionTab = .saved) {
        _selectedTab = State(initialValue: initialTab)
    }

    private var currentPosts: [SocialPost] {
        switch selectedTab {
        case .saved: return store.savedPosts
        case .queue: return store.queuedPosts
        }
    }

    private var deckSettings: WatchQOLSettings {
        var copy = store.settings
        copy.viewStyle = .bigCard
        return copy
    }

    private var activePostID: String? {
        guard currentPosts.indices.contains(activeIndex) else { return nil }
        return currentPosts[activeIndex].id
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            VStack(spacing: 4) {
                switcherBar

                if currentPosts.count > 1 {
                    deckProgressBar
                }

                deckContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            prefetchDeckMedia(around: activeIndex)
        }
        .onChange(of: selectedTab) { _, _ in
            activeIndex = 0
            prefetchDeckMedia(around: 0)
        }
        .onChange(of: currentPosts.count) { _, newCount in
            if newCount == 0 {
                activeIndex = 0
            } else if activeIndex >= newCount {
                activeIndex = max(0, newCount - 1)
            }
        }
        .onChange(of: activeIndex) { _, newIndex in
            prefetchDeckMedia(around: newIndex)
        }
        .task(id: activePostID) {
            guard let postID = activePostID, !store.isRead(postID) else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            store.markAsRead(postID: postID)
        }
        .sheet(item: Binding(
            get: { selectedPostID.map { CollectionPostSelection(id: $0) } },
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

    private var switcherBar: some View {
        HStack(spacing: 4) {
            segmentPill(
                tab: .saved,
                title: "Saved (\(store.savedPosts.count))",
                symbol: "bookmark.fill"
            )
            segmentPill(
                tab: .queue,
                title: "Queue (\(store.queuedPosts.count))",
                symbol: "text.badge.plus"
            )
        }
        .padding(2.5)
        .background(
            Capsule()
                .fill(Color(white: 0.13))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        )
        .padding(.horizontal, 8)
        .padding(.top, 2)
    }

    private func segmentPill(tab: WatchCollectionTab, title: String, symbol: String) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
            withAnimation(.easeOut(duration: 0.18)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .bold))
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? store.settings.resolvedAccentForeground : .white.opacity(0.75))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .padding(.horizontal, 4)
            .background(
                Capsule()
                    .fill(isSelected ? store.settings.resolvedAccent : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab == .saved
            ? "Saved Offline, \(store.savedPosts.count) posts"
            : "Read Queue, \(store.queuedPosts.count) posts"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : .isButton)
    }

    private var deckProgressBar: some View {
        let total = max(1, currentPosts.count)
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

    @ViewBuilder
    private var deckContent: some View {
        let items = currentPosts
        if items.isEmpty {
            emptyState
        } else {
            TabView(selection: $activeIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, post in
                    PostCardView(
                        post: post,
                        isActive: index == activeIndex,
                        isRead: store.isRead(post.id),
                        isQueued: store.isQueued(post.id),
                        settings: deckSettings,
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
            }
            .id(selectedTab)
            .tabViewStyle(.verticalPage)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: selectedTab == .saved ? "bookmark" : "text.badge.plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(store.settings.resolvedAccent)

            Text(selectedTab == .saved ? "No Saved Posts" : "Read Queue Empty")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)

            Text(
                selectedTab == .saved
                    ? "Bookmark any post on Watch or iPhone to keep it ready offline here."
                    : "Queue posts from the feed on Watch or iPhone to swipe through them later."
            )
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)

            if selectedTab == .saved && !store.queuedPosts.isEmpty {
                Button {
                    if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = .queue
                    }
                } label: {
                    Text("View Queue (\(store.queuedPosts.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(store.settings.resolvedAccentForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(store.settings.resolvedAccent))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            } else if selectedTab == .queue && !store.savedPosts.isEmpty {
                Button {
                    if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = .saved
                    }
                } label: {
                    Text("View Saved (\(store.savedPosts.count))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(store.settings.resolvedAccentForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(store.settings.resolvedAccent))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func prefetchDeckMedia(around index: Int) {
        let items = currentPosts
        guard !items.isEmpty else { return }
        let lower = max(0, index)
        let upper = min(items.count - 1, index + 2)
        guard lower <= upper else { return }
        var urls: [URL] = []
        for idx in lower...upper {
            urls.append(contentsOf: items[idx].allImageURLs)
        }
        if !urls.isEmpty {
            WatchImageCache.shared.prefetch(
                urls: urls,
                maxPixelSize: store.settings.mediaQuality.cardImageMaxPixels
            )
        }
    }
}

private struct CollectionPostSelection: Identifiable {
    let id: String
}
