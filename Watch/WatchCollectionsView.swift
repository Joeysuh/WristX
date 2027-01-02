import SwiftUI
import WatchKit

enum WatchCollectionTab: String, CaseIterable, Identifiable {
    case saved = "Saved", queue = "Queue"
    var id: String { rawValue }
}

struct WatchCollectionsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var webLauncher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: WatchCollectionTab
    @State private var selectedPostID: String?

    init(initialTab: WatchCollectionTab = .saved) {
        _selectedTab = State(initialValue: initialTab)
    }

    private var currentPosts: [SocialPost] { selectedTab == .saved ? store.savedPosts : store.queuedPosts }
    private var accent: Color { store.settings.resolvedAccent }
    private var accentForeground: Color { store.settings.resolvedAccentForeground }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 5) {
                        WatchFilterPill(title: "Saved (\(store.savedPosts.count))", symbol: "bookmark.fill", isSelected: selectedTab == .saved, accent: accent, accentForeground: accentForeground, expand: true) {
                            switchTab(.saved)
                        }
                        WatchFilterPill(title: "Queue (\(store.queuedPosts.count))", symbol: "clock.fill", isSelected: selectedTab == .queue, accent: accent, accentForeground: accentForeground, expand: true) {
                            switchTab(.queue)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                if currentPosts.isEmpty {
                    emptySection
                } else {
                    Section("\(selectedTab.rawValue) (\(currentPosts.count))") {
                        ForEach(currentPosts) { post in
                            Button { openItem(post) } label: {
                                WatchPostSummaryRow(post: post, accent: accent)
                            }
                        }
                        .onDelete { offsets in
                            if selectedTab == .saved { store.removeSavedPost(at: offsets) }
                            else { store.removeQueuedPost(at: offsets) }
                        }
                    }
                }
            }
            .navigationTitle(selectedTab.rawValue)
            .sheet(item: Binding(postID: $selectedPostID)) { PostDetailWatchView(postID: $0.id) }
        }
    }

    private var emptySection: some View {
        let isSaved = selectedTab == .saved
        let otherTab: WatchCollectionTab = isSaved ? .queue : .saved
        let otherCount = isSaved ? store.queuedPosts.count : store.savedPosts.count

        return Section {
            VStack(spacing: 8) {
                Image(systemName: isSaved ? "bookmark" : "clock")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(accent)
                Text(isSaved ? "No Saved Items" : "Queue Empty")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.white)
                Text(isSaved ? "Save threads from iPhone or Watch for quick access." : "Send real posts from iPhone to open them on Watch.")
                    .font(.caption2)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                if otherCount > 0 {
                    Button { switchTab(otherTab) } label: {
                        Text("View \(otherTab.rawValue) (\(otherCount))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentForeground)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Capsule().fill(accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .listRowBackground(Color.clear)
        }
    }

    private func openItem(_ post: SocialPost) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        if post.isWebOnlyItem, let url = post.webURL {
            dismiss()
            webLauncher.openAfterDismiss(url: url, ephemeral: store.shouldUseEphemeralWebSession, hapticsEnabled: store.settings.hapticsEnabled)
        } else {
            selectedPostID = post.id
        }
    }

    private func switchTab(_ tab: WatchCollectionTab) {
        WatchHaptic.play(.click, enabled: store.settings.hapticsEnabled)
        withAnimation(.easeOut(duration: 0.16)) { selectedTab = tab }
    }
}
