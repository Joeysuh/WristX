import AVFoundation
import AVKit
import Combine
import SwiftUI
import WatchKit

// MARK: - Shared Watch Primitives

enum WatchHaptic {
    static func play(_ type: WKHapticType, enabled: Bool = true) {
        if enabled { WKInterfaceDevice.current().play(type) }
    }
}

enum WatchPalette {
    static let likePink = Color(red: 0.98, green: 0.09, blue: 0.50)
    static let repostGreen = Color(red: 0.0, green: 0.73, blue: 0.49)
    static let downvoteBlue = Color(red: 0.44, green: 0.58, blue: 1.0)
    static let nsfwRed = Color(red: 1.0, green: 0.45, blue: 0.45)
    static let spoilerAmber = Color(red: 0.98, green: 0.76, blue: 0.28)
    static let surface = Color(white: 0.12)
    static let surfaceSoft = Color(white: 0.09)
}

extension FeedTextSize {
    private func sized(_ compact: CGFloat, _ regular: CGFloat, _ large: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch self {
        case .compact: return .system(size: compact, weight: weight)
        case .regular: return .system(size: regular, weight: weight)
        case .large: return .system(size: large, weight: weight)
        }
    }

    var cardHeadline: Font { sized(13, 14.5, 16, weight: self == .large ? .bold : .semibold) }
    var cardBody: Font { sized(12, 13.5, 15) }
    var readerTitle: Font { sized(14.5, 16, 17.5, weight: .bold) }
    var readerBody: Font { sized(12.5, 14, 15.5) }
    var commentBody: Font { sized(11.5, 12.5, 14) }
}

struct WatchPostSelection: Identifiable { let id: String }

extension Binding where Value == WatchPostSelection? {
    init(postID: Binding<String?>) {
        self.init(
            get: { postID.wrappedValue.map(WatchPostSelection.init) },
            set: { postID.wrappedValue = $0?.id }
        )
    }
}

struct WatchAvatar: View {
    let text: String
    let colorHex: String
    var size: CGFloat = 22
    var bordered = false

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: colorHex)).frame(width: size, height: size)
            Text(text)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .overlay {
            if bordered { Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.65) }
        }
    }
}

struct WatchProgressBar: View {
    let current: Int
    let total: Int
    let accent: Color

    var body: some View {
        let safeTotal = max(1, total)
        let fraction = CGFloat(min(max(1, current), safeTotal)) / CGFloat(safeTotal)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.11))
                Capsule()
                    .fill(accent)
                    .frame(width: max(2, geo.size.width * fraction))
                    .animation(.easeOut(duration: 0.22), value: current)
            }
        }
        .frame(height: 2)
        .padding(.horizontal, 10)
        .accessibilityHidden(true)
    }
}

struct WatchFilterPill: View {
    let title: String
    var symbol: String? = nil
    let isSelected: Bool
    let accent: Color
    let accentForeground: Color
    var expand = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.system(size: 8.5, weight: .bold)) }
                Text(title).font(.system(size: 9.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? accentForeground : .white.opacity(0.82))
            .frame(maxWidth: expand ? .infinity : nil)
            .padding(.horizontal, expand ? 4 : 8)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(isSelected ? accent : Color(white: 0.15)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : .isButton)
    }
}

struct WatchMetaStrip: View {
    private struct Badge: Identifiable {
        let id, text: String
        let symbol: String?
        let fg, bg: Color
    }

    let post: SocialPost
    let accent: Color
    var isQueued = false
    var isX = AppBrand.platformName == "X"
    var maxBadges: Int? = 2

