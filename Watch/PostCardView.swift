import SwiftUI
import WatchKit

struct PostCardView: View {
    let post: SocialPost
    let isActive: Bool
    let settings: WatchQOLSettings
    let onLike: () -> Void
    let onDownvote: () -> Void
    let onRepost: () -> Void
    let onBookmark: () -> Void
    let onOpenDetail: () -> Void
    let onOpenPhoto: (URL, String) -> Void

    @State private var showLikeBurst = false

    private var isX: Bool { AppBrand.platformName == "X" }
    private var isBigCard: Bool { settings.viewStyle == .bigCard }

    /// Adapts media height dynamically to 40mm/41mm, 44mm/45mm, and 46mm/49mm Ultra watch screens.
    private var adaptiveMediaHeight: CGFloat {
        let screenH = WKInterfaceDevice.current().screenBounds.height
        if screenH <= 215 {
            return isBigCard ? 82 : 72
        } else if screenH <= 242 {
            return isBigCard ? 100 : 86
        } else {
            return isBigCard ? 116 : 96
        }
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
            VStack(alignment: .leading, spacing: isBigCard ? 6 : 5) {
                if post.isRepostItem && isX {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.2.squarepath")
                            .font(.system(size: 9, weight: .semibold))
                        Text("Reposted")
                            .font(.system(size: 9.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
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

                mediaBlock

                if isBigCard {
                    Spacer(minLength: 2)
                }

                actionBar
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
                    .foregroundStyle(isX ? Color(red: 0.98, green: 0.09, blue: 0.50) : AppBrand.accentColor)
                    .shadow(color: .black.opacity(0.65), radius: 10)
                    .transition(.scale(scale: 0.45).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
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
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AppBrand.accentColor)
                    }
                }

                Text(isX ? post.handle : post.author)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(post.relativeTime)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var contentBlock: some View {
        if let title = post.title, !title.isEmpty {
            Text(title)
                .font(headlineFont)
                .foregroundStyle(.white)
                .lineLimit(post.hasMedia ? 2 : 5)
                .fixedSize(horizontal: false, vertical: true)

            if !post.hasMedia && !post.body.isEmpty {
                Text(post.body)
                    .font(bodyFont)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(3)
            }
        } else {
            Text(post.body)
                .font(bodyFont)
                .foregroundStyle(.white)
                .lineLimit(post.hasMedia ? 3 : 7)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var mediaBlock: some View {
        if let videoURL = post.videoURL {
            AutoPlayWatchVideoView(
                url: videoURL,
                posterURL: post.imageURL,
                durationLabel: post.videoDurationLabel,
                isActive: isActive,
                autoPlay: settings.autoPlayVideos,
                mutedByDefault: settings.mutedByDefault,
                mediaQuality: settings.mediaQuality,
                hapticsEnabled: settings.hapticsEnabled,
                height: adaptiveMediaHeight
            )
        } else if let imageURL = post.imageURL {
            Button {
                triggerHaptic(.click)
                onOpenPhoto(imageURL, post.title ?? post.body)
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
        }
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

                Button {
                    triggerHaptic(.click)
                    onBookmark()
                } label: {
                    Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(post.isBookmarked ? AppBrand.accentColor : .secondary)
                        .symbolEffect(.bounce, value: post.isBookmarked)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.isBookmarked ? "Remove bookmark" : "Save offline")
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
                        .foregroundStyle(post.isLiked ? AppBrand.accentColor : .white)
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

                Button {
                    triggerHaptic(.click)
                    onBookmark()
                } label: {
                    Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(post.isBookmarked ? AppBrand.accentColor : .secondary)
                        .symbolEffect(.bounce, value: post.isBookmarked)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(white: 0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.isBookmarked ? "Remove saved post" : "Save offline")
            }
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
