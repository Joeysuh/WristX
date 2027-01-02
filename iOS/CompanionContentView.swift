import SwiftUI
import UIKit

enum CompanionTab: Hashable { case feed, accounts, library, studio }

// MARK: - Shared Design System

struct AccentTheme {
    let preset: AppAccentPreset
    let scheme: ColorScheme

    var tint: Color {
        switch (preset, scheme) {
        case (.monochrome, .light): return Color(white: 0.12)
        case (.amber, .light): return Color(red: 0.72, green: 0.42, blue: 0.0)
        case (.emerald, .light): return Color(red: 0.03, green: 0.54, blue: 0.37)
        default: return preset.color
        }
    }

    var pillFill: Color { preset == .monochrome && scheme == .light ? Color(white: 0.12) : preset.color }
    var pillForeground: Color { preset == .monochrome ? (scheme == .light ? .white : .black) : (preset == .amber ? .black : .white) }
    var prominentForeground: Color { preset == .monochrome ? (scheme == .light ? .white : .black) : (preset == .amber && scheme == .dark ? .black : .white) }
    var pillBorder: Color { preset == .monochrome && scheme == .dark ? Color.white.opacity(0.24) : .clear }
}

enum Haptics {
    static func fire(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light, enabled: Bool) {
        if enabled { UIImpactFeedbackGenerator(style: style).impactOccurred() }
    }
}

struct AvatarBadge: View {
    let initials: String
    let colorHex: String
    var size: CGFloat = 36
    var ringColor: Color? = nil

    var body: some View {
        Circle()
            .fill(Color(hex: colorHex))
            .frame(width: size, height: size)
            .overlay(Text(initials).font(.system(size: max(8, size * 0.36), weight: .bold)).foregroundStyle(.white))
            .overlay { if let ringColor { Circle().strokeBorder(ringColor, lineWidth: 2).padding(-3) } }
    }
}

struct TagPill: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = .secondary
    var foreground: Color? = nil
    var filled = false
    var border: Color = .clear

    static func accent(_ text: String, icon: String? = nil, theme: AccentTheme) -> TagPill {
        TagPill(text: text, systemImage: icon, tint: theme.pillFill, foreground: theme.pillForeground, filled: true, border: theme.pillBorder)
    }

    static func neutral(_ text: String, icon: String? = nil) -> TagPill {
        TagPill(text: text, systemImage: icon, tint: Color(.tertiarySystemFill), foreground: .primary, filled: true)
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).lineLimit(1)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(filled ? tint : tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(border, lineWidth: 0.7))
        .foregroundStyle(foreground ?? (filled ? Color.white : tint))
        .fixedSize(horizontal: true, vertical: false)
    }
}

extension View {
    func cardSurface(cornerRadius: CGFloat = 16, borderColor: Color = Color.primary.opacity(0.06), borderWidth: CGFloat = 0.75) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(borderColor, lineWidth: borderWidth))
    }
}

private struct AddEntryRow: View {
    let placeholder: String
    let buttonTitle: String
    let tint: Color
    var disableAutocorrect = false
    @Binding var text: String
    let onAdd: () -> Void

    private var isEmpty: Bool { text.trimmed.isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(disableAutocorrect ? .never : .sentences)
                .autocorrectionDisabled(disableAutocorrect)
                .submitLabel(.done)
                .onSubmit { if !isEmpty { onAdd() } }
            Button(buttonTitle, action: onAdd)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .foregroundStyle(isEmpty ? Color.secondary.opacity(0.5) : tint)
                .disabled(isEmpty)
        }
    }
}

// MARK: - Root Tab Container