    private var badges: [Badge] {
        var list: [Badge] = []
        if post.isNSFW {
            list.append(.init(id: "nsfw", text: "NSFW", symbol: "exclamationmark.shield.fill",
                              fg: WatchPalette.nsfwRed, bg: Color(red: 0.42, green: 0.09, blue: 0.09).opacity(0.82)))
        }
        if post.isSpoiler {
            list.append(.init(id: "spoiler", text: "Spoiler", symbol: "eye.slash.fill",
                              fg: WatchPalette.spoilerAmber, bg: Color(red: 0.38, green: 0.27, blue: 0.06).opacity(0.82)))
        }
        if post.isPinned { list.append(.init(id: "pin", text: "Pinned", symbol: "pin.fill", fg: accent, bg: accent.opacity(0.18))) }
        if isQueued { list.append(.init(id: "queue", text: "Queued", symbol: "clock.fill", fg: accent, bg: accent.opacity(0.18))) }
        if post.isRepostItem && isX {
            list.append(.init(id: "repost", text: "Repost", symbol: "arrow.2.squarepath", fg: .secondary, bg: Color.white.opacity(0.08)))
        }
        if let flair = post.flairText, !flair.isEmpty {
            list.append(.init(id: "flair", text: flair, symbol: nil, fg: .white.opacity(0.88), bg: Color(white: 0.16)))
        }
        return maxBadges.map { Array(list.prefix($0)) } ?? list
    }

    var body: some View {
        let items = badges
        if !items.isEmpty {
            HStack(spacing: 4) {
                ForEach(items) { badge in
                    HStack(spacing: 2.5) {
                        if let symbol = badge.symbol { Image(systemName: symbol).font(.system(size: 7.5, weight: .bold)) }
                        Text(badge.text).font(.system(size: 8.5, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(badge.fg)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(badge.bg))
                }
            }
        }
    }
}

struct WatchSpoilerTextBanner: View {
    let isNSFW: Bool
    let onReveal: () -> Void

    var body: some View {
        Button(action: onReveal) {
            HStack(spacing: 6) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isNSFW ? WatchPalette.nsfwRed : WatchPalette.spoilerAmber)
                Text("\(isNSFW ? "Sensitive" : "Spoiler") · Tap to reveal")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(white: 0.13))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.55))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reveal hidden \(isNSFW ? "sensitive" : "spoiler") text")
    }
}

/// Unified hero media container for video, multi-photo gallery, single photo, and NSFW/spoiler veil.
struct WatchPostMediaView: View {
    let post: SocialPost
    let isActive: Bool
    let isBlurred: Bool
    let settings: WatchQOLSettings
    let height: CGFloat
    var showSpeedControl = false
    @Binding var galleryIndex: Int
    let onReveal: () -> Void
    let onOpenPhoto: ([URL], Int, String) -> Void

    var body: some View {
        let images = post.allImageURLs
        if let videoURL = post.videoURL {
            mediaShell {
                AutoPlayWatchVideoView(
                    url: videoURL, posterURL: post.imageURL ?? images.first, durationLabel: post.videoDurationLabel,
                    isActive: isActive && !isBlurred, autoPlay: settings.autoPlayVideos, mutedByDefault: settings.mutedByDefault,
                    mediaQuality: settings.mediaQuality, hapticsEnabled: settings.hapticsEnabled, height: height,
                    accentColor: settings.resolvedAccent, showSpeedControl: showSpeedControl
                )
            }
        } else if !images.isEmpty {
            let safeIdx = min(max(0, galleryIndex), images.count - 1)
            let isGallery = images.count > 1
            mediaShell {
                Button {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    onOpenPhoto(images, safeIdx, post.title ?? post.body)
                } label: {
                    CachedAsyncImage(url: images[safeIdx], maxPixelSize: settings.mediaQuality.cardImageMaxPixels, contentMode: .fill)
                        .id(images[safeIdx].absoluteString)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .clipped()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isGallery ? "Zoom photo \(safeIdx + 1) of \(images.count)" : "Zoom photo")
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18).onEnded { value in
                        guard isGallery, abs(value.translation.width) > abs(value.translation.height) else { return }
                        if value.translation.width < -22 && safeIdx < images.count - 1 { stepGallery(to: safeIdx + 1) }
                        else if value.translation.width > 22 && safeIdx > 0 { stepGallery(to: safeIdx - 1) }
                    }
                )
                .overlay(alignment: .bottomLeading) {
                    if isGallery {
                        HStack(spacing: 4) {
                            galleryStep("chevron.left", target: safeIdx - 1, enabled: safeIdx > 0)
                            Text("\(safeIdx + 1)/\(images.count)").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.white)
                            galleryStep("chevron.right", target: safeIdx + 1, enabled: safeIdx < images.count - 1)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.74)))
                        .padding(5)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(5)
                        .background(Circle().fill(Color.black.opacity(0.58)))
                        .padding(5)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func mediaShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            content()
            if isBlurred {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    Color.black.opacity(0.66)
                    VStack(spacing: 4) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(post.isNSFW ? WatchPalette.nsfwRed : WatchPalette.spoilerAmber)
                        Text("Tap to reveal \(post.isNSFW ? "NSFW" : "Spoiler")")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    withAnimation(.easeOut(duration: 0.2)) { onReveal() }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Tap to reveal \(post.isNSFW ? "sensitive" : "spoiler") media")
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
    }

