import SafariServices
import SwiftUI
import UIKit

struct SafariURLItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

struct SafariBrowserView: UIViewControllerRepresentable {
    let url: URL
    let tintColor: Color

    static func safeWebURL(from url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true

        let controller = SFSafariViewController(url: url, configuration: config)
        controller.preferredControlTintColor = UIColor(tintColor)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {
        uiViewController.preferredControlTintColor = UIColor(tintColor)
    }
}
