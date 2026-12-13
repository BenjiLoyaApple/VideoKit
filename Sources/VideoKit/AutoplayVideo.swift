import AVFoundation
import SwiftUI

/// A video that plays by itself, silently, like a background or a slide in a carousel.
///
/// It downloads the video once through ``VideoCache`` and shows the placeholder until it's ready.
/// It doesn't play while the app is in the background, and on iOS it respects
/// the Auto-Play Video Previews accessibility setting: when that's off, only the placeholder shows.
/// It doesn't respond to touches, so it can sit under buttons and gestures.
///
/// ```swift
/// AutoplayVideo(url: promo.videoURL, loops: true) {
///     Image("promo-poster")
///         .resizable()
///         .scaledToFill()
/// }
/// ```
public struct AutoplayVideo<Placeholder: View>: View {
    private let url: URL
    private let isPlaying: Bool
    private let loops: Bool
    private let isMuted: Bool
    private let contentMode: SwiftUI.ContentMode
    private let onFinish: () -> Void
    private let onReady: (TimeInterval) -> Void
    private let placeholder: Placeholder

    @Environment(\.scenePhase) private var scenePhase
    @State private var isAutoplayEnabled = AutoplayVideo<EmptyView>.isAutoplayEnabled
    @State private var downloaded: Download?

    public init(
        url: URL,
        isPlaying: Bool = true,
        loops: Bool = false,
        isMuted: Bool = true,
        contentMode: SwiftUI.ContentMode = .fill,
        onFinish: @escaping () -> Void = {},
        onReady: @escaping (TimeInterval) -> Void = { _ in },
        /// Creates a video with a placeholder, such as a poster image.
        ///
        /// - Parameters:
        ///   - url: A web or file URL of the video.
        ///   - isPlaying: Whether it plays now. Pass `false` to pause, for example for a slide that isn't visible.
        ///   - loops: Whether it starts again at the end.
        ///   - isMuted: Whether the sound is off.
        ///   - contentMode: `.fill` crops the video to fill the view, `.fit` shows all of it.
        ///   - onFinish: Called when the video ends, if it doesn't loop.
        ///   - onReady: Called with the video's length in seconds once it's ready to play.
        ///   - placeholder: The view to show until the video is ready, and when autoplay is off.
        @ViewBuilder placeholder: () -> Placeholder
    ) {
        self.url = url
        self.isPlaying = isPlaying
        self.loops = loops
        self.isMuted = isMuted
        self.contentMode = contentMode
        self.onFinish = onFinish
        self.onReady = onReady
        self.placeholder = placeholder()
    }

    private var file: URL? {
        if let downloaded, downloaded.source == url { return downloaded.file }
        return VideoCache.cachedFile(for: url)
    }

    public var body: some View {
        ZStack {
            placeholder
            if isAutoplayEnabled, let file {
                PlayerRepresentable(
                    url: file,
                    isPlaying: isPlaying && scenePhase == .active,
                    loops: loops,
                    isMuted: isMuted,
                    contentMode: contentMode,
                    onFinish: onFinish
                )
            }
        }
        .allowsHitTesting(false)
        .task(id: LoadKey(url: url, isAutoplayEnabled: isAutoplayEnabled)) {
            guard isAutoplayEnabled else { return }
            do {
                let file: URL
                if let ready = self.file {
                    file = ready
                } else {
                    file = try await VideoCache.file(for: url)
                    downloaded = Download(source: url, file: file)
                }
                let duration = try await AVURLAsset(url: file).load(.duration)
                guard !Task.isCancelled else { return }
                onReady(duration.seconds)
            } catch {
                #if DEBUG
                print("[AutoplayVideo] Video unavailable: \(error.localizedDescription)")
                #endif
            }
        }
        #if os(iOS)
        .task {
            for await _ in NotificationCenter.default.notifications(named: UIAccessibility.videoAutoplayStatusDidChangeNotification) {
                isAutoplayEnabled = AutoplayVideo<EmptyView>.isAutoplayEnabled
            }
        }
        #endif
    }
}

