import SwiftUI
import WatchKit

struct PostDetailWatchView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher

    let postID: String
    @State private var replyText = ""
    @State private var isSending = false
    @State private var zoomPhoto: PhotoURLItem?

    private let quickReplies = ["Great post", "Agreed", "Incredible", "Thanks"]

    private var post: SocialPost? {
        store.posts.first(where: { $0.id == postID }) ?? store.savedPosts.first(where: { $0.id == postID })
    }

    var body: some View {
        NavigationStack {
            if let post {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text(AppBrand.platformName == "X" ? post.author : (post.community ?? post.handle))
                                .font(.footnote.weight(.bold))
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
                                hapticsEnabled: store.settings.hapticsEnabled,
                                height: 112
                            )
                        } else if let imageURL = post.imageURL {
                            Button {
                                zoomPhoto = PhotoURLItem(url: imageURL)
                            } label: {
                                AsyncImage(url: imageURL) { phase in
                                    switch phase {
                                    case .success(let image):
                                        image.resizable().scaledToFill()
                                    default:
                                        Color(white: 0.12)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 112)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Reply / Comment")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            TextField("Dictate or type reply...", text: $replyText)
                                .font(.footnote)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quickReplies, id: \.self) { chip in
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

                        if !post.comments.isEmpty {
                            Divider()
                            Text("Replies (\(post.comments.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            ForEach(post.comments) { comment in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(comment.author)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(AppBrand.accentColor)
                                        Spacer()
                                        Text(comment.relativeTime)
                                            .font(.system(size: 10))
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
                                webLauncher.open(url: webURL, ephemeral: !store.settings.staySignedInWeb)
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
                .sheet(item: $zoomPhoto) { photo in
                    ZoomablePhotoSheet(url: photo.url, caption: post.title ?? post.body)
                }
            } else {
                Text("Post unavailable")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
