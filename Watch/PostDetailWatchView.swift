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
    private var post: SocialPost? { store.findPost(id: postID) }

    private struct VisibleCommentRow: Identifiable {
        let comment: SocialComment
        let hiddenReplyCount, childReplyCount: Int
        let isCollapsed: Bool
        var id: String { comment.id }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let post {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                postHeader(post)
                                WatchMetaStrip(post: post, accent: accent, isX: isX, maxBadges: 3)

                                if let title = post.title, !title.isEmpty {
                                    Text(title)
                                        .font(store.settings.textSize.readerTitle)
                                        .foregroundStyle(Color.white)
                                        .lineSpacing(1.5)
                                }
                                if !post.body.isEmpty {
                                    if !post.hasMedia && shouldBlur(post) {
                                        WatchSpoilerTextBanner(isNSFW: post.isNSFW) {
                                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                                            withAnimation(.easeOut(duration: 0.2)) { isSensitiveRevealed = true }
                                        }
                                    } else {
                                        markdownText(post.body, font: store.settings.textSize.readerBody)
                                            .foregroundStyle(Color.white.opacity(0.92))
                                            .tint(accent)
                                            .lineSpacing(2)
                                    }
                                }
                                if post.hasMedia {
                                    WatchPostMediaView(
                                        post: post,
                                        isActive: true,
                                        isBlurred: shouldBlur(post),
                                        settings: store.settings,
                                        height: 112,
                                        showSpeedControl: true,
                                        galleryIndex: $detailGalleryIndex,
                                        onReveal: { isSensitiveRevealed = true },
                                        onOpenPhoto: { zoomPhoto = PhotoGalleryItem(urls: $0, initialIndex: $1, caption: $2) }
                                    )
                                }
                                if let externalURL = post.externalLinkURL {
                                    externalLinkCard(externalURL, domain: post.externalLinkDomain)
                                }
                                actionControls(post, scrollProxy: proxy)
                                Divider().opacity(0.45)
                                commentsHeader(post)
                                replyComposer(post).id("replyComposer")
                                commentsList(post, scrollProxy: proxy)
                            }
                            .padding(.horizontal, 5)
                            .padding(.bottom, 16)
                        }
                        .task(id: post.id) {
                            store.markAsRead(postID: post.id)
                            await store.loadComments(for: post.id)
                        }
                        .userActivity("com.wrist.viewpost", isActive: post.webURL != nil) { activity in
                            activity.title = post.title ?? post.author
                            activity.webpageURL = post.webURL
                            activity.isEligibleForHandoff = true
                        }
                    }
                } else {
                    Text("Post unavailable")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            .navigationTitle("Thread")
            .sheet(item: $zoomPhoto) { ZoomablePhotoSheet(urls: $0.urls, initialIndex: $0.initialIndex, caption: $0.caption) }
        }
        .onChange(of: postID) { _, _ in
            detailGalleryIndex = 0
            isSensitiveRevealed = false
            collapsedCommentIDs = []
            replyingToAuthor = nil
        }
        .onDisappear { speech.stop() }
    }

    private func shouldBlur(_ post: SocialPost) -> Bool {
        store.settings.blurSensitiveMedia && post.isSensitive && !isSensitiveRevealed
    }

    private func postHeader(_ post: SocialPost) -> some View {
        HStack(spacing: 6) {
            WatchAvatar(text: post.avatarInitials, colorHex: post.avatarColorHex, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(isX ? post.author : (post.community ?? post.handle))
                        .font(.footnote.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if post.isVerified {
                        Image(systemName: "checkmark.seal.fill").font(.caption2).foregroundStyle(accent)
                    }
                }
                Text(isX ? post.handle : post.author)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 4)
            Text(post.relativeTime)
                .font(.caption2)
                .foregroundStyle(Color.secondary)
                .layoutPriority(1)
        }
    }

    private func externalLinkCard(_ url: URL, domain: String?) -> some View {
        let host = (domain?.isEmpty == false ? domain : nil) ?? url.host ?? url.absoluteString
        return Button {
            webLauncher.open(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "link.circle.fill").font(.system(size: 15)).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Open Article").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white)
                    Text(host).font(.system(size: 9.5)).foregroundStyle(Color.secondary).lineLimit(1).minimumScaleFactor(0.82)
                }
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(WatchPalette.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open article on \(host)")
    }

    // MARK: - 42mm-Safe Action Strip & 2x2 Utility Grid

    private func actionControls(_ post: SocialPost, scrollProxy: ScrollViewProxy) -> some View {
        let queued = store.isQueued(post.id)
        let speaking = speech.isSpeaking(postID: post.id)

        return VStack(spacing: 5) {
            HStack(spacing: 4) {
                engagementPill(
                    isX ? (post.isLiked ? "heart.fill" : "heart") : "arrow.up",
                    label: SocialPost.formatCount(post.likeCount),
                    fg: post.isLiked ? (isX ? WatchPalette.likePink : accent) : Color.white,
                    bg: WatchPalette.surface,
                    trigger: post.isLiked,
                    a11y: isX ? (post.isLiked ? "Unlike" : "Like") : (post.isLiked ? "Remove upvote" : "Upvote")
                ) {
                    WatchHaptic.play(.directionUp, enabled: store.settings.hapticsEnabled)
                    store.toggleLike(postID: post.id)
                }

                if isX {
                    engagementPill(
                        "arrow.2.squarepath",
                        label: SocialPost.formatCount(post.repostCount),
                        fg: post.isReposted ? WatchPalette.repostGreen : Color.secondary,
                        bg: WatchPalette.surface,
                        trigger: post.isReposted,
                        a11y: post.isReposted ? "Undo repost" : "Repost"
                    ) {
                        WatchHaptic.play(.directionUp, enabled: store.settings.hapticsEnabled)
                        store.toggleRepost(postID: post.id)
                    }
                } else {
                    engagementPill(
                        "arrow.down",
                        label: nil,
                        fg: post.isDownvoted ? WatchPalette.downvoteBlue : Color.secondary,
                        bg: WatchPalette.surface,
                        trigger: post.isDownvoted,
                        fixedWidth: 36,
                        a11y: post.isDownvoted ? "Remove downvote" : "Downvote"
                    ) {
                        WatchHaptic.play(.directionDown, enabled: store.settings.hapticsEnabled)
                        store.toggleDownvote(postID: post.id)
                    }
                }

                engagementPill(
                    "arrowshape.turn.up.left.fill",
                    label: "Reply",
                    fg: accentForeground,
                    bg: accent,
                    trigger: false,
                    a11y: "Jump to reply composer"
                ) {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    withAnimation(.easeOut(duration: 0.22)) { scrollProxy.scrollTo("replyComposer", anchor: .top) }
                }
            }

            HStack(spacing: 5) {
                utilityTile(speaking ? "stop.circle.fill" : "speaker.wave.2.fill", label: speaking ? "Stop" : "Listen", active: speaking) {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    speech.toggleSpeak(postID: post.id, text: post.speakableSummary)
                }
                utilityTile(queued ? "clock.badge.checkmark.fill" : "clock.badge.plus", label: queued ? "Queued" : "Queue", active: queued) {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    store.toggleQueue(postID: post.id)
                }
            }

            HStack(spacing: 5) {
                utilityTile(post.isBookmarked ? "bookmark.fill" : "bookmark", label: post.isBookmarked ? "Saved" : "Save", active: post.isBookmarked) {
                    WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                    store.toggleBookmark(postID: post.id)
                }
                if let webURL = post.webURL {
                    utilityTile("safari", label: "Web", active: false) {
                        webLauncher.open(url: webURL, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
                    }
                }
            }
        }
    }

    private func engagementPill<V: Equatable>(
        _ symbol: String,
        label: String?,
        fg: Color,
        bg: Color,
        trigger: V,
        fixedWidth: CGFloat? = nil,
        a11y: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 2.5) {
                Image(systemName: symbol).symbolEffect(.bounce, value: trigger)
                if let label {
                    Text(label)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 3)
            .frame(width: fixedWidth, minHeight: 36)
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
            .background(Capsule().fill(bg))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11y)
    }

    private func utilityTile(_ symbol: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).symbolEffect(.bounce, value: active)
                Text(label).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(active ? accent : Color.white.opacity(0.9))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? accent.opacity(0.18) : WatchPalette.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(active ? accent.opacity(0.55) : Color.clear, lineWidth: 0.7))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Reply Composer & Threaded Replies

    private func commentsHeader(_ post: SocialPost) -> some View {
        HStack {
            Text("Replies (\(post.comments.count))").font(.caption.weight(.semibold)).foregroundStyle(Color.secondary)
            Spacer()
            if store.loadingCommentsForPostID == post.id { ProgressView().scaleEffect(0.6) }
        }
    }

    private func replyComposer(_ post: SocialPost) -> some View {
        let canSend = !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
        return VStack(alignment: .leading, spacing: 6) {
            if let target = replyingToAuthor {
                HStack(spacing: 4) {
                    Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 9)).foregroundStyle(accent)
                    Text("To \(target)").font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                    Spacer(minLength: 2)
                    Button {
                        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                        withAnimation(.easeOut(duration: 0.15)) { replyingToAuthor = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.secondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel reply to \(target)")
                }
                .padding(.leading, 8)
                .background(Capsule().fill(accent.opacity(0.16)))
            }

            HStack(spacing: 6) {
                TextField(replyingToAuthor != nil ? "Reply..." : "Dictate or reply...", text: $replyText)
                    .font(.caption)
                Button {
                    Task {
                        isSending = true
                        let ok = await store.addComment(postID: post.id, text: replyText, replyToAuthor: replyingToAuthor)
                        isSending = false
                        WatchHaptic.play(ok ? .success : .failure, enabled: store.settings.hapticsEnabled)
                        if ok { replyText = ""; replyingToAuthor = nil }
                    }
                } label: {
                    Group {
                        if isSending { ProgressView().scaleEffect(0.6) }
                        else { Image(systemName: "paperplane.fill").font(.system(size: 12, weight: .bold)) }
                    }
                    .foregroundStyle(canSend ? accentForeground : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(canSend ? accent : Color(white: 0.16)))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Post reply")
            }

            if !store.settings.quickReplies.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(store.settings.quickReplies, id: \.self) { chip in
                            Button {
                                replyText = chip
                                WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            } label: {
                                Text(chip)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.9))
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 34)
                                    .background(Capsule().fill(WatchPalette.surface))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func commentsList(_ post: SocialPost, scrollProxy: ScrollViewProxy) -> some View {
        if post.comments.isEmpty {
            Text(store.settings.hasLiveNativeSource ? "No replies loaded yet." : "No replies yet.")
                .font(.caption2)
                .foregroundStyle(Color.secondary)
                .padding(.top, 2)
        } else {
            let rows = visibleCommentRows(for: post.comments)
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    commentRow(row, post: post, showTopDivider: idx > 0 && row.comment.depth == 0, scrollProxy: scrollProxy)
                }
            }
            .padding(.top, 2)
        }
    }

    private func commentRow(_ row: VisibleCommentRow, post: SocialPost, showTopDivider: Bool, scrollProxy: ScrollViewProxy) -> some View {
        let comment = row.comment
        let isOP = (!comment.author.isEmpty && comment.author == post.author) || (!comment.handle.isEmpty && comment.handle == post.handle)
        let palette: [Color] = [accent, .purple, .orange, .mint]
        let barColor = palette[max(0, comment.depth) % palette.count]

        return VStack(alignment: .leading, spacing: 0) {
            if showTopDivider {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5).padding(.bottom, 5)
            }
            VStack(alignment: .leading, spacing: 4) {
                Button { toggleCollapse(comment.id) } label: {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text(comment.author)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(isOP ? accent : Color.white.opacity(0.92))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            if isOP {
                                Text("OP")
                                    .font(.system(size: 7.5, weight: .heavy))
                                    .foregroundStyle(accentForeground)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(Capsule().fill(accent))
                            }
                            Spacer(minLength: 2)
                            if row.isCollapsed {
                                HStack(spacing: 2) {
                                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                                    Text(row.hiddenReplyCount > 0 ? "+\(row.hiddenReplyCount)" : "Hidden")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .monospacedDigit()
                                }
                                .foregroundStyle(barColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(barColor.opacity(0.18)))
                            } else {
                                Text(comment.relativeTime).font(.system(size: 9)).foregroundStyle(Color.secondary)
                            }
                        }
                        if !row.isCollapsed {
                            markdownText(comment.text, font: store.settings.textSize.commentBody)
                                .foregroundStyle(Color.white.opacity(0.92))
                                .tint(accent)
                                .lineSpacing(1.3)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAction(named: row.isCollapsed ? "Expand thread" : "Collapse thread") { toggleCollapse(comment.id) }

                if !row.isCollapsed {
                    HStack(spacing: 10) {
                        Button {
                            WatchHaptic.play(.directionUp, enabled: store.settings.hapticsEnabled)
                            store.toggleCommentLike(postID: post.id, commentID: comment.id)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: isX ? (comment.isLiked ? "heart.fill" : "heart") : "arrow.up")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .symbolEffect(.bounce, value: comment.isLiked)
                                Text(SocialPost.formatCount(comment.score)).font(.system(size: 10, weight: .semibold)).monospacedDigit()
                            }
                            .foregroundStyle(comment.isLiked ? (isX ? WatchPalette.likePink : accent) : Color.secondary)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(comment.isLiked ? "Remove like on comment" : "Like comment")

                        Button {
                            WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
                            withAnimation(.easeOut(duration: 0.16)) { replyingToAuthor = comment.author }
                            withAnimation(.easeOut(duration: 0.24)) { scrollProxy.scrollTo("replyComposer", anchor: .top) }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrowshape.turn.up.left").font(.system(size: 9.5, weight: .semibold))
                                Text("Reply").font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(Color.secondary)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Reply to \(comment.author)")

                        Spacer(minLength: 2)
                        if row.childReplyCount > 0 {
                            Button { toggleCollapse(comment.id) } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color.secondary.opacity(0.75))
                                    .frame(width: 32, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Collapse \(row.childReplyCount) replies")
                        }
                    }
                }
            }
            .padding(.leading, 9)
            .padding(.trailing, 4)
            .padding(.vertical, row.isCollapsed ? 6 : 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(row.isCollapsed ? Color(white: 0.08) : Color.clear))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.25, style: .continuous)
                    .fill(barColor)
                    .frame(width: 2.5)
                    .padding(.vertical, 3)
                    .padding(.leading, 2)
            }
            .padding(.leading, CGFloat(min(comment.depth, 3)) * 6)
        }
    }

    private func visibleCommentRows(for comments: [SocialComment]) -> [VisibleCommentRow] {
        var rows: [VisibleCommentRow] = []
        var i = 0
        while i < comments.count {
            let current = comments[i]
            var scan = i + 1
            while scan < comments.count && comments[scan].depth > current.depth { scan += 1 }
            let descendants = scan - (i + 1)
            let collapsed = collapsedCommentIDs.contains(current.id)
            rows.append(.init(comment: current, hiddenReplyCount: collapsed ? descendants : 0, childReplyCount: descendants, isCollapsed: collapsed))
            i = collapsed ? scan : i + 1
        }
        return rows
    }

    private func toggleCollapse(_ id: String) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        withAnimation(.easeInOut(duration: 0.18)) {
            if !collapsedCommentIDs.insert(id).inserted { collapsedCommentIDs.remove(id) }
        }
    }

    @ViewBuilder
    private func markdownText(_ raw: String, font: Font) -> some View {
        if let md = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            Text(md).font(font)
        } else {
            Text(raw).font(font)
        }
    }
}
