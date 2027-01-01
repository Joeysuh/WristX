import SwiftUI
import WatchKit

struct PostDetailWatchView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @ObservedObject private var speech = SpeechManager.shared

    let postID: String

    @State private var replyText = ""
    @State private var replyingToAuthor: String?
    @State private var isSending = false
    @State private var zoomPhoto: PhotoGalleryItem?
    @State private var detailGalleryIndex = 0
    @State private var isSensitiveRevealed = false
    @State private var collapsedCommentIDs: Set<String> = []

    private var isX: Bool { AppBrand.platformName == "X" }
    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }

    private var post: SocialPost? {
        store.findPost(id: postID)
    }

    private var readerTitleFont: Font {
        switch store.settings.textSize {
        case .compact: return .system(size: 14.5, weight: .bold)
        case .regular: return .system(size: 16, weight: .bold)
        case .large: return .system(size: 17.5, weight: .bold)
        }
    }

    private var readerBodyFont: Font {
        switch store.settings.textSize {
        case .compact: return .system(size: 12.5, weight: .regular)
        case .regular: return .system(size: 14, weight: .regular)
        case .large: return .system(size: 15.5, weight: .regular)
        }
    }

    private var commentBodyFont: Font {
        switch store.settings.textSize {
        case .compact: return .system(size: 11.5, weight: .regular)
        case .regular: return .system(size: 12.5, weight: .regular)
        case .large: return .system(size: 14, weight: .regular)
        }
    }

    private struct VisibleCommentRow: Identifiable {
        let comment: SocialComment
        let hiddenReplyCount: Int
        let isCollapsed: Bool
        let childReplyCount: Int

        var id: String { comment.id }
    }

    var body: some View {
        NavigationStack {
            if let post {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            postHeader(for: post)

                            if hasPostMetaBadges(for: post) {
                                postMetaStrip(for: post)
                            }

                            if let title = post.title, !title.isEmpty {
                                Text(title)
                                    .font(readerTitleFont)
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if !post.body.isEmpty {
                                if !post.hasMedia && shouldBlurMedia(for: post) {
                                    Button {
                                        triggerHaptic(.click)
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            isSensitiveRevealed = true
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "eye.slash.fill")
                                                .font(.caption)
                                                .foregroundStyle(
                                                    post.isNSFW
                                                        ? Color(red: 1.0, green: 0.45, blue: 0.45)
                                                        : Color(red: 0.98, green: 0.76, blue: 0.28)
                                                )
                                            Text("\(post.isNSFW ? "Sensitive" : "Spoiler") text · Tap to reveal")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.white)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(Color(white: 0.14))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    markdownText(post.body, font: readerBodyFont)
                                        .foregroundStyle(.white.opacity(0.92))
                                        .tint(accent)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            detailMediaBlock(for: post)

                            if let externalURL = post.externalLinkURL {
                                externalLinkButton(url: externalURL, domain: post.externalLinkDomain)
                            }

                            toolbarActionRows(for: post)

                            Divider()

                            replyComposer(for: post)
                                .id("replyComposer")

                            Divider()

                            commentsSection(for: post, scrollProxy: scrollProxy)

                            if let webURL = post.webURL {
                                Button {
                                    webLauncher.open(
                                        url: webURL,
                                        ephemeral: store.shouldUseEphemeralWebSession,
                                        hapticsEnabled: store.settings.hapticsEnabled
                                    )
                                } label: {
                                    Label("Open on \(AppBrand.platformName) Web", systemImage: "safari")
                                        .font(.caption.weight(.medium))
                                        .frame(maxWidth: .infinity)
                                }
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 12)
                    }
                    .navigationTitle("Thread")
                    .task(id: post.id) {
                        store.markAsRead(postID: post.id)
                        await store.loadComments(for: post.id)
                    }
                    .userActivity("com.wrist.viewpost", isActive: post.webURL != nil) { activity in
                        activity.title = post.title ?? post.author
                        activity.webpageURL = post.webURL
                        activity.isEligibleForHandoff = true
                    }
                    .sheet(item: $zoomPhoto) { item in
                        ZoomablePhotoSheet(
                            urls: item.urls,
                            initialIndex: item.initialIndex,
                            caption: item.caption
                        )
                    }
                }
            } else {
                Text("Post unavailable")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: postID) { _, _ in
            detailGalleryIndex = 0
            isSensitiveRevealed = false
            collapsedCommentIDs = []
            replyingToAuthor = nil
        }
        .onDisappear {
            speech.stop()
        }
    }

    // MARK: - Header & Metadata

    private func postHeader(for post: SocialPost) -> some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color(hex: post.avatarColorHex))
                    .frame(width: 22, height: 22)
                Text(post.avatarInitials)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(isX ? post.author : (post.community ?? post.handle))
                        .font(.footnote.weight(.bold))
                        .lineLimit(1)
                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption2)
                            .foregroundStyle(accent)
                    }
                }
                Text(isX ? post.handle : post.author)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(post.relativeTime)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func hasPostMetaBadges(for post: SocialPost) -> Bool {
        post.isPinned || post.isNSFW || post.isSpoiler || !(post.flairText ?? "").isEmpty
    }

    private func postMetaStrip(for post: SocialPost) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if post.isPinned {
                    metaBadge(
                        symbol: "pin.fill",
                        text: "Pinned",
                        foreground: accent,
                        background: accent.opacity(0.18)
                    )
                }
                if post.isNSFW {
                    metaBadge(
                        symbol: "exclamationmark.shield.fill",
                        text: "NSFW",
                        foreground: Color(red: 1.0, green: 0.45, blue: 0.45),
                        background: Color(red: 0.45, green: 0.10, blue: 0.10).opacity(0.75)
                    )
                }
                if post.isSpoiler {
                    metaBadge(
                        symbol: "eye.slash.fill",
                        text: "Spoiler",
                        foreground: Color(red: 0.98, green: 0.76, blue: 0.28),
                        background: Color(red: 0.42, green: 0.30, blue: 0.08).opacity(0.75)
                    )
                }
                if let flair = post.flairText, !flair.isEmpty {
                    Text(flair)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(white: 0.16)))
                }
            }
        }
    }

    private func metaBadge(
        symbol: String,
        text: String,
        foreground: Color,
        background: Color
    ) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
            Text(text)
                .font(.system(size: 8.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(background))
    }

    // MARK: - Media & External Link

    private func shouldBlurMedia(for post: SocialPost) -> Bool {
        store.settings.blurSensitiveMedia && post.isSensitive && !isSensitiveRevealed
    }

    @ViewBuilder
    private func detailMediaBlock(for post: SocialPost) -> some View {
        let images = post.allImageURLs
        let blurred = shouldBlurMedia(for: post)

        if let videoURL = post.videoURL {
            ZStack {
                AutoPlayWatchVideoView(
                    url: videoURL,
                    posterURL: post.imageURL ?? images.first,
                    durationLabel: post.videoDurationLabel,
                    isActive: !blurred,
                    autoPlay: store.settings.autoPlayVideos,
                    mutedByDefault: store.settings.mutedByDefault,
                    mediaQuality: store.settings.mediaQuality,
                    hapticsEnabled: store.settings.hapticsEnabled,
                    height: 118,
                    accentColor: accent,
                    showSpeedControl: true
                )

                if blurred {
                    detailBlurVeil(for: post)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if images.count > 1 {
            let safeIdx = min(max(0, detailGalleryIndex), images.count - 1)
            ZStack {
                Button {
                    triggerHaptic(.click)
                    zoomPhoto = PhotoGalleryItem(
                        urls: images,
                        initialIndex: safeIdx,
                        caption: post.title ?? post.body
                    )
                } label: {
                    CachedAsyncImage(
                        url: images[safeIdx],
                        maxPixelSize: store.settings.mediaQuality.cardImageMaxPixels,
                        contentMode: .fill
                    )
                    .id(images[safeIdx].absoluteString)
                    .frame(maxWidth: .infinity)
                    .frame(height: 118)
                    .clipped()
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            if value.translation.width < -22 && safeIdx < images.count - 1 {
                                triggerHaptic(.click)
                                withAnimation(.easeOut(duration: 0.16)) { detailGalleryIndex = safeIdx + 1 }
                            } else if value.translation.width > 22 && safeIdx > 0 {
                                triggerHaptic(.click)
                                withAnimation(.easeOut(duration: 0.16)) { detailGalleryIndex = safeIdx - 1 }
                            }
                        }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
                )
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 4) {
                        Button {
                            guard safeIdx > 0 else { return }
                            triggerHaptic(.click)
                            withAnimation(.easeOut(duration: 0.16)) { detailGalleryIndex = safeIdx - 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(safeIdx > 0 ? .white : .white.opacity(0.35))
                        }
                        .buttonStyle(.plain)

                        Text("\(safeIdx + 1)/\(images.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)

                        Button {
                            guard safeIdx < images.count - 1 else { return }
                            triggerHaptic(.click)
                            withAnimation(.easeOut(duration: 0.16)) { detailGalleryIndex = safeIdx + 1 }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(safeIdx < images.count - 1 ? .white : .white.opacity(0.35))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .padding(5)
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(5)
                        .background(Circle().fill(Color.black.opacity(0.6)))
                        .padding(5)
                        .allowsHitTesting(false)
                }

                if blurred {
                    detailBlurVeil(for: post)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if let imageURL = images.first {
            ZStack {
                Button {
                    triggerHaptic(.click)
                    zoomPhoto = PhotoGalleryItem(
                        urls: [imageURL],
                        initialIndex: 0,
                        caption: post.title ?? post.body
                    )
                } label: {
                    CachedAsyncImage(
                        url: imageURL,
                        maxPixelSize: store.settings.mediaQuality.cardImageMaxPixels,
                        contentMode: .fill
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 118)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(5)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                            .padding(5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zoom photo")

                if blurred {
                    detailBlurVeil(for: post)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func detailBlurVeil(for post: SocialPost) -> some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            Color.black.opacity(0.68)
            VStack(spacing: 4) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(
                        post.isNSFW
                            ? Color(red: 1.0, green: 0.45, blue: 0.45)
                            : Color(red: 0.98, green: 0.76, blue: 0.28)
                    )
                Text("Tap to reveal \(post.isNSFW ? "Sensitive" : "Spoiler")")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            triggerHaptic(.click)
            withAnimation(.easeOut(duration: 0.2)) {
                isSensitiveRevealed = true
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Tap to reveal \(post.isNSFW ? "Sensitive" : "Spoiler") media")
    }

    private func externalLinkButton(url: URL, domain: String?) -> some View {
        let displayDomain = (domain?.isEmpty == false ? domain : nil) ?? url.host ?? url.absoluteString
        return Button {
            webLauncher.open(
                url: url,
                ephemeral: store.shouldUseEphemeralWebSession,
                hapticsEnabled: store.settings.hapticsEnabled
            )
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "link.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Open Article")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(displayDomain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(white: 0.13))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open article on \(displayDomain)")
    }

    // MARK: - Toolbar Action Rows

    private func toolbarActionRows(for post: SocialPost) -> some View {
        let queued = store.isQueued(post.id)
        let speaking = speech.isSpeaking(postID: post.id)

        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    triggerHaptic(.directionUp)
                    store.toggleLike(postID: post.id)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isX ? (post.isLiked ? "heart.fill" : "heart") : "arrow.up")
                            .symbolEffect(.bounce, value: post.isLiked)
                        Text(SocialPost.formatCount(post.likeCount))
                            .monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(post.isLiked ? (isX ? Color(red: 0.98, green: 0.09, blue: 0.50) : accent) : .white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(white: 0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isX ? (post.isLiked ? "Unlike" : "Like") : (post.isLiked ? "Remove upvote" : "Upvote"))

                if isX {
                    Button {
                        triggerHaptic(.directionUp)
                        store.toggleRepost(postID: post.id)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.2.squarepath")
                                .symbolEffect(.bounce, value: post.isReposted)
                            Text(SocialPost.formatCount(post.repostCount))
                                .monospacedDigit()
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(post.isReposted ? Color(red: 0.0, green: 0.73, blue: 0.49) : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(white: 0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.isReposted ? "Undo repost" : "Repost")
                } else {
                    Button {
                        triggerHaptic(.directionDown)
                        store.toggleDownvote(postID: post.id)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11, weight: .bold))
                            .symbolEffect(.bounce, value: post.isDownvoted)
                            .foregroundStyle(post.isDownvoted ? Color(red: 0.44, green: 0.58, blue: 1.0) : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color(white: 0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.isDownvoted ? "Remove downvote" : "Downvote")
                }

                Spacer(minLength: 2)

                Button {
                    triggerHaptic(.click)
                    store.toggleBookmark(postID: post.id)
                } label: {
                    Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .symbolEffect(.bounce, value: post.isBookmarked)
                        .foregroundStyle(post.isBookmarked ? accent : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(white: 0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.isBookmarked ? "Remove bookmark" : "Save offline")
            }

            HStack(spacing: 6) {
                Button {
                    triggerHaptic(.click)
                    store.toggleQueue(postID: post.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: queued ? "clock.badge.checkmark.fill" : "clock.badge.plus")
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.bounce, value: queued)
                        Text(queued ? "Queued" : "Queue")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(queued ? accent : .white.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(queued ? accent.opacity(0.18) : Color(white: 0.14))
                            .overlay(
                                Capsule().strokeBorder(
                                    queued ? accent.opacity(0.6) : Color.clear,
                                    lineWidth: 0.7
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(queued ? "Remove from read queue" : "Add to read queue")

                Button {
                    triggerHaptic(.click)
                    speech.toggleSpeak(postID: post.id, text: post.speakableSummary)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: speaking ? "stop.circle.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.bounce, value: speaking)
                        Text(speaking ? "Stop" : "Listen")
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(speaking ? accent : .white.opacity(0.88))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(speaking ? accent.opacity(0.18) : Color(white: 0.14))
                            .overlay(
                                Capsule().strokeBorder(
                                    speaking ? accent.opacity(0.6) : Color.clear,
                                    lineWidth: 0.7
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(speaking ? "Stop reading aloud" : "Read post aloud")
            }
        }
    }

    // MARK: - Reply Composer

    private func replyComposer(for post: SocialPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Reply / Comment")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let targetAuthor = replyingToAuthor {
                HStack(spacing: 4) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(accent)
                    Text("Replying to \(targetAuthor)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button {
                        triggerHaptic(.click)
                        withAnimation(.easeOut(duration: 0.15)) {
                            replyingToAuthor = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel reply to \(targetAuthor)")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(accent.opacity(0.16))
                        .overlay(Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 0.6))
                )
            }

            TextField(
                replyingToAuthor != nil ? "Reply to \(replyingToAuthor ?? "")..." : "Dictate or type reply...",
                text: $replyText
            )
            .font(.footnote)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.settings.quickReplies, id: \.self) { chip in
                        Button(chip) {
                            replyText = chip
                            triggerHaptic(.click)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(white: 0.16)))
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                Task {
                    isSending = true
                    let ok = await store.addComment(
                        postID: post.id,
                        text: replyText,
                        replyToAuthor: replyingToAuthor
                    )
                    isSending = false
                    if ok {
                        replyText = ""
                        replyingToAuthor = nil
                        triggerHaptic(.success)
                    } else {
                        triggerHaptic(.failure)
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "paperplane.fill")
                    Text(isSending ? "Sending..." : "Post Reply")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(accentForeground)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
            .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
        }
    }

    // MARK: - Apollo-Style Collapsible Comment Threads

    @ViewBuilder
    private func commentsSection(for post: SocialPost, scrollProxy: ScrollViewProxy) -> some View {
        HStack {
            Text("Replies (\(post.comments.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if store.loadingCommentsForPostID == post.id {
                ProgressView()
                    .scaleEffect(0.6)
            }
        }

        if post.comments.isEmpty {
            Text(store.settings.hasLiveNativeSource ? "No replies loaded yet." : "Be the first to reply.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else {
            let rows = visibleCommentRows(for: post.comments)
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { row in
                    commentRowView(row: row, post: post, scrollProxy: scrollProxy)
                }
            }
        }
    }

    private func commentRowView(
        row: VisibleCommentRow,
        post: SocialPost,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let comment = row.comment
        let isOP = isOriginalPoster(comment: comment, post: post)
        let barColor = depthBarColor(for: comment.depth)

        return VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(comment.author)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isOP ? accent : .white.opacity(0.92))
                        .lineLimit(1)

                    if isOP {
                        Text("OP")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(accentForeground)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(accent))
                    }

                    Spacer(minLength: 2)

                    if row.isCollapsed {
                        Text(row.hiddenReplyCount > 0 ? "+\(row.hiddenReplyCount) hidden" : "Collapsed")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(barColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(barColor.opacity(0.18)))
                    } else {
                        Text(comment.relativeTime)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }

                if !row.isCollapsed {
                    markdownText(comment.text, font: commentBodyFont)
                        .foregroundStyle(.white.opacity(0.92))
                        .tint(accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                toggleCollapse(commentID: comment.id)
            }
            .accessibilityAction(named: row.isCollapsed ? "Expand thread" : "Collapse thread") {
                toggleCollapse(commentID: comment.id)
            }

            if !row.isCollapsed {
                HStack(spacing: 6) {
                    Button {
                        triggerHaptic(.directionUp)
                        store.toggleCommentLike(postID: post.id, commentID: comment.id)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isX ? (comment.isLiked ? "heart.fill" : "heart") : "arrow.up")
                                .font(.system(size: 9.5, weight: .bold))
                                .symbolEffect(.bounce, value: comment.isLiked)
                            Text(SocialPost.formatCount(comment.score))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(
                            comment.isLiked
                                ? (isX ? Color(red: 0.98, green: 0.09, blue: 0.50) : accent)
                                : .secondary
                        )
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(comment.isLiked ? "Remove like on comment" : "Like comment")

                    Button {
                        triggerHaptic(.click)
                        withAnimation(.easeOut(duration: 0.16)) {
                            replyingToAuthor = comment.author
                        }
                        withAnimation(.easeOut(duration: 0.25)) {
                            scrollProxy.scrollTo("replyComposer", anchor: .top)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrowshape.turn.up.left")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Reply")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reply to \(comment.author)")

                    Spacer(minLength: 2)

                    if row.childReplyCount > 0 {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary.opacity(0.65))
                            .onTapGesture {
                                toggleCollapse(commentID: comment.id)
                            }
                            .accessibilityLabel("Collapse \(row.childReplyCount) replies")
                    }
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, row.isCollapsed ? 6 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(white: row.isCollapsed ? 0.08 : 0.10))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(barColor)
                .frame(width: 2.5)
                .padding(.vertical, 5)
                .padding(.leading, 3.5)
        }
        .padding(.leading, CGFloat(min(comment.depth, 3)) * 8)
    }

    private func visibleCommentRows(for comments: [SocialComment]) -> [VisibleCommentRow] {
        var rows: [VisibleCommentRow] = []
        var index = 0
        while index < comments.count {
            let current = comments[index]
            var scan = index + 1
            while scan < comments.count && comments[scan].depth > current.depth {
                scan += 1
            }
            let descendantCount = scan - (index + 1)
            let isCollapsed = collapsedCommentIDs.contains(current.id)
            if isCollapsed {
                rows.append(
                    VisibleCommentRow(
                        comment: current,
                        hiddenReplyCount: descendantCount,
                        isCollapsed: true,
                        childReplyCount: descendantCount
                    )
                )
                index = scan
            } else {
                rows.append(
                    VisibleCommentRow(
                        comment: current,
                        hiddenReplyCount: 0,
                        isCollapsed: false,
                        childReplyCount: descendantCount
                    )
                )
                index += 1
            }
        }
        return rows
    }

    private func toggleCollapse(commentID: String) {
        triggerHaptic(.click)
        withAnimation(.easeInOut(duration: 0.18)) {
            if collapsedCommentIDs.contains(commentID) {
                collapsedCommentIDs.remove(commentID)
            } else {
                collapsedCommentIDs.insert(commentID)
            }
        }
    }

    private func depthBarColor(for depth: Int) -> Color {
        switch depth {
        case 0: return accent
        case 1: return .purple
        case 2: return .orange
        default:
            let palette: [Color] = [accent, .purple, .orange]
            return palette[depth % palette.count]
        }
    }

    private func isOriginalPoster(comment: SocialComment, post: SocialPost) -> Bool {
        let authorMatch = !comment.author.isEmpty && comment.author == post.author
        let handleMatch = !comment.handle.isEmpty && comment.handle == post.handle
        return authorMatch || handleMatch
    }

    // MARK: - Helpers

    @ViewBuilder
    private func markdownText(_ raw: String, font: Font) -> some View {
        if let md = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(md).font(font)
        } else {
            Text(raw).font(font)
        }
    }

    private func triggerHaptic(_ type: WKHapticType) {
        if store.settings.hapticsEnabled {
            WKInterfaceDevice.current().play(type)
        }
    }
}