struct CompanionContentView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var webController = LiveWebController()
    @State private var selectedTab: CompanionTab = .feed
    @State private var feedSurface: CompanionFeedSurface = .cards
    @State private var safariDestination: SafariURLItem?
    @State private var showingNativeSignIn = false
    @State private var sessionResetNonce = 0

    private var theme: AccentTheme { AccentTheme(preset: store.settings.accentPreset, scheme: colorScheme) }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                CompanionFeedPreviewView(
                    webController: webController,
                    feedSurface: $feedSurface,
                    sessionResetNonce: sessionResetNonce,
                    onOpenInSafari: openInSafari,
                    onShowSignIn: { showingNativeSignIn = true },
                    onOpenStudio: { selectedTab = .studio },
                    onOpenAccounts: { selectedTab = .accounts },
                    onSwitchAccount: { switchAccountAndOpenFeed(to: $0, loadingURL: nil) }
                )
                .tabItem { Label("Feed", systemImage: "newspaper.fill") }
                .tag(CompanionTab.feed)

                AccountsTabView(
                    webController: webController,
                    theme: theme,
                    sessionResetNonce: $sessionResetNonce,
                    onSwitchAccount: { switchAccountAndOpenFeed(to: $0, loadingURL: $1) },
                    onOpenInSafari: openInSafari,
                    onShowSignIn: { showingNativeSignIn = true },
                    onAccountCreated: handleAccountCreated
                )
                .tabItem { Label("Accounts", systemImage: "person.2.circle.fill") }
                .tag(CompanionTab.accounts)

                LibraryTabView(theme: theme, onOpenURL: openInSafari)
                    .tabItem { Label("Library", systemImage: "bookmark.fill") }
                    .badge(store.queuedPosts.count)
                    .tag(CompanionTab.library)

                WatchStudioTabView(theme: theme, onResetDefaults: resetAllDefaults)
                    .tabItem { Label("Watch Studio", systemImage: "applewatch") }
                    .tag(CompanionTab.studio)
            }

            if let toast = store.toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: store.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.toastIsError ? Color.orange : theme.tint)
                    Text(toast).font(.caption.weight(.semibold)).lineLimit(2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { store.dismissToast() }
            }
        }
        .tint(theme.tint)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: store.toastMessage)
        .fullScreenCover(item: $safariDestination) { item in
            SafariBrowserView(url: item.url, tintColor: theme.tint)
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showingNativeSignIn) {
            NativeSignInSheet(theme: theme) {
                feedSurface = .cards
                selectedTab = .feed
            }
        }
        .onChange(of: store.settings) { _, _ in store.persistAndSync(immediate: false) }
        .onContinueUserActivity("com.wrist.viewpost") { activity in
            if let url = activity.webpageURL {
                openInSafari(url)
            } else {
                feedSurface = .cards
                selectedTab = .feed
            }
        }
    }

    private func openInSafari(_ url: URL) {
        guard let safeURL = SafariBrowserView.safeWebURL(from: url) else { return }
        safariDestination = SafariURLItem(url: safeURL)
    }

    private func handleAccountCreated(hasNativeSource: Bool) {
        webController.clearSessionState()
        feedSurface = .cards
        selectedTab = .feed
        Task { await store.refreshFeed() }
    }

    private func switchAccountAndOpenFeed(to accountID: UUID, loadingURL url: URL?) {
        let switching = (accountID != store.activeAccountID)
        let target = store.accounts.first { $0.id == accountID }
        let targetEphemeral = (target?.ephemeralWebSession ?? false) || !store.settings.staySignedInWeb
        let targetKey = LiveWebController.sessionKey(accountID: accountID, isEphemeral: targetEphemeral, nonce: sessionResetNonce)

        if switching { webController.clearSessionState() }
        if let url {
            webController.navigate(to: url, sessionKey: targetKey)
            feedSurface = .isolated
        } else {
            feedSurface = .cards
        }
        if switching {
            store.switchAccount(to: accountID)
            Task { await store.refreshFeed() }
        }
        selectedTab = .feed
    }

    private func resetAllDefaults() {
        let oldIDs = store.accounts.map(\.id)
        Task {
            await webController.purgeActiveWebData()
            store.resetDefaults()
            feedSurface = .cards
            safariDestination = nil
            webController.clearSessionState()
            sessionResetNonce += 1
            for id in oldIDs {
                await AppStore.purgeWebDataStore(for: id, deleteContainer: true)
            }
            await store.refreshFeed()
        }
    }
}

// MARK: - Tab 2: Accounts & iPhone-Only Search

