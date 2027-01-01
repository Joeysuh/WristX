import AVFoundation
import AVKit
import Combine
import SwiftUI
import WatchKit

struct AutoPlayWatchVideoView: View {
    private static let speedSteps: [Float] = [1.0, 1.5, 2.0]

    let url: URL
    let posterURL: URL?
    let durationLabel: String?
    let isActive: Bool
    let autoPlay: Bool
    let mutedByDefault: Bool
    let mediaQuality: MediaQualityMode
    let hapticsEnabled: Bool
    let height: CGFloat
    let accentColor: Color
    let showSpeedControl: Bool

    @Environment(\.scenePhase) private var scenePhase

    @State private var player: AVPlayer?
    @State private var isMuted: Bool
    @State private var manualStarted = false
    @State private var userPaused = false
    @State private var isReadyToDisplay = false
    @State private var isBuffering = false
    @State private var playbackProgress: Double = 0
    @State private var playbackSpeed: Float = 1.0
    @State private var hudSymbol: String?
    @State private var hudDismissTask: Task<Void, Never>?
    @State private var timeObserver: Any?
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
        height: CGFloat = 100,
        accentColor: Color = AppBrand.accentColor,
        showSpeedControl: Bool = false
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
        self.accentColor = accentColor
        self.showSpeedControl = showSpeedControl
        self._isMuted = State(initialValue: mutedByDefault)
    }

    private var shouldPlayNow: Bool {
        scenePhase == .active && isActive && !userPaused && (autoPlay || manualStarted)
    }

    private var speedLabel: String {
        if abs(playbackSpeed - 1.5) < 0.01 { return "1.5x" }
        if abs(playbackSpeed - 2.0) < 0.01 { return "2x" }
        return "1x"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.08))

            // Always render cached poster underneath so there is zero black flash while buffering
            posterBackdrop

            if let player, (autoPlay || manualStarted) {
                VideoPlayer(player: player)
                    .allowsHitTesting(false)
                    .opacity(isReadyToDisplay ? 1.0 : 0.01)
                    .animation(.easeOut(duration: 0.2), value: isReadyToDisplay)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let hudSymbol {
                Image(systemName: hudSymbol)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.black.opacity(0.68)))
                    .transition(.scale(scale: 0.72).combined(with: .opacity))
                    .allowsHitTesting(false)
            } else if !shouldPlayNow && !isBuffering {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 30))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.62))
                    .shadow(radius: 4)
                    .allowsHitTesting(false)
            } else if isBuffering && !isReadyToDisplay {
                ProgressView()
                    .scaleEffect(0.75)
                    .padding(6)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            togglePlayPause()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(shouldPlayNow ? "Pause video" : "Play video")
        .overlay(alignment: .bottom) {
            if isReadyToDisplay || playbackProgress > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.white.opacity(0.20))
                        Rectangle()
                            .fill(accentColor)
                            .frame(width: geo.size.width * CGFloat(playbackProgress))
                    }
                }
                .frame(height: 2)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
        )
        .overlay(alignment: .topLeading) {
            if showSpeedControl {
                Button {
                    cyclePlaybackSpeed()
                } label: {
                    Text(speedLabel)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(playbackSpeed > 1.0 ? accentColor : .white)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.76))
                                .overlay(
                                    Capsule().strokeBorder(
                                        playbackSpeed > 1.0 ? accentColor.opacity(0.85) : Color.white.opacity(0.14),
                                        lineWidth: 0.8
                                    )
                                )
                        )
                }
                .buttonStyle(.plain)
                .padding(6)
                .accessibilityLabel("Playback speed \(speedLabel)")
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                isMuted.toggle()
                configureAudioSession(muted: isMuted)
                player?.isMuted = isMuted
                if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isMuted ? .white : accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.76))
                            .overlay(
                                Capsule().strokeBorder(
                                    isMuted ? Color.white.opacity(0.12) : accentColor.opacity(0.85),
                                    lineWidth: 0.8
                                )
                            )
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
            .padding(.leading, 6)
            .padding(.bottom, 7)
            .allowsHitTesting(false)
        }
        .onAppear {
            syncPlaybackState()
        }
        .onChange(of: url) { _, _ in
            teardownPlayer()
            syncPlaybackState()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                userPaused = false
                manualStarted = false
                teardownPlayer()
            } else {
                syncPlaybackState()
            }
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

    private func togglePlayPause() {
        guard scenePhase == .active, isActive else { return }
        if hapticsEnabled { WKInterfaceDevice.current().play(.click) }

        if shouldPlayNow {
            userPaused = true
            player?.pause()
            flashHUD("pause.fill")
        } else {
            userPaused = false
            manualStarted = true
            startPlayerIfNeeded()
            flashHUD("play.fill")
        }
    }

    private func cyclePlaybackSpeed() {
        if let idx = Self.speedSteps.firstIndex(where: { abs($0 - playbackSpeed) < 0.01 }) {
            playbackSpeed = Self.speedSteps[(idx + 1) % Self.speedSteps.count]
        } else {
            playbackSpeed = 1.0
        }
        player?.defaultRate = playbackSpeed
        if shouldPlayNow {
            player?.rate = playbackSpeed
        }
        if hapticsEnabled { WKInterfaceDevice.current().play(.click) }
    }

    private func flashHUD(_ symbol: String) {
        hudDismissTask?.cancel()
        withAnimation(.spring(response: 0.2, dampingFraction: 0.78)) {
            hudSymbol = symbol
        }
        hudDismissTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.22)) {
                    hudSymbol = nil
                }
            }
        }
    }

    private func syncPlaybackState() {
        guard scenePhase == .active, isActive else {
            teardownPlayer()
            return
        }
        if userPaused {
            player?.pause()
            return
        }
        if autoPlay || manualStarted {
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
            existing.defaultRate = playbackSpeed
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
        newPlayer.defaultRate = playbackSpeed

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

        let expectedPlayerID = ObjectIdentifier(newPlayer)

        let periodicObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak newPlayer] time in
            guard let duration = newPlayer?.currentItem?.duration.seconds,
                  duration.isFinite, duration > 0 else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            let fraction = min(1.0, max(0.0, seconds / duration))
            Task { @MainActor in
                if let current = player, ObjectIdentifier(current) == expectedPlayerID {
                    playbackProgress = fraction
                }
            }
        }
        timeObserver = periodicObserver

        let observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak newPlayer] _ in
            guard let p = newPlayer else { return }
            p.seek(to: .zero)
            let rate = p.defaultRate > 0 ? p.defaultRate : 1.0
            p.playImmediately(atRate: rate)
            Task { @MainActor in
                if let current = player, ObjectIdentifier(current) == expectedPlayerID {
                    playbackProgress = 0
                }
            }
        }
        endObserver = observer
        player = newPlayer
        newPlayer.play()
    }

    private func teardownPlayer() {
        hudDismissTask?.cancel()
        hudDismissTask = nil
        hudSymbol = nil

        statusCancellable?.cancel()
        statusCancellable = nil

        if let timeObserver, let currentPlayer = player {
            currentPlayer.removeTimeObserver(timeObserver)
        }
        timeObserver = nil

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        isReadyToDisplay = false
        isBuffering = false
        playbackProgress = 0
    }
}

