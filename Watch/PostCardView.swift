import SwiftUI
import WatchKit

struct PostCardView: View {
    let post: SocialPost
    let isActive: Bool
    var isRead = false
    var isQueued = false
    let settings: WatchQOLSettings
    let onLike: () -> Void
    let onDownvote: () -> Void
    let onRepost: () -> Void
    let onBookmark: () -> Void
    var onQueue: () -> Void = {}
    let onOpenDetail: () -> Void
    let onOpenPhoto: ([URL], Int, String) -> Void

    @State private var showLikeBurst = false
    @State private var galleryIndex = 0
    @State private var isRevealed = false

    private var isX: Bool { AppBrand.platformName == "X" }
    private var isBigCard: Bool { settings.viewStyle == .bigCard }
    private var accent: Color { settings.resolvedAccent }
    private var shouldBlur: Bool { settings.blurSensitiveMedia && post.isSensitive && !isRevealed }
    private var isCompactWatch: Bool { WKInterfaceDevice.current().screenBounds.height <= 215 }
    private var showsMetaBadge: Bool {
        post.isNSFW || post.isSpoiler || post.isPinned || isQueued || (post.isRepostItem && isX) || !(post.flairText ?? "").isEmpty
    }
    private var hasExternalLink: Bool { post.videoURL == nil && !(post.externalLinkDomain ?? "").isEmpty }

