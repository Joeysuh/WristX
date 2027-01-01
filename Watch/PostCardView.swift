import SwiftUI
import WatchKit

struct PostCardView: View {
    let post: SocialPost
    let isActive: Bool
    let isRead: Bool
    let isQueued: Bool
    let settings: WatchQOLSettings
    let onLike: () -> Void
    let onDownvote: () -> Void
    let onRepost: () -> Void
    let onBookmark: () -> Void
    let onQueue: () -> Void
    let onOpenDetail: () -> Void
    let onOpenPhoto: ([URL], Int, String) -> Void

    @State private var showLikeBurst = false
    @State private var galleryIndex = 0
    @State private var isRevealed = false

    init(
        post: SocialPost,
        isActive: Bool,
        isRead: Bool = false,
        isQueued: Bool = false,
        settings: WatchQOLSettings,
        onLike: @escaping () -> Void,
        onDownvote: @escaping () -> Void,
        onRepost: @escaping () -> Void,
        onBookmark: @escaping () -> Void,
        onQueue: @escaping () -> Void = {},
        onOpenDetail: @escaping () -> Void,
        onOpenPhoto: @escaping ([URL], Int, String) -> Void
    ) {
        self.post = post
        self.isActive = isActive
        self.isRead = isRead
        self.isQueued = isQueued
        self.settings = settings
        self.onLike = onLike
        self.onDownvote = onDownvote
        self.onRepost = onRepost
        self.onBookmark = onBookmark
        self.onQueue = onQueue
        self.onOpenDetail = onOpenDetail
        self.onOpenPhoto = onOpenPhoto
    }

    private var isX: Bool { AppBrand.platformName == "X" }
    private var isBigCard: Bool { settings.viewStyle == .bigCard }
    private var accent: Color { settings.resolvedAccent }

    private var hasMetaBadges: Bool {
        post.isPinned
            || (post.isRepostItem && isX)
            || !(post.flairText ?? "").isEmpty
            || post.isNSFW
            || post.isSpoiler
            || isQueued
    }

    private var hasExternalLinkChip: Bool {
        guard post.videoURL == nil, let domain = post.externalLinkDomain else { return false }
        return !domain.isEmpty
    }

    private var shouldBlurMedia: Bool {
        settings.blurSensitiveMedia && post.isSensitive && !isRevealed
    }

    private var isCompactWatch: Bool {
        WKInterfaceDevice.current().screenBounds.height <= 215
    }

    /// Adapts media height dynamically to 40mm/41mm, 44mm/45mm, and 46mm/49mm Ultra watch screens
    /// while preserving breathing room so action bars never clip even with meta badges or link chips.
    private var adaptiveMediaHeight: CGFloat {
        let screenH = WKInterfaceDevice.current().screenBounds.height
        let base: CGFloat
        if screenH <= 215 {
            base = isBigCard ? 78 : 70
        } else if screenH <= 242 {
            base = isBigCard ? 96 : 84
        } else {
            base = isBigCard ? 112 : 94
        }

        var adjustment: CGFloat = 0
        if isBigCard {
            if hasMetaBadges { adjustment += screenH <= 215 ? 8 : 6 }
            if hasExternalLinkChip { adjustment += screenH <= 215 ? 10 : 8 }
        }
        return max(58, base - adjustment)
    }

    private var headlineFont: Font {
        switch settings.textSize {
        case .compact: return .system(size: 13, weight: .semibold)
        case .regular: return .system(size: 14.5, weight: .semibold)
        case .large: return .system(size: 16, weight: .bold)
        }
    }

    private var bodyFont: Font {
        switch settings.textSize {
        case .compact: return .system(size: 12.5, weight: .regular)
        case .regular: return .system(size: 14, weight: .regular)
        case .large: return .system(size: 15.5, weight: .regular)
        }
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: isBigCard ? 5 : 5) {
                if hasMetaBadges {
                    topMetaStrip
                }

                headerRow

                contentBlock
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        triggerDoubleTapLike()
                    }
                    .onTapGesture(count: 1) {
                        triggerHaptic(.click)
                        onOpenDetail()
                    }

