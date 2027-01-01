import AVFoundation
import AVKit
import Combine
import SwiftUI
import WatchKit

struct AutoPlayWatchVideoView: View {
    let url: URL
    let posterURL: URL?
    let durationLabel: String?
    let isActive: Bool
    let autoPlay: Bool
    let mutedByDefault: Bool
    let mediaQuality: MediaQualityMode
    let hapticsEnabled: Bool
    let height: CGFloat

    @Environment(\.scenePhase) private var scenePhase

    @State private var player: AVPlayer?
    @State private var isMuted: Bool
    @State private var manualStarted = false
    @State private var userPaused = false
    @State private var isReadyToDisplay = false
    @State private var isBuffering = false
    @State private var endObserver: NSObjectProtocol?
    @State private var statusCancellable: AnyCancellable?

    init(
        url: URL,
        posterURL: URL?,
        durationLabel: String?,
        isActive: Bool,
        autoPlay: Bool,
        mutedByDefault: Bool,
        mediaQuality: MediaQualityMode = .auto,
        hapticsEnabled: Bool,
        height: CGFloat = 100
    ) {
        self.url = url
        self.posterURL = posterURL
        self.durationLabel = durationLabel
        self.isActive = isActive
        self.autoPlay = autoPlay
        self.mutedByDefault = mutedByDefault
        self.mediaQuality = mediaQuality
        self.hapticsEnabled = hapticsEnabled
        self.height = height
        self._isMuted = State(initialValue: mutedByDefault)
    }

    private var shouldPlayNow: Bool {
        scenePhase == .active && isActive && !userPaused && (autoPlay || manualStarted)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.08))

            // Always render cached poster underneath so there is zero black flash while buffering
            posterBackdrop

            if let player, (autoPlay || manualStarted) {
                VideoPlayer(player: player)
                    .opacity(isReadyToDisplay ? 1.0 : 0.01)
                    .animation(.easeOut(duration: 0.2), value: isReadyToDisplay)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if !shouldPlayNow && !isBuffering {
                Button {
                    if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
                    userPaused = false
                    manualStarted = true
                    startPlayerIfNeeded()
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 30))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.62))
                        .shadow(radius: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play video")
            } else if isBuffering && !isReadyToDisplay {
                ProgressView()
                    .scaleEffect(0.75)
                    .padding(6)
                    .background(Circle().fill(Color.black.opacity(0.55)))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
        )
        .overlay(alignment: .topTrailing) {
            Button {
                isMuted.toggle()
                configureAudioSession(muted: isMuted)
                player?.isMuted = isMuted
                if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule().fill(isMuted ? Color.black.opacity(0.72) : AppBrand.accentColor)
                    )
            }
            .buttonStyle(.plain)
            .padding(6)
            .accessibilityLabel(isMuted ? "Unmute video" : "Mute video")
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 4) {
                if let durationLabel, !durationLabel.isEmpty {
                    Text(durationLabel)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                }
                if mediaQuality == .dataSaver {
                    Text("SD")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                }
            }
            .padding(6)
        }
        .onAppear {
            syncPlaybackState()
        }
        .onChange(of: isActive) { _, _ in
            if !isActive { userPaused = false }
            syncPlaybackState()
        }
        .onChange(of: autoPlay) { _, _ in
            syncPlaybackState()
        }
        .onChange(of: mutedByDefault) { _, newMuted in
            isMuted = newMuted
            player?.isMuted = newMuted
            if newMuted { configureAudioSession(muted: true) }
        }
        .onChange(of: mediaQuality) { _, newQuality in
            player?.currentItem?.preferredPeakBitRate = newQuality.preferredVideoPeakBitRate
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                syncPlaybackState()
            } else {
                // Immediately release decoder when wrist lowers to save Watch battery
                teardownPlayer()
            }
        }
        .onDisappear {
            teardownPlayer()
        }
    }

    @ViewBuilder
    private var posterBackdrop: some View {
        if let posterURL {
            CachedAsyncImage(
                url: posterURL,
                maxPixelSize: mediaQuality.cardImageMaxPixels,
                contentMode: .fill
            )
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
        } else {
            LinearGradient(
                colors: [Color(white: 0.12), Color(white: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func syncPlaybackState() {
        if shouldPlayNow {
            startPlayerIfNeeded()
        } else {
            teardownPlayer()
        }
    }

    private func configureAudioSession(muted: Bool) {
        let session = AVAudioSession.sharedInstance()
        if muted {
            // .ambient automatically mixes quietly with AirPods music / podcasts without interrupting them
            try? session.setCategory(.ambient)
        } else {
            try? session.setCategory(.playback, options: [])
            try? session.setActive(true)
        }
    }

    private func startPlayerIfNeeded() {
        configureAudioSession(muted: isMuted)

        if let existing = player {
            existing.isMuted = isMuted
            existing.play()
            return
        }

        isBuffering = true
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 3.0
        item.preferredPeakBitRate = mediaQuality.preferredVideoPeakBitRate

        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.isMuted = isMuted
        newPlayer.actionAtItemEnd = .none
        newPlayer.automaticallyWaitsToMinimizeStalling = true

        statusCancellable = newPlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { status in
                switch status {
                case .playing:
                    isReadyToDisplay = true
                    isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    isBuffering = true
                case .paused:
                    isBuffering = false
                @unknown default:
                    break
                }
            }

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
        statusCancellable?.cancel()
        statusCancellable = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        isReadyToDisplay = false
        isBuffering = false
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }
}

struct PhotoURLItem: Identifiable {
    let id = UUID()
    let url: URL
    let caption: String
}

struct ZoomablePhotoSheet: View {
    let url: URL
    let caption: String

    @State private var scale: Double = 1.0
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var showCaption = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CachedAsyncImage(url: url, maxPixelSize: 960, contentMode: .fit)
                .scaleEffect(scale)
                .offset(offset)
                .animation(.easeOut(duration: 0.12), value: scale)
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            guard scale > 1.05 else { return }
                            let maxPan = CGFloat(scale - 1.0) * 95
                            let nx = dragStartOffset.width + value.translation.width
                            let ny = dragStartOffset.height + value.translation.height
                            offset = CGSize(
                                width: min(maxPan, max(-maxPan, nx)),
                                height: min(maxPan, max(-maxPan, ny))
                            )
                        }
                        .onEnded { _ in
                            dragStartOffset = offset
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                        if scale > 1.25 {
                            scale = 1.0
                            offset = .zero
                            dragStartOffset = .zero
                        } else {
                            scale = 2.2
                        }
                    }
                }
                .onTapGesture(count: 1) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showCaption.toggle()
                    }
                }
        }
        .focusable(true)
        .digitalCrownRotation(
            $scale,
            from: 1.0,
            through: 3.5,
            by: 0.15,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onChange(of: scale) { _, newScale in
            if newScale <= 1.05 {
                withAnimation(.easeOut(duration: 0.15)) {
                    offset = .zero
                    dragStartOffset = .zero
                }
            }
        }
        .overlay(alignment: .bottom) {
            if showCaption {
                VStack(spacing: 3) {
                    if !caption.isEmpty {
                        Text(caption)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.75)))
                    }
                    Text(scale > 1.05 ? String(format: "%.1fx · Drag to pan", scale) : "1.0x · Crown or double-tap")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
    }
}
