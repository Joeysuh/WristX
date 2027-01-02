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
    static let surface = Color(white: 0.13)
    static let surfaceSoft = Color(white: 0.09)
}

extension FeedTextSize {
    private func sized(_ compact: CGFloat, _ regular: CGFloat, _ large: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch self {
        case .compact: .system(size: compact, weight: weight)
        case .regular: .system(size: regular, weight: weight)
        case .large: .system(size: large, weight: weight)
        }
    }

    var cardHeadline: Font { sized(12.5, 14, 15.5, weight: self == .large ? .bold : .semibold) }
    var cardBody: Font { sized(11.5, 13, 14.5) }
    var readerTitle: Font { sized(14, 15.5, 17, weight: .bold) }
    var readerBody: Font { sized(12.5, 13.5, 15) }
    var commentBody: Font { sized(11.5, 12.5, 13.5) }
}

extension SocialPost {
    /// True for URL-only items queued or saved from Live Web with no native body or media.
    var isWebOnlyItem: Bool {
        id.hasPrefix("web-") || (comments.isEmpty && !hasMedia && body == webURLString && externalLinkURLString == webURLString)
    }

    var summarySymbol: String {
        isWebOnlyItem ? "safari" : (videoURL != nil ? "play.rectangle.fill" : (hasMedia ? "photo" : "text.alignleft"))
    }

    var summaryHeadline: String {
        (title?.isEmpty == false ? title : nil) ?? (body.isEmpty ? webURLString : body)
    }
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

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: colorHex)).frame(width: size, height: size)
            Text(text)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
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
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(title)
                    .font(.system(size: 10.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isSelected ? accentForeground : Color.white.opacity(0.88))
            .frame(maxWidth: expand ? .infinity : nil, minHeight: 34)
            .padding(.horizontal, expand ? 4 : 9)
            .background(Capsule().fill(isSelected ? accent : WatchPalette.surface))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : .isButton)
    }
}

/// 42mm-safe 4-column swatch picker (26pt circles, 32pt ring, 36pt min hit height).
struct WatchSwatchGrid<Item: Hashable>: View {
    let items: [Item]
    let color: (Item) -> Color
    let isSelected: (Item) -> Bool
    let label: (Item) -> String
    let onSelect: (Item) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(items, id: \.self) { item in
                let selected = isSelected(item)
                Button { onSelect(item) } label: {
                    ZStack {
                        Circle().fill(color(item)).frame(width: 26, height: 26)
                        if selected {
                            Circle().strokeBorder(Color.white, lineWidth: 1.8).frame(width: 32, height: 32)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label(item))
                .accessibilityAddTraits(selected ? .isSelected : .isButton)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.surfaceSoft))
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowBackground(Color.clear)
    }
}

/// Full-width rounded CTA row button tailored for watchOS 10 Lists/Forms.
struct WatchPrimaryListButton: View {
    let title: String
    var symbol: String? = nil
    var enabled = true
    var minHeight: CGFloat = 40
    let accent: Color
    let accentForeground: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12.5, weight: .bold)) }
                Text(title)
                    .font(.footnote.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(enabled ? accentForeground : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(enabled ? accent : WatchPalette.surface))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowBackground(Color.clear)
    }
}

struct WatchPostSummaryRow: View {
    let post: SocialPost
    let accent: Color
    var showTime = true

