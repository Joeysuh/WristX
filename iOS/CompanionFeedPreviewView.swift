import SwiftUI
import UIKit

struct CompanionFeedPreviewView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var onOpenStudio: () -> Void = {}
    var onOpenAccounts: () -> Void = {}

    private var readableAccent: Color {
        if colorScheme == .light && store.settings.accentPreset == .monochrome {
            return .primary
        }
        return store.settings.resolvedAccent
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    channelStrip
                        .padding(.top, 4)

                    if !store.settings.hasLiveNativeSource {
                        previewModeBanner
                            .padding(.horizontal, 16)
                    }

                    if speech.speakingPostID != nil {
                        nowSpeakingBanner
                            .padding(.horizontal, 16)
                    }

                    if store.isLoading && store.visiblePosts.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                                .controlSize(.regular)
                            Text("Loading \(store.activeChannel.title)...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                    } else if store.visiblePosts.isEmpty {
                        emptyFeedCard
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                    } else {
                        ForEach(Array(store.visiblePosts.enumerated()), id: \.element.id) { index, post in
                            CompanionPostCard(
                                post: post,
                                readableAccent: readableAccent,
                                onHaptic: triggerHaptic
                            )
                            .padding(.horizontal, 16)
                            .onAppear {
                                store.prefetchMedia(around: index)
                            }
                        }

                        if store.hasMorePages {
                            loadMoreSection
                                .padding(.horizontal, 16)
                                .padding(.top, 4)
                        }

                        feedFooterSummary
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 20)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .refreshable {
                await store.refreshFeed()
            }
            .navigationTitle(AppBrand.appName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 7) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(AppBrand.platformName == "X" ? Color.black : AppBrand.accentColor)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                                )
                            BrandMarkView(size: 13)
                        }

                        if store.unreadCount > 0 {
                            Text("\(store.unreadCount) unread")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    activeAccountPill
                }
            }
        }
    }

    // MARK: - Top-Right Active Account Pill

    private var activeAccountPill: some View {
        Menu {
            Section("Switch Account") {
                ForEach(store.accounts) { account in
                    Button {
                        triggerHaptic(.light)
                        store.switchAccount(to: account.id)
                    } label: {
                        if account.id == store.activeAccountID {
                            Label("\(account.label) (\(account.modeLabel))", systemImage: "checkmark")
                        } else {
                            Text("\(account.label) (\(account.modeLabel))")
                        }
                    }
                }
            }

            Divider()

            Button {
                onOpenAccounts()
            } label: {
                Label("Manage Accounts", systemImage: "person.2.circle")
            }

            if AppBrand.platformName == "Reddit" {
                Menu {
                    ForEach(FeedSortOrder.allCases) { order in
                        Button {
                            store.settings.sortOrder = order
                            Task { await store.refreshFeed() }
                        } label: {
                            if store.settings.sortOrder == order {
                                Label(order.label, systemImage: "checkmark")
                            } else {
                                Text(order.label)
                            }
                        }
                    }
                } label: {
                    Label("Sort: \(store.settings.sortOrder.label)", systemImage: "arrow.up.arrow.down")
                }
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color(hex: store.activeAccount.colorHex))
                        .frame(width: 20, height: 20)
                    Text(store.activeAccount.badgeInitial)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }

                Text(store.activeAccount.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            .padding(.trailing, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
        .accessibilityLabel("Active account \(store.activeAccount.label)")
    }

    // MARK: - Horizontal Channel Pill Strip

    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.channels) { channel in
                    let isSelected = channel.id == store.activeChannel.id
                    Button {
                        triggerHaptic(.light)
                        Task { await store.refreshFeed(channel: channel) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: channel.symbolName)
                                .font(.caption.weight(.semibold))
                            Text(channel.title)
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(isSelected ? store.settings.resolvedAccent : Color(.secondarySystemGroupedBackground))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    isSelected
                                        ? (store.settings.accentPreset == .monochrome ? Color.primary.opacity(0.18) : Color.clear)
                                        : Color.primary.opacity(0.07),
                                    lineWidth: 0.8
                                )
                        )
                        .foregroundStyle(isSelected ? store.settings.resolvedAccentForeground : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                if store.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Preview Mode Header Banner

    private var previewModeBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(readableAccent)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(readableAccent.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Preview Mode — \(store.activeAccount.label)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Browse sample cards here, open free Live Web, or connect any free RSS, Atom, or JSON Feed URL in Watch Studio.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                if let webURL = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                    Link(destination: webURL) {
                        Label("Live Web", systemImage: "safari")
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
                                        lineWidth: 0.8
                                    )
                            )
                            .foregroundStyle(store.settings.resolvedAccentForeground)
                    }
                }

                Button {
                    triggerHaptic(.light)
                    onOpenStudio()
                } label: {
                    Label("Add Feed URL", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                        )
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(readableAccent.opacity(0.22), lineWidth: 0.9)
        )
    }

    // MARK: - Active Read Aloud Banner

    private var nowSpeakingBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(readableAccent)
            Text("Reading post aloud")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button {
                triggerHaptic(.light)
                speech.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(readableAccent.opacity(0.28), lineWidth: 0.8)
        )
    }

    // MARK: - Empty & Load More States

    private var emptyFeedCard: some View {
        VStack(spacing: 14) {
            ContentUnavailableView {
                Label("No Posts Visible", systemImage: "tray")
            } description: {
                if store.settings.hideReadPosts && !store.posts.isEmpty {
                    Text("All loaded posts have been marked as read. Turn off Hide Read Posts or pull to refresh.")
                } else if store.settings.mediaOnly && !store.posts.isEmpty {
                    Text("No loaded posts contain photos or videos while Media Only is enabled.")
                } else {
                    Text("Pull down to refresh \(store.activeChannel.title) or switch channels above.")
                }
            } actions: {
                HStack(spacing: 10) {
                    if store.settings.hideReadPosts {
                        Button("Show Read Posts") {
                            store.settings.hideReadPosts = false
                        }
                        .buttonStyle(.bordered)
                    }
                    Button("Refresh") {
                        Task { await store.refreshFeed() }
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(colorScheme == .light && store.settings.accentPreset == .monochrome ? Color.white : store.settings.resolvedAccentForeground)
                }
            }
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var loadMoreSection: some View {
        Button {
            triggerHaptic(.light)
            Task { await store.loadMoreIfNeeded() }
        } label: {
            HStack(spacing: 8) {
                if store.isLoadingMore {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading more posts...")
                        .font(.subheadline.weight(.semibold))
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                    Text("Load More Posts")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
            )
            .foregroundStyle(readableAccent)
        }
        .buttonStyle(.plain)
        .disabled(store.isLoadingMore)
    }

    private var feedFooterSummary: some View {
        HStack(spacing: 6) {
            Image(systemName: "applewatch")
                .font(.caption2)
            Text("\(store.visiblePosts.count) posts · \(store.queuedPosts.count) in Watch Queue · \(store.postsReadToday) read today")
                .font(.caption2)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard store.settings.hapticsEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }
}

// MARK: - Feed Post Card

private struct CompanionPostCard: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared

    let post: SocialPost
    let readableAccent: Color
    let onHaptic: (UIImpactFeedbackGenerator.FeedbackStyle) -> Void

    @State private var isExpanded = false
    @State private var revealedSensitive = false
    @State private var currentPhotoIndex = 0

    private var isRead: Bool {
        store.isRead(post.id)
    }

    private var isQueued: Bool {
        store.isQueued(post.id)
    }

    private var isSpeaking: Bool {
        speech.isSpeaking(postID: post.id)
    }

    private var shouldBlurMedia: Bool {
        post.isSensitive && store.settings.blurSensitiveMedia && !revealedSensitive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            cardHeader

            if hasMetaBadges {
                metaBadgeStrip
            }

            textContent

            if !post.allImageURLs.isEmpty {
                mediaGallerySection
            } else if post.videoURL != nil {
                videoAttachmentBanner
            }

            if let extURL = post.externalLinkURL {
                externalLinkChip(url: extURL)
            }

            Divider()
                .overlay(Color.primary.opacity(0.06))

            actionBar
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isQueued ? readableAccent.opacity(0.32) : Color.primary.opacity(0.06),
                    lineWidth: isQueued ? 1.0 : 0.75
                )
        )
        .opacity(isRead ? 0.74 : 1.0)
    }

    // MARK: - Card Header

    private var cardHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(hex: post.avatarColorHex))
                    .frame(width: 36, height: 36)
                Text(post.avatarInitials)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(post.author)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption2)
                            .foregroundStyle(readableAccent)
                    }

                    if post.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    if let community = post.community, !community.isEmpty {
                        Text(community)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(readableAccent)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !post.handle.isEmpty {
                        Text(post.handle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(post.relativeTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 6)

            HStack(spacing: 6) {
                if isRead {
                    Text("Read")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                }

                if isQueued {
                    HStack(spacing: 3) {
                        Image(systemName: "applewatch")
                        Image(systemName: "checkmark")
                    }
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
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
            }
        }
    }

    // MARK: - Flair & Sensitivity Pills

    private var hasMetaBadges: Bool {
        let hasFlair = !(post.flairText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasFlair || post.isSpoiler || post.isNSFW || post.isRepostItem
    }

    private var metaBadgeStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if post.isRepostItem {
                    Label("Repost", systemImage: "arrow.2.squarepath")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.14)))
                        .foregroundStyle(.green)
                }

                if let flair = post.flairText?.trimmingCharacters(in: .whitespacesAndNewlines), !flair.isEmpty {
                    Text(flair)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(readableAccent.opacity(0.13)))
                        .foregroundStyle(readableAccent)
                }

                if post.isSpoiler {
                    Label("Spoiler", systemImage: "eye.slash.fill")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.16)))
                        .foregroundStyle(.orange)
                }

                if post.isNSFW {
                    Label("NSFW", systemImage: "exclamationmark.shield.fill")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.red.opacity(0.16)))
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Title & Body

    private var textContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let title = post.title, !title.isEmpty {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !post.body.isEmpty && post.body != post.title {
                if !post.hasMedia && shouldBlurMedia {
                    Button {
                        onHaptic(.light)
                        withAnimation(.easeInOut(duration: 0.2)) {
                            revealedSensitive = true
                        }
                        store.markAsRead(postID: post.id)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "eye.slash.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(post.isNSFW ? "Sensitive Text (NSFW)" : "Spoiler Text Hidden")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("Tap to reveal")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "eye")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(readableAccent)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(.tertiarySystemFill))
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(post.body)
                        .font(.subheadline)
                        .foregroundStyle(post.title == nil ? Color.primary : Color.secondary)
                        .lineLimit(isExpanded ? nil : 5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !post.hasMedia && shouldBlurMedia {
                onHaptic(.light)
                withAnimation(.easeInOut(duration: 0.2)) {
                    revealedSensitive = true
                }
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }
            store.markAsRead(postID: post.id)
        }
    }

    // MARK: - Media Gallery & Tap-to-Reveal Veil

    private var mediaGallerySection: some View {
        let images = post.allImageURLs
        return ZStack {
            if images.count > 1 {
                TabView(selection: $currentPhotoIndex) {
                    ForEach(Array(images.enumerated()), id: \.offset) { idx, url in
                        Color(.tertiarySystemFill)
                            .overlay {
                                CachedAsyncImage(url: url, maxPixelSize: 960, contentMode: .fill)
                            }
                            .clipped()
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: 232)
                .blur(radius: shouldBlurMedia ? 26 : 0)
            } else if let firstURL = images.first {
                Color(.tertiarySystemFill)
                    .frame(height: 220)
                    .overlay {
                        CachedAsyncImage(url: firstURL, maxPixelSize: 960, contentMode: .fill)
                    }
                    .clipped()
                    .blur(radius: shouldBlurMedia ? 26 : 0)
            }

            // Spoiler / NSFW Tap-to-Reveal Veil
            if shouldBlurMedia {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)

                    VStack(spacing: 8) {
                        Image(systemName: "eye.slash.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)

                        Text(post.isNSFW ? "Sensitive Media (NSFW)" : "Spoiler Media")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)

                        Text("Tap to Reveal")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(store.settings.resolvedAccent))
                            .foregroundStyle(store.settings.resolvedAccentForeground)
                    }
                    .padding(16)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onHaptic(.light)
                    withAnimation(.easeInOut(duration: 0.2)) {
                        revealedSensitive = true
                    }
                    store.markAsRead(postID: post.id)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if !shouldBlurMedia && (images.count > 1 || (post.isSensitive && store.settings.blurSensitiveMedia)) {
                HStack(spacing: 6) {
                    if images.count > 1 {
                        Text("\(min(currentPhotoIndex + 1, images.count)) / \(images.count)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .allowsHitTesting(false)
                    }
                    if post.isSensitive && store.settings.blurSensitiveMedia {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                revealedSensitive = false
                            }
                        } label: {
                            Label("Hide", systemImage: "eye.slash")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.65)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !shouldBlurMedia && post.videoURL != nil {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.caption2)
                    Text(post.videoDurationLabel ?? "Video")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.68)))
                .padding(10)
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.7)
        )
    }

    private var videoAttachmentBanner: some View {
        Group {
            if let url = post.webURL {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(readableAccent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Video Attachment")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(post.videoDurationLabel ?? "Open in browser")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
                }
            }
        }
    }

    // MARK: - External Link Chip

    private func externalLinkChip(url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 7) {
                Image(systemName: "link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(readableAccent)

                Text(post.externalLinkDomain ?? url.host ?? url.absoluteString)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            )
        }
        .simultaneousGesture(TapGesture().onEnded {
            store.markAsRead(postID: post.id)
        })
    }

    // MARK: - Per-Card Action Bar

    private var actionBar: some View {
        HStack(spacing: 3) {
            // Like / Upvote
            Button {
                onHaptic(.light)
                store.toggleLike(postID: post.id)
                store.markAsRead(postID: post.id)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: AppBrand.platformName == "Reddit"
                          ? "arrow.up"
                          : (post.isLiked ? "heart.fill" : "heart"))
                        .font(.subheadline.weight(.semibold))
                    Text(SocialPost.formatCount(post.likeCount))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(post.isLiked ? (AppBrand.platformName == "Reddit" ? Color.orange : Color.pink) : Color.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            // Downvote on Reddit / Repost on X
            if AppBrand.platformName == "Reddit" {
                Button {
                    onHaptic(.light)
                    store.toggleDownvote(postID: post.id)
                    store.markAsRead(postID: post.id)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(post.isDownvoted ? Color.indigo : Color.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    onHaptic(.light)
                    store.toggleRepost(postID: post.id)
                    store.markAsRead(postID: post.id)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.2.squarepath")
                            .font(.subheadline.weight(.semibold))
                        if post.repostCount > 0 {
                            Text(SocialPost.formatCount(post.repostCount))
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(post.isReposted ? Color.green : Color.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)

            // Send to Watch Queue (1-tap offline Watch queue)
            Button {
                onHaptic(.medium)
                store.toggleQueue(postID: post.id)
                store.markAsRead(postID: post.id)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "applewatch")
                        .font(.caption.weight(.semibold))
                    Image(systemName: isQueued ? "clock.badge.checkmark.fill" : "clock.badge.plus")
                        .font(.caption.weight(.semibold))
                    Text(isQueued ? "Queued" : "Watch")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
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
            .buttonStyle(.plain)
            .accessibilityLabel(isQueued ? "Remove from Watch Queue" : "Send to Watch Queue")

            // Listen (Read Aloud)
            Button {
                onHaptic(.light)
                speech.toggleSpeak(postID: post.id, text: post.speakableSummary)
                store.markAsRead(postID: post.id)
            } label: {
                Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSpeaking ? readableAccent : Color.secondary)
                    .frame(width: 28, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSpeaking ? "Stop reading aloud" : "Listen to post")

            // Bookmark
            Button {
                onHaptic(.light)
                store.toggleBookmark(postID: post.id)
                store.markAsRead(postID: post.id)
            } label: {
                Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(post.isBookmarked ? readableAccent : Color.secondary)
                    .frame(width: 28, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(post.isBookmarked ? "Remove bookmark" : "Bookmark post")

            // Native ShareLink
            if let shareURL = post.webURL {
                ShareLink(item: shareURL, subject: Text(post.title ?? post.author), message: Text(post.speakableSummary)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share post")
            }
        }
    }
}