private struct AccountsTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var webController: LiveWebController
    let theme: AccentTheme
    @Binding var sessionResetNonce: Int
    let onSwitchAccount: (UUID, URL?) -> Void
    let onOpenInSafari: (URL) -> Void
    let onShowSignIn: () -> Void
    let onAccountCreated: (Bool) -> Void

    @State private var searchInput = ""
    @State private var liveSearchResults: [SocialPost] = []
    @State private var isSearchingLive = false
    @State private var accountBeingEdited: AccountProfile?
    @State private var accountPendingSignOut: AccountProfile?

    private var trimmedQuery: String { searchInput.trimmed }
    private var displayedSearchPosts: [SocialPost] {
        if !liveSearchResults.isEmpty { return Array(liveSearchResults.prefix(12)) }
        return trimmedQuery.isEmpty ? [] : Array(store.searchCachedPosts(query: trimmedQuery).prefix(8))
    }

    var body: some View {
        NavigationStack {
            List {
                signInHeroSection
                if !store.accounts.isEmpty {
                    accountsSection
                }
                searchSection
            }
            .navigationTitle("Accounts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        onShowSignIn()
                    } label: { Image(systemName: "person.badge.plus") }
                    .accessibilityLabel("Sign In to \(AppBrand.platformName)")
                }
            }
            .sheet(item: $accountBeingEdited) { account in
                AccountEditorSheet(mode: .edit(account)) { _ in }
            }
            .alert(
                "Sign Out of \(accountPendingSignOut?.label ?? AppBrand.platformName)?",
                isPresented: Binding(get: { accountPendingSignOut != nil }, set: { if !$0 { accountPendingSignOut = nil } })
            ) {
                Button("Sign Out & Remove", role: .destructive) {
                    if let target = accountPendingSignOut {
                        accountPendingSignOut = nil
                        signOut(account: target)
                    }
                }
                Button("Cancel", role: .cancel) { accountPendingSignOut = nil }
            } message: {
                Text("Signs out on both iPhone and Apple Watch for this account.")
            }
        }
    }

    private var signInHeroSection: some View {
        Section {
            Button {
                Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                onShowSignIn()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(theme.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.accounts.isEmpty ? "Sign In to \(AppBrand.platformName)" : "Add Another \(AppBrand.platformName) Account")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.primary)
                        Text("Syncs automatically to your Apple Watch")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer()
                    TagPill.accent("Sign In", theme: theme)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        } header: {
            Text("Real Account · Synced to Watch")
        } footer: {
            Text(AppBrand.loginHelpNote)
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach(store.accounts) { account in
                accountRow(account)
            }

            if let active = store.activeAccount {
                Button {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    accountBeingEdited = active
                } label: {
                    Label("Rename / Edit \(active.label)", systemImage: "pencil.circle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.primary)
                }

                Button(role: .destructive) {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    accountPendingSignOut = active
                } label: {
                    Label("Sign Out of \(active.label)", systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.subheadline.weight(.medium))
                }
            }
        } header: {
            Text("Signed-In Accounts")
        } footer: {
            Text("Switching accounts here immediately updates your Apple Watch feed over WatchConnectivity.")
        }
    }

    private func accountRow(_ account: AccountProfile) -> some View {
        let isActive = account.id == store.activeAccountID
        let isSignedIn = account.isSignedInAccount

        return HStack(spacing: 12) {
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                onSwitchAccount(account.id, nil)
            } label: {
                HStack(spacing: 12) {
                    AvatarBadge(initials: account.badgeInitial, colorHex: account.colorHex, size: 40, ringColor: isActive ? theme.tint : nil)
                        .overlay(alignment: .bottomTrailing) {
                            if isSignedIn {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 11, height: 11)
                                    .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                                    .offset(x: 2, y: 2)
                            }
                        }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(account.label).font(.body.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1)
                            if isSignedIn {
                                TagPill(text: "Synced", tint: .green)
                            } else {
                                TagPill(text: account.modeLabel, tint: theme.tint)
                            }
                        }
                        Text(accountMetaLine(for: account)).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
            }
            .buttonStyle(.plain)

            if isActive {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.tint)
            }
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                accountPendingSignOut = account
            } label: { Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") }
            Button { openEditor(for: account) } label: { Label("Edit", systemImage: "pencil") }
                .tint(theme.tint)
        }
        .contextMenu {
            Button { openEditor(for: account) } label: { Label("Rename / Edit Account", systemImage: "pencil") }
            Button(role: .destructive) { accountPendingSignOut = account } label: {
                Label("Sign Out & Remove", systemImage: "rectangle.portrait.and.arrow.right")
            }
        }
    }

    private var searchSection: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.secondary)
                TextField("Search \(AppBrand.platformName)...", text: $searchInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { submitLiveSearch(trimmedQuery) }
                    .onChange(of: searchInput) { _, newValue in
                        if newValue.trimmed.isEmpty { liveSearchResults = [] }
                    }
                if !searchInput.isEmpty {
                    Button {
                        searchInput = ""
                        liveSearchResults = []
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.borderless)
                }
                if isSearchingLive {
                    ProgressView().controlSize(.small)
                } else if !trimmedQuery.isEmpty {
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        submitLiveSearch(trimmedQuery)
                    } label: { TagPill.accent("Search", icon: "magnifyingglass", theme: theme) }
                    .buttonStyle(.borderless)
                }
            }

            if !trimmedQuery.isEmpty && !displayedSearchPosts.isEmpty {
                ForEach(displayedSearchPosts) { post in
                    let queued = store.isQueued(post.id)
                    HStack(spacing: 10) {
                        Button {
                            if let url = post.webURL {
                                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                                onOpenInSafari(url)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(post.title ?? post.body).font(.subheadline.weight(.medium)).foregroundStyle(Color.primary).lineLimit(2)
                                Text("\(post.community ?? post.handle) · \(post.relativeTime)").font(.caption).foregroundStyle(Color.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                            if store.findPost(id: post.id) == nil {
                                store.posts.append(post)
                            }
                            store.toggleQueue(postID: post.id)
                        } label: {
                            Image(systemName: queued ? "clock.badge.checkmark.fill" : "clock.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(queued ? theme.tint : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(queued ? "Remove from Watch Queue" : "Send to Watch Queue")
                    }
                }
            }

            ForEach(store.localSearches) { entry in
                HStack(spacing: 10) {
                    Image(systemName: "iphone").font(.caption).foregroundStyle(Color.secondary)
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        searchInput = entry.query
                        submitLiveSearch(entry.query)
                    } label: {
                        Text(entry.query).font(.subheadline).foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                    Image(systemName: "arrow.up.left").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondary)
                }
            }
            .onDelete { store.removeLocalSearch(at: $0) }

            if !store.localSearches.isEmpty {
                Button(role: .destructive) { store.clearLocalSearches() } label: {
                    Label("Clear iPhone Search History", systemImage: "trash")
                }
            }
        } header: {
            Label("iPhone Search · Never Synced to Watch", systemImage: "lock.fill")
        } footer: {
            Text("Searches live \(AppBrand.platformName) posts directly inside the app. History stays strictly on this iPhone.")
        }
    }

    private func openEditor(for account: AccountProfile) {
        if account.id != store.activeAccountID { store.switchAccount(to: account.id) }
        accountBeingEdited = account
    }

    private func accountMetaLine(for account: AccountProfile) -> String {
        let saved = store.savedCount(for: account.id)
        let handleText = account.handle.trimmed
        if handleText.isEmpty { return "\(saved) saved · \(store.searchHistoryCount(for: account.id)) searches" }
        return "\(handleText) · \(saved) saved"
    }

    private func submitLiveSearch(_ raw: String) {
        let clean = raw.trimmed
        guard !clean.isEmpty else { return }
        isSearchingLive = true
        Task {
            let results = await store.runLiveNativeSearch(query: clean)
            isSearchingLive = false
            if searchInput.trimmed == clean {
                liveSearchResults = results
            }
        }
    }

    private func signOut(account: AccountProfile) {
        let isActive = (account.id == store.activeAccountID)
        store.deleteAccount(id: account.id)
        if isActive {
            webController.clearSessionState()
            sessionResetNonce += 1
            Task { await store.refreshFeed() }
        }
    }
}

// MARK: - Tab 3: Library (Saved & Watch Queue)

private enum LibrarySegment: String, CaseIterable, Identifiable {
    case saved, queue
    var id: String { rawValue }
}

