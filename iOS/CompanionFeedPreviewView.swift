import SwiftUI
import UIKit

struct CompanionFeedPreviewView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var onOpenStudio: () -> Void = {}
    var onOpenAccounts: () -> Void = {}

    private var theme: AccentTheme { AccentTheme(preset: store.settings.accentPreset, scheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    channelStrip.padding(.top, 2)
                    if !store.settings.hasLiveNativeSource { compactSourcePill.padding(.horizontal, 16) }
                    if speech.speakingPostID != nil { nowSpeakingPill.padding(.horizontal, 16) }

                    if store.isLoading && store.visiblePosts.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("Loading \(store.activeChannel.title)...").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 64)
                    } else if store.visiblePosts.isEmpty {
                        emptyFeedCard.padding(.horizontal, 16).padding(.top, 12)
                    } else {
                        ForEach(Array(store.visiblePosts.enumerated()), id: \.element.id) { index, post in
                            CompanionPostCard(post: post, theme: theme)
                                .padding(.horizontal, 16)
                                .onAppear { store.prefetchMedia(around: index) }
                        }
                        if store.hasMorePages { loadMoreButton.padding(.horizontal, 16).padding(.top, 2) }
                        Label("\(store.visiblePosts.count) posts · \(store.queuedPosts.count) queued · \(store.postsReadToday) read today", systemImage: "applewatch")
                            .font(.caption2).foregroundStyle(.secondary).padding(.top, 2).padding(.bottom, 20)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await store.refreshFeed() }
            .navigationTitle(AppBrand.appName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 7) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(AppBrand.platformName == "X" ? Color.black : AppBrand.accentColor)
                                .frame(width: 24, height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                            BrandMarkView(size: 13)
                        }
                        if store.unreadCount > 0 { TagPill(text: "\(store.unreadCount) unread", tint: .secondary) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { activeAccountMenu }
            }
        }
    }

    private var activeAccountMenu: some View {
        Menu {
            Section("Switch Account") {
                ForEach(store.accounts) { account in
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        store.switchAccount(to: account.id)
                    } label: {
                        if account.id == store.activeAccountID { Label("\(account.label) (\(account.modeLabel))", systemImage: "checkmark") }
                        else { Text("\(account.label) (\(account.modeLabel))") }
                    }
                }
            }
            Divider()
            Button(action: onOpenAccounts) { Label("Manage Accounts", systemImage: "person.2.circle") }
            if AppBrand.platformName == "Reddit" {
                Menu {
                    ForEach(FeedSortOrder.allCases) { order in
                        Button {
                            store.settings.sortOrder = order
                            Task { await store.refreshFeed() }
                        } label: {
                            if store.settings.sortOrder == order { Label(order.label, systemImage: "checkmark") } else { Text(order.label) }
                        }
                    }
                } label: { Label("Sort: \(store.settings.sortOrder.label)", systemImage: "arrow.up.arrow.down") }
            }
        } label: {
            HStack(spacing: 6) {
                AvatarBadge(initials: store.activeAccount.badgeInitial, colorHex: store.activeAccount.colorHex, size: 20)
                Text(store.activeAccount.label).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.leading, 4).padding(.trailing, 8).padding(.vertical, 4)
            .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.7))
        }
        .accessibilityLabel("Active account \(store.activeAccount.label)")
    }

    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.channels) { channel in
                    let selected = channel.id == store.activeChannel.id
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        Task { await store.refreshFeed(channel: channel) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: channel.symbolName).font(.caption.weight(.semibold))
                            Text(channel.title).font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 13).padding(.vertical, 7.5)
                        .background(Capsule().fill(selected ? theme.pillFill : Color(.secondarySystemGroupedBackground)))
                        .overlay(Capsule().strokeBorder(selected ? theme.pillBorder : Color.primary.opacity(0.07), lineWidth: 0.75))
                        .foregroundStyle(selected ? theme.pillForeground : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                if store.isLoading { ProgressView().controlSize(.small).padding(.horizontal, 6) }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
    }

    private var compactSourcePill: some View {
        HStack(spacing: 8) {
            Circle().fill(theme.tint).frame(width: 6, height: 6)
            Text("Preview · \(store.activeAccount.label)").font(.caption.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if let webURL = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                Link(destination: webURL) { TagPill(text: "Live Web", systemImage: "safari", tint: theme.tint) }
            }
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled); onOpenStudio()
            } label: { TagPill.neutral("RSS / URL", icon: "plus") }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .cardSurface(cornerRadius: 12, borderColor: Color.primary.opacity(0.07))
    }

    private var nowSpeakingPill: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform").font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.tint).symbolEffect(.variableColor.iterative, isActive: true)
            Text("Reading aloud").font(.caption.weight(.semibold))
            Spacer()
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled); speech.stop()
            } label: { TagPill.neutral("Stop", icon: "stop.fill") }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .cardSurface(cornerRadius: 12, borderColor: theme.tint.opacity(0.28))
    }

    private var emptyFeedCard: some View {
        ContentUnavailableView {
            Label("No Posts Visible", systemImage: "tray")
        } description: {
            if store.settings.hideReadPosts && !store.posts.isEmpty {
                Text("All loaded posts are marked read. Turn off Hide Read Posts or pull to refresh.")
            } else if store.settings.mediaOnly && !store.posts.isEmpty {
                Text("No loaded posts contain photos or videos while Media Only is on.")
            } else {
                Text("Pull down to refresh \(store.activeChannel.title) or switch channels above.")
            }
        } actions: {
            HStack(spacing: 10) {
                if store.settings.hideReadPosts { Button("Show Read") { store.settings.hideReadPosts = false }.buttonStyle(.bordered) }
                Button("Refresh") { Task { await store.refreshFeed() } }
                    .buttonStyle(.borderedProminent).foregroundStyle(theme.prominentForeground)
            }
        }
        .padding(.vertical, 24).frame(maxWidth: .infinity).cardSurface(cornerRadius: 18)
    }

    private var loadMoreButton: some View {
        Button {
            Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
            Task { await store.loadMoreIfNeeded() }
        } label: {
            HStack(spacing: 8) {
                if store.isLoadingMore { ProgressView().controlSize(.small); Text("Loading more...") }
                else { Image(systemName: "arrow.down.circle"); Text("Load More Posts") }
            }
            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
            .foregroundStyle(theme.tint).cardSurface(cornerRadius: 14, borderColor: Color.primary.opacity(0.08))
        }
        .buttonStyle(.plain).disabled(store.isLoadingMore)
    }
}

