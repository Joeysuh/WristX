import SwiftUI

@main
struct CompanionMainApp: App {
    @StateObject private var store = BookmarkStore()

    var body: some Scene {
        WindowGroup {
            CompanionContentView()
                .environmentObject(store)
                .onAppear {
                    store.activateConnectivityIfNeeded()
                }
        }
    }
}
