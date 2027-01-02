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

    var pillFill: Color {
        preset == .monochrome && scheme == .light ? Color(white: 0.12) : preset.color
    }

    var pillForeground: Color {
        if preset == .monochrome { return scheme == .light ? .white : .black }
        return preset == .amber ? .black : .white
    }

    var prominentForeground: Color {
        if preset == .monochrome { return scheme == .light ? .white : .black }
        return preset == .amber && scheme == .dark ? .black : .white
    }

    var pillBorder: Color {
        preset == .monochrome && scheme == .dark ? Color.white.opacity(0.24) : .clear
    }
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
        .foregroundStyle(foreground ?? (filled ? .white : tint))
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

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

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
    @Environment(\.openURL) private var openURL
    @State private var selectedTab: CompanionTab = .feed

    private var theme: AccentTheme { AccentTheme(preset: store.settings.accentPreset, scheme: colorScheme) }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                CompanionFeedPreviewView(
                    onOpenStudio: { selectedTab = .studio },
                    onOpenAccounts: { selectedTab = .accounts }
                )
                .tabItem { Label("Feed", systemImage: "newspaper.fill") }
                .tag(CompanionTab.feed)

                AccountsTabView(theme: theme)
                    .tabItem { Label("Accounts", systemImage: "person.2.circle.fill") }
                    .tag(CompanionTab.accounts)

                LibraryTabView(theme: theme)
                    .tabItem { Label("Library", systemImage: "bookmark.fill") }
                    .badge(store.queuedPosts.count)
                    .tag(CompanionTab.library)

                WatchStudioTabView(theme: theme)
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
        .onChange(of: store.settings) { _, _ in store.persistAndSync(immediate: false) }
        .onContinueUserActivity("com.wrist.viewpost") { activity in
            selectedTab = .feed
            if let url = activity.webpageURL { openURL(url) }
        }
    }
}

// MARK: - Tab 2: Accounts & iPhone-Only Search

private struct AccountsTabView: View {
    @EnvironmentObject private var store: AppStore
    let theme: AccentTheme

    @State private var searchInput = ""
    @State private var showingAddAccount = false

