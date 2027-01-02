import AVKit
import SwiftUI
import UIKit

enum CompanionFeedSurface: String, CaseIterable {
    case cards
    case safari
    case isolated
}

private struct SelectedPostRef: Identifiable {
    let id: String
}

struct CompanionFeedPreviewView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var webController: LiveWebController
    @ObservedObject private var speech = SpeechManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @Binding var feedSurface: CompanionFeedSurface
    let sessionResetNonce: Int
    var onOpenInSafari: (URL) -> Void
    var onShowSignIn: () -> Void = {}
    var onOpenStudio: () -> Void = {}
    var onOpenAccounts: () -> Void = {}
    var onSwitchAccount: (UUID) -> Void = { _ in }

    @State private var quickLinkInput = ""
    @State private var activeCommentPost: SelectedPostRef?
    @State private var showingComposeSheet = false

    private var theme: AccentTheme { AccentTheme(preset: store.settings.accentPreset, scheme: colorScheme) }
    private var resolvedSurface: CompanionFeedSurface { feedSurface }
    private var isShowingSafariHub: Bool { resolvedSurface == .safari }
    private var isShowingIsolated: Bool { resolvedSurface == .isolated }
    private var isShowingCards: Bool { resolvedSurface == .cards }

    private var activeURL: URL? { webController.currentURL ?? store.activeChannel.webURL }
    private var activeURLString: String { activeURL?.absoluteString ?? AppBrand.primaryWebURLString }
    private var canCaptureCurrentPage: Bool {
        SafariBrowserView.safeWebURL(from: activeURL) != nil
    }

    private var activePageTitle: String {
        let trimmed = webController.pageTitle.trimmed
        return trimmed.isEmpty ? store.activeChannel.title : trimmed
    }

    private var isCurrentPageQueued: Bool {
        store.queuedPosts.contains { $0.webURLString.caseInsensitiveCompare(activeURLString) == .orderedSame }
    }

    private var isCurrentPageSaved: Bool {
        store.savedPosts.contains { $0.webURLString.caseInsensitiveCompare(activeURLString) == .orderedSame }
    }

    private var initialWebURL: URL {
        store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) ?? URL(string: "about:blank")!
    }

    private var liveSessionID: String {
        LiveWebController.sessionKey(accountID: store.storageAccountID, isEphemeral: store.shouldUseEphemeralWebSession, nonce: sessionResetNonce)
    }

    private var popupBinding: Binding<PopupWebSession?> {
        Binding(
            get: { webController.activePopup },
            set: { if $0 == nil { webController.dismissPopup() } }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isShowingIsolated {
                    progressLine
                }
                if !isShowingSafariHub {
                    channelStrip.background(Color(.systemBackground))
                    if isShowingIsolated {
                        liveWatchSyncBanner
                    } else if isShowingCards && !store.isWebSignedIn && store.posts.isEmpty {
                        nativeSignInPromptBanner
                    }
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
                }

                switch resolvedSurface {
                case .cards:
                    nativeCardsContent
                case .safari:
                    safariHubContent
                case .isolated:
                    liveWebContent
                }
            }
            .background(isShowingIsolated ? Color(.systemBackground) : Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { leadingToolbarControls }
                ToolbarItem(placement: .principal) { modeToggle }
                ToolbarItem(placement: .topBarTrailing) { trailingToolbarControls }
            }
            .sheet(item: popupBinding) { session in
                PopupWebSheetView(session: session, theme: theme) {
                    webController.dismissPopup(session.webView)
                }
            }
            .sheet(item: $activeCommentPost) { ref in
                CompanionCommentsSheet(postID: ref.id, theme: theme, onOpenURL: onOpenInSafari)
            }
            .sheet(isPresented: $showingComposeSheet) {
                CompanionComposeSheet(theme: theme)
            }
            .onAppear {
                if isShowingIsolated {
                    webController.checkAuthCookies()
                    webController.triggerImmediateExtract()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && isShowingIsolated {
                    webController.checkAuthCookies()
                    webController.triggerImmediateExtract()
                }
            }
            .onChange(of: feedSurface) { _, newSurface in
                if newSurface == .isolated {
                    webController.checkAuthCookies()
                    webController.triggerImmediateExtract()
                }
            }
        }
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        Haptics.fire(style, enabled: store.settings.hapticsEnabled)
    }

    // MARK: - Navigation Bar (Sized for 375pt iPhone Width Without Overflow)

    private var leadingToolbarControls: some View {
        HStack(spacing: 4) {
            Button {
                haptic()
                if let home = store.channels.first {
                    openChannel(home)
                } else if let homeURL = URL(string: AppBrand.primaryWebURLString) {
                    webController.load(homeURL)
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(AppBrand.isMicroblog ? Color.black : AppBrand.accentColor)
                        .frame(width: 24, height: 24)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                    BrandMarkView(size: 13)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(AppBrand.appName) Home")

            if isShowingIsolated && webController.canGoBack {
                toolbarIcon("chevron.left", width: 22, label: "Back") { webController.goBack() }
            }
            if isShowingCards {
                toolbarIcon("arrow.clockwise", width: 22, label: "Refresh Feed") {
                    Task { await store.refreshFeed() }
                }
                .disabled(store.isLoading)
            } else if isShowingIsolated {
                toolbarIcon("arrow.clockwise", width: 22, label: "Reload & Sync to Watch") {
                    webController.reload()
                }
            }
        }
    }

    private var modeToggle: some View {
        HStack(spacing: 2) {
            modeChip("Live \(AppBrand.platformName)", active: isShowingIsolated) {
                haptic()
                withAnimation(.easeInOut(duration: 0.18)) { feedSurface = .isolated }
            }
            modeChip("Watch Feed", active: isShowingCards) {
                haptic()
                webController.triggerImmediateExtract()
                withAnimation(.easeInOut(duration: 0.18)) { feedSurface = .cards }
            }
        }
        .padding(2)
        .background(Capsule().fill(Color(.tertiarySystemFill)))
        .fixedSize()
    }

    private func modeChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(active ? theme.pillFill : Color.clear))
                .foregroundStyle(active ? theme.pillForeground : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private var trailingToolbarControls: some View {
        HStack(spacing: 5) {
            if isShowingIsolated {
                toolbarIcon(
                    "applewatch.radiowaves.left.and.right",
                    width: 24,
                    tint: store.posts.isEmpty ? Color.primary : Color.green,
                    label: "Sync Feed to Apple Watch",
                    style: .medium
                ) {
                    webController.triggerImmediateExtract()
                    store.persistAndSync(immediate: true)
                    store.pushLiveFeedMessageToWatchIfReachable()
                    store.showToast(store.posts.isEmpty ? "Sign in & scroll to capture feed" : "Synced \(store.posts.count) posts to Apple Watch", isError: false)
                }

                toolbarIcon(
                    isCurrentPageQueued ? "clock.badge.checkmark.fill" : "clock.badge.plus",
                    width: 22,
                    tint: isCurrentPageQueued ? theme.tint : Color.primary,
                    label: isCurrentPageQueued ? "In Apple Watch Queue" : "Send Page to Watch Queue"
                ) {
                    store.queueWebPage(title: activePageTitle, urlString: activeURLString)
                }
                .disabled(!canCaptureCurrentPage)
            }
            activeAccountMenu
        }
    }

    private var liveWatchSyncBanner: some View {
        let signedIn = webController.isSignedIn || store.isWebSignedIn
        let handle = webController.detectedHandle.trimmed.isEmpty ? (store.activeAccount?.handle.trimmed ?? "") : webController.detectedHandle.trimmed
        return HStack(spacing: 8) {
            if signedIn {
                Circle().fill(Color.green).frame(width: 7, height: 7)
                Text(handle.isEmpty
                     ? (store.posts.isEmpty ? "Signed in · Loading feed for Watch..." : "Watch synced · \(store.posts.count) posts")
                     : "\(handle) · \(store.posts.count) posts on Watch")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    haptic(.medium)
                    webController.triggerImmediateExtract()
                    store.persistAndSync(immediate: true)
                    store.pushLiveFeedMessageToWatchIfReachable()
                    store.showToast(store.posts.isEmpty ? "Scroll your feed to capture posts" : "Pushed \(store.posts.count) posts to Watch", isError: false)
                } label: {
                    TagPill(text: "Sync Watch", systemImage: "applewatch", tint: .green)
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "person.badge.key.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.tint)
                Text("Sign in with username/email & password to sync to Watch")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    haptic()
                    onShowSignIn()
                } label: {
                    TagPill.accent("Sign In", theme: theme)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.85))
    }

    private var nativeSignInPromptBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "applewatch.radiowaves.left.and.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.tint)
            Text("Sign in to \(AppBrand.platformName) to load your real feed on iPhone & Watch")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                haptic()
                onShowSignIn()
            } label: {
                TagPill.accent("Sign In", theme: theme)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.85))
    }

    private func toolbarIcon(
        _ systemImage: String,
        width: CGFloat,
        tint: Color = .primary,
        label: String,
        style: UIImpactFeedbackGenerator.FeedbackStyle = .light,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            haptic(style)
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: width, height: 28)
        }
        .accessibilityLabel(label)
    }

    private var activeAccountMenu: some View {
        Menu {
            if !store.accounts.isEmpty {
                Section("Accounts") {
                    ForEach(store.accounts) { account in
                        Button {
                            haptic()
                            onSwitchAccount(account.id)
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
            }
            Button {
                haptic()
                onShowSignIn()
            } label: {
                Label("Sign In to \(AppBrand.platformName)", systemImage: "person.crop.circle.badge.checkmark")
            }
            Button(action: onOpenAccounts) {
                Label("Accounts & Search", systemImage: "person.2.circle")
            }
            if isShowingCards && !AppBrand.isMicroblog {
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
            if let active = store.activeAccount {
                HStack(spacing: 3) {
                    AvatarBadge(initials: active.badgeInitial, colorHex: active.colorHex, size: 22)
                        .overlay(alignment: .bottomTrailing) {
                            if active.isSignedInAccount {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
                                    .offset(x: 1, y: 1)
                            }
                        }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.secondary)
                }
                .padding(.leading, 2)
                .padding(.trailing, 4)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(.secondarySystemGroupedBackground)))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6))
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.tint)
                    .frame(width: 28, height: 28)
            }
        }
        .accessibilityLabel(store.activeAccount.map { "Account menu, \($0.label)" } ?? "Sign in and account menu")
    }

    // MARK: - Optional Web / Safari Hub

    private var safariHubContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                heroLaunchCard
                pinnedFeedsCard
                watchQueueLinkCard
                watchSyncCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var heroLaunchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(AppBrand.isMicroblog ? Color.black : AppBrand.accentColor)
                        .frame(width: 46, height: 46)
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
                    BrandMarkView(size: 24)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(AppBrand.appName).font(.title3.weight(.bold))
                        TagPill(text: "Open Web", systemImage: "safari.fill", tint: theme.tint)
                    }
                    Text("Open \(AppBrand.platformName) in Apple In-App Safari")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
            }

            Text("Need full web settings or profile management? Launch \(AppBrand.platformName) in Safari anytime, or switch back to Feed for the native app experience.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                Button {
                    haptic(.medium)
                    if let url = store.activeChannel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                        onOpenInSafari(url)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "safari.fill").font(.subheadline.weight(.semibold))
                        Text("Open \(store.activeChannel.title) on Web").font(.subheadline.weight(.bold))
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(theme.pillFill))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.pillBorder, lineWidth: 0.75))
                    .foregroundStyle(theme.pillForeground)
                }
                .buttonStyle(.plain)

                Button {
                    haptic()
                    onShowSignIn()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark").font(.subheadline.weight(.semibold))
                        Text("Sign In & Sync to Apple Watch").font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "applewatch").font(.caption.weight(.semibold)).foregroundStyle(Color.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(.tertiarySystemFill)))
                    .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    private var pinnedFeedsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(AppBrand.isMicroblog ? "Pinned X Feeds" : "Pinned Subreddits")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    haptic()
                    onOpenStudio()
                } label: {
                    Text("Manage")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.tint)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(Array(store.channels.enumerated()), id: \.element.id) { idx, channel in
                if idx > 0 {
                    Divider().padding(.leading, 48)
                }
                Button {
                    haptic()
                    store.activeChannel = channel
                    if let url = channel.webURL ?? URL(string: AppBrand.primaryWebURLString) {
                        onOpenInSafari(url)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: channel.symbolName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(channel.id == store.activeChannel.id ? theme.tint : Color.secondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(channel.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                            Text(channel.webURLString)
                                .font(.caption2)
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.secondary.opacity(0.75))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 4)
        .cardSurface(cornerRadius: 18)
    }

    private var watchQueueLinkCard: some View {
        let hasText = !quickLinkInput.trimmed.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "applewatch.and.arrow.forward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.tint)
                Text("Send Link to Apple Watch")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !store.queuedPosts.isEmpty {
                    TagPill(text: "\(store.queuedPosts.count) queued", tint: theme.tint)
                }
            }

            HStack(spacing: 8) {
                TextField("Paste \(AppBrand.platformName) post URL...", text: $quickLinkInput)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.send)
                    .onSubmit { sendQuickLink(toQueue: true) }
                if hasText {
                    Button { quickLinkInput = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(.tertiarySystemFill)))

            HStack(spacing: 8) {
                Button {
                    haptic(.medium)
                    sendQuickLink(toQueue: true)
                } label: {
                    Label(hasText ? "Send to Watch" : "Paste & Send to Watch", systemImage: "applewatch")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.pillFill))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.pillBorder, lineWidth: 0.7))
                        .foregroundStyle(theme.pillForeground)
                }
                .buttonStyle(.plain)

                Button {
                    haptic()
                    sendQuickLink(toQueue: false)
                } label: {
                    Label("Save", systemImage: "bookmark")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(.tertiarySystemFill)))
                        .foregroundStyle(Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    private var watchSyncCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "applewatch")
                .font(.title3.weight(.semibold))
                .foregroundStyle(theme.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Apple Watch Companion").font(.subheadline.weight(.semibold))
                    TagPill(text: store.syncStatus, tint: store.syncStatus == "Synced" ? .green : theme.tint)
                }
                Text("On your Apple Watch, tap Open \(AppBrand.platformName) or Sign In to browse and stay signed in directly on your wrist.")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .cardSurface(cornerRadius: 16)
    }

    private func sendQuickLink(toQueue: Bool) {
        let raw = quickLinkInput.trimmed.isEmpty ? (UIPasteboard.general.string?.trimmed ?? "") : quickLinkInput.trimmed
        guard let url = SafariBrowserView.safeWebURL(from: URL(string: raw)) else {
            store.showToast("Copy or paste a valid https:// link first", isError: true)
            return
        }
        let pathLabel = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let title = pathLabel.isEmpty ? (url.host ?? AppBrand.platformName) : pathLabel
        if toQueue {
            store.queueWebPage(title: title, urlString: url.absoluteString)
        } else {
            store.saveWebPage(title: title, urlString: url.absoluteString)
        }
        quickLinkInput = ""
    }

    // MARK: - Progress Line, Pinned Strip & Isolated Sign-In Fallback Banner

    private var progressLine: some View {
        GeometryReader { proxy in
            let clamped = min(max(webController.estimatedProgress, 0.05), 1.0)
            Rectangle()
                .fill(theme.tint)
                .frame(width: proxy.size.width * clamped, height: 2)
                .animation(.easeOut(duration: 0.18), value: clamped)
        }
        .frame(height: 2)
        .opacity(webController.isLoading && isShowingIsolated ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: webController.isLoading)
    }

    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(store.channels) { channel in
                    let selected = isChannelSelected(channel)
                    Button {
                        haptic()
                        openChannel(channel)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: channel.symbolName).font(.caption2.weight(.semibold))
                            Text(channel.title).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selected ? theme.pillFill : Color(.secondarySystemGroupedBackground)))
                        .overlay(Capsule().strokeBorder(selected ? theme.pillBorder : Color.primary.opacity(0.07), lineWidth: 0.7))
                        .foregroundStyle(selected ? theme.pillForeground : Color.primary)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    haptic()
                    onOpenStudio()
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color(.secondarySystemGroupedBackground)))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Manage Pinned Feeds")

                if isShowingCards && store.isLoading {
                    ProgressView().controlSize(.small).padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private var safariSignInBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "safari.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.tint)
            Text("Google, Apple, or Passkey login? Use Safari.")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                haptic()
                if let url = SafariBrowserView.safeWebURL(from: webController.currentURL) ?? URL(string: AppBrand.loginWebURLString) {
                    onOpenInSafari(url)
                }
            } label: {
                TagPill.accent("Open Safari", theme: theme)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.85))
    }

    // MARK: - Optional Isolated WebView Content (Per-Account Cookie Store)

    private var liveWebContent: some View {
        ZStack {
            LiveSocialWebView(
                controller: webController,
                accountID: store.storageAccountID,
                isEphemeral: store.shouldUseEphemeralWebSession,
                sessionResetNonce: sessionResetNonce,
                initialURL: initialWebURL
            )
            .id(liveSessionID)

            if let errorMessage = webController.lastError {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.slash").font(.title2.weight(.semibold)).foregroundStyle(Color.secondary)
                    Text("Unable to load \(AppBrand.platformName)").font(.headline)
                    Text(errorMessage).font(.caption).foregroundStyle(Color.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                    HStack(spacing: 10) {
                        Button("Open in Safari") {
                            if let url = SafariBrowserView.safeWebURL(from: webController.currentURL) ?? URL(string: AppBrand.primaryWebURLString) {
                                onOpenInSafari(url)
                            }
                        }
                        .buttonStyle(.bordered)
                        Button("Retry") { webController.reload() }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(theme.prominentForeground)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
            }
        }
    }

    // MARK: - Optional Native Cards Mode (Custom RSS / API Feed)

    private var nativeCardsContent: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if speech.speakingPostID != nil {
                    nowSpeakingPill.padding(.horizontal, 16).padding(.top, 10)
                }

                if store.isLoading && store.visiblePosts.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Loading \(store.activeChannel.title)...").font(.subheadline).foregroundStyle(Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                } else if store.visiblePosts.isEmpty {
                    emptyFeedCard.padding(.horizontal, 16).padding(.top, 16)
                } else {
                    ForEach(Array(store.visiblePosts.enumerated()), id: \.element.id) { index, post in
                        CompanionPostCard(
                            post: post,
                            theme: theme,
                            onOpenComments: { activeCommentPost = SelectedPostRef(id: post.id) },
                            onOpenURL: onOpenInSafari
                        )
                        .padding(.horizontal, 16)
                        .padding(.top, index == 0 ? 12 : 0)
                        .onAppear { store.prefetchMedia(around: index) }
                    }
                    if store.hasMorePages {
                        loadMoreButton.padding(.horizontal, 16).padding(.top, 2)
                    }
                    Label("\(store.visiblePosts.count) posts · \(store.queuedPosts.count) queued · \(store.postsReadToday) read today", systemImage: "applewatch")
                        .font(.caption2)
                        .foregroundStyle(Color.secondary)
                        .padding(.top, 2)
                        .padding(.bottom, 20)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await store.refreshFeed() }
    }

    private var nowSpeakingPill: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.tint)
                .symbolEffect(.variableColor.iterative, isActive: true)
            Text("Reading aloud").font(.caption.weight(.semibold))
            Spacer()
            Button {
                haptic()
                speech.stop()
            } label: {
                TagPill.neutral("Stop", icon: "stop.fill")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .cardSurface(cornerRadius: 12, borderColor: theme.tint.opacity(0.28))
    }

    private var emptyFeedCard: some View {
        ContentUnavailableView {
            Label("No Synced Posts Yet", systemImage: "applewatch")
        } description: {
            if store.settings.hideReadPosts && !store.posts.isEmpty {
                Text("All loaded posts are marked read. Turn off Hide Read Posts or pull to refresh.")
            } else if store.settings.mediaOnly && !store.posts.isEmpty {
                Text("No loaded posts contain photos or videos while Media Only is on.")
            } else {
                Text("Switch to Live \(AppBrand.platformName) and sign in with your account. Posts automatically sync here and to your Apple Watch.")
            }
        } actions: {
            HStack(spacing: 10) {
                Button("Open Live \(AppBrand.platformName)") {
                    feedSurface = .isolated
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(theme.prominentForeground)
                Button("Refresh") { Task { await store.refreshFeed() } }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 18)
    }

    private var loadMoreButton: some View {
        Button {
            haptic()
            Task { await store.loadMoreIfNeeded() }
        } label: {
            HStack(spacing: 8) {
                if store.isLoadingMore {
                    ProgressView().controlSize(.small)
                    Text("Loading more...")
                } else {
                    Image(systemName: "arrow.down.circle")
                    Text("Load More Posts")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(theme.tint)
            .cardSurface(cornerRadius: 14, borderColor: Color.primary.opacity(0.08))
        }
        .buttonStyle(.plain)
        .disabled(store.isLoadingMore)
    }

    // MARK: - Actions & Matching Helpers

    private func openChannel(_ channel: FeedChannel) {
        store.activeChannel = channel
        if channel.query.hasPrefix("rss:") {
            feedSurface = .cards
            Task { await store.refreshFeed(channel: channel) }
            return
        }
        switch resolvedSurface {
        case .safari:
            if let url = AppBrand.webURL(for: channel, sortOrder: store.settings.sortOrder) ?? channel.webURL {
                onOpenInSafari(url)
            }
        case .isolated:
            if AppBrand.isMicroblog, (channel.query == "x:following" || channel.query == "x:foryou"),
               webController.currentURL?.path.lowercased().hasPrefix("/home") == true {
                webController.switchXHomeTab(channel.query == "x:following" ? "following" : "foryou")
            } else if let url = AppBrand.webURL(for: channel, sortOrder: store.settings.sortOrder) ?? channel.webURL {
                webController.load(url)
            }
        case .cards:
            Task { await store.refreshFeed(channel: channel) }
        }
    }

    private func openLoginInSafari() {
        if let loginURL = URL(string: AppBrand.loginWebURLString) {
            onOpenInSafari(loginURL)
        }
    }

    private func isChannelSelected(_ channel: FeedChannel) -> Bool {
        if !isShowingIsolated { return channel.id == store.activeChannel.id }
        guard let current = webController.currentURL, let target = channel.webURL else {
            return channel.id == store.activeChannel.id
        }
        return normalizedEndpoint(current) == normalizedEndpoint(target)
    }

    private func normalizedEndpoint(_ url: URL) -> String {
        var host = (url.host ?? "").lowercased()
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) {
            host = String(host.dropFirst(prefix.count))
            break
        }
        let path = url.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let query = url.query?.lowercased() ?? ""
        return query.isEmpty ? "\(host)/\(path)" : "\(host)/\(path)?\(query)"
    }
}

// MARK: - Isolated OAuth Popup Sheet

private struct PopupWebSheetView: View {
    @ObservedObject var session: PopupWebSession
    let theme: AccentTheme
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            PopupSocialWebView(session: session)
                .ignoresSafeArea(edges: .bottom)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if session.canGoBack {
                            Button { session.goBack() } label: {
                                Image(systemName: "chevron.left").font(.subheadline.weight(.semibold))
                            }
                            .accessibilityLabel("Back")
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Color.secondary)
                            Text(session.hostLabel).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if session.isLoading { ProgressView().controlSize(.mini) }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: onClose).foregroundStyle(theme.tint)
                    }
                }
        }
        .interactiveDismissDisabled(false)
    }
}