                if hasExternalLinkChip, let domain = post.externalLinkDomain {
                    externalLinkChip(domain: domain)
                }

                mediaBlock

                if isBigCard {
                    Spacer(minLength: 2)
                }

                actionBar
                    .layoutPriority(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, isBigCard ? 5 : 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isBigCard ? Color.black : Color(white: 0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(isBigCard ? 0.0 : 0.07),
                                lineWidth: 0.6
                            )
                    )
            )

            if showLikeBurst {
                Image(systemName: isX ? "heart.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(isX ? Color(red: 0.98, green: 0.09, blue: 0.50) : accent)
                    .shadow(color: .black.opacity(0.65), radius: 10)
                    .transition(.scale(scale: 0.45).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: post.id) { _, _ in
            galleryIndex = 0
            isRevealed = false
        }
        .onChange(of: settings.blurSensitiveMedia) { _, shouldBlur in
            if shouldBlur {
                isRevealed = false
            }
        }
    }

    private var topMetaStrip: some View {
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

                if post.isRepostItem && isX {
                    metaBadge(
                        symbol: "arrow.2.squarepath",
                        text: "Reposted",
                        foreground: .secondary,
                        background: Color.white.opacity(0.08)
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
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(white: 0.16)))
                }

                if isQueued {
                    metaBadge(
                        symbol: "clock.badge.checkmark.fill",
                        text: "Queued",
                        foreground: accent,
                        background: accent.opacity(0.18)
                    )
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
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2)
        .background(Capsule().fill(background))
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color(hex: post.avatarColorHex))
                    .frame(width: 22, height: 22)
                Text(post.avatarInitials)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(isX ? post.author : (post.community ?? post.handle))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white.opacity(isRead ? 0.80 : 1.0))
                        .lineLimit(1)

                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(accent)
                    }
                }

                Text(isX ? post.handle : post.author)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                if isRead {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.75))
                        .accessibilityLabel("Read")
                }

                Text(post.relativeTime)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var contentBlock: some View {
        let primaryOpacity: Double = isRead ? 0.74 : 1.0
        let secondaryOpacity: Double = isRead ? 0.62 : 0.85

        if let title = post.title, !title.isEmpty {
            Text(title)
                .font(headlineFont)
                .foregroundStyle(Color.white.opacity(primaryOpacity))
                .lineLimit(post.hasMedia ? (isCompactWatch && hasMetaBadges ? 1 : 2) : 5)
                .fixedSize(horizontal: false, vertical: true)

            if !post.hasMedia && !post.body.isEmpty {
                if shouldBlurMedia {
                    textSpoilerVeil
                } else {
                    Text(post.body)
                        .font(bodyFont)
                        .foregroundStyle(Color.white.opacity(secondaryOpacity))
                        .lineLimit(3)
                }
            }
        } else {
            if !post.hasMedia && shouldBlurMedia {
                textSpoilerVeil
            } else {
                Text(post.body)
                    .font(bodyFont)
                    .foregroundStyle(Color.white.opacity(primaryOpacity))
                    .lineLimit(post.hasMedia ? (isCompactWatch && hasMetaBadges ? 2 : 3) : 7)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var textSpoilerVeil: some View {
        Button {
            triggerHaptic(.click)
            withAnimation(.easeOut(duration: 0.2)) {
                isRevealed = true
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        post.isNSFW
                            ? Color(red: 1.0, green: 0.45, blue: 0.45)
                            : Color(red: 0.98, green: 0.76, blue: 0.28)
                    )
                Text("\(post.isNSFW ? "Sensitive" : "Spoiler") text · Tap to reveal")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(white: 0.14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reveal hidden \(post.isNSFW ? "sensitive" : "spoiler") text")
    }

    private func externalLinkChip(domain: String) -> some View {
        Button {
            triggerHaptic(.click)
            onOpenDetail()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text(domain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(Color(white: 0.14))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("External link \(domain)")
    }

    @ViewBuilder
    private var mediaBlock: some View {
        let images = post.allImageURLs

        if let videoURL = post.videoURL {
            ZStack {
                AutoPlayWatchVideoView(
                    url: videoURL,
                    posterURL: post.imageURL ?? images.first,
                    durationLabel: post.videoDurationLabel,
                    isActive: isActive && !shouldBlurMedia,
                    autoPlay: settings.autoPlayVideos,
                    mutedByDefault: settings.mutedByDefault,
                    mediaQuality: settings.mediaQuality,
                    hapticsEnabled: settings.hapticsEnabled,
                    height: adaptiveMediaHeight,
                    accentColor: accent
                )

                if shouldBlurMedia {
                    sensitiveBlurVeil
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: adaptiveMediaHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if images.count > 1 {
            let safeIdx = min(max(0, galleryIndex), images.count - 1)
            ZStack {
                Button {
                    triggerHaptic(.click)
                    onOpenPhoto(images, safeIdx, post.title ?? post.body)
                } label: {
                    CachedAsyncImage(
                        url: images[safeIdx],
                        maxPixelSize: settings.mediaQuality.cardImageMaxPixels,
                        contentMode: .fill
                    )
                    .id(images[safeIdx].absoluteString)
                    .frame(maxWidth: .infinity)
                    .frame(height: adaptiveMediaHeight)
                    .clipped()
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            if value.translation.width < -22 && safeIdx < images.count - 1 {
                                triggerHaptic(.click)
                                withAnimation(.easeOut(duration: 0.16)) { galleryIndex = safeIdx + 1 }
                            } else if value.translation.width > 22 && safeIdx > 0 {
                                triggerHaptic(.click)
                                withAnimation(.easeOut(duration: 0.16)) { galleryIndex = safeIdx - 1 }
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
                            withAnimation(.easeOut(duration: 0.16)) { galleryIndex = safeIdx - 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(safeIdx > 0 ? .white : .white.opacity(0.35))
                        }
                        .buttonStyle(.plain)

                        Text("\(safeIdx + 1)/\(images.count)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)

                        Button {
                            guard safeIdx < images.count - 1 else { return }
                            triggerHaptic(.click)
                            withAnimation(.easeOut(duration: 0.16)) { galleryIndex = safeIdx + 1 }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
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

                if shouldBlurMedia {
                    sensitiveBlurVeil
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: adaptiveMediaHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if let imageURL = images.first {
            ZStack {
                Button {
                    triggerHaptic(.click)
                    onOpenPhoto([imageURL], 0, post.title ?? post.body)
                } label: {
                    CachedAsyncImage(
                        url: imageURL,
                        maxPixelSize: settings.mediaQuality.cardImageMaxPixels,
                        contentMode: .fill
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: adaptiveMediaHeight)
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

                if shouldBlurMedia {
                    sensitiveBlurVeil
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: adaptiveMediaHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var sensitiveBlurVeil: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            Color.black.opacity(0.68)
            VStack(spacing: 4) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 15, weight: .semibold))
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
                isRevealed = true
            }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Tap to reveal \(post.isNSFW ? "Sensitive" : "Spoiler") media")
    }

    private var actionBar: some View {
        HStack(spacing: 0) {
            if isX {
                actionButton(
                    symbol: "bubble.left",
                    label: SocialPost.formatCount(post.commentCount),
                    tint: .secondary,
                    bounceTrigger: post.commentCount,
                    accessibilityLabel: "Replies, \(post.commentCount)"
                ) {
                    triggerHaptic(.click)
                    onOpenDetail()
                }

                Spacer(minLength: 2)

                actionButton(
                    symbol: "arrow.2.squarepath",
                    label: SocialPost.formatCount(post.repostCount),
                    tint: post.isReposted ? Color(red: 0.0, green: 0.73, blue: 0.49) : .secondary,
                    bounceTrigger: post.isReposted,
                    accessibilityLabel: post.isReposted ? "Undo repost" : "Repost"
                ) {
                    triggerHaptic(.directionUp)
                    onRepost()
                }

                Spacer(minLength: 2)

                actionButton(
                    symbol: post.isLiked ? "heart.fill" : "heart",
                    label: SocialPost.formatCount(post.likeCount),
                    tint: post.isLiked ? Color(red: 0.98, green: 0.09, blue: 0.50) : .secondary,
                    bounceTrigger: post.isLiked,
                    accessibilityLabel: post.isLiked ? "Unlike" : "Like"
                ) {
                    triggerHaptic(.directionUp)
                    onLike()
                }

                Spacer(minLength: 2)

                bookmarkQueueControl(capsuleStyle: false)
            } else {
                HStack(spacing: 2) {
                    Button {
                        triggerHaptic(.directionUp)
                        onLike()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 11, weight: .bold))
                                .symbolEffect(.bounce, value: post.isLiked)
                            Text(SocialPost.formatCount(post.likeCount))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(post.isLiked ? accent : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.isLiked ? "Remove upvote" : "Upvote")

                    Button {
                        triggerHaptic(.directionDown)
                        onDownvote()
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11, weight: .bold))
                            .symbolEffect(.bounce, value: post.isDownvoted)
                            .foregroundStyle(post.isDownvoted ? Color(red: 0.44, green: 0.58, blue: 1.0) : .secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.isDownvoted ? "Remove downvote" : "Downvote")
                }
                .background(Capsule().fill(Color(white: 0.14)))

                Spacer(minLength: 4)

                actionButton(
                    symbol: "bubble.left",
                    label: SocialPost.formatCount(post.commentCount),
                    tint: .secondary,
                    bounceTrigger: post.commentCount,
                    accessibilityLabel: "Comments, \(post.commentCount)"
                ) {
                    triggerHaptic(.click)
                    onOpenDetail()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(white: 0.14)))

                Spacer(minLength: 4)

                bookmarkQueueControl(capsuleStyle: true)
            }
        }
    }

    private func bookmarkQueueControl(capsuleStyle: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(post.isBookmarked ? accent : (isQueued ? accent.opacity(0.88) : .secondary))
                .symbolEffect(.bounce, value: post.isBookmarked)
                .padding(.horizontal, capsuleStyle ? 7 : 6)
                .padding(.vertical, 5)
                .background {
                    if capsuleStyle {
                        Capsule()
                            .fill(Color(white: 0.14))
                            .overlay(
                                Capsule().strokeBorder(
                                    isQueued ? accent.opacity(0.65) : Color.clear,
                                    lineWidth: 0.8
                                )
                            )
                    }
                }

            if isQueued {
                Circle()
                    .fill(accent)
                    .frame(width: 4.5, height: 4.5)
                    .offset(x: capsuleStyle ? -2 : -1, y: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            triggerHaptic(.click)
            onBookmark()
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            triggerHaptic(.directionUp)
            onQueue()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(post.isBookmarked ? "Remove saved post" : "Save offline")
        .accessibilityHint("Long press to \(isQueued ? "remove from" : "add to") read queue")
        .accessibilityAction(named: isQueued ? "Remove from read queue" : "Add to read queue") {
            triggerHaptic(.directionUp)
            onQueue()
        }
    }

    private func actionButton<V: Equatable>(
        symbol: String,
        label: String,
        tint: Color,
        bounceTrigger: V,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .symbolEffect(.bounce, value: bounceTrigger)
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func triggerDoubleTapLike() {
        triggerHaptic(.directionUp)
        if !post.isLiked {
            onLike()
        }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.62)) {
            showLikeBurst = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            withAnimation(.easeOut(duration: 0.2)) {
                showLikeBurst = false
            }
        }
    }

    private func triggerHaptic(_ type: WKHapticType) {
        if settings.hapticsEnabled {
            WKInterfaceDevice.current().play(type)
        }
    }
}