struct PhotoGalleryItem: Identifiable {
    let id = UUID()
    let urls: [URL]
    let initialIndex: Int
    let caption: String

    init(urls: [URL], initialIndex: Int = 0, caption: String) {
        self.urls = urls
        self.initialIndex = urls.isEmpty ? 0 : max(0, min(initialIndex, urls.count - 1))
        self.caption = caption
    }

    init(url: URL, caption: String) {
        self.urls = [url]
        self.initialIndex = 0
        self.caption = caption
    }
}

struct PhotoURLItem: Identifiable {
    let id = UUID()
    let url: URL
    let caption: String

    var galleryItem: PhotoGalleryItem {
        PhotoGalleryItem(url: url, caption: caption)
    }
}

struct ZoomablePhotoSheet: View {
    let urls: [URL]
    let initialIndex: Int
    let caption: String

    @State private var currentIndex: Int
    @State private var scale: Double = 1.0
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var showCaption = true

    init(urls: [URL], initialIndex: Int = 0, caption: String) {
        self.urls = urls
        let clamped = urls.isEmpty ? 0 : max(0, min(initialIndex, urls.count - 1))
        self.initialIndex = clamped
        self.caption = caption
        self._currentIndex = State(initialValue: clamped)
    }

    init(url: URL, caption: String) {
        self.init(urls: [url], initialIndex: 0, caption: caption)
    }

