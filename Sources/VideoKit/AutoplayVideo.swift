import AVFoundation
import SwiftUI

public struct AutoplayVideo: View {
    private let url: URL
    private let isPlaying: Bool
    private let onFinish: () -> Void

    public init(url: URL, isPlaying: Bool = true, onFinish: @escaping () -> Void = {}) {
        self.url = url
        self.isPlaying = isPlaying
        self.onFinish = onFinish
    }

    public var body: some View {
        PlayerRepresentable(url: url, isPlaying: isPlaying, onFinish: onFinish)
    }
}

#if os(iOS)
private struct PlayerRepresentable: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool
    let onFinish: () -> Void

    func makeUIView(context: Context) -> PlayerView {
        PlayerView()
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        view.update(url: url, isPlaying: isPlaying, onFinish: onFinish)
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.stop()
    }
}
#else
private struct PlayerRepresentable: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool
    let onFinish: () -> Void

    func makeNSView(context: Context) -> PlayerView {
        PlayerView()
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        view.update(url: url, isPlaying: isPlaying, onFinish: onFinish)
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
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private var url: URL?
    private var onFinish: () -> Void = {}
    private var endObserver: (any NSObjectProtocol)?

    init() {
        super.init(frame: .zero)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        playerLayer.videoGravity = .resizeAspectFill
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

    func update(url: URL, isPlaying: Bool, onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        if url != self.url {
            self.url = url
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            removeEndObserver()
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
        if isPlaying {
            player.play()
        } else {
            player.pause()
        }
    }

    func stop() {
        player.pause()
        removeEndObserver()
    }

    private func removeEndObserver() {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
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