// MARK: - Native Reader Post Card (Optional RSS / API Feed Mode)

private struct CompanionPostCard: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let post: SocialPost
    let theme: AccentTheme
    var onOpenComments: () -> Void = {}
    var onOpenURL: (URL) -> Void = { _ in }

    @State private var isExpanded = false
    @State private var revealedSensitive = false
    @State private var currentPhotoIndex = 0

    private var isRead: Bool { store.isRead(post.id) }
    private var isQueued: Bool { store.isQueued(post.id) }
    private var isSpeaking: Bool { speech.isSpeaking(postID: post.id) }
    private var shouldConceal: Bool { post.isSensitive && store.settings.blurSensitiveMedia && !revealedSensitive }
    private var hasMetaBadges: Bool {
        !(post.flairText?.trimmed.isEmpty ?? true) || post.isSpoiler || post.isNSFW || post.isRepostItem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 11) {
                header
                if hasMetaBadges { metaBadges }
                textContent
            }
            .padding(.horizontal, 16)
            .padding(.top, 15)
            .padding(.bottom, 12)

            if let videoURL = post.videoURL, !shouldConceal {
                CompanionInlineVideoView(
                    url: videoURL,
                    posterURL: post.imageURL,
                    autoPlay: store.settings.autoPlayVideos,
                    mutedByDefault: store.settings.mutedByDefault
                )
            } else if !post.allImageURLs.isEmpty {
                mediaGallery
            }

            if let extURL = post.externalLinkURL {
                linkRow(url: extURL, icon: "link", iconFont: .caption.weight(.semibold), title: post.externalLinkDomain ?? extURL.host ?? extURL.absoluteString, subtitle: nil, markRead: true)
                    .padding(.horizontal, 16)
                    .padding(.top, (post.allImageURLs.isEmpty && post.videoURL == nil) ? 0 : 12)
                    .padding(.bottom, 10)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)
                .padding(.top, (!post.allImageURLs.isEmpty && post.externalLinkURL == nil) ? 0 : 2)
                .padding(.horizontal, 16)

            actionBar.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .cardSurface(
            cornerRadius: 18,
            borderColor: isQueued ? theme.tint.opacity(0.32) : Color.primary.opacity(0.06),
            borderWidth: isQueued ? 1.0 : 0.75
        )
        .opacity(isRead ? 0.76 : 1.0)
    }

    private var header: some View {
        HStack(spacing: 10) {
            AvatarBadge(initials: post.avatarInitials, colorHex: post.avatarColorHex, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(post.author).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if post.isVerified { Image(systemName: "checkmark.seal.fill").font(.caption2).foregroundStyle(theme.tint) }
                    if post.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Color.secondary) }
                }
                HStack(spacing: 4) {
                    if let community = post.community, !community.isEmpty {
                        Text(community).fontWeight(.medium).foregroundStyle(theme.tint).lineLimit(1)
                        Text("·").foregroundStyle(Color.secondary)
                    } else if !post.handle.isEmpty {
                        Text(post.handle).foregroundStyle(Color.secondary).lineLimit(1)
                        Text("·").foregroundStyle(Color.secondary)
                    }
                    Text(post.relativeTime).foregroundStyle(Color.secondary)
                }
                .font(.caption)
            }
            Spacer(minLength: 4)
            if isRead { TagPill(text: "Read", tint: .secondary) }
            if isQueued { TagPill.accent("Queued", icon: "applewatch", theme: theme) }
        }
    }

    private var metaBadges: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if post.isRepostItem { TagPill(text: "Repost", systemImage: "arrow.2.squarepath", tint: .green) }
                if let flair = post.flairText?.trimmed, !flair.isEmpty { TagPill(text: flair, tint: theme.tint) }
                if post.isSpoiler { TagPill(text: "Spoiler", systemImage: "eye.slash.fill", tint: .orange) }
                if post.isNSFW { TagPill(text: "NSFW", systemImage: "exclamationmark.shield.fill", tint: .red) }
            }
        }
    }

    private var textContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = post.title, !title.isEmpty {
                Text(title).font(.headline).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
            }
            if !post.body.isEmpty && post.body != post.title {
                if !post.hasMedia && shouldConceal {
                    Button(action: revealSensitive) {
                        HStack(spacing: 9) {
                            Image(systemName: "eye.slash.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(post.isNSFW ? "Sensitive Text (NSFW)" : "Spoiler Hidden").font(.caption.weight(.semibold)).foregroundStyle(Color.primary)
                                Text("Tap to reveal inline").font(.caption2).foregroundStyle(Color.secondary)
                            }
                            Spacer()
                            TagPill.accent("Reveal", icon: "eye", theme: theme)
                        }
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(post.body).font(.subheadline).lineSpacing(2)
                        .foregroundStyle(post.title == nil ? Color.primary : Color.secondary)
                        .lineLimit(isExpanded ? nil : 5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !post.hasMedia && shouldConceal {
                revealSensitive()
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                store.markAsRead(postID: post.id)
            }
        }
    }

    private var mediaGallery: some View {
        let images = post.allImageURLs
        return ZStack {
            if images.count > 1 {
                TabView(selection: $currentPhotoIndex) {
                    ForEach(Array(images.enumerated()), id: \.offset) { idx, url in
                        Color(.tertiarySystemFill)
                            .overlay { CachedAsyncImage(url: url, maxPixelSize: 960, contentMode: .fill) }
                            .clipped()
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: 248)
                .blur(radius: shouldConceal ? 26 : 0)
            } else if let firstURL = images.first {
                Color(.tertiarySystemFill)
                    .frame(height: 236)
                    .overlay { CachedAsyncImage(url: firstURL, maxPixelSize: 960, contentMode: .fill) }
                    .clipped()
                    .blur(radius: shouldConceal ? 26 : 0)
            }

            if shouldConceal {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    VStack(spacing: 9) {
                        Image(systemName: "eye.slash.fill").font(.title3.weight(.semibold))
                        Text(post.isNSFW ? "Sensitive Media (NSFW)" : "Spoiler Media").font(.subheadline.weight(.semibold))
                        TagPill.accent("Tap to Reveal", icon: "eye", theme: theme)
                    }
                    .padding(16)
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: revealSensitive)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !shouldConceal && (images.count > 1 || (post.isSensitive && store.settings.blurSensitiveMedia)) {
                HStack(spacing: 6) {
                    if images.count > 1 { overlayChip("\(min(currentPhotoIndex + 1, images.count)) / \(images.count)") }
                    if post.isSensitive && store.settings.blurSensitiveMedia {
                        Button { withAnimation(.easeInOut(duration: 0.2)) { revealedSensitive = false } } label: {
                            overlayChip("Hide", systemImage: "eye.slash")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !shouldConceal && post.videoURL != nil {
                overlayChip(post.videoDurationLabel ?? "Video", systemImage: "play.fill").padding(10).allowsHitTesting(false)
            }
        }
        .clipped()
    }

    private func overlayChip(_ text: String, systemImage: String? = nil) -> some View {
        TagPill(text: text, systemImage: systemImage, tint: Color.black.opacity(0.68), foreground: .white, filled: true)
    }

    private func linkRow(url: URL, icon: String, iconFont: Font, title: String, subtitle: String?, markRead: Bool) -> some View {
        Button {
            Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
            if markRead { store.markAsRead(postID: post.id) }
            onOpenURL(url)
        } label: {
            HStack(spacing: subtitle == nil ? 7 : 10) {
                Image(systemName: icon).font(iconFont).foregroundStyle(theme.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(subtitle == nil ? .caption.weight(.medium) : .subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Color.secondary) }
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, subtitle == nil ? 11 : 10)
            .padding(.vertical, subtitle == nil ? 8.5 : 10)
            .background(RoundedRectangle(cornerRadius: subtitle == nil ? 11 : 12, style: .continuous).fill(Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
    }

    private var actionBar: some View {
        let isCommunity = !AppBrand.isMicroblog
        return HStack(spacing: 4) {
            metricButton(
                isCommunity ? "arrow.up" : (post.isLiked ? "heart.fill" : "heart"),
                count: post.likeCount,
                tint: post.isLiked ? (isCommunity ? Color.orange : Color.pink) : Color.secondary
            ) { act(.light) { store.toggleLike(postID: post.id) } }

            if isCommunity {
                Button { act(.light) { store.toggleDownvote(postID: post.id) } } label: {
                    Image(systemName: "arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(post.isDownvoted ? Color.indigo : Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            } else {
                metricButton("arrow.2.squarepath", count: post.repostCount > 0 ? post.repostCount : nil, tint: post.isReposted ? Color.green : Color.secondary) {
                    act(.light) { store.toggleRepost(postID: post.id) }
                }
            }

            metricButton("bubble.left", count: post.commentCount, tint: Color.secondary) {
                act(.light) { onOpenComments() }
            }

            Spacer(minLength: 4)

            Button { act(.medium) { store.toggleQueue(postID: post.id) } } label: {
                isQueued
                    ? TagPill.accent("Queued", icon: "clock.badge.checkmark.fill", theme: theme)
                    : TagPill.neutral("Watch", icon: "applewatch")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isQueued ? "Remove from Watch Queue" : "Send to Watch Queue")

            iconButton(isSpeaking ? "stop.circle.fill" : "speaker.wave.2", active: isSpeaking, label: isSpeaking ? "Stop reading aloud" : "Listen to post") {
                act(.light) { speech.toggleSpeak(postID: post.id, text: post.speakableSummary) }
            }
            iconButton(post.isBookmarked ? "bookmark.fill" : "bookmark", active: post.isBookmarked, label: post.isBookmarked ? "Remove bookmark" : "Bookmark post") {
                act(.light) { store.toggleBookmark(postID: post.id) }
            }
            if let shareURL = post.webURL {
                ShareLink(item: shareURL, subject: Text(post.title ?? post.author), message: Text(post.speakableSummary)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share post")
            }
        }
    }

    private func metricButton(_ symbol: String, count: Int?, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                if let count {
                    Text(SocialPost.formatCount(count)).font(.caption.weight(.medium)).monospacedDigit().fixedSize(horizontal: true, vertical: false)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemImage: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(active ? theme.tint : Color.secondary)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func revealSensitive() {
        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
        withAnimation(.easeInOut(duration: 0.2)) { revealedSensitive = true }
        store.markAsRead(postID: post.id)
    }

    private func act(_ haptic: UIImpactFeedbackGenerator.FeedbackStyle, _ work: () -> Void) {
        Haptics.fire(haptic, enabled: store.settings.hapticsEnabled)
        work()
        store.markAsRead(postID: post.id)
    }
}

// MARK: - Inline Muted Auto-Playing Video (iOS Feed)

private struct CompanionInlineVideoView: View {
    let url: URL
    let posterURL: URL?
    let autoPlay: Bool
    let mutedByDefault: Bool

    @State private var player: AVPlayer?
    @State private var isMuted: Bool

    init(url: URL, posterURL: URL?, autoPlay: Bool, mutedByDefault: Bool) {
        self.url = url
        self.posterURL = posterURL
        self.autoPlay = autoPlay
        self.mutedByDefault = mutedByDefault
        _isMuted = State(initialValue: mutedByDefault)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let player {
                VideoPlayer(player: player)
                    .frame(height: 250)
            } else {
                ZStack {
                    Color(.tertiarySystemFill)
                    if let posterURL {
                        CachedAsyncImage(url: posterURL, maxPixelSize: 960, contentMode: .fill)
                    }
                    ProgressView()
                }
                .frame(height: 250)
                .clipped()
            }

            Button {
                isMuted.toggle()
                player?.isMuted = isMuted
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(Circle().fill(Color.black.opacity(0.65)))
            }
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityLabel(isMuted ? "Unmute video" : "Mute video")
        }
        .onAppear {
            guard player == nil else {
                if autoPlay { player?.play() }
                return
            }
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = isMuted
            p.actionAtItemEnd = .none
            player = p
            if autoPlay { p.play() }
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

// MARK: - Native Comments & Reply Sheet (iOS)

struct CompanionCommentsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let postID: String
    let theme: AccentTheme
    var onOpenURL: (URL) -> Void = { _ in }

    @State private var replyText = ""
    @State private var isSending = false

    private var post: SocialPost? { store.findPost(id: postID) }
    private var canReply: Bool { !replyText.trimmed.isEmpty && !isSending }

    var body: some View {
        NavigationStack {
            Group {
                if let post {
                    List {
                        Section {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(post.author) · \(post.community ?? post.handle) · \(post.relativeTime)")
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                                if let title = post.title, !title.isEmpty {
                                    Text(title).font(.headline)
                                }
                                if !post.body.isEmpty && post.body != post.title {
                                    Text(post.body).font(.subheadline).foregroundStyle(Color.primary)
                                }
                                if let url = post.webURL {
                                    Button {
                                        onOpenURL(url)
                                    } label: {
                                        Label("Open Original Post", systemImage: "safari").font(.caption.weight(.semibold)).foregroundStyle(theme.tint)
                                    }
                                    .buttonStyle(.borderless)
                                    .padding(.top, 2)
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        Section("Reply") {
                            HStack(spacing: 8) {
                                TextField(store.settings.isAuthenticated ? "Write a reply..." : "Sign in on Accounts tab to reply...", text: $replyText, axis: .vertical)
                                    .lineLimit(1...4)
                                Button {
                                    Task { await sendReply(for: post) }
                                } label: {
                                    if isSending { ProgressView().controlSize(.small) }
                                    else { TagPill.accent("Send", theme: theme) }
                                }
                                .buttonStyle(.borderless)
                                .disabled(!canReply)
                            }
                        }

                        Section("Comments (\(post.comments.count))") {
                            if store.loadingCommentsForPostID == post.id && post.comments.isEmpty {
                                HStack { Spacer(); ProgressView(); Spacer() }
                            } else if post.comments.isEmpty {
                                Text("No comments loaded yet.")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondary)
                            } else {
                                ForEach(post.comments) { comment in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(comment.author).font(.caption.weight(.semibold))
                                            Text("· \(comment.relativeTime)").font(.caption2).foregroundStyle(Color.secondary)
                                            Spacer()
                                            if comment.score > 0 {
                                                Text("\(SocialPost.formatCount(comment.score))").font(.caption2).foregroundStyle(Color.secondary)
                                            }
                                        }
                                        Text(comment.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.leading, CGFloat(comment.depth) * 14)
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    .task(id: post.id) {
                        await store.loadComments(for: post.id)
                    }
                } else {
                    ContentUnavailableView("Post Unavailable", systemImage: "text.bubble")
                }
            }
            .navigationTitle("Thread")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundStyle(theme.tint)
                }
            }
        }
    }

    private func sendReply(for post: SocialPost) async {
        let text = replyText.trimmed
        guard !text.isEmpty else { return }
        isSending = true
        let ok = await store.addComment(postID: post.id, text: text)
        isSending = false
        if ok { replyText = "" }
    }
}

// MARK: - Native Compose Post Sheet (iOS)

private struct CompanionComposeSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let theme: AccentTheme

    @State private var draft = ""
    @State private var destination = ""
    @State private var isPosting = false

    private var remaining: Int { 300 - draft.count }
    private var canSubmit: Bool { !draft.trimmed.isEmpty && remaining >= 0 && !isPosting }

    var body: some View {
        NavigationStack {
            Form {
                if !AppBrand.isMicroblog {
                    Section("Community") {
                        TextField("r/technology", text: $destination)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                Section {
                    TextEditor(text: $draft)
                        .frame(minHeight: 120)
                } header: {
                    Text(store.activeAccount.map { "Posting as \($0.label)" } ?? "New Post")
                } footer: {
                    HStack {
                        Text("Posts directly to \(AppBrand.platformName)")
                        Spacer()
                        Text("\(remaining)").monospacedDigit().foregroundStyle(remaining < 0 ? Color.red : Color.secondary)
                    }
                }
            }
            .navigationTitle("New Post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isPosting ? "Posting..." : "Post") {
                        Task {
                            isPosting = true
                            let ok = await store.submitNewPost(text: draft, destination: destination)
                            isPosting = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(!canSubmit)
                    .foregroundStyle(theme.tint)
                }
            }
        }
    }
}
