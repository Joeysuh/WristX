import SwiftUI

struct AddBookmarkWatchView: View {
    @EnvironmentObject private var store: BookmarkStore
    @EnvironmentObject private var launcher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @AppStorage("staySignedIn") private var staySignedIn = AppBrand.defaultStaySignedIn
    @State private var input = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(AppBrand.inputPlaceholder, text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text(AppBrand.inputHint)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }

                Button("Open & Save") {
                    guard let bookmark = AppBrand.parseQuickInput(input) else {
                        errorMessage = "Enter a valid shortcut or URL."
                        return
                    }
                    store.add(bookmark)
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        launcher.open(bookmark: bookmark, ephemeral: !staySignedIn)
                    }
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .navigationTitle("Add Shortcut")
        }
    }
}
