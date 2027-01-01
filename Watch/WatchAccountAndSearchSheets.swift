import SwiftUI
import WatchKit

struct WatchAccountSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var newLabel = ""
    @State private var newHandle = ""
    @State private var newIsPrivateWeb = true

    var body: some View {
        NavigationStack {
            List {
                Section("Switch Account") {
                    ForEach(store.accounts) { account in
                        let isActive = account.id == store.activeAccountID
                        Button {
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                            store.switchAccount(to: account.id)
                            dismiss()
                            if account.hasLiveNativeSource {
                                Task { await store.refreshFeed() }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: account.colorHex))
                                        .frame(width: 24, height: 24)
                                    Text(account.badgeInitial)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.label)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text("\(account.handle) · \(account.modeLabel)")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 2)

                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.footnote)
                                        .foregroundStyle(AppBrand.accentColor)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.compactMap { store.accounts.indices.contains($0) ? store.accounts[$0].id : nil }
                        for id in ids {
                            store.deleteAccount(id: id)
                        }
                    }
                }

                Section {
                    Button {
                        if let url = URL(string: AppBrand.loginWebURLString) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                webLauncher.open(
                                    url: url,
                                    ephemeral: store.shouldUseEphemeralWebSession,
                                    hapticsEnabled: store.settings.hapticsEnabled
                                )
                            }
                        }
                    } label: {
                        Label("Sign In / Switch Web Login", systemImage: "person.badge.key.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(AppBrand.accentColor)
                    }
                } footer: {
                    Text(store.activeAccount.ephemeralWebSession
                         ? "\(store.activeAccount.label) uses an isolated private web session so cookies never mix with Main."
                         : "\(store.activeAccount.label) keeps its Live Web sign-in on Watch. Switch to Alt or Guest for an isolated session.")
                }

                Section("Add Profile on Watch") {
                    TextField("Name (e.g. Work)", text: $newLabel)
                        .font(.caption)
                    TextField(AppBrand.platformName == "X" ? "@handle (optional)" : "u/user (optional)", text: $newHandle)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Private Web Session", isOn: $newIsPrivateWeb)
                        .font(.caption)
                    Button {
                        let colorIdx = store.accounts.count % AccountProfile.paletteHexes.count
                        store.addAccount(
                            label: newLabel,
                            handle: newHandle,
                            colorHex: AccountProfile.paletteHexes[colorIdx],
                            ephemeralWebSession: newIsPrivateWeb
                        )
                        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                        newLabel = ""
                        newHandle = ""
                        dismiss()
                    } label: {
                        Label("Create & Switch", systemImage: "plus.circle.fill")
                            .font(.footnote.weight(.semibold))
                    }
                    .tint(AppBrand.accentColor)
                    .disabled(newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Accounts")
        }
    }
}

struct WatchSearchSheet: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var liveResults: [SocialPost] = []
    @State private var isSearching = false
    @State private var selectedPostID: String?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayedMatches: [SocialPost] {
        if !liveResults.isEmpty { return liveResults }
        return store.searchCachedPosts(query: trimmedQuery)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Dictate or type search...", text: $query)
                        .font(.footnote)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            runSearch(query)
                        }

                    if !trimmedQuery.isEmpty {
                        Button {
                            runSearch(trimmedQuery)
                        } label: {
                            HStack {
                                Label(
                                    store.settings.hasLiveNativeSource ? "Search Native Feed" : "Search Live \(AppBrand.platformName)",
                                    systemImage: "magnifyingglass"
                                )
                                .font(.footnote.weight(.semibold))
                                Spacer()
                                if isSearching {
                                    ProgressView().scaleEffect(0.65)
                                }
                            }
                        }
                        .tint(AppBrand.accentColor)

                        if store.settings.hasLiveNativeSource {
                            Button {
                                openWebSearch(trimmedQuery)
                            } label: {
                                Label("Open in Live Web", systemImage: "safari")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            if let parsed = AppBrand.parseChannelInput(trimmedQuery) {
                                store.addChannel(parsed)
                                store.recordLocalSearch(trimmedQuery)
                                if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.success) }
                                dismiss()
                                Task { await store.refreshFeed(channel: parsed) }
                            }
                        } label: {
                            Label("Pin as Watch Feed", systemImage: "pin.fill")
                                .font(.caption)
                        }
                    }
                } footer: {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                        Text("Watch-only search (\(store.activeAccount.label)) · Separate from iPhone")
                    }
                }

                if !displayedMatches.isEmpty {
                    Section("Matches (\(displayedMatches.count))") {
                        ForEach(displayedMatches.prefix(12)) { post in
                            Button {
                                selectedPostID = post.id
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(post.title ?? post.body)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(2)
                                    Text("\(post.community ?? post.author) · \(post.relativeTime)")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if !store.localSearches.isEmpty {
                    Section("Watch Recent (\(store.localSearches.count))") {
                        ForEach(store.localSearches) { entry in
                            Button {
                                query = entry.query
                                runSearch(entry.query)
                            } label: {
                                HStack {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text(entry.query)
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.removeLocalSearch(at: offsets)
                        }

                        Button(role: .destructive) {
                            store.clearLocalSearches()
                            if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                        } label: {
                            Label("Clear Watch History", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Search")
            .sheet(item: Binding(
                get: { selectedPostID.map { SearchPostSelection(id: $0) } },
                set: { selectedPostID = $0?.id }
            )) { sel in
                PostDetailWatchView(postID: sel.id)
            }
        }
    }

    private func runSearch(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if store.settings.hapticsEnabled { WKInterfaceDevice.current().play(.click) }
        store.recordLocalSearch(clean)

        if store.settings.hasLiveNativeSource {
            isSearching = true
            Task {
                liveResults = await store.runLiveNativeSearch(query: clean)
                isSearching = false
            }
        } else {
            openWebSearch(clean)
        }
    }

    private func openWebSearch(_ q: String) {
        store.recordLocalSearch(q)
        guard let url = AppBrand.searchWebURL(query: q) else { return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            webLauncher.open(
                url: url,
                ephemeral: store.shouldUseEphemeralWebSession,
                hapticsEnabled: store.settings.hapticsEnabled
            )
        }
    }
}

private struct SearchPostSelection: Identifiable {
    let id: String
}
