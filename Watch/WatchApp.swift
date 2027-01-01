import SwiftUI

@main
struct WatchMainApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var webLauncher = WatchWebLauncher()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(store)
                .environmentObject(webLauncher)
                .onAppear {
                    store.activateConnectivityIfNeeded()
                }
        }
    }
}
