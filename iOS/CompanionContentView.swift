import SwiftUI

struct CompanionContentView: View {
    @EnvironmentObject private var store: BookmarkStore

    @State private var quickInput = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Open \(AppBrand.appName) on Apple Watch", systemImage: "applewatch")
                            .font(.headline)
                        Text(
                            "\(AppBrand.appName) runs directly on your Watch and opens automatically. Use this screen if you want to add custom shortcuts with your iPhone keyboard."
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Add Watch Shortcut") {
                    HStack {
                        TextField(AppBrand.inputPlaceholder, text: $quickInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button("Add") {
                            addBookmark()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppBrand.accentColor)
                        .disabled(quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("Saved Shortcuts") {
                    ForEach(store.bookmarks) { item in
                        HStack(spacing: 12) {
                            Image(systemName: item.symbolName)
                                .foregroundStyle(AppBrand.accentColor)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                Text(item.urlString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onDelete { offsets in
                        store.delete(at: offsets)
                    }
                }

                Section {
                    Button {
                        store.pushToCounterpart()
                    } label: {
                        Label("Sync to Watch (\(store.syncStatus))", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Button(role: .destructive) {
                        store.resetDefaults()
                    } label: {
                        Label("Reset Defaults", systemImage: "arrow.counterclockwise")
                    }
                }
            }
            .navigationTitle(AppBrand.appName)
        }
    }

    private func addBookmark() {
        errorMessage = nil
        guard let bookmark = AppBrand.parseQuickInput(quickInput) else {
            errorMessage = "Enter a valid shortcut or URL."
            return
        }
        store.add(bookmark)
        quickInput = ""
    }
}