    private func galleryStep(_ symbol: String, target: Int, enabled: Bool) -> some View {
        Button { if enabled { stepGallery(to: target) } } label: {
            Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(enabled ? .white : .white.opacity(0.32))
        }
        .buttonStyle(.plain).disabled(!enabled)
    }

    private func stepGallery(to next: Int) {
        WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
        withAnimation(.easeOut(duration: 0.16)) { galleryIndex = next }
    }
}

// MARK: - Auto-Play Watch Video

struct AutoPlayWatchVideoView: View {
    private static let speedSteps: [Float] = [1.0, 1.5, 2.0]

    let url: URL
    let posterURL: URL?
    let durationLabel: String?
    let isActive, autoPlay, mutedByDefault, hapticsEnabled, showSpeedControl: Bool
    let mediaQuality: MediaQualityMode
    let height: CGFloat
    let accentColor: Color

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
        url: URL, posterURL: URL?, durationLabel: String?, isActive: Bool,
        autoPlay: Bool, mutedByDefault: Bool, mediaQuality: MediaQualityMode = .auto,
        hapticsEnabled: Bool, height: CGFloat = 100, accentColor: Color = AppBrand.accentColor,
        showSpeedControl: Bool = false
    ) {
        self.url = url; self.posterURL = posterURL; self.durationLabel = durationLabel
        self.isActive = isActive; self.autoPlay = autoPlay; self.mutedByDefault = mutedByDefault
        self.mediaQuality = mediaQuality; self.hapticsEnabled = hapticsEnabled
        self.height = height; self.accentColor = accentColor; self.showSpeedControl = showSpeedControl
        _isMuted = State(initialValue: mutedByDefault)
    }

    private var shouldPlayNow: Bool { scenePhase == .active && isActive && !userPaused && (autoPlay || manualStarted) }
    private var speedLabel: String { playbackSpeed == 1.5 ? "1.5x" : (playbackSpeed >= 2.0 ? "2x" : "1x") }
    private var cornerBadgeText: String? {
        let dur = (durationLabel?.isEmpty == false) ? durationLabel : nil
        if let dur { return mediaQuality == .dataSaver ? "\(dur) · SD" : dur }
        return mediaQuality == .dataSaver ? "SD" : nil
    }

    var body: some View {
        ZStack {
            Color(white: 0.07)
            if let posterURL {
                CachedAsyncImage(url: posterURL, maxPixelSize: mediaQuality.cardImageMaxPixels, contentMode: .fill)
                    .frame(maxWidth: .infinity).frame(height: height).clipped()
            } else {
                LinearGradient(colors: [Color(white: 0.12), Color(white: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            if let player, (autoPlay || manualStarted) {
                VideoPlayer(player: player)
                    .allowsHitTesting(false)
                    .opacity(isReadyToDisplay ? 1.0 : 0.01)
                    .animation(.easeOut(duration: 0.2), value: isReadyToDisplay)
            }
            if let hudSymbol {
                Image(systemName: hudSymbol)
                    .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(Circle().fill(Color.black.opacity(0.65)))
                    .transition(.scale(scale: 0.72).combined(with: .opacity)).allowsHitTesting(false)
            } else if !shouldPlayNow && !isBuffering {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 28)).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.58)).allowsHitTesting(false)
            } else if isBuffering && !isReadyToDisplay {
                ProgressView().scaleEffect(0.72).padding(6)
                    .background(Circle().fill(Color.black.opacity(0.52))).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: togglePlayPause)
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel(shouldPlayNow ? "Pause video" : "Play video")
        .overlay(alignment: .bottom) {
            if isReadyToDisplay || playbackProgress > 0 {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.20))
                        Rectangle().fill(accentColor).frame(width: geo.size.width * CGFloat(playbackProgress))
                    }
                }
                .frame(height: 2).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if showSpeedControl {
                Button(action: cyclePlaybackSpeed) {
                    Text(speedLabel)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(playbackSpeed > 1.0 ? accentColor : .white)
                        .padding(.horizontal, 6.5).padding(.vertical, 3.5)
                        .background(overlayPill(active: playbackSpeed > 1.0))
                }
                .buttonStyle(.plain).padding(5).accessibilityLabel("Playback speed \(speedLabel)")
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                isMuted.toggle()
                configureAudioSession(muted: isMuted)
                player?.isMuted = isMuted
                WatchHaptic.play(.click, enabled: hapticsEnabled)
            } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isMuted ? .white : accentColor)
                    .padding(.horizontal, 6.5).padding(.vertical, 4)
                    .background(overlayPill(active: !isMuted))
            }
            .buttonStyle(.plain).padding(5).accessibilityLabel(isMuted ? "Unmute video" : "Mute video")
        }
        .overlay(alignment: .bottomLeading) {
            if let badge = cornerBadgeText {
                Text(badge)
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.black.opacity(0.68)))
                    .padding(.leading, 5).padding(.bottom, 6)
                    .allowsHitTesting(false)
            }
        }
        .onAppear(perform: syncPlaybackState)
        .onChange(of: url) { _, _ in teardownPlayer(); syncPlaybackState() }
        .onChange(of: isActive) { _, active in
            if active { syncPlaybackState() } else { userPaused = false; manualStarted = false; teardownPlayer() }
        }
        .onChange(of: autoPlay) { _, _ in syncPlaybackState() }
        .onChange(of: mutedByDefault) { _, newMuted in
            isMuted = newMuted; player?.isMuted = newMuted
            if newMuted { configureAudioSession(muted: true) }
        }
        .onChange(of: mediaQuality) { _, q in player?.currentItem?.preferredPeakBitRate = q.preferredVideoPeakBitRate }
        .onChange(of: scenePhase) { _, phase in if phase == .active { syncPlaybackState() } else { teardownPlayer() } }
        .onDisappear(perform: teardownPlayer)
    }

    private func overlayPill(active: Bool) -> some View {
        Capsule().fill(Color.black.opacity(0.72))
            .overlay(Capsule().strokeBorder(active ? accentColor.opacity(0.85) : Color.white.opacity(0.14), lineWidth: 0.7))
    }

    private func togglePlayPause() {
        guard scenePhase == .active, isActive else { return }
        WatchHaptic.play(.click, enabled: hapticsEnabled)
        if shouldPlayNow { userPaused = true; player?.pause(); flashHUD("pause.fill") }
        else { userPaused = false; manualStarted = true; startPlayerIfNeeded(); flashHUD("play.fill") }
    }

    private func cyclePlaybackSpeed() {
        let idx = Self.speedSteps.firstIndex(where: { abs($0 - playbackSpeed) < 0.01 }) ?? 0
        playbackSpeed = Self.speedSteps[(idx + 1) % Self.speedSteps.count]
        player?.defaultRate = playbackSpeed
        if shouldPlayNow && player?.timeControlStatus == .playing { player?.rate = playbackSpeed }
        WatchHaptic.play(.click, enabled: hapticsEnabled)
    }

    private func flashHUD(_ symbol: String) {
        hudDismissTask?.cancel()
        withAnimation(.spring(response: 0.2, dampingFraction: 0.78)) { hudSymbol = symbol }
        hudDismissTask = Task {
            try? await Task.sleep(nanoseconds: 620_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { withAnimation(.easeOut(duration: 0.22)) { hudSymbol = nil } }
        }
    }

    private func syncPlaybackState() {
        guard scenePhase == .active, isActive else { teardownPlayer(); return }
        if userPaused { player?.pause(); return }
        if autoPlay || manualStarted { startPlayerIfNeeded() } else { teardownPlayer() }
    }

    private func configureAudioSession(muted: Bool) {
        let session = AVAudioSession.sharedInstance()
        if muted { try? session.setCategory(.ambient) } // Mixes with AirPods music/podcasts.
        else { try? session.setCategory(.playback, options: []); try? session.setActive(true) }
    }

    private func startPlayerIfNeeded() {
        configureAudioSession(muted: isMuted)
        if let existing = player {
            existing.isMuted = isMuted; existing.defaultRate = playbackSpeed; existing.play(); return
        }
        isBuffering = true
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 3.0
        item.preferredPeakBitRate = mediaQuality.preferredVideoPeakBitRate

        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.isMuted = isMuted; newPlayer.actionAtItemEnd = .none
        newPlayer.automaticallyWaitsToMinimizeStalling = true; newPlayer.defaultRate = playbackSpeed

        statusCancellable = newPlayer.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { status in
            isReadyToDisplay = (status == .playing) || isReadyToDisplay
            isBuffering = (status == .waitingToPlayAtSpecifiedRate)
        }

        let expectedID = ObjectIdentifier(newPlayer)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak newPlayer] time in
            guard let dur = newPlayer?.currentItem?.duration.seconds, dur.isFinite, dur > 0, time.seconds.isFinite else { return }
            let fraction = min(1.0, max(0.0, time.seconds / dur))
            Task { @MainActor in if let cur = player, ObjectIdentifier(cur) == expectedID { playbackProgress = fraction } }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak newPlayer] _ in
            guard let p = newPlayer else { return }
            p.seek(to: .zero)
            p.playImmediately(atRate: p.defaultRate > 0 ? p.defaultRate : 1.0)
            Task { @MainActor in if let cur = player, ObjectIdentifier(cur) == expectedID { playbackProgress = 0 } }
        }
        player = newPlayer
        newPlayer.play()
    }

    private func teardownPlayer() {
        hudDismissTask?.cancel(); hudDismissTask = nil; hudSymbol = nil
        statusCancellable?.cancel(); statusCancellable = nil
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        player?.pause(); player?.replaceCurrentItem(with: nil); player = nil
        isReadyToDisplay = false; isBuffering = false; playbackProgress = 0
    }
}

