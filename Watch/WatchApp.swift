import SwiftUI

@main
struct WatchMainApp: App {
    @StateObject private var store = BookmarkStore()
    @StateObject private var launcher = WatchWebLauncher()

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(store)
                .environmentObject(launcher)
                .onAppear {
                    store.activateConnectivityIfNeeded()
                }
        }
    }
}