private struct LibraryTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let theme: AccentTheme
    let onOpenURL: (URL) -> Void

    @State private var segment: LibrarySegment = .saved
    @State private var searchQuery = ""

    private var query: String { searchQuery.trimmed.lowercased() }
    private var displayedPosts: [SocialPost] {
        let source = segment == .saved ? store.savedPosts : store.queuedPosts
        guard !query.isEmpty else { return source }
        return source.filter {
            "\($0.title ?? "") \($0.body) \($0.author) \($0.handle) \($0.community ?? "") \($0.externalLinkDomain ?? "")"
                .lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Library Section", selection: $segment) {
                        Text("Saved (\(store.savedPosts.count))").tag(LibrarySegment.saved)
                        Text("Watch Queue (\(store.queuedPosts.count))").tag(LibrarySegment.queue)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if displayedPosts.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label(
                                query.isEmpty ? (segment == .saved ? "No Saved Posts" : "Watch Queue is Empty") : "No Matches",
                                systemImage: query.isEmpty ? (segment == .saved ? "bookmark" : "applewatch") : "magnifyingglass"
                            )
                        } description: {
                            Text(query.isEmpty
                                 ? "Tap Send to Watch or Bookmark while browsing real \(AppBrand.platformName)."
                                 : "No \(segment == .saved ? "saved" : "queued") items match \"\(searchQuery)\".")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        ForEach(displayedPosts) { post in
                            LibraryPostRow(post: post, mode: segment, theme: theme, onOpenURL: onOpenURL)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { remove(ids: [post.id]) } label: { Label("Remove", systemImage: "trash") }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingSwipeAction(for: post) }
                        }
                        .onDelete { offsets in
                            remove(ids: Set(offsets.compactMap { displayedPosts.indices.contains($0) ? displayedPosts[$0].id : nil }))
                        }
                    } header: {
                        if let active = store.activeAccount {
                            Text("\(active.label) · \(segment == .saved ? "Saved" : "Synced to Apple Watch")")
                        } else {
                            Text(segment == .saved ? "Saved" : "Synced to Apple Watch")
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: segment == .saved ? "Filter saved items..." : "Filter Watch queue..."
            )
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if speech.speakingPostID != nil {
                        Button { speech.stop() } label: { Label("Stop Audio", systemImage: "stop.circle.fill") }
                    }
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        store.persistAndSync(immediate: true)
                    } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .accessibilityLabel("Sync Library to Apple Watch")
                }
            }
        }
    }

    @ViewBuilder
    private func leadingSwipeAction(for post: SocialPost) -> some View {
        if segment == .saved {
            let queued = store.isQueued(post.id)
            Button {
                Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                store.toggleQueue(postID: post.id)
            } label: {
                Label(queued ? "Unqueue" : "Queue", systemImage: queued ? "clock.badge.xmark" : "applewatch")
            }
            .tint(theme.tint)
        } else {
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                store.toggleBookmark(postID: post.id)
            } label: {
                Label(post.isBookmarked ? "Unsave" : "Save", systemImage: post.isBookmarked ? "bookmark.slash" : "bookmark.fill")
            }
            .tint(theme.tint)
        }
    }

    private func remove(ids: Set<String>) {
        if segment == .saved {
            store.removeSavedPost(at: IndexSet(store.savedPosts.enumerated().compactMap { ids.contains($0.element.id) ? $0.offset : nil }))
        } else {
            store.removeQueuedPost(at: IndexSet(store.queuedPosts.enumerated().compactMap { ids.contains($0.element.id) ? $0.offset : nil }))
        }
    }
}

