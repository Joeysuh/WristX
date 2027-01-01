import SwiftUI
import WatchKit

struct PostDetailWatchView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    let postID: String
    @State private var replyText = ""
    @State private var isSending = false
    @State private var zoomPhoto: PhotoURLItem?

    private var isX: Bool { AppBrand.platformName == "X" }

    private var post: SocialPost? {
        store.findPost(id: postID)
    }

    var body: some View {
        NavigationStack {
            if let post {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: post.avatarColorHex))
                                    .frame(width: 20, height: 20)
                                Text(post.avatarInitials)
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text(isX ? post.author : (post.community ?? post.handle))
                                .font(.footnote.weight(.bold))
                                .lineLimit(1)
                            if post.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(AppBrand.accentColor)
                            }
                            Spacer()
                            Text(post.relativeTime)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if let title = post.title, !title.isEmpty {
                            Text(title)
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !post.body.isEmpty {
                            Text(post.body)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let videoURL = post.videoURL {
                            AutoPlayWatchVideoView(
                                url: videoURL,
                                posterURL: post.imageURL,
                                durationLabel: post.videoDurationLabel,
                                isActive: true,
                                autoPlay: store.settings.autoPlayVideos,
                                mutedByDefault: store.settings.mutedByDefault,
                                mediaQuality: store.settings.mediaQuality,
                                hapticsEnabled: store.settings.hapticsEnabled,
                                height: 112
                            )
                        } else if let imageURL = post.imageURL {
                            Button {
                                zoomPhoto = PhotoURLItem(url: imageURL, caption: post.title ?? post.body)
                            } label: {
                                CachedAsyncImage(
                                    url: imageURL,
                                    maxPixelSize: store.settings.mediaQuality.cardImageMaxPixels,
                                    contentMode: .fill
                                )
                                .frame(maxWidth: .infinity)
                                .frame(height: 112)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Zoom photo")
                        }

                        inlineActionBar(for: post)

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Reply / Comment")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            TextField("Dictate or type reply...", text: $replyText)
                                .font(.footnote)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(store.settings.quickReplies, id: \.self) { chip in
                                        Button(chip) {
                                            replyText = chip
                                            if store.settings.hapticsEnabled {
                                                WKInterfaceDevice.current().play(.click)
                                            }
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
                                    let ok = await store.addComment(postID: post.id, text: replyText)
                                    isSending = false
                                    if ok {
                                        replyText = ""
                                        if store.settings.hapticsEnabled {
                                            WKInterfaceDevice.current().play(.success)
                                        }
                                    } else if store.settings.hapticsEnabled {
                                        WKInterfaceDevice.current().play(.failure)
                                    }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "paperplane.fill")
                                    Text(isSending ? "Sending..." : "Post Reply")
                                }
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity)
                            }
                            .tint(AppBrand.accentColor)
                            .disabled(replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                        }

                        Divider()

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
                            ForEach(post.comments) { comment in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(comment.author)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(AppBrand.accentColor)
                                            .lineLimit(1)
                                        Spacer()
                                        if comment.score > 0 {
                                            Text("\(SocialPost.formatCount(comment.score))")
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(comment.relativeTime)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(comment.text)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.92))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(8)
                                .padding(.leading, CGFloat(min(comment.depth, 2)) * 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(white: 0.1))
                                )
                            }
                        }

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
                    await store.loadComments(for: post.id)
                }
                .sheet(item: $zoomPhoto) { photo in
                    ZoomablePhotoSheet(url: photo.url, caption: photo.caption)
                }
            } else {
                Text("Post unavailable")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func inlineActionBar(for post: SocialPost) -> some View {
        HStack(spacing: 8) {
            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.directionUp) }
                store.toggleLike(postID: post.id)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isX ? (post.isLiked ? "heart.fill" : "heart") : "arrow.up")
                        .symbolEffect(.bounce, value: post.isLiked)
                    Text(SocialPost.formatCount(post.likeCount))
                        .monospacedDigit()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(post.isLiked ? (isX ? Color(red: 0.98, green: 0.09, blue: 0.50) : AppBrand.accentColor) : .white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)

            if isX {
                Button {
                    if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.directionUp) }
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
            } else {
                Button {
                    if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.directionDown) }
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
            }

            Spacer(minLength: 2)

            Button {
                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                store.toggleBookmark(postID: post.id)
            } label: {
                Image(systemName: post.isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .symbolEffect(.bounce, value: post.isBookmarked)
                    .foregroundStyle(post.isBookmarked ? AppBrand.accentColor : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)
        }
    }
}
