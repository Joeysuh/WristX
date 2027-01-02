import SwiftUI
import WatchKit

/// Scroll-safe native List card for 42mm Apple Watch.
/// Zero competing double-tap, drag, or long-press gestures so Digital Crown scrolling and clicks stay rock-solid.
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

    @State private var galleryIndex = 0
    @State private var isRevealed = false

    private var isX: Bool { AppBrand.platformName == "X" }
    private var accent: Color { settings.resolvedAccent }
    private var shouldBlur: Bool { settings.blurSensitiveMedia && post.isSensitive && !isRevealed }
    private var showsMetaBadge: Bool {
        post.isNSFW || post.isSpoiler || post.isPinned || isQueued || (post.isRepostItem && isX) || !(post.flairText ?? "").isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsMetaBadge {
                WatchMetaStrip(post: post, accent: accent, isQueued: isQueued, isX: isX, maxBadges: 2)
            }

            Button {
                WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                onOpenDetail()
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    headerRow
                    contentBlock
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens full thread")

            if post.videoURL == nil, let domain = post.externalLinkDomain, !domain.isEmpty {
                Button {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    onOpenDetail()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "link")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(accent)
                        Text(domain)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.88))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 28)
                    .background(Capsule().fill(Color(white: 0.16)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("External link \(domain)")
            }

            if post.hasMedia {
                WatchPostMediaView(
                    post: post,
                    isActive: isActive,
                    isBlurred: shouldBlur,
                    settings: settings,
                    height: 88,
                    galleryIndex: $galleryIndex,
                    onReveal: { isRevealed = true },
                    onOpenPhoto: onOpenPhoto
                )
            }

            actionBar
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(WatchPalette.surfaceSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                        .allowsHitTesting(false)
                )
        )
        .onChange(of: post.id) { _, _ in galleryIndex = 0; isRevealed = false }
        .onChange(of: settings.blurSensitiveMedia) { _, blur in if blur { isRevealed = false } }
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            WatchAvatar(text: post.avatarInitials, colorHex: post.avatarColorHex, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2.5) {
                    Text(isX ? post.author : (post.community ?? post.handle))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(isRead ? 0.78 : 1.0))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(accent)
                    }
                }
                Text(isX ? post.handle : post.author)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 4)
            HStack(spacing: 2.5) {
                if isRead {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Color.secondary.opacity(0.8))
                        .accessibilityLabel("Read")
                }
                Text(post.relativeTime)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var contentBlock: some View {
        let primaryAlpha = isRead ? 0.76 : 1.0
        if let title = post.title, !title.isEmpty {
            Text(title)
                .font(settings.textSize.cardHeadline)
                .foregroundStyle(Color.white.opacity(primaryAlpha))
                .lineSpacing(1.2)
                .lineLimit(post.hasMedia ? 3 : 5)
            if !post.hasMedia && !post.body.isEmpty {
                if shouldBlur {
                    WatchSpoilerTextBanner(isNSFW: post.isNSFW, onReveal: reveal)
                } else {
                    Text(post.body)
                        .font(settings.textSize.cardBody)
                        .foregroundStyle(Color.white.opacity(isRead ? 0.62 : 0.86))
                        .lineSpacing(1.2)
                        .lineLimit(3)
                }
            }
        } else if !post.hasMedia && shouldBlur {
            WatchSpoilerTextBanner(isNSFW: post.isNSFW, onReveal: reveal)
        } else {
            Text(post.body)
                .font(settings.textSize.cardBody)
                .foregroundStyle(Color.white.opacity(primaryAlpha))
                .lineSpacing(1.2)
                .lineLimit(post.hasMedia ? 3 : 6)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 3) {
            if isX {
                metricButton("bubble.left", count: post.commentCount, tint: Color.secondary, trigger: post.commentCount, a11y: "Replies, \(post.commentCount)") {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    onOpenDetail()
                }
                metricButton(
                    "arrow.2.squarepath",
                    count: post.repostCount,
                    tint: post.isReposted ? WatchPalette.repostGreen : Color.secondary,
                    trigger: post.isReposted,
                    a11y: post.isReposted ? "Undo repost" : "Repost"
                ) {
                    WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled)
                    onRepost()
                }
                metricButton(
                    post.isLiked ? "heart.fill" : "heart",
                    count: post.likeCount,
                    tint: post.isLiked ? WatchPalette.likePink : Color.secondary,
                    trigger: post.isLiked,
                    a11y: post.isLiked ? "Unlike" : "Like"
                ) {
                    WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled)
                    onLike()
                }
            } else {
                metricButton(
                    "arrow.up",
                    count: post.likeCount,
                    tint: post.isLiked ? accent : Color.white,
                    trigger: post.isLiked,
                    a11y: post.isLiked ? "Remove upvote" : "Upvote"
                ) {
                    WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled)
                    onLike()
                }
                iconActionButton(
                    "arrow.down",
                    tint: post.isDownvoted ? WatchPalette.downvoteBlue : Color.secondary,
                    trigger: post.isDownvoted,
                    a11y: post.isDownvoted ? "Remove downvote" : "Downvote"
                ) {
                    WatchHaptic.play(.directionDown, enabled: settings.hapticsEnabled)
                    onDownvote()
                }
                metricButton("bubble.left", count: post.commentCount, tint: Color.secondary, trigger: post.commentCount, a11y: "Comments, \(post.commentCount)") {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    onOpenDetail()
                }
            }
            saveButton
        }
        .padding(.top, 2)
    }

    private func metricButton<V: Equatable>(
        _ symbol: String,
        count: Int,
        tint: Color,
        trigger: V,
        a11y: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .symbolEffect(.bounce, value: trigger)
                Text(SocialPost.formatCount(count))
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .allowsTightening(true)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WatchPalette.surface))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11y)
    }

    private func iconActionButton<V: Equatable>(_ symbol: String, tint: Color, trigger: V, a11y: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .symbolEffect(.bounce, value: trigger)
                .foregroundStyle(tint)
                .frame(width: 30, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WatchPalette.surface))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11y)
    }

    private var saveButton: some View {
        Button {
            WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
            onBookmark()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(post.isBookmarked ? accent : (isQueued ? accent.opacity(0.9) : Color.secondary))
                    .symbolEffect(.bounce, value: post.isBookmarked)
                    .frame(width: 30, minHeight: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WatchPalette.surface))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                if isQueued {
                    Circle().fill(accent).frame(width: 4.5, height: 4.5).padding(4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(post.isBookmarked ? "Remove saved post" : "Save offline")
        .accessibilityAction(named: isQueued ? "Remove from read queue" : "Add to read queue") {
            WatchHaptic.play(.directionUp, enabled: settings.hapticsEnabled)
            onQueue()
        }
    }

    private func reveal() {
        WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
        withAnimation(.easeOut(duration: 0.2)) { isRevealed = true }
    }
}