extension AutoplayVideo where Placeholder == EmptyView {
    /// Creates a video without a placeholder.
    ///
    /// - Parameters:
    ///   - url: A web or file URL of the video.
    ///   - isPlaying: Whether it plays now. Pass `false` to pause, for example for a slide that isn't visible.
    ///   - loops: Whether it starts again at the end.
    ///   - isMuted: Whether the sound is off.
    ///   - contentMode: `.fill` crops the video to fill the view, `.fit` shows all of it.
    ///   - onFinish: Called when the video ends, if it doesn't loop.
    ///   - onReady: Called with the video's length in seconds once it's ready to play.
    public init(
        url: URL,
        isPlaying: Bool = true,
        loops: Bool = false,
        isMuted: Bool = true,
        contentMode: SwiftUI.ContentMode = .fill,
        onFinish: @escaping () -> Void = {},
        onReady: @escaping (TimeInterval) -> Void = { _ in }
    ) {
        self.init(url: url, isPlaying: isPlaying, loops: loops, isMuted: isMuted, contentMode: contentMode, onFinish: onFinish, onReady: onReady) {
            EmptyView()
        }
    }

    /// Whether videos may play by themselves.
    ///
    /// On iOS it follows the Auto-Play Video Previews accessibility setting; on macOS it's always `true`.
    /// When it's `false`, `onReady` isn't called, so keep your usual slide time for that case.
    public static var isAutoplayEnabled: Bool {
        #if os(iOS)
        UIAccessibility.isVideoAutoplayEnabled
        #else
        true
        #endif
    }
}

private struct Download {
    let source: URL
    let file: URL
}

private struct LoadKey: Equatable {
    let url: URL
    let isAutoplayEnabled: Bool
}

#if os(iOS)
private struct PlayerRepresentable: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool
    let loops: Bool
    let isMuted: Bool
    let contentMode: SwiftUI.ContentMode
    let onFinish: () -> Void

    func makeUIView(context: Context) -> PlayerView {
        PlayerView()
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.update(url: url, isPlaying: isPlaying, loops: loops, isMuted: isMuted, contentMode: contentMode, onFinish: onFinish)
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.stop()
    }
}
#else
private struct PlayerRepresentable: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool
    let loops: Bool
    let isMuted: Bool
    let contentMode: SwiftUI.ContentMode
    let onFinish: () -> Void

    func makeNSView(context: Context) -> PlayerView {
        PlayerView()
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        view.update(url: url, isPlaying: isPlaying, loops: loops, isMuted: isMuted, contentMode: contentMode, onFinish: onFinish)
    }

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) {
        view.stop()
    }
}
#endif

#if os(iOS)
private typealias PlatformView = UIView
#else
private typealias PlatformView = NSView
#endif

private final class PlayerView: PlatformView {
    private let player = AVQueuePlayer()
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    private var url: URL?
    private var loops = false
    private var onFinish: () -> Void = {}
    private var endObserver: (any NSObjectProtocol)?

    init() {
        super.init(frame: .zero)
        player.preventsDisplaySleepDuringVideoPlayback = false
        #if os(iOS)
        isUserInteractionEnabled = false
        layer.addSublayer(playerLayer)
        #else
        wantsLayer = true
        layer?.addSublayer(playerLayer)
        #endif
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(url: URL, isPlaying: Bool, loops: Bool, isMuted: Bool, contentMode: SwiftUI.ContentMode, onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        player.isMuted = isMuted
        playerLayer.videoGravity = contentMode == .fill ? .resizeAspectFill : .resizeAspect
        if url != self.url || loops != self.loops {
            self.url = url
            self.loops = loops
            load(url, loops: loops)
        }
        if isPlaying {
            player.play()
        } else {
            player.pause()
        }
    }

    func stop() {
        player.pause()
        reset()
    }

    private func load(_ url: URL, loops: Bool) {
        reset()
        let item = AVPlayerItem(url: url)
        if loops {
            player.actionAtItemEnd = .advance
            looper = AVPlayerLooper(player: player, templateItem: item)
        } else {
            player.actionAtItemEnd = .pause
            player.insert(item, after: nil)
            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: item,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onFinish()
                }
            }
        }
    }

    private func reset() {
        looper?.disableLooping()
        looper = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player.removeAllItems()
    }

    private func attachPlayer(_ isInWindow: Bool) {
        playerLayer.player = isInWindow ? player : nil
    }

    private func layoutPlayerLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    #if os(iOS)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachPlayer(window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPlayerLayer()
    }
    #else
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attachPlayer(window != nil)
    }

    override func layout() {
        super.layout()
        layoutPlayerLayer()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
    #endif
}
