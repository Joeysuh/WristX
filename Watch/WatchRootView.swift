import SwiftUI
import WatchKit

struct WatchRootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    @State private var activeIndex: Int = 0
    @State private var showingMenu = false
    @State private var showingCompose = false
    @State private var selectedPostID: String?
    @State private var zoomPhoto: PhotoURLItem?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            feedContent
                .padding(.top, 30)

            topChromeBar
        }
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
        .sheet(isPresented: $showingMenu) {
            WatchMenuSheet()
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
            ZoomablePhotoSheet(url: photo.url, caption: "")
        }
    }

    private var topChromeBar: some View {
        HStack(spacing: 6) {
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingMenu = true
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(AppBrand.accentColor)
                        .frame(width: 7, height: 7)
                    Text(store.activeChannel.title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)

            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                Task { await store.refreshFeed() }
            } label: {
                if store.isLoading {
                    ProgressView()
                        .scaleEffect(0.65)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color(white: 0.14)))
                }
            }
            .buttonStyle(.plain)

            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                showingCompose = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(AppBrand.accentColor))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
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
                    store.persistAndSync()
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
                        onOpenPhoto: { zoomPhoto = PhotoURLItem(url: $0) }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.verticalPage)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, post in
                        PostCardView(
                            post: post,
                            isActive: index == 0,
                            settings: store.settings,
                            onLike: { store.toggleLike(postID: post.id) },
                            onDownvote: { store.toggleDownvote(postID: post.id) },
                            onRepost: { store.toggleRepost(postID: post.id) },
                            onBookmark: { store.toggleBookmark(postID: post.id) },
                            onOpenDetail: { selectedPostID = post.id },
                            onOpenPhoto: { zoomPhoto = PhotoURLItem(url: $0) }
                        )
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

    @State private var newChannelText = ""
    @State private var selectedSavedPostID: String?

    var body: some View {
        NavigationStack {
            List {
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
                    }
                }

                Section("Quality of Life") {
                    Picker("Layout", selection: $store.settings.viewStyle) {
                        ForEach(FeedViewStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .font(.footnote)

                    Picker("Text Size", selection: $store.settings.textSize) {
                        ForEach(FeedTextSize.allCases) { sz in
                            Text(sz.label).tag(sz)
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
                    }
                }

                Section("Live Web Fallback") {
                    Button {
                        let targetURL = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString)
                        if let targetURL {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                webLauncher.open(url: targetURL, ephemeral: !store.settings.staySignedInWeb)
                            }
                        }
                    } label: {
                        Label("Open Live \(AppBrand.platformName) Web", systemImage: "safari")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(AppBrand.accentColor)
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
            .onChange(of: store.settings) { _, _ in
                store.persistAndSync()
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
                    Text("Uses Apple Watch Dictation, Scribble, Watch keyboard, or iPhone keyboard.")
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
                            }
                        } else if let url = AppBrand.composeWebURL(text: draft, destination: destination) {
                            isPosting = false
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                webLauncher.open(url: url, ephemeral: false)
                            }
                        }
                    }
                }
                .tint(AppBrand.accentColor)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPosting)
            }
            .navigationTitle("New Post")
        }
    }
}