// MARK: - Flagship Social Reader Post Card

private struct CompanionPostCard: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let post: SocialPost
    let theme: AccentTheme

    @State private var isExpanded = false
    @State private var revealedSensitive = false
    @State private var currentPhotoIndex = 0

    private var isRead: Bool { store.isRead(post.id) }
    private var isQueued: Bool { store.isQueued(post.id) }
    private var isSpeaking: Bool { speech.isSpeaking(postID: post.id) }
    private var shouldConceal: Bool { post.isSensitive && store.settings.blurSensitiveMedia && !revealedSensitive }
    private var hasMetaBadges: Bool {
        !(post.flairText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || post.isSpoiler || post.isNSFW || post.isRepostItem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                header
                if hasMetaBadges { metaBadges }
                textContent
            }
            .padding(.horizontal, 16).padding(.top, 15).padding(.bottom, 12)

            if !post.allImageURLs.isEmpty { mediaGallery }
            else if post.videoURL != nil, let url = post.webURL {
                videoBanner(url: url).padding(.horizontal, 16).padding(.bottom, 10)
            }

            if let extURL = post.externalLinkURL {
                externalLinkChip(url: extURL)
                    .padding(.horizontal, 16)
                    .padding(.top, post.allImageURLs.isEmpty ? 0 : 12)
                    .padding(.bottom, 10)
            }

            Rectangle().fill(Color.primary.opacity(0.06)).frame(height: 0.5)
                .padding(.top, (!post.allImageURLs.isEmpty && post.externalLinkURL == nil) ? 0 : 2)
                .padding(.horizontal, 16)

            actionBar.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .cardSurface(cornerRadius: 18, borderColor: isQueued ? theme.tint.opacity(0.32) : Color.primary.opacity(0.06), borderWidth: isQueued ? 1.0 : 0.75)
        .opacity(isRead ? 0.76 : 1.0)
    }

    private var header: some View {
        HStack(spacing: 10) {
            AvatarBadge(initials: post.avatarInitials, colorHex: post.avatarColorHex, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(post.author).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if post.isVerified { Image(systemName: "checkmark.seal.fill").font(.caption2).foregroundStyle(theme.tint) }
                    if post.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                }
                HStack(spacing: 4) {
                    if let community = post.community, !community.isEmpty {
                        Text(community).fontWeight(.medium).foregroundStyle(theme.tint).lineLimit(1)
                        Text("·").foregroundStyle(.secondary)
                    } else if !post.handle.isEmpty {
                        Text(post.handle).foregroundStyle(.secondary).lineLimit(1)
                        Text("·").foregroundStyle(.secondary)
                    }
                    Text(post.relativeTime).foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            Spacer(minLength: 4)
            if isRead { TagPill(text: "Read", tint: .secondary) }
            if isQueued { TagPill.accent("Queued", icon: "applewatch", theme: theme) }
        }
    }

    private var metaBadges: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if post.isRepostItem { TagPill(text: "Repost", systemImage: "arrow.2.squarepath", tint: .green) }
                if let flair = post.flairText?.trimmingCharacters(in: .whitespacesAndNewlines), !flair.isEmpty { TagPill(text: flair, tint: theme.tint) }
                if post.isSpoiler { TagPill(text: "Spoiler", systemImage: "eye.slash.fill", tint: .orange) }
                if post.isNSFW { TagPill(text: "NSFW", systemImage: "exclamationmark.shield.fill", tint: .red) }
            }
        }
    }

    private var textContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = post.title, !title.isEmpty {
                Text(title).font(.headline).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
            }
            if !post.body.isEmpty && post.body != post.title {
                if !post.hasMedia && shouldConceal {
                    Button(action: revealSensitive) {
                        HStack(spacing: 9) {
                            Image(systemName: "eye.slash.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(post.isNSFW ? "Sensitive Text (NSFW)" : "Spoiler Hidden").font(.caption.weight(.semibold)).foregroundStyle(.primary)
                                Text("Tap to reveal inline").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            TagPill.accent("Reveal", icon: "eye", theme: theme)
                        }
                        .padding(11).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(post.body).font(.subheadline).lineSpacing(2)
                        .foregroundStyle(post.title == nil ? Color.primary : Color.secondary)
                        .lineLimit(isExpanded ? nil : 5).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !post.hasMedia && shouldConceal { revealSensitive() }
            else { withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }; store.markAsRead(postID: post.id) }
        }
    }

    private var mediaGallery: some View {
        let images = post.allImageURLs
        return ZStack {
            if images.count > 1 {
                TabView(selection: $currentPhotoIndex) {
                    ForEach(Array(images.enumerated()), id: \.offset) { idx, url in
                        Color(.tertiarySystemFill).overlay { CachedAsyncImage(url: url, maxPixelSize: 960, contentMode: .fill) }.clipped().tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic)).frame(height: 248).blur(radius: shouldConceal ? 26 : 0)
            } else if let firstURL = images.first {
                Color(.tertiarySystemFill).frame(height: 236)
                    .overlay { CachedAsyncImage(url: firstURL, maxPixelSize: 960, contentMode: .fill) }
                    .clipped().blur(radius: shouldConceal ? 26 : 0)
            }

            if shouldConceal {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    VStack(spacing: 9) {
                        Image(systemName: "eye.slash.fill").font(.title3.weight(.semibold))
                        Text(post.isNSFW ? "Sensitive Media (NSFW)" : "Spoiler Media").font(.subheadline.weight(.semibold))
                        TagPill.accent("Tap to Reveal", icon: "eye", theme: theme)
                    }
                    .padding(16)
                }
                .contentShape(Rectangle()).onTapGesture(perform: revealSensitive)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !shouldConceal && (images.count > 1 || (post.isSensitive && store.settings.blurSensitiveMedia)) {
                HStack(spacing: 6) {
                    if images.count > 1 { overlayChip("\(min(currentPhotoIndex + 1, images.count)) / \(images.count)") }
                    if post.isSensitive && store.settings.blurSensitiveMedia {
                        Button { withAnimation(.easeInOut(duration: 0.2)) { revealedSensitive = false } } label: { overlayChip("Hide", systemImage: "eye.slash") }
                            .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !shouldConceal && post.videoURL != nil {
                overlayChip(post.videoDurationLabel ?? "Video", systemImage: "play.fill").padding(10).allowsHitTesting(false)
            }
        }
        .clipped()
    }

    private func overlayChip(_ text: String, systemImage: String? = nil) -> some View {
        TagPill(text: text, systemImage: systemImage, tint: Color.black.opacity(0.68), foreground: .white, filled: true)
    }

    private func videoBanner(url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(theme.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Video Attachment").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(post.videoDurationLabel ?? "Open in browser").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(10).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
        }
    }

    private func externalLinkChip(url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 7) {
                Image(systemName: "link").font(.caption.weight(.semibold)).foregroundStyle(theme.tint)
                Text(post.externalLinkDomain ?? url.host ?? url.absoluteString).font(.caption.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11).padding(.vertical, 8.5)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(.tertiarySystemFill)))
        }
        .simultaneousGesture(TapGesture().onEnded { store.markAsRead(postID: post.id) })
    }

    private var actionBar: some View {
        HStack(spacing: 4) {
            Button { act(.light) { store.toggleLike(postID: post.id) } } label: {
                HStack(spacing: 4) {
                    Image(systemName: AppBrand.platformName == "Reddit" ? "arrow.up" : (post.isLiked ? "heart.fill" : "heart"))
                    Text(SocialPost.formatCount(post.likeCount)).font(.caption.weight(.medium)).monospacedDigit().fixedSize(horizontal: true, vertical: false)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(post.isLiked ? (AppBrand.platformName == "Reddit" ? Color.orange : Color.pink) : Color.secondary)
                .padding(.horizontal, 6).padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            if AppBrand.platformName == "Reddit" {
                Button { act(.light) { store.toggleDownvote(postID: post.id) } } label: {
                    Image(systemName: "arrow.down").font(.subheadline.weight(.semibold))
                        .foregroundStyle(post.isDownvoted ? Color.indigo : Color.secondary).padding(.horizontal, 6).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            } else {
                Button { act(.light) { store.toggleRepost(postID: post.id) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.2.squarepath")
                        if post.repostCount > 0 {
                            Text(SocialPost.formatCount(post.repostCount)).font(.caption.weight(.medium)).monospacedDigit().fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(post.isReposted ? Color.green : Color.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)

            Button { act(.medium) { store.toggleQueue(postID: post.id) } } label: {
                isQueued ? TagPill.accent("Queued", icon: "clock.badge.checkmark.fill", theme: theme) : TagPill.neutral("Watch", icon: "applewatch")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isQueued ? "Remove from Watch Queue" : "Send to Watch Queue")

            iconButton(isSpeaking ? "stop.circle.fill" : "speaker.wave.2", active: isSpeaking, label: isSpeaking ? "Stop reading aloud" : "Listen to post") {
                act(.light) { speech.toggleSpeak(postID: post.id, text: post.speakableSummary) }
            }
            iconButton(post.isBookmarked ? "bookmark.fill" : "bookmark", active: post.isBookmarked, label: post.isBookmarked ? "Remove bookmark" : "Bookmark post") {
                act(.light) { store.toggleBookmark(postID: post.id) }
            }
            if let shareURL = post.webURL {
                ShareLink(item: shareURL, subject: Text(post.title ?? post.author), message: Text(post.speakableSummary)) {
                    Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain).accessibilityLabel("Share post")
            }
        }
    }

    private func iconButton(_ systemImage: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.subheadline.weight(.semibold)).foregroundStyle(active ? theme.tint : Color.secondary).frame(width: 30, height: 30)
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func revealSensitive() {
        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
        withAnimation(.easeInOut(duration: 0.2)) { revealedSensitive = true }
        store.markAsRead(postID: post.id)
    }

    private func act(_ haptic: UIImpactFeedbackGenerator.FeedbackStyle, _ work: () -> Void) {
        Haptics.fire(haptic, enabled: store.settings.hapticsEnabled); work(); store.markAsRead(postID: post.id)
    }
}