private struct LibraryPostRow: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let post: SocialPost
    let mode: LibrarySegment
    let theme: AccentTheme
    let onOpenURL: (URL) -> Void

    private var isSpeaking: Bool { speech.isSpeaking(postID: post.id) }
    private var isQueued: Bool { store.isQueued(post.id) }
    private var isBlurred: Bool { post.isSensitive && store.settings.blurSensitiveMedia }
    private var sourceLabel: String { post.externalLinkDomain ?? post.community ?? post.author }
    private var showBodyLine: Bool {
        guard let title = post.title, !title.isEmpty else { return false }
        return !post.body.isEmpty && post.body != title && post.body != post.webURLString
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                if let url = post.webURL {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    onOpenURL(url)
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    if let thumbURL = post.imageURL ?? post.allImageURLs.first {
                        Color(.tertiarySystemFill)
                            .frame(width: 60, height: 60)
                            .overlay { CachedAsyncImage(url: thumbURL, maxPixelSize: 220, contentMode: .fill).blur(radius: isBlurred ? 10 : 0) }
                            .clipped()
                            .overlay {
                                if isBlurred {
                                    Image(systemName: "eye.slash.fill").font(.caption).foregroundStyle(.white)
                                        .padding(5).background(Circle().fill(Color.black.opacity(0.58)))
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(post.title ?? post.body).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(2)
                        if showBodyLine { Text(post.body).font(.caption).foregroundStyle(Color.secondary).lineLimit(1) }
                        Text("\(sourceLabel) · \(post.relativeTime)").font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Color.secondary.opacity(0.6)).padding(.top, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                Button {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    speech.toggleSpeak(postID: post.id, text: post.speakableSummary)
                } label: {
                    isSpeaking ? TagPill(text: "Stop", systemImage: "stop.circle.fill", tint: theme.tint) : TagPill.neutral("Listen", icon: "speaker.wave.2")
                }
                .buttonStyle(.borderless)

                if mode == .saved {
                    Button {
                        Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                        store.toggleQueue(postID: post.id)
                    } label: {
                        isQueued ? TagPill.accent("Queued", icon: "clock.badge.checkmark.fill", theme: theme) : TagPill.neutral("To Queue", icon: "applewatch")
                    }
                    .buttonStyle(.borderless)
                } else {
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        store.toggleBookmark(postID: post.id)
                    } label: {
                        post.isBookmarked ? TagPill(text: "Saved", systemImage: "bookmark.fill", tint: theme.tint) : TagPill.neutral("To Saved", icon: "bookmark")
                    }
                    .buttonStyle(.borderless)
                }

                Spacer(minLength: 4)
                if let url = post.webURL {
                    ShareLink(item: url, subject: Text(post.title ?? post.author), message: Text(post.speakableSummary)) {
                        Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold)).foregroundStyle(theme.tint).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Tab 4: Watch Studio

private struct WatchStudioTabView: View {
    @EnvironmentObject private var store: AppStore
    let theme: AccentTheme
    let onResetDefaults: () -> Void

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var newQuickReply = ""
    @State private var channelError: String?
    @State private var cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
    @State private var showingBackupSheet = false
    @State private var showingResetConfirmation = false
    @State private var showOptionalFeed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WatchOLEDDeviceCard(theme: theme) {
                        Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                        store.persistAndSync(immediate: true)
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                }
                appearanceSection
                watchExperienceSection
                feedsAndFiltersSections
                optionalFeedSection
                backupStorageSection
            }
            .navigationTitle("Watch Studio")
            .onAppear {
                cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
                if store.settings.hasLiveNativeSource { showOptionalFeed = true }
            }
            .sheet(isPresented: $showingBackupSheet) { BackupRestoreSheet(theme: theme) }
            .alert("Reset Defaults?", isPresented: $showingResetConfirmation) {
                Button("Reset", role: .destructive, action: onResetDefaults)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Resets Watch settings, accounts, pinned feeds, and iPhone search history to factory defaults.")
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance & Layout") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Accent Theme").font(.subheadline.weight(.medium))
                    Spacer()
                    Text(store.settings.accentPreset.label).font(.caption.weight(.semibold)).foregroundStyle(Color.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(AppAccentPreset.allCases) { preset in
                            let selected = store.settings.accentPreset == preset
                            let sw = AccentTheme(preset: preset, scheme: theme.scheme)
                            Button {
                                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { store.settings.accentPreset = preset }
                            } label: {
                                VStack(spacing: 5) {
                                    Circle().fill(preset.color).frame(width: 34, height: 34)
                                        .overlay(Circle().strokeBorder(preset == .monochrome ? Color.primary.opacity(0.28) : Color.black.opacity(0.08), lineWidth: 0.9))
                                        .overlay { if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(preset.foregroundOnAccent) } }
                                        .padding(3)
                                        .overlay(Circle().strokeBorder(selected ? sw.tint : .clear, lineWidth: 2))
                                    Text(preset.label).font(.system(size: 10, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.primary : Color.secondary).lineLimit(1)
                                }
                                .frame(width: 56)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.vertical, 4)

            Picker("Feed Style", selection: $store.settings.viewStyle) { ForEach(FeedViewStyle.allCases) { Text($0.label).tag($0) } }
            if !AppBrand.isMicroblog {
                Picker("Default Sort", selection: $store.settings.sortOrder) { ForEach(FeedSortOrder.allCases) { Text($0.label).tag($0) } }
            }
            Picker("Text Size", selection: $store.settings.textSize) { ForEach(FeedTextSize.allCases) { Text($0.label).tag($0) } }
            Picker("Media Bandwidth", selection: $store.settings.mediaQuality) { ForEach(MediaQualityMode.allCases) { Text($0.label).tag($0) } }
        }
    }

    private var watchExperienceSection: some View {
        Section("App & Watch Experience") {
            Toggle("Haptics", isOn: $store.settings.hapticsEnabled)
            Toggle("Auto-Play Videos", isOn: $store.settings.autoPlayVideos)
            Toggle("Muted by Default", isOn: $store.settings.mutedByDefault)
            Toggle("Media Only (Photos & Videos)", isOn: $store.settings.mediaOnly)
            Toggle("Hide Read Posts", isOn: $store.settings.hideReadPosts)
            Toggle("Blur Spoilers & NSFW", isOn: $store.settings.blurSensitiveMedia)
            if AppBrand.isMicroblog { Toggle("Hide Reposts", isOn: $store.settings.hideReposts) }
        }
    }

    @ViewBuilder
    private var feedsAndFiltersSections: some View {
        Section {
            AddEntryRow(placeholder: AppBrand.inputPlaceholder, buttonTitle: "Add", tint: theme.tint, disableAutocorrect: true, text: $newChannelInput) {
                channelError = nil
                guard let parsed = AppBrand.parseChannelInput(newChannelInput) else {
                    channelError = "Enter a valid feed name or URL."
                    return
                }
                store.addChannel(parsed)
                newChannelInput = ""
            }
            if let channelError { Text(channelError).font(.caption).foregroundStyle(Color.red) }
            ForEach(store.channels) { ch in
                HStack(spacing: 12) {
                    Image(systemName: ch.symbolName).foregroundStyle(theme.tint).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.title).font(.body.weight(.medium))
                        Text(ch.webURLString).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
            }
            .onDelete { store.deleteChannels(at: $0) }
        } header: {
            Text(AppBrand.isMicroblog ? "Pinned Feeds" : "Pinned Communities & HN")
        } footer: {
            Text("Pinned items sync directly to the Feed strip and Apple Watch.")
        }

        Section("Watch Quick Replies") {
            AddEntryRow(placeholder: "Add 1-tap Watch reply...", buttonTitle: "Add", tint: theme.tint, text: $newQuickReply) {
                let clean = newQuickReply.trimmed
                if !clean.isEmpty && !store.settings.quickReplies.contains(clean) {
                    store.settings.quickReplies.append(clean)
                    store.persistAndSync(immediate: false)
                }
                newQuickReply = ""
            }
            ForEach(store.settings.quickReplies, id: \.self) { Label($0, systemImage: "text.bubble").font(.subheadline) }
                .onDelete { offsets in
                    for i in offsets.sorted(by: >) where store.settings.quickReplies.indices.contains(i) { store.settings.quickReplies.remove(at: i) }
                    if store.settings.quickReplies.isEmpty { store.settings.quickReplies = WatchQOLSettings.defaultQuickReplies }
                    store.persistAndSync(immediate: false)
                }
        }

        Section("Muted Keywords") {
            AddEntryRow(placeholder: "Hide posts containing...", buttonTitle: "Mute", tint: theme.tint, disableAutocorrect: true, text: $newMuteWord) {
                let clean = newMuteWord.trimmed
                if !clean.isEmpty && !store.settings.mutedKeywords.contains(clean) {
                    store.settings.mutedKeywords.append(clean)
                    store.persistAndSync(immediate: false)
                }
                newMuteWord = ""
            }
            ForEach(store.settings.mutedKeywords, id: \.self) { Label($0, systemImage: "speaker.slash").font(.subheadline) }
                .onDelete { offsets in
                    for i in offsets.sorted(by: >) where store.settings.mutedKeywords.indices.contains(i) { store.settings.mutedKeywords.remove(at: i) }
                }
        }
    }

    private var optionalFeedSection: some View {
        let hasCustomOverride = !store.settings.customFeedURL.trimmed.isEmpty
        let hasCustomOrToken = hasCustomOverride || !store.settings.apiToken.trimmed.isEmpty
        return Section {
            DisclosureGroup(isExpanded: $showOptionalFeed) {
                TextField("RSS / Atom / JSON Feed URL", text: $store.settings.customFeedURL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                SecureField(AppBrand.apiTokenPlaceholder, text: $store.settings.apiToken)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    Task { await store.testAPIConnection() }
                } label: {
                    HStack {
                        Label("Test Connection", systemImage: "bolt.horizontal.circle").foregroundStyle(theme.tint)
                        Spacer()
                        if store.isTestingConnection { ProgressView() }
                        else if let r = store.lastTestResult { TagPill(text: "\(r.latencyMs) ms", tint: r.ok ? .green : .orange).monospacedDigit() }
                    }
                }
                .disabled(store.isTestingConnection)
                if let r = store.lastTestResult {
                    Label("\(r.summary) (\(r.latencyMs) ms)", systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(r.ok ? Color.green : Color.orange)
                }
                if hasCustomOrToken {
                    Button(role: .destructive) {
                        store.settings.customFeedURL = ""
                        store.settings.apiToken = ""
                        store.lastTestResult = nil
                        store.persistAndSync(immediate: true)
                    } label: { Label("Clear Custom Feed & Token", systemImage: "xmark.circle").font(.subheadline) }
                }
            } label: {
                HStack(spacing: 8) {
                    Text("Custom RSS / API Feed").font(.subheadline.weight(.medium)).foregroundStyle(Color.primary)
                    Spacer()
                    if hasCustomOverride { TagPill(text: "Active", tint: .green) }
                    else { Text("Optional").font(.caption).foregroundStyle(Color.secondary) }
                }
            }
        } header: { Text("Advanced") } footer: { Text(AppBrand.apiSetupHint) }
    }

    private var backupStorageSection: some View {
        Section {
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                showingBackupSheet = true
            } label: {
                HStack {
                    Label("Export / Import JSON Backup", systemImage: "arrow.up.arrow.down.circle").foregroundStyle(theme.tint)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                store.clearReadHistory()
            } label: {
                HStack {
                    Label("Clear Read History", systemImage: "eye.slash").foregroundStyle(Color.primary)
                    Spacer()
                    Text(store.readPostIDs.isEmpty ? "Empty" : "\(store.readPostIDs.count) read").font(.caption).foregroundStyle(Color.secondary)
                }
            }
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                store.clearMediaAndFeedCache()
                cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
            } label: {
                HStack {
                    Label("Clear Media Cache", systemImage: "internaldrive").foregroundStyle(Color.primary)
                    Spacer()
                    Text(cacheUsageLabel).font(.caption).foregroundStyle(Color.secondary)
                }
            }
            Button(role: .destructive) { showingResetConfirmation = true } label: {
                Label("Reset Defaults", systemImage: "arrow.counterclockwise")
            }
        } header: { Text("Backup & Storage") } footer: {
            Text("JSON backups include accounts, Watch settings, pinned feeds, saved items, and Watch queue. Device-local searches are excluded.")
        }
    }
}

// MARK: - Live Miniature Apple Watch OLED Card

private struct WatchOLEDDeviceCard: View {
    @EnvironmentObject private var store: AppStore
    let theme: AccentTheme
    let onSyncNow: () -> Void

    private var watchAccent: Color { store.settings.resolvedAccent }
    private var watchFG: Color { store.settings.resolvedAccentForeground }
    private var titleSize: CGFloat { store.settings.textSize == .compact ? 8.5 : (store.settings.textSize == .large ? 11.0 : 9.5) }
    private var syncColor: Color {
        switch store.syncStatus {
        case "Synced": return .green
        case "Ready": return theme.tint
        case "Sync pending": return .orange
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 16) {
            ZStack(alignment: .trailing) {
                VStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(LinearGradient(colors: [Color(white: 0.50), Color(white: 0.24)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 4.5, height: 22)
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color(white: 0.28)).frame(width: 3.5, height: 28)
                }
                .offset(x: 4, y: -6)

                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.26), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 126, height: 154)
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black).padding(6)
                            .overlay(oledScreen.padding(11))
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .shadow(color: .black.opacity(0.26), radius: 10, y: 5)
            }
            .padding(.trailing, 2)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(AppBrand.appName).font(.headline)
                    TagPill(text: "v6.0", tint: theme.tint)
                }
                HStack(spacing: 6) {
                    if let active = store.activeAccount {
                        AvatarBadge(initials: active.badgeInitial, colorHex: active.colorHex, size: 17)
                        Text("\(active.label) · \(active.displaySubtitle)")
                            .font(.caption.weight(.medium)).foregroundStyle(Color.secondary).lineLimit(1)
                    } else {
                        Image(systemName: "bolt.horizontal.circle.fill").font(.caption).foregroundStyle(theme.tint)
                        Text("Native \(AppBrand.platformName) · Free")
                            .font(.caption.weight(.medium)).foregroundStyle(Color.secondary).lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    Circle().fill(syncColor).frame(width: 7, height: 7)
                    Text(store.syncStatus).font(.caption.weight(.semibold)).foregroundStyle(syncColor)
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(syncColor.opacity(0.14)))
                Text("\(store.queuedPosts.count) queued · \(store.postsReadToday) read today")
                    .font(.caption2).foregroundStyle(Color.secondary).lineLimit(1)
                Button(action: onSyncNow) {
                    Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 7.5)
                        .background(Capsule().fill(theme.pillFill))
                        .overlay(Capsule().strokeBorder(theme.pillBorder, lineWidth: 0.75))
                        .foregroundStyle(theme.pillForeground)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    private var oledScreen: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                BrandMarkView(size: 9)
                if let active = store.activeAccount {
                    AvatarBadge(initials: active.badgeInitial, colorHex: active.colorHex, size: 11)
                }
                Spacer()
                Text("10:09").font(.system(size: 8, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.9))
            }
            HStack(spacing: 3) {
                Image(systemName: store.activeChannel.symbolName)
                    .font(.system(size: 6.5, weight: .bold))
                Text(store.activeChannel.title)
                    .font(.system(size: 7.5, weight: .bold)).lineLimit(1)
            }
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .background(Capsule().fill(watchAccent)).foregroundStyle(watchFG)

            if store.settings.viewStyle == .bigCard {
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: [watchAccent.opacity(0.55), Color(white: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 36)
                        .overlay(alignment: .bottomLeading) {
                            Label(store.settings.mediaQuality == .dataSaver ? "Saver" : "HD", systemImage: "photo.fill")
                                .font(.system(size: 6, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
                        }
                    Text(store.activeChannel.title).font(.system(size: titleSize, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("Spin Crown to scroll").font(.system(size: max(7, titleSize - 1.2))).foregroundStyle(Color(white: 0.65)).lineLimit(1)
                    HStack(spacing: 8) {
                        Image(systemName: AppBrand.isMicroblog ? "heart.fill" : "arrow.up").foregroundStyle(watchAccent)
                        Image(systemName: "speaker.wave.2").foregroundStyle(Color(white: 0.65))
                        Image(systemName: "bookmark.fill").foregroundStyle(watchAccent)
                    }
                    .font(.system(size: 7.5, weight: .semibold))
                }
                .padding(6).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.11)))
            } else {
                VStack(spacing: 4) {
                    compactRow(store.channels.first?.title ?? "Home")
                    compactRow(store.channels.dropFirst().first?.title ?? "Saved")
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func compactRow(_ title: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(watchAccent).frame(width: 2.5, height: 22)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title).font(.system(size: titleSize, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text("Pinned feed").font(.system(size: max(7, titleSize - 1.2))).foregroundStyle(Color(white: 0.65)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.11)))
    }
}

// MARK: - Unified Add / Edit Account Sheet

private enum AccountEditorMode {
    case add
    case edit(AccountProfile)
}

private struct AccountEditorSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private let isEditing: Bool
    private let originalEphemeral: Bool
    private let onComplete: (Bool) -> Void

    @State private var label: String
    @State private var handle: String
    @State private var selectedHex: String
    @State private var ephemeralWeb: Bool
    @State private var customFeedURL = ""
    @State private var apiToken = ""
    @State private var showOptionalFeed = false

    init(mode: AccountEditorMode, onCreated: @escaping (Bool) -> Void = { _ in }) {
        self.onComplete = onCreated
        switch mode {
        case .add:
            isEditing = false
            originalEphemeral = false
            _label = State(initialValue: "")
            _handle = State(initialValue: "")
            _selectedHex = State(initialValue: AccountProfile.paletteHexes[2])
            _ephemeralWeb = State(initialValue: false)
        case .edit(let account):
            isEditing = true
            originalEphemeral = account.ephemeralWebSession
            _label = State(initialValue: account.label)
            _handle = State(initialValue: account.handle)
            _selectedHex = State(initialValue: account.colorHex)
            _ephemeralWeb = State(initialValue: account.ephemeralWebSession)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account Details") {
                    TextField(isEditing ? "Account Name" : "Account Name (e.g. Personal, Work)", text: $label)
                    TextField(AppBrand.isMicroblog ? "@handle.bsky.social (optional)" : "u/username (optional)", text: $handle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack(spacing: 10) {
                        Text("Badge Color")
                        Spacer()
                        ForEach(AccountProfile.paletteHexes, id: \.self) { hex in
                            Button { selectedHex = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 24, height: 24)
                                    .overlay(Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).opacity(selectedHex == hex ? 1 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Toggle("Private Session (Don't Save Cookies)", isOn: $ephemeralWeb)
                } footer: {
                    Text(isEditing
                         ? "Changing Private Session reloads this account's web session immediately."
                         : "Leave off to keep this account signed in separately alongside your other accounts.")
                }

                if !isEditing {
                    Section {
                        DisclosureGroup("Optional RSS / API Feed", isExpanded: $showOptionalFeed) {
                            TextField("RSS / Atom / JSON Feed URL", text: $customFeedURL)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            SecureField(AppBrand.apiTokenPlaceholder, text: $apiToken)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Account" : "Add Real Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add", action: submit)
                        .disabled(label.trimmed.isEmpty)
                }
            }
        }
    }

    private func submit() {
        if isEditing {
            store.updateActiveAccount(label: label, handle: handle, colorHex: selectedHex, ephemeralWebSession: ephemeralWeb)
            let changed = (ephemeralWeb != originalEphemeral)
            dismiss()
            onComplete(changed)
        } else {
            let hasNativeSource = !customFeedURL.trimmed.isEmpty || !apiToken.trimmed.isEmpty
            store.addAccount(label: label, handle: handle, colorHex: selectedHex, apiToken: apiToken, customFeedURL: customFeedURL, ephemeralWebSession: ephemeralWeb)
            dismiss()
            onComplete(hasNativeSource)
        }
    }
}

private struct BackupRestoreSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let theme: AccentTheme

    @State private var exportedJSON = ""
    @State private var copied = false
    @State private var importInput = ""
    @State private var statusMessage: String?
    @State private var importOK = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Includes accounts, Watch settings, pinned feeds, saved items, and Watch queue. Device-local searches are excluded.", systemImage: "lock.shield.fill")
                        .font(.caption).foregroundStyle(Color.secondary).symbolRenderingMode(.hierarchical)
                }
                Section("Export Backup") {
                    Button {
                        exportedJSON = store.exportBackupJSON()
                        UIPasteboard.general.string = exportedJSON
                        copied = true
                    } label: {
                        Label(copied ? "Copied Backup JSON" : "Copy Backup JSON to Clipboard", systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(copied ? Color.green : theme.tint)
                    }
                    if !exportedJSON.isEmpty {
                        ScrollView {
                            Text(exportedJSON)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(Color.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 110)
                    }
                }
                Section {
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            importInput = clip
                            statusMessage = nil
                        } else {
                            importOK = false
                            statusMessage = "Clipboard does not contain text."
                        }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard").foregroundStyle(theme.tint)
                    }
                    TextEditor(text: $importInput)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 120)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button {
                        let ok = store.importBackupJSON(importInput)
                        importOK = ok
                        statusMessage = ok ? "Backup restored and synced to Apple Watch." : "Invalid backup JSON. Paste a valid \(AppBrand.appName) backup."
                    } label: {
                        Label("Restore Backup", systemImage: "arrow.down.doc.fill").font(.subheadline.weight(.semibold)).foregroundStyle(theme.tint)
                    }
                    .disabled(importInput.trimmed.isEmpty)
                    if let statusMessage {
                        Label(statusMessage, systemImage: importOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(importOK ? Color.green : Color.orange)
                    }
                } header: { Text("Import / Restore Backup") } footer: {
                    Text("Restoring replaces current accounts, settings, feeds, saved items, and queue while keeping device-local searches private.")
                }
            }
            .navigationTitle("Backup & Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { exportedJSON = store.exportBackupJSON() }
        }
    }
}

// MARK: - Native Sign In Sheet (Auto-Syncs to Apple Watch)

private struct NativeSignInSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let theme: AccentTheme
    var onSignedIn: () -> Void = {}

    @State private var identifier = ""
    @State private var secret = ""
    @State private var totp = ""
    @State private var instanceHost = AppBrand.defaultInstanceHost
    @State private var showServerField = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !identifier.trimmed.isEmpty && !secret.isEmpty && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        BrandMarkView(size: 32)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Sign In to \(AppBrand.platformName)")
                                .font(.subheadline.weight(.bold))
                            Text(AppBrand.loginHelpNote)
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Credentials") {
                    TextField(AppBrand.loginIdentifierLabel, text: $identifier)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                    SecureField(AppBrand.loginSecretLabel, text: $secret)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                    if AppBrand.supportsTOTP {
                        TextField("2FA Code (if enabled)", text: $totp)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                    }
                }

                Section {
                    DisclosureGroup("Server / Instance", isExpanded: $showServerField) {
                        TextField(AppBrand.defaultInstanceHost, text: $instanceHost)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                } footer: {
                    Text("Default: \(AppBrand.defaultInstanceHost). Your session token syncs directly to Apple Watch over WatchConnectivity.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.orange)
                    }
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView()
                                Text("Signing in...").font(.subheadline.weight(.semibold))
                            } else {
                                Label("Sign In & Sync to Watch", systemImage: "applewatch.radiowaves.left.and.right")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                        }
                        .foregroundStyle(canSubmit ? theme.tint : Color.secondary)
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
        }
    }

    private func submit() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            _ = try await store.signInNativeAccount(
                identifier: identifier.trimmed,
                secret: secret,
                instanceHost: instanceHost.trimmed.isEmpty ? AppBrand.defaultInstanceHost : instanceHost.trimmed,
                totp: totp.trimmed
            )
            Haptics.fire(.success, enabled: store.settings.hapticsEnabled)
            dismiss()
            onSignedIn()
        } catch {
            Haptics.fire(.error, enabled: store.settings.hapticsEnabled)
            errorMessage = error.localizedDescription
        }
    }
}

