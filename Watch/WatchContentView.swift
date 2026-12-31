import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var store: BookmarkStore
    @EnvironmentObject private var launcher: WatchWebLauncher

    @AppStorage("autoOpen") private var autoOpen = true
    @AppStorage("staySignedIn") private var staySignedIn = AppBrand.defaultStaySignedIn

    @State private var didAutoOpen = false
    @State private var showingAddSheet = false

    private var ephemeral: Bool { !staySignedIn }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        openPrimary()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: AppBrand.primarySymbol)
                                .font(.title3)
                                .foregroundStyle(.white)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(AppBrand.primaryActionTitle)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(staySignedIn ? "Stays signed in" : "Instant · no login")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            Spacer()
                            if launcher.isOpening {
                                ProgressView()
                                    .tint(.white)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AppBrand.accentColor.gradient)
                    )
                }

                if let error = launcher.lastError {
                    Section {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    ForEach(store.bookmarks) { item in
                        Button {
                            launcher.open(bookmark: item, ephemeral: ephemeral)
                        } label: {
                            Label(item.title, systemImage: item.symbolName)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                        }
                    }
                    .onDelete { offsets in
                        store.delete(at: offsets)
                    }

                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("Add Shortcut", systemImage: "plus.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Toggle("Auto-Open", isOn: $autoOpen)
                        .font(.footnote)
                    Toggle("Stay Signed In", isOn: $staySignedIn)
                        .font(.footnote)
                } footer: {
                    Text(
                        staySignedIn
                            ? "Saves login cookies on your Watch. Tip: tap a password field to autofill from iPhone."
                            : "Skips Apple's sign-in prompt and opens immediately with no saved cookies."
                    )
                }
            }
            .navigationTitle(AppBrand.appName)
            .sheet(isPresented: $showingAddSheet) {
                AddBookmarkWatchView()
            }
            .onAppear {
                if autoOpen && !didAutoOpen {
                    didAutoOpen = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        openPrimary()
                    }
                }
            }
        }
    }

    private func openPrimary() {
        if let url = URL(string: AppBrand.primaryURLString) {
            launcher.open(url: url, ephemeral: ephemeral)
        }
    }
}
