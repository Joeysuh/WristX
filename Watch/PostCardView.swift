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
    let onOpenPhoto: (URL) -> Void

    private var isX: Bool { AppBrand.platformName == "X" }
    private var isBigCard: Bool { settings.viewStyle == .bigCard }

    private var headlineFont: Font {
        switch settings.textSize {
        case .compact: return .system(size: 13, weight: .semibold)
        case .regular: return .system(size: 14.5, weight: .semibold)
        case .large: return .system(size: 16.5, weight: .bold)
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
        VStack(alignment: .leading, spacing: isBigCard ? 7 : 5) {
            headerRow

            contentBlock
                .contentShape(Rectangle())
                .onTapGesture {
                    triggerHaptic()
                    onOpenDetail()
                }

            mediaBlock

            if isBigCard {
                Spacer(minLength: 2)
            }

            actionBar
        }
        .padding(.horizontal, 8)
        .padding(.vertical, isBigCard ? 6 : 8)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isBigCard ? Color.black : Color(white: 0.08))
        )
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(colorFromHex(post.avatarColorHex))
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
                hapticsEnabled: settings.hapticsEnabled,
                height: isBigCard ? 96 : 84
            )
        } else if let imageURL = post.imageURL {
            Button {
                triggerHaptic()
                onOpenPhoto(imageURL)
            } label: {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        ZStack {
                            Color(white: 0.12)
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        }
                    default:
                        ZStack {
                            Color(white: 0.1)
                            ProgressView()
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: isBigCard ? 96 : 84)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 0) {
            if isX {
                actionButton(
                    symbol: "bubble.left",
                    label: SocialPost.formatCount(post.commentCount),
                    tint: .secondary
                ) {
                    triggerHaptic()
                    onOpenDetail()
                }

                Spacer(minLength: 2)

                actionButton(
                    symbol: "arrow.2.squarepath",
                    label: SocialPost.formatCount(post.repostCount),
                    tint: post.isReposted ? Color(red: 0.0, green: 0.73, blue: 0.49) : .secondary
                ) {
                    triggerHaptic()
                    onRepost()
                }

                Spacer(minLength: 2)

                actionButton(
                    symbol: post.isLiked ? "heart.fill" : "heart",
                    label: SocialPost.formatCount(post.likeCount),
                    tint: post.isLiked ? Color(red: 0.98, green: 0.09, blue: 0.50) : .secondary
                ) {
                    triggerHaptic()
                    onLike()
                }

                Spacer(minLength: 2)

                Button {
                    triggerHaptic()
                    onBookmark()
                } label: {
                    Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(post.isBookmarked ? AppBrand.accentColor : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 2) {
                    Button {
                        triggerHaptic()
                        onLike()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 11, weight: .bold))
                            Text(SocialPost.formatCount(post.likeCount))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(post.isLiked ? AppBrand.accentColor : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)

                    Button {
                        triggerHaptic()
                        onDownvote()
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(post.isDownvoted ? Color(red: 0.44, green: 0.58, blue: 1.0) : .secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
                .background(Capsule().fill(Color(white: 0.14)))

                Spacer(minLength: 4)

                actionButton(
                    symbol: "bubble.left",
                    label: SocialPost.formatCount(post.commentCount),
                    tint: .secondary
                ) {
                    triggerHaptic()
                    onOpenDetail()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(white: 0.14)))

                Spacer(minLength: 4)

                Button {
                    triggerHaptic()
                    onBookmark()
                } label: {
                    Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(post.isBookmarked ? AppBrand.accentColor : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(white: 0.14)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func actionButton(symbol: String, label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func triggerHaptic() {
        if settings.hapticsEnabled {
            WKInterfaceDevice.current().play(.click)
        }
    }

    private func colorFromHex(_ hex: String) -> Color {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