    private var currentURL: URL? {
        guard !urls.isEmpty else { return nil }
        return urls.indices.contains(currentIndex) ? urls[currentIndex] : urls[0]
    }

    private var hasMultiplePhotos: Bool {
        urls.count > 1
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let currentURL {
                CachedAsyncImage(url: currentURL, maxPixelSize: 960, contentMode: .fit)
                    .id(currentURL.absoluteString)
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
                            .onEnded { value in
                                if scale > 1.05 {
                                    dragStartOffset = offset
                                } else if hasMultiplePhotos,
                                          abs(value.translation.width) > 34,
                                          abs(value.translation.width) > abs(value.translation.height) {
                                    if value.translation.width < 0 {
                                        stepPhoto(by: 1)
                                    } else {
                                        stepPhoto(by: -1)
                                    }
                                }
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
            } else {
                Text("Image unavailable")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
        .onAppear {
            prefetchAdjacentPhotos()
        }
        .onChange(of: currentIndex) { _, _ in
            prefetchAdjacentPhotos()
        }
        .onChange(of: scale) { _, newScale in
            if newScale <= 1.05 {
                withAnimation(.easeOut(duration: 0.15)) {
                    offset = .zero
                    dragStartOffset = .zero
                }
            }
        }
        .overlay(alignment: .leading) {
            if hasMultiplePhotos && showCaption {
                Button {
                    stepPhoto(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.68))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                        )
                }
                .buttonStyle(.plain)
                .disabled(currentIndex <= 0)
                .opacity(currentIndex > 0 ? 1.0 : 0.28)
                .padding(.leading, 4)
                .accessibilityLabel("Previous photo")
            }
        }
        .overlay(alignment: .trailing) {
            if hasMultiplePhotos && showCaption {
                Button {
                    stepPhoto(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.68))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                        )
                }
                .buttonStyle(.plain)
                .disabled(currentIndex >= urls.count - 1)
                .opacity(currentIndex < urls.count - 1 ? 1.0 : 0.28)
                .padding(.trailing, 4)
                .accessibilityLabel("Next photo")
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
                    HStack(spacing: 5) {
                        if hasMultiplePhotos {
                            Text("\(currentIndex + 1)/\(urls.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.82)))
                        }
                        Text(scale > 1.05 ? String(format: "%.1fx · Drag to pan", scale) : "1.0x · Crown or double-tap")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.78)))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
    }

    private func stepPhoto(by delta: Int) {
        let next = currentIndex + delta
        guard urls.indices.contains(next) else { return }
        WKInterfaceDevice.current().play(.click)
        withAnimation(.easeOut(duration: 0.16)) {
            currentIndex = next
            scale = 1.0
            offset = .zero
            dragStartOffset = .zero
        }
    }

    private func prefetchAdjacentPhotos() {
        var neighbors: [URL] = []
        if currentIndex - 1 >= 0 { neighbors.append(urls[currentIndex - 1]) }
        if currentIndex + 1 < urls.count { neighbors.append(urls[currentIndex + 1]) }
        if !neighbors.isEmpty {
            WatchImageCache.shared.prefetch(urls: neighbors, maxPixelSize: 960)
        }
    }
}
