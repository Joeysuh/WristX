import SwiftUI

struct QuickPostWatchView: View {
    @EnvironmentObject private var launcher: WatchWebLauncher
    @Environment(\.dismiss) private var dismiss

    @AppStorage("staySignedIn") private var staySignedIn = AppBrand.defaultStaySignedIn
    @State private var draftText = ""
    @State private var destination = ""

    var body: some View {
        NavigationStack {
            Form {
                if let destPlaceholder = AppBrand.composeDestinationPlaceholder {
                    Section {
                        TextField(destPlaceholder, text: $destination)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    TextField(AppBrand.composePlaceholder, text: $draftText)
                } footer: {
                    Text("Use Dictation, Scribble, Watch keyboard, or your iPhone keyboard.")
                }

                Button("Continue to Post") {
                    guard let url = AppBrand.composeURL(text: draftText, destination: destination) else {
                        return
                    }
                    staySignedIn = true
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        launcher.open(url: url, ephemeral: false)
                    }
                }
                .tint(AppBrand.accentColor)
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Open Blank Composer") {
                    guard let url = URL(string: AppBrand.composeBlankURLString) else {
                        return
                    }
                    staySignedIn = true
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        launcher.open(url: url, ephemeral: false)
                    }
                }
                .foregroundStyle(.secondary)
            }
            .navigationTitle(AppBrand.composeTitle)
        }
    }
}