    var body: some View {
        let subtitle = post.community ?? post.externalLinkDomain ?? post.author
        VStack(alignment: .leading, spacing: 2.5) {
            Text(post.summaryHeadline)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.white)
                .lineLimit(2)
            HStack(spacing: 4) {
                Image(systemName: post.summarySymbol)
                    .font(.system(size: 8.5))
                    .foregroundStyle(accent)
                Text(showTime ? "\(subtitle) · \(post.relativeTime)" : subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                if showTime && post.isWebOnlyItem {
                    Spacer(minLength: 2)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .padding(.vertical, 1)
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
                              fg: WatchPalette.nsfwRed, bg: Color(red: 0.42, green: 0.09, blue: 0.09).opacity(0.85)))
        }
        if post.isSpoiler {
            list.append(.init(id: "spoiler", text: "Spoiler", symbol: "eye.slash.fill",
                              fg: WatchPalette.spoilerAmber, bg: Color(red: 0.38, green: 0.27, blue: 0.06).opacity(0.85)))
        }
        if post.isPinned { list.append(.init(id: "pin", text: "Pinned", symbol: "pin.fill", fg: accent, bg: accent.opacity(0.18))) }
        if isQueued { list.append(.init(id: "queue", text: "Queued", symbol: "clock.fill", fg: accent, bg: accent.opacity(0.18))) }
        if post.isRepostItem && isX {
            list.append(.init(id: "repost", text: "Repost", symbol: "arrow.2.squarepath", fg: Color.secondary, bg: Color.white.opacity(0.08)))
        }
        if let flair = post.flairText, !flair.isEmpty {
            list.append(.init(id: "flair", text: flair, symbol: nil, fg: Color.white.opacity(0.9), bg: Color(white: 0.17)))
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
                        Text(badge.text)
                            .font(.system(size: 8.5, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(badge.fg)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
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
                Text("\(isNSFW ? "Sensitive" : "Spoiler") - Tap to reveal")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(WatchPalette.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.55))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Reveal hidden \(isNSFW ? "sensitive" : "spoiler") text")
    }
}

/// Safe media container for scrollable watchOS Lists and Detail ScrollViews (zero DragGestures).
struct WatchPostMediaView: View {
    let post: SocialPost
    let isActive, isBlurred: Bool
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
                    url: videoURL,
                    posterURL: post.imageURL ?? images.first,
                    durationLabel: post.videoDurationLabel,
                    isActive: isActive && !isBlurred,
                    autoPlay: settings.autoPlayVideos,
                    mutedByDefault: settings.mutedByDefault,
                    mediaQuality: settings.mediaQuality,
                    hapticsEnabled: settings.hapticsEnabled,
                    height: height,
                    accentColor: settings.resolvedAccent,
                    showSpeedControl: showSpeedControl
                )
            }
        } else if !images.isEmpty {
            let safeIdx = min(max(0, galleryIndex), images.count - 1)
            let isGallery = images.count > 1
            mediaShell {
                ZStack {
                    Button {
                        WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                        onOpenPhoto(images, safeIdx, post.title ?? post.body)
                    } label: {
                        CachedAsyncImage(url: images[safeIdx], maxPixelSize: settings.mediaQuality.cardImageMaxPixels, contentMode: .fill)
                            .id(images[safeIdx].absoluteString)
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                            .clipped()
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isGallery ? "Zoom photo \(safeIdx + 1) of \(images.count)" : "Zoom photo")

                    VStack {
                        Spacer()
                        HStack {
                            if isGallery {
                                HStack(spacing: 2) {
                                    galleryStep("chevron.left", target: safeIdx - 1, enabled: safeIdx > 0, label: "Previous photo")
                                    Text("\(safeIdx + 1)/\(images.count)")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.white)
                                        .lineLimit(1)
                                    galleryStep("chevron.right", target: safeIdx + 1, enabled: safeIdx < images.count - 1, label: "Next photo")
                                }
                                .padding(.horizontal, 2)
                                .background(Capsule().fill(Color.black.opacity(0.76)))
                            }
                            Spacer()
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.9))
                                .padding(5)
                                .background(Circle().fill(Color.black.opacity(0.62)))
                                .allowsHitTesting(false)
                        }
                        .padding(4)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mediaShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            content()
            if isBlurred {
                Button {
                    WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
                    withAnimation(.easeOut(duration: 0.2)) { onReveal() }
                } label: {
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        Color.black.opacity(0.68)
                        VStack(spacing: 4) {
                            Image(systemName: "eye.slash.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(post.isNSFW ? WatchPalette.nsfwRed : WatchPalette.spoilerAmber)
                            Text("Tap to reveal \(post.isNSFW ? "NSFW" : "Spoiler")")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .padding(.horizontal, 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tap to reveal \(post.isNSFW ? "sensitive" : "spoiler") media")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
    }

    private func galleryStep(_ symbol: String, target: Int, enabled: Bool, label: String) -> some View {
        Button {
            guard enabled else { return }
            WatchHaptic.play(.click, enabled: settings.hapticsEnabled)
            withAnimation(.easeOut(duration: 0.16)) { galleryIndex = target }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.3))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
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
        url: URL,
        posterURL: URL?,
        durationLabel: String?,
        isActive: Bool,
        autoPlay: Bool,
        mutedByDefault: Bool,
        mediaQuality: MediaQualityMode = .auto,
        hapticsEnabled: Bool,
        height: CGFloat = 90,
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
        _isMuted = State(initialValue: mutedByDefault)
    }

    private var shouldPlayNow: Bool { scenePhase == .active && isActive && !userPaused && (autoPlay || manualStarted) }
    private var speedLabel: String { playbackSpeed == 1.5 ? "1.5x" : (playbackSpeed >= 2.0 ? "2x" : "1x") }
    private var cornerBadgeText: String? {
        let dur = (durationLabel?.isEmpty == false) ? durationLabel : nil
        if let dur { return mediaQuality == .dataSaver ? "\(dur) SD" : dur }
        return mediaQuality == .dataSaver ? "SD" : nil
    }

    var body: some View {
        ZStack {
            Button(action: togglePlayPause) {
                ZStack {
                    Color(white: 0.07)
                    if let posterURL {
                        CachedAsyncImage(url: posterURL, maxPixelSize: mediaQuality.cardImageMaxPixels, contentMode: .fill)
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                            .clipped()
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
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.black.opacity(0.68)))
                            .transition(.scale(scale: 0.72).combined(with: .opacity))
                    } else if !shouldPlayNow && !isBuffering {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 28))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.black.opacity(0.6))
                    } else if isBuffering && !isReadyToDisplay {
                        ProgressView()
                            .scaleEffect(0.72)
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shouldPlayNow ? "Pause video" : "Play video")

            VStack {
                HStack {
                    if showSpeedControl {
                        Button(action: cyclePlaybackSpeed) {
                            Text(speedLabel)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(playbackSpeed > 1.0 ? accentColor : Color.white)
                                .frame(minWidth: 32, minHeight: 30)
                                .padding(.horizontal, 4)
                                .background(overlayPill(active: playbackSpeed > 1.0))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Playback speed \(speedLabel)")
                    }
                    Spacer()
                    Button {
                        isMuted.toggle()
                        configureAudioSession(muted: isMuted)
                        player?.isMuted = isMuted
                        WatchHaptic.play(.click, enabled: hapticsEnabled)
                    } label: {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isMuted ? Color.white : accentColor)
                            .frame(width: 30, height: 30)
                            .background(overlayPill(active: !isMuted))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isMuted ? "Unmute video" : "Mute video")
                }
                .padding(4)

                Spacer()

                if let badge = cornerBadgeText {
                    HStack {
                        Text(badge)
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.72)))
                            .allowsHitTesting(false)
                        Spacer()
                    }
                    .padding([.leading, .bottom], 5)
                }

                if isReadyToDisplay || playbackProgress > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.20))
                            Rectangle().fill(accentColor).frame(width: geo.size.width * CGFloat(playbackProgress))
                        }
                    }
                    .frame(height: 2)
                    .allowsHitTesting(false)
                }
            }
        }
        .onAppear(perform: syncPlaybackState)
        .onChange(of: url) { _, _ in teardownPlayer(); syncPlaybackState() }
        .onChange(of: isActive) { _, active in
            if active { syncPlaybackState() } else { userPaused = false; manualStarted = false; teardownPlayer() }
        }
        .onChange(of: autoPlay) { _, _ in syncPlaybackState() }
        .onChange(of: mutedByDefault) { _, newMuted in
            isMuted = newMuted
            player?.isMuted = newMuted
            if newMuted { configureAudioSession(muted: true) }
        }
        .onChange(of: mediaQuality) { _, q in player?.currentItem?.preferredPeakBitRate = q.preferredVideoPeakBitRate }
        .onChange(of: scenePhase) { _, phase in if phase == .active { syncPlaybackState() } else { teardownPlayer() } }
        .onDisappear(perform: teardownPlayer)
    }

    private func overlayPill(active: Bool) -> some View {
        Capsule()
            .fill(Color.black.opacity(0.74))
            .overlay(Capsule().strokeBorder(active ? accentColor.opacity(0.85) : Color.white.opacity(0.16), lineWidth: 0.7))
    }

    private func togglePlayPause() {
        guard scenePhase == .active, isActive else { return }
        WatchHaptic.play(.click, enabled: hapticsEnabled)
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
        let idx = Self.speedSteps.firstIndex { abs($0 - playbackSpeed) < 0.01 } ?? 0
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
            withAnimation(.easeOut(duration: 0.22)) { hudSymbol = nil }
        }
    }

    private func syncPlaybackState() {
        guard scenePhase == .active, isActive else { teardownPlayer(); return }
        if userPaused { player?.pause(); return }
        if autoPlay || manualStarted { startPlayerIfNeeded() } else { teardownPlayer() }
    }

    private func configureAudioSession(muted: Bool) {
        let session = AVAudioSession.sharedInstance()
        if muted { try? session.setCategory(.ambient) }
        else { try? session.setCategory(.playback, options: []); try? session.setActive(true) }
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

    init(urls: [URL], initialIndex: Int = 0, caption: String) {
        let clamped = urls.isEmpty ? 0 : max(0, min(initialIndex, urls.count - 1))
        self.urls = urls
        self.initialIndex = clamped
        self.caption = caption
        _currentIndex = State(initialValue: clamped)
    }

    init(url: URL, caption: String) { self.init(urls: [url], initialIndex: 0, caption: caption) }

    private var currentURL: URL? { urls.indices.contains(currentIndex) ? urls[currentIndex] : urls.first }
    private var hasMultiple: Bool { urls.count > 1 }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let currentURL {
                    CachedAsyncImage(url: currentURL, maxPixelSize: 960, contentMode: .fit)
                        .id(currentURL.absoluteString)
                        .scaleEffect(scale)
                        .offset(offset)
                        .animation(.easeOut(duration: 0.12), value: scale)
                        .gesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    guard scale > 1.05 else { return }
                                    let maxPan = CGFloat(scale - 1.0) * 82
                                    offset = CGSize(
                                        width: min(maxPan, max(-maxPan, dragStartOffset.width + value.translation.width)),
                                        height: min(maxPan, max(-maxPan, dragStartOffset.height + value.translation.height))
                                    )
                                }
                                .onEnded { _ in if scale > 1.05 { dragStartOffset = offset } }
                        )
                } else {
                    Text("Image unavailable")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            .navigationTitle(hasMultiple ? "\(currentIndex + 1) of \(urls.count)" : "Photo")
            .navigationBarTitleDisplayMode(.inline)
            .focusable(true)
            .digitalCrownRotation($scale, from: 1.0, through: 3.5, by: 0.1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .onAppear(perform: prefetchNeighbors)
            .onChange(of: currentIndex) { _, _ in prefetchNeighbors() }
            .onChange(of: scale) { _, s in if s <= 1.05 { withAnimation(.easeOut(duration: 0.15)) { resetOffset() } } }
            .safeAreaInset(edge: .bottom, spacing: 2) {
                VStack(spacing: 4) {
                    if !caption.isEmpty && scale <= 1.05 {
                        Text(caption)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.9))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                    HStack(spacing: 6) {
                        if hasMultiple { galleryChevron(-1) }
                        Button {
                            WatchHaptic.play(.click)
                            withAnimation(.easeOut(duration: 0.18)) {
                                if scale > 1.15 { scale = 1.0; resetOffset() } else { scale = 2.0 }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: scale > 1.15 ? "arrow.down.right.and.arrow.up.left" : "plus.magnifyingglass")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(String(format: "%.1fx", scale))
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .background(Capsule().fill(Color(white: 0.18).opacity(0.94)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(scale > 1.15 ? "Reset zoom" : "Zoom in")
                        if hasMultiple { galleryChevron(1) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 4)
            }
        }
    }

    private func galleryChevron(_ delta: Int) -> some View {
        let enabled = urls.indices.contains(currentIndex + delta)
        return Button { stepPhoto(by: delta) } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color(white: 0.18).opacity(0.94)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.3)
        .accessibilityLabel(delta < 0 ? "Previous photo" : "Next photo")
    }

    private func stepPhoto(by delta: Int) {
        let next = currentIndex + delta
        guard urls.indices.contains(next) else { return }
        WatchHaptic.play(.click)
        withAnimation(.easeOut(duration: 0.16)) { currentIndex = next; scale = 1.0; resetOffset() }
    }

    private func resetOffset() {
        offset = .zero
        dragStartOffset = .zero
    }

    private func prefetchNeighbors() {
        let neighbors = [currentIndex - 1, currentIndex + 1].filter { urls.indices.contains($0) }.map { urls[$0] }
        if !neighbors.isEmpty { WatchImageCache.shared.prefetch(urls: neighbors, maxPixelSize: 960) }
    }
}
