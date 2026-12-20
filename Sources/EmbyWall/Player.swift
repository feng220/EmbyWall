import SwiftUI
import AVKit
import AppKit

// MARK: - AVPlayerView bridge

struct NativePlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .floating
        v.showsFullScreenToggleButton = true
        v.allowsPictureInPicturePlayback = true
        v.videoGravity = .resizeAspect
        return v
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player { nsView.player = player }
    }
}

// MARK: - Full-window player

struct PlayerOverlay: View {
    let context: PlayingContext
    @EnvironmentObject var state: AppState
    @State private var player: AVPlayer?
    @State private var timer: Timer?
    @State private var showBar = true
    @State private var failure: String?
    @State private var statusObserver: NSKeyValueObservation?

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            if let p = player {
                NativePlayer(player: p)
                    .ignoresSafeArea()
            } else if let f = failure {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 34)).foregroundColor(.white.opacity(0.7))
                    Text("无法播放").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    Text(f).font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center).frame(maxWidth: 520)
                    Button("关闭") { close() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text("正在连接服务器…").font(.system(size: 12)).foregroundColor(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if showBar {
                HStack(spacing: 12) {
                    Button(action: close) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }.buttonStyle(.plain).help("返回（Esc）")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.item.displayTitle)
                            .font(.system(size: 14, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                        Text(context.method == "DirectPlay" ? "直连播放" : "服务器转码")
                            .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 26)
                .background(LinearGradient(colors: [.black.opacity(0.75), .clear],
                                           startPoint: .top, endPoint: .bottom))
                .transition(.opacity)
            }
        }
        .onHover { showBar = $0 }
        .onExitCommand { close() }
        .onAppear(perform: start)
        .onDisappear(perform: teardown)
    }

    private func start() {
        let asset = AVURLAsset(url: context.url)
        let pi = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: pi)
        p.allowsExternalPlayback = true
        player = p

        statusObserver = pi.observe(\.status, options: [.new]) { item, _ in
            if item.status == .failed {
                DispatchQueue.main.async {
                    failure = item.error?.localizedDescription ?? "服务器未返回可播放的流"
                }
            }
        }

        let startSeconds = Double(context.startTicks) / 10_000_000.0
        if startSeconds > 5 {
            p.seek(to: CMTime(seconds: startSeconds, preferredTimescale: 600)) { _ in
                p.play()
            }
        } else {
            p.play()
        }

        Task { await state.client.reportStart(itemId: context.item.Id, ticks: context.startTicks, method: context.method) }

        timer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { _ in
            guard let p = player else { return }
            let ticks = Int64(p.currentTime().seconds * 10_000_000)
            let paused = p.rate == 0
            let id = context.item.Id
            let method = context.method
            Task { await state.client.reportProgress(itemId: id, ticks: ticks, paused: paused, method: method) }
        }
    }

    private func teardown() {
        timer?.invalidate(); timer = nil
        statusObserver?.invalidate(); statusObserver = nil
        guard let p = player else { return }
        let ticks = Int64(p.currentTime().seconds * 10_000_000)
        p.pause()
        let id = context.item.Id
        let method = context.method
        Task { await state.client.reportStopped(itemId: id, ticks: ticks, method: method) }
        player = nil
    }

    private func close() {
        teardown()
        state.playing = nil
        Task { await state.loadHome() }
    }
}
