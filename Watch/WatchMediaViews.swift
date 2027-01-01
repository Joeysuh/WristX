import AVFoundation
import AVKit
import SwiftUI
import WatchKit

struct AutoPlayWatchVideoView: View {
    let url: URL
    let posterURL: URL?
    let durationLabel: String?
    let isActive: Bool
    let autoPlay: Bool
    let mutedByDefault: Bool
    let hapticsEnabled: Bool
    let height: CGFloat

    @State private var player: AVPlayer?
    @State private var isMuted: Bool
    @State private var manualStarted = false
    @State private var endObserver: NSObjectProtocol?

    init(
        url: URL,
        posterURL: URL?,
        durationLabel: String?,
        isActive: Bool,
        autoPlay: Bool,
        mutedByDefault: Bool,
        hapticsEnabled: Bool,
        height: CGFloat = 104
    ) {
        self.url = url
        self.posterURL = posterURL
        self.durationLabel = durationLabel
        self.isActive = isActive
        self.autoPlay = autoPlay
        self.mutedByDefault = mutedByDefault
        self.hapticsEnabled = hapticsEnabled
        self.height = height
        self._isMuted = State(initialValue: mutedByDefault)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.08))

            if let player, (autoPlay || manualStarted) {
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ZStack {
                    if let posterURL {
                        AsyncImage(url: posterURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Color(white: 0.1)
                            }
                        }
                    } else {
                        Color(white: 0.1)
                    }

                    Button {
                        if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                        manualStarted = true
                        startPlayerIfNeeded()
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                    }
                    .buttonStyle(.plain)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .overlay(alignment: .topTrailing) {
            Button {
                isMuted.toggle()
                player?.isMuted = isMuted
                if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(isMuted ? Color.black.opacity(0.72) : AppBrand.accentColor)
                    )
            }
            .buttonStyle(.plain)
            .padding(6)
        }
        .overlay(alignment: .bottomLeading) {
            if let durationLabel, !durationLabel.isEmpty {
                Text(durationLabel)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.72)))
                    .padding(6)
            }
        }
        .onAppear {
            if isActive && autoPlay {
                startPlayerIfNeeded()
            }
        }
        .onChange(of: isActive) { _, active in
            if active && (autoPlay || manualStarted) {
                startPlayerIfNeeded()
            } else {
                teardownPlayer()
            }
        }
        .onDisappear {
            teardownPlayer()
        }
    }

    private func startPlayerIfNeeded() {
        if let existing = player {
            existing.isMuted = isMuted
            existing.play()
            return
        }
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.isMuted = isMuted
        newPlayer.actionAtItemEnd = .none

        let observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak newPlayer] _ in
            newPlayer?.seek(to: .zero)
            newPlayer?.play()
        }
        endObserver = observer
        player = newPlayer
        newPlayer.play()
    }

    private func teardownPlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }
}

struct PhotoURLItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ZoomablePhotoSheet: View {
    let url: URL
    let caption: String

    @State private var scale: Double = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .animation(.easeOut(duration: 0.12), value: scale)
                case .failure:
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text("Could not load image")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                default:
                    ProgressView()
                }
            }
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) {
                    scale = scale > 1.2 ? 1.0 : 2.0
                }
            }
        }
        .focusable(true)
        .digitalCrownRotation(
            $scale,
            from: 1.0,
            through: 3.0,
            by: 0.15,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .overlay(alignment: .bottom) {
            VStack(spacing: 2) {
                Text(String(format: "%.1fx · Crown to zoom", scale))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.7)))
            }
            .padding(.bottom, 6)
        }
    }
}