// MARK: - Photo Gallery Zoom Sheet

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

    init(url: URL, caption: String) { self.init(urls: [url], initialIndex: 0, caption: caption) }
}

struct ZoomablePhotoSheet: View {
    let urls: [URL]
    let initialIndex: Int
    let caption: String

    @State private var currentIndex: Int
    @State private var scale: Double = 1.0
    @State private var offset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var showChrome = true

    init(urls: [URL], initialIndex: Int = 0, caption: String) {
        let clamped = urls.isEmpty ? 0 : max(0, min(initialIndex, urls.count - 1))
        self.urls = urls; self.initialIndex = clamped; self.caption = caption
        _currentIndex = State(initialValue: clamped)
    }

    init(url: URL, caption: String) { self.init(urls: [url], initialIndex: 0, caption: caption) }

    private var currentURL: URL? { urls.indices.contains(currentIndex) ? urls[currentIndex] : urls.first }
    private var hasMultiple: Bool { urls.count > 1 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let currentURL {
                CachedAsyncImage(url: currentURL, maxPixelSize: 960, contentMode: .fit)
                    .id(currentURL.absoluteString)
                    .scaleEffect(scale).offset(offset)
                    .animation(.easeOut(duration: 0.12), value: scale)
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { v in
                                guard scale > 1.05 else { return }
                                let maxPan = CGFloat(scale - 1.0) * 95
                                offset = CGSize(
                                    width: min(maxPan, max(-maxPan, dragStartOffset.width + v.translation.width)),
                                    height: min(maxPan, max(-maxPan, dragStartOffset.height + v.translation.height))
                                )
                            }
                            .onEnded { v in
                                if scale > 1.05 { dragStartOffset = offset }
                                else if hasMultiple, abs(v.translation.width) > 34, abs(v.translation.width) > abs(v.translation.height) {
                                    stepPhoto(by: v.translation.width < 0 ? 1 : -1)
                                }
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                            if scale > 1.25 { scale = 1.0; offset = .zero; dragStartOffset = .zero } else { scale = 2.2 }
                        }
                    }
                    .onTapGesture(count: 1) { withAnimation(.easeInOut(duration: 0.15)) { showChrome.toggle() } }
            } else {
                Text("Image unavailable").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .focusable(true)
        .digitalCrownRotation($scale, from: 1.0, through: 3.5, by: 0.1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onAppear(perform: prefetchNeighbors)
        .onChange(of: currentIndex) { _, _ in prefetchNeighbors() }
        .onChange(of: scale) { _, s in
            if s <= 1.05 { withAnimation(.easeOut(duration: 0.15)) { offset = .zero; dragStartOffset = .zero } }
        }
        .overlay(alignment: .leading) { if hasMultiple && showChrome { galleryChevron(-1) } }
        .overlay(alignment: .trailing) { if hasMultiple && showChrome { galleryChevron(1) } }
        .overlay(alignment: .bottom) {
            if showChrome {
                VStack(spacing: 3) {
                    if !caption.isEmpty && scale <= 1.05 {
                        Text(caption).font(.system(size: 10)).foregroundStyle(.white.opacity(0.9))
                            .lineLimit(2).multilineTextAlignment(.center)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.72)))
                    }
                    let zoom = String(format: "%.1fx", scale)
                    Text(hasMultiple
                         ? (scale > 1.05 ? "\(currentIndex + 1)/\(urls.count) · \(zoom)" : "\(currentIndex + 1)/\(urls.count) · Crown zoom")
                         : (scale > 1.05 ? "\(zoom) · Drag to pan" : "1.0x · Crown zoom"))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                }
                .padding(.horizontal, 8).padding(.bottom, 6)
            }
        }
    }

    private func galleryChevron(_ delta: Int) -> some View {
        let enabled = urls.indices.contains(currentIndex + delta)
        return Button { stepPhoto(by: delta) } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.black.opacity(0.68)).overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)))
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1.0 : 0.25)
        .padding(delta < 0 ? .leading : .trailing, 4)
        .accessibilityLabel(delta < 0 ? "Previous photo" : "Next photo")
    }

    private func stepPhoto(by delta: Int) {
        let next = currentIndex + delta
        guard urls.indices.contains(next) else { return }
        WatchHaptic.play(.click)
        withAnimation(.easeOut(duration: 0.16)) { currentIndex = next; scale = 1.0; offset = .zero; dragStartOffset = .zero }
    }

    private func prefetchNeighbors() {
        let neighbors = [currentIndex - 1, currentIndex + 1].filter { urls.indices.contains($0) }.map { urls[$0] }
        if !neighbors.isEmpty { WatchImageCache.shared.prefetch(urls: neighbors, maxPixelSize: 960) }
    }
}