    /// Adapts hero media height for 40/41mm, 44/45mm, and 46/49mm Ultra screens without clipping action bars.
    private var mediaHeight: CGFloat {
        let h = WKInterfaceDevice.current().screenBounds.height
        let base: CGFloat = h <= 215 ? (isBigCard ? 88 : 74) : (h <= 242 ? (isBigCard ? 106 : 88) : (isBigCard ? 124 : 98))
        let trim: CGFloat = isBigCard ? ((showsMetaBadge ? (h <= 215 ? 8 : 6) : 0) + (hasExternalLink ? (h <= 215 ? 9 : 7) : 0)) : 0
        return max(62, base - trim)
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: isBigCard ? 4 : 5) {
                if showsMetaBadge {
                    WatchMetaStrip(post: post, accent: accent, isQueued: isQueued, isX: isX, maxBadges: 2)
                }
                headerRow

                contentBlock
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { triggerDoubleTapLike() }
                    .onTapGesture(count: 1) { WatchHaptic.play(.click, enabled: settings.hapticsEnabled); onOpenDetail() }

                if hasExternalLink, let domain = post.externalLinkDomain {
                    Button { WatchHaptic.play(.click, enabled: settings.hapticsEnabled); onOpenDetail() } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "link").font(.system(size: 8, weight: .semibold)).foregroundStyle(accent)
                            Text(domain).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.84)).lineLimit(1)
                        }
                        .padding(.horizontal, 6.5).padding(.vertical, 2)
                        .background(Capsule().fill(Color(white: 0.13)))
                    }
                    .buttonStyle(.plain).accessibilityLabel("External link \(domain)")
                }

                if post.hasMedia {
                    WatchPostMediaView(
                        post: post, isActive: isActive, isBlurred: shouldBlur, settings: settings,
                        height: mediaHeight, galleryIndex: $galleryIndex, onReveal: { isRevealed = true }, onOpenPhoto: onOpenPhoto
                    )
                }
                if isBigCard { Spacer(minLength: 1) }
                actionBar.layoutPriority(1)
            }
            .padding(.horizontal, 8).padding(.vertical, isBigCard ? 4 : 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isBigCard ? Color.black : Color(white: 0.08))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(isBigCard ? 0 : 0.07), lineWidth: 0.5))
            )

            if showLikeBurst {
                Image(systemName: isX ? "heart.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(isX ? WatchPalette.likePink : accent)
                    .shadow(color: .black.opacity(0.65), radius: 10)
                    .transition(.scale(scale: 0.45).combined(with: .opacity)).allowsHitTesting(false)
            }
        }
        .onChange(of: post.id) { _, _ in galleryIndex = 0; isRevealed = false }
        .onChange(of: settings.blurSensitiveMedia) { _, blur in if blur { isRevealed = false } }
    }

    private var headerRow: some View {
        HStack(spacing: 5.5) {
            WatchAvatar(text: post.avatarInitials, colorHex: post.avatarColorHex, size: isBigCard ? 21 : 20)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2.5) {
                    Text(isX ? post.author : (post.community ?? post.handle))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(isRead ? 0.78 : 1.0)).lineLimit(1)
                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 9.5)).foregroundStyle(accent)
                    }
                }
                Text(isX ? post.handle : post.author).font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 3)
            HStack(spacing: 2.5) {
                if isRead {
                    Image(systemName: "checkmark").font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.secondary.opacity(0.75)).accessibilityLabel("Read")
                }
                Text(post.relativeTime).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var contentBlock: some View {
        let primaryAlpha = isRead ? 0.74 : 1.0
        if let title = post.title, !title.isEmpty {
            Text(title).font(settings.textSize.cardHeadline).foregroundStyle(Color.white.opacity(primaryAlpha))
                .lineSpacing(1.2).lineLimit(post.hasMedia ? (isCompactWatch && showsMetaBadge ? 1 : 2) : 5)
                .fixedSize(horizontal: false, vertical: true)
            if !post.hasMedia && !post.body.isEmpty {
                if shouldBlur {
                    WatchSpoilerTextBanner(isNSFW: post.isNSFW, onReveal: reveal)
                } else {
                    Text(post.body).font(settings.textSize.cardBody)
                        .foregroundStyle(Color.white.opacity(isRead ? 0.60 : 0.84)).lineSpacing(1.2).lineLimit(3)
                }
            }
        } else if !post.hasMedia && shouldBlur {
            WatchSpoilerTextBanner(isNSFW: post.isNSFW, onReveal: reveal)
        } else {
            Text(post.body).font(settings.textSize.cardBody).foregroundStyle(Color.white.opacity(primaryAlpha))
                .lineSpacing(1.2).lineLimit(post.hasMedia ? (isCompactWatch && showsMetaBadge ? 2 : 3) : 7)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 0) {
            if isX {
                metricButton("bubble.left", count: post.commentCount, tint: .secondary, trigger: post.commentCount, a11y: "Replies, \(post.commentCount)") {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled); onOpenDetail()
                }
                Spacer(minLength: 2)
                metricButton("arrow.2.squarepath", count: post.repostCount, tint: post.isReposted ? WatchPalette.repostGreen : .secondary,
                             trigger: post.isReposted, a11y: post.isReposted ? "Undo repost" : "Repost") {
                    WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled); onRepost()
                }
                Spacer(minLength: 2)
                metricButton(post.isLiked ? "heart.fill" : "heart", count: post.likeCount, tint: post.isLiked ? WatchPalette.likePink : .secondary,
                             trigger: post.isLiked, a11y: post.isLiked ? "Unlike" : "Like") {
                    WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled); onLike()
                }
                Spacer(minLength: 2)
                bookmarkQueueControl(capsule: false)
            } else {
                HStack(spacing: 1) {
                    Button { WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled); onLike() } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.up").font(.system(size: 10.5, weight: .bold)).symbolEffect(.bounce, value: post.isLiked)
                            Text(SocialPost.formatCount(post.likeCount)).font(.system(size: 10.5, weight: .semibold))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                        }
                        .foregroundStyle(post.isLiked ? accent : .white)
                        .padding(.leading, 6).padding(.trailing, 4).frame(minHeight: 24)
                    }
                    .buttonStyle(.plain).accessibilityLabel(post.isLiked ? "Remove upvote" : "Upvote")

                    Button { WatchHaptic.play(.directionDown, enabled: settings.hapticsEnabled); onDownvote() } label: {
                        Image(systemName: "arrow.down").font(.system(size: 10.5, weight: .bold)).symbolEffect(.bounce, value: post.isDownvoted)
                            .foregroundStyle(post.isDownvoted ? WatchPalette.downvoteBlue : .secondary)
                            .padding(.leading, 2).padding(.trailing, 6).frame(minHeight: 24)
                    }
                    .buttonStyle(.plain).accessibilityLabel(post.isDownvoted ? "Remove downvote" : "Downvote")
                }
                .background(Capsule().fill(WatchPalette.surface))
                Spacer(minLength: 3)
                metricButton("bubble.left", count: post.commentCount, tint: .secondary, trigger: post.commentCount, a11y: "Comments, \(post.commentCount)", pill: true) {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled); onOpenDetail()
                }
                Spacer(minLength: 3)
                bookmarkQueueControl(capsule: true)
            }
        }
        .frame(minHeight: 25)
    }

    private func metricButton<V: Equatable>(
        _ symbol: String, count: Int, tint: Color, trigger: V, a11y: String, pill: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 2.5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).symbolEffect(.bounce, value: trigger)
                Text(SocialPost.formatCount(count)).font(.system(size: 10, weight: .medium))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
            }
            .foregroundStyle(tint).padding(.horizontal, pill ? 7 : 3).frame(minHeight: 24)
            .background { if pill { Capsule().fill(WatchPalette.surface) } }
        }
        .buttonStyle(.plain).accessibilityLabel(a11y)
    }

    private func bookmarkQueueControl(capsule: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(post.isBookmarked ? accent : (isQueued ? accent.opacity(0.9) : .secondary))
                .symbolEffect(.bounce, value: post.isBookmarked)
                .padding(.horizontal, capsule ? 7.5 : 5).frame(minHeight: 24)
                .background {
                    if capsule {
                        Capsule().fill(WatchPalette.surface)
                            .overlay(Capsule().strokeBorder(isQueued ? accent.opacity(0.65) : .clear, lineWidth: 0.75))
                    }
                }
            if isQueued {
                Circle().fill(accent).frame(width: 4.5, height: 4.5).offset(x: capsule ? -2 : -1, y: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { WatchHaptic.play(.click, enabled: settings.hapticsEnabled); onBookmark() }
        .onLongPressGesture(minimumDuration: 0.45) { WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled); onQueue() }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(post.isBookmarked ? "Remove saved post" : "Save offline")
        .accessibilityHint("Long press to \(isQueued ? "remove from" : "add to") read queue")
        .accessibilityAction(named: isQueued ? "Remove from read queue" : "Add to read queue") {
            WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled); onQueue()
        }
    }

    private func reveal() {
        WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
        withAnimation(.easeOut(duration: 0.2)) { isRevealed = true }
    }

    private func triggerDoubleTapLike() {
        WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled)
        if !post.isLiked { onLike() }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.62)) { showLikeBurst = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            withAnimation(.easeOut(duration: 0.2)) { showLikeBurst = false }
        }
    }
}