    private var trimmedQuery: String { searchInput.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var matchedPosts: [SocialPost] {
        trimmedQuery.isEmpty ? [] : Array(store.searchCachedPosts(query: trimmedQuery).prefix(8))
    }

    var body: some View {
        NavigationStack {
            List {
                accountsSection
                searchSection
            }
            .navigationTitle("Accounts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                        showingAddAccount = true
                    } label: { Image(systemName: "person.badge.plus") }
                    .accessibilityLabel("Add Account Profile")
                }
            }
            .sheet(isPresented: $showingAddAccount) { AddAccountSheet() }
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach(store.accounts) { account in
                let isActive = account.id == store.activeAccountID
                Button {
                    Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                    store.switchAccount(to: account.id)
                } label: {
                    HStack(spacing: 12) {
                        AvatarBadge(initials: account.badgeInitial, colorHex: account.colorHex, size: 40, ringColor: isActive ? theme.tint : nil)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(account.label).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                TagPill(text: account.modeLabel, tint: account.hasLiveNativeSource ? theme.tint : .secondary)
                                if account.ephemeralWebSession {
                                    TagPill(text: "Private Web", systemImage: "hand.raised.fill", tint: .indigo)
                                }
                            }
                            Text("\(account.handle) · \(store.savedCount(for: account.id)) saved · \(store.searchHistoryCount(for: account.id)) searches")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if isActive {
                            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.tint)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .deleteDisabled(store.accounts.count <= 1)
            }
            .onDelete { offsets in
                offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }
                    .forEach { store.deleteAccount(id: $0) }
            }

            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                showingAddAccount = true
            } label: {
                Label("Add Account Profile", systemImage: "plus.circle.fill")
                    .font(.body.weight(.medium)).foregroundStyle(theme.tint)
            }
        } header: {
            Text("Account Profiles")
        } footer: {
            Text("Each account isolates saved posts, Watch queue, feed cache, optional feed URL or API token, and private web sessions.")
        }
    }

    private var searchSection: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search \(AppBrand.platformName) on iPhone...", text: $searchInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { store.recordLocalSearch(searchInput) }
                if !searchInput.isEmpty {
                    Button { searchInput = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
                if !trimmedQuery.isEmpty, let webURL = AppBrand.searchWebURL(query: trimmedQuery) {
                    Link(destination: webURL) { TagPill.accent("Web", icon: "safari", theme: theme) }
                        .buttonStyle(.borderless)
                        .simultaneousGesture(TapGesture().onEnded { store.recordLocalSearch(trimmedQuery) })
                }
            }

            if !trimmedQuery.isEmpty {
                if matchedPosts.isEmpty {
                    Label("No loaded posts match \"\(trimmedQuery)\". Tap Web to search live.", systemImage: "doc.text.magnifyingglass")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(matchedPosts) { post in
                        let queued = store.isQueued(post.id)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(post.title ?? post.body).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text("\(post.community ?? post.author) · \(post.relativeTime)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Button {
                                Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                                store.toggleQueue(postID: post.id)
                            } label: {
                                Image(systemName: queued ? "clock.badge.checkmark.fill" : "clock.badge.plus")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(queued ? theme.tint : Color.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(queued ? "Remove from Watch Queue" : "Send to Watch Queue")
                            if let url = post.webURL {
                                Link(destination: url) {
                                    Image(systemName: "arrow.up.right.square").font(.subheadline).foregroundStyle(theme.tint)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }

            ForEach(store.localSearches) { entry in
                HStack(spacing: 10) {
                    Image(systemName: "iphone").font(.caption).foregroundStyle(.secondary)
                    Button { searchInput = entry.query } label: {
                        Text(entry.query).font(.subheadline).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                    if let url = AppBrand.searchWebURL(query: entry.query) {
                        Link(destination: url) {
                            Image(systemName: "safari").font(.subheadline).foregroundStyle(theme.tint)
                        }
                        .buttonStyle(.borderless)
                    }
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
            Text("Filters loaded posts under \(store.activeAccount.label). History stays strictly on this iPhone.")
        }
    }
}

// MARK: - Tab 3: Library (Saved Offline & Watch Queue)

private enum LibrarySegment: String, CaseIterable, Identifiable {
    case saved, queue
    var id: String { rawValue }
}

private struct LibraryTabView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var speech = SpeechManager.shared
    let theme: AccentTheme

    @State private var segment: LibrarySegment = .saved
    @State private var searchQuery = ""

    private var query: String { searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private var displayedPosts: [SocialPost] {
        let source = segment == .saved ? store.savedPosts : store.queuedPosts
        guard !query.isEmpty else { return source }
        return source.filter {
            "\($0.title ?? "") \($0.body) \($0.author) \($0.handle) \($0.community ?? "") \($0.flairText ?? "")"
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
                            Text(emptyDescription)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section {
                        ForEach(displayedPosts) { post in
                            LibraryPostRow(post: post, mode: segment, theme: theme)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { remove(ids: [post.id]) } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    leadingSwipeAction(for: post)
                                }
                        }
                        .onDelete { offsets in
                            remove(ids: Set(offsets.compactMap { displayedPosts.indices.contains($0) ? displayedPosts[$0].id : nil }))
                        }
                    } header: {
                        Text("\(store.activeAccount.label) · \(segment == .saved ? "Saved Offline" : "Synced to Apple Watch")")
                    }
                }
            }
            .navigationTitle("Library")
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: segment == .saved ? "Filter saved posts..." : "Filter Watch queue..."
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

    private var emptyDescription: String {
        if !query.isEmpty { return "No \(segment == .saved ? "saved" : "queued") posts match \"\(searchQuery)\"." }
        return segment == .saved
            ? "Bookmark posts on iPhone or Apple Watch to read offline under \(store.activeAccount.label)."
            : "Tap Watch on any Feed card to queue posts for offline Apple Watch reading."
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

    private var isSpeaking: Bool { speech.isSpeaking(postID: post.id) }
    private var isQueued: Bool { store.isQueued(post.id) }
    private var isBlurred: Bool { post.isSensitive && store.settings.blurSensitiveMedia }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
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
                    Text(post.title ?? post.body).font(.subheadline.weight(.semibold)).lineLimit(2)
                    if let title = post.title, !title.isEmpty, !post.body.isEmpty, post.body != title {
                        Text(post.body).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text("\(post.community ?? post.author) · \(post.relativeTime)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }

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
                        Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.tint).frame(width: 28, height: 28)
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

    @State private var newChannelInput = ""
    @State private var newMuteWord = ""
    @State private var newQuickReply = ""
    @State private var channelError: String?
    @State private var cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
    @State private var showingBackupSheet = false
    @State private var showingResetConfirmation = false

    private static let rssPresets: [(String, String)] = [
        ("NASA News", "https://www.nasa.gov/rss/dyn/breaking_news.rss"),
        ("Hacker News", "https://hnrss.org/frontpage"),
        ("TechCrunch", "https://techcrunch.com/feed/")
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    WatchOLEDPreviewCard(theme: theme) {
                        Haptics.fire(.medium, enabled: store.settings.hapticsEnabled)
                        store.persistAndSync(immediate: true)
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                }
                appearanceSection
                feedSourceSection
                playbackPrivacySection
                feedsAndFiltersSections
                backupStorageSection
            }
            .navigationTitle("Watch Studio")
            .onAppear { cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage() }
            .sheet(isPresented: $showingBackupSheet) { BackupRestoreSheet(theme: theme) }
            .alert("Reset Defaults?", isPresented: $showingResetConfirmation) {
                Button("Reset", role: .destructive) { store.resetDefaults() }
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
                    Text(store.settings.accentPreset.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
                                        .overlay {
                                            if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(preset.foregroundOnAccent) }
                                        }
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

            Picker("Watch Launch Mode", selection: $store.settings.launchMode) { ForEach(WatchLaunchMode.allCases) { Text($0.label).tag($0) } }
            Picker("Feed Style", selection: $store.settings.viewStyle) { ForEach(FeedViewStyle.allCases) { Text($0.label).tag($0) } }
            if AppBrand.platformName == "Reddit" {
                Picker("Default Sort", selection: $store.settings.sortOrder) { ForEach(FeedSortOrder.allCases) { Text($0.label).tag($0) } }
            }
            Picker("Text Size", selection: $store.settings.textSize) { ForEach(FeedTextSize.allCases) { Text($0.label).tag($0) } }
            Picker("Media Bandwidth", selection: $store.settings.mediaQuality) { ForEach(MediaQualityMode.allCases) { Text($0.label).tag($0) } }
        }
    }

    private var feedSourceSection: some View {
        Section {
            Toggle("Isolated Private Web Session", isOn: Binding(
                get: { store.activeAccount.ephemeralWebSession },
                set: { val in
                    let a = store.activeAccount
                    store.updateActiveAccount(label: a.label, handle: a.handle, colorHex: a.colorHex, ephemeralWebSession: val)
                }
            ))
            TextField("Custom Feed URL (RSS / Atom / JSON Feed)", text: $store.settings.customFeedURL)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Free presets:").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Self.rssPresets, id: \.0) { name, url in
                        let active = store.settings.customFeedURL == url
                        Button {
                            Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                            store.settings.customFeedURL = url
                            store.persistAndSync(immediate: true)
                            Task { await store.refreshFeed() }
                        } label: { active ? TagPill.accent(name, theme: theme) : TagPill.neutral(name) }
                        .buttonStyle(.plain)
                    }
                    if !store.settings.customFeedURL.isEmpty {
                        Button {
                            Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                            store.settings.customFeedURL = ""
                            store.persistAndSync(immediate: true)
                        } label: { TagPill(text: "Clear", tint: .red) }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            SecureField(AppBrand.apiTokenPlaceholder, text: $store.settings.apiToken)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                Task { await store.testAPIConnection() }
            } label: {
                HStack {
                    Label("Test Live Connection", systemImage: "bolt.horizontal.circle").foregroundStyle(theme.tint)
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
        } header: {
            Text("\(store.activeAccount.label) · Feed Source")
        } footer: {
            Text(AppBrand.apiSetupHint)
        }
    }

    private var playbackPrivacySection: some View {
        Section("Playback & Privacy") {
            Toggle("Auto-Play Videos", isOn: $store.settings.autoPlayVideos)
            Toggle("Muted by Default", isOn: $store.settings.mutedByDefault)
            Toggle("Media Only (Photos & Videos)", isOn: $store.settings.mediaOnly)
            Toggle("Hide Read Posts", isOn: $store.settings.hideReadPosts)
            Toggle("Blur Spoilers & NSFW", isOn: $store.settings.blurSensitiveMedia)
            if AppBrand.platformName == "X" { Toggle("Hide Reposts", isOn: $store.settings.hideReposts) }
            Toggle("Haptic Clicks", isOn: $store.settings.hapticsEnabled)
            Toggle("Stay Signed In (Main Live Web)", isOn: $store.settings.staySignedInWeb)
        }
    }

    @ViewBuilder
    private var feedsAndFiltersSections: some View {
        Section("Pinned Watch Feeds") {
            AddEntryRow(placeholder: AppBrand.inputPlaceholder, buttonTitle: "Add", tint: theme.tint, disableAutocorrect: true, text: $newChannelInput) {
                channelError = nil
                guard let parsed = AppBrand.parseChannelInput(newChannelInput) else {
                    channelError = "Enter a valid feed name or URL."; return
                }
                store.addChannel(parsed); newChannelInput = ""
            }
            if let channelError { Text(channelError).font(.caption).foregroundStyle(.red) }
            ForEach(store.channels) { ch in
                HStack(spacing: 12) {
                    Image(systemName: ch.symbolName).foregroundStyle(theme.tint).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.title).font(.body.weight(.medium))
                        Text(ch.webURLString).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .onDelete { store.deleteChannels(at: $0) }
        }

        Section("Watch Quick Replies") {
            AddEntryRow(placeholder: "Add 1-tap Watch reply...", buttonTitle: "Add", tint: theme.tint, text: $newQuickReply) {
                let clean = newQuickReply.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !store.settings.quickReplies.contains(clean) {
                    store.settings.quickReplies.append(clean); store.persistAndSync(immediate: false)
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
                let clean = newMuteWord.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !store.settings.mutedKeywords.contains(clean) {
                    store.settings.mutedKeywords.append(clean); store.persistAndSync(immediate: false)
                }
                newMuteWord = ""
            }
            ForEach(store.settings.mutedKeywords, id: \.self) { Label($0, systemImage: "speaker.slash").font(.subheadline) }
                .onDelete { offsets in
                    for i in offsets.sorted(by: >) where store.settings.mutedKeywords.indices.contains(i) { store.settings.mutedKeywords.remove(at: i) }
                    store.persistAndSync(immediate: false)
                }
        }
    }

    private var backupStorageSection: some View {
        Section {
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled); showingBackupSheet = true
            } label: {
                HStack {
                    Label("Export / Import JSON Backup", systemImage: "arrow.up.arrow.down.circle").foregroundStyle(theme.tint)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled); store.clearReadHistory()
            } label: {
                HStack {
                    Label("Clear Read History", systemImage: "eye.slash").foregroundStyle(.primary)
                    Spacer()
                    Text(store.readPostIDs.isEmpty ? "Empty" : "\(store.readPostIDs.count) read").font(.caption).foregroundStyle(.secondary)
                }
            }
            Button {
                Haptics.fire(.light, enabled: store.settings.hapticsEnabled)
                store.clearMediaAndFeedCache()
                cacheUsageLabel = WatchImageCache.shared.formattedDiskUsage()
            } label: {
                HStack {
                    Label("Clear Media Cache", systemImage: "internaldrive").foregroundStyle(.primary)
                    Spacer()
                    Text(cacheUsageLabel).font(.caption).foregroundStyle(.secondary)
                }
            }
            Button(role: .destructive) { showingResetConfirmation = true } label: {
                Label("Reset Defaults", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Backup & Storage")
        } footer: {
            Text("JSON backups include accounts, Watch settings, feeds, saved posts, and Watch queue. Device-local searches are excluded.")
        }
    }
}

// MARK: - Live Miniature Apple Watch OLED Preview

private struct WatchOLEDPreviewCard: View {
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
                    TagPill(text: "v4.0", tint: theme.tint)
                }
                HStack(spacing: 6) {
                    AvatarBadge(initials: store.activeAccount.badgeInitial, colorHex: store.activeAccount.colorHex, size: 17)
                    Text("\(store.activeAccount.label) · \(store.activeAccount.modeLabel)")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Circle().fill(syncColor).frame(width: 7, height: 7)
                    Text(store.syncStatus).font(.caption.weight(.semibold)).foregroundStyle(syncColor)
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(syncColor.opacity(0.14)))
                Text("\(store.queuedPosts.count) queued · \(store.postsReadToday) read today")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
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
                AvatarBadge(initials: store.activeAccount.badgeInitial, colorHex: store.activeAccount.colorHex, size: 11)
                Spacer()
                Text("10:09").font(.system(size: 8, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.9))
            }
            HStack(spacing: 3) {
                Image(systemName: store.settings.launchMode == .liveWeb ? "safari.fill" : store.activeChannel.symbolName).font(.system(size: 6.5, weight: .bold))
                Text(store.settings.launchMode == .liveWeb ? "Live Web" : store.activeChannel.title).font(.system(size: 7.5, weight: .bold)).lineLimit(1)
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
                    Text(AppBrand.platformName == "Reddit" ? "Top discussion" : "Live headline")
                        .font(.system(size: titleSize, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("Spin Crown to scroll").font(.system(size: max(7, titleSize - 1.2))).foregroundStyle(Color(white: 0.65)).lineLimit(1)
                    HStack(spacing: 8) {
                        Image(systemName: AppBrand.platformName == "Reddit" ? "arrow.up" : "heart.fill").foregroundStyle(watchAccent)
                        Image(systemName: "speaker.wave.2").foregroundStyle(Color(white: 0.65))
                        Image(systemName: "bookmark.fill").foregroundStyle(watchAccent)
                    }
                    .font(.system(size: 7.5, weight: .semibold))
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.11)))
            } else {
                VStack(spacing: 4) {
                    compactRow(AppBrand.platformName == "Reddit" ? "r/technology" : "@SpaceX")
                    compactRow(AppBrand.platformName == "Reddit" ? "r/apple" : "@NASA")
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
                Text("Compact OLED row").font(.system(size: max(7, titleSize - 1.2))).foregroundStyle(Color(white: 0.65)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.11)))
    }
}

// MARK: - Sheets

private struct AddAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var handle = ""
    @State private var selectedHex = AccountProfile.paletteHexes[2]
    @State private var customFeedURL = ""
    @State private var apiToken = ""
    @State private var ephemeralWeb = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Account Name (e.g. Alt, Work)", text: $label)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/username (optional)", text: $handle)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack(spacing: 10) {
                        Text("Badge Color"); Spacer()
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
                    Toggle("Isolated Private Web Session", isOn: $ephemeralWeb)
                    TextField("Custom Feed URL (RSS / Atom / JSON)", text: $customFeedURL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    SecureField(AppBrand.apiTokenPlaceholder, text: $apiToken)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: {
                    Text("Isolate alt or guest accounts so Live Web logins never collide with your primary account.")
                }
            }
            .navigationTitle("Add Account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        store.addAccount(label: label, handle: handle, colorHex: selectedHex, apiToken: apiToken, customFeedURL: customFeedURL, ephemeralWebSession: ephemeralWeb)
                        dismiss()
                    }
                    .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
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
                    Label("Includes accounts, Watch settings, pinned feeds, saved posts, and Watch queue. Device-local searches are excluded.", systemImage: "lock.shield.fill")
                        .font(.caption).foregroundStyle(.secondary).symbolRenderingMode(.hierarchical)
                }
                Section("Export Backup") {
                    Button {
                        exportedJSON = store.exportBackupJSON()
                        UIPasteboard.general.string = exportedJSON
                        copied = true
                    } label: {
                        Label(copied ? "Copied Backup JSON" : "Copy Backup JSON to Clipboard", systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(copied ? Color.green : theme.tint)
                    }
                    if !exportedJSON.isEmpty {
                        ScrollView {
                            Text(exportedJSON).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }
                        .frame(maxHeight: 110)
                    }
                }
                Section {
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty { importInput = clip; statusMessage = nil }
                        else { importOK = false; statusMessage = "Clipboard does not contain text." }
                    } label: {
                        Label("Paste from Clipboard", systemImage: "doc.on.clipboard").foregroundStyle(theme.tint)
                    }
                    TextEditor(text: $importInput).font(.system(.caption, design: .monospaced)).frame(minHeight: 120)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button {
                        let ok = store.importBackupJSON(importInput)
                        importOK = ok
                        statusMessage = ok ? "Backup restored and synced to Apple Watch." : "Invalid backup JSON. Paste a valid \(AppBrand.appName) backup."
                    } label: {
                        Label("Restore Backup", systemImage: "arrow.down.doc.fill").font(.subheadline.weight(.semibold)).foregroundStyle(theme.tint)
                    }
                    .disabled(importInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let statusMessage {
                        Label(statusMessage, systemImage: importOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(importOK ? Color.green : Color.orange)
                    }
                } header: {
                    Text("Import / Restore Backup")
                } footer: {
                    Text("Restoring replaces current accounts, settings, feeds, saved posts, and queue while keeping device-local searches private.")
                }
            }
            .navigationTitle("Backup & Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { exportedJSON = store.exportBackupJSON() }
        }
    }
}
