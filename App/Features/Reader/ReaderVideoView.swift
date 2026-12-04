import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// 视频源（bookSourceType 4）的章节播放视图。
/// AVPlayer 播放正文规则解析出的直链（m3u8/mp4 均由系统解码），
/// 按章节地址记忆播放进度；正文规则返回失败提示时展示可读文本。
struct ReaderVideoView: View {
    let url: String
    let title: String
    let failureMessage: String
    let progressKey: String
    let background: UIColor
    let foreground: UIColor
    let onPosition: (Int, Int, Int) -> Void
    let onTap: () -> Void

    var body: some View {
        Group {
            if url.isEmpty {
                failureView
            } else {
                VideoPlayerContainer(url: url, progressKey: progressKey)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .onAppear { onPosition(0, 1, 1) }
    }

    private var failureView: some View {
        VStack(spacing: 16) {
            Image(systemName: failureMessage.contains("⚠") ? "exclamationmark.triangle" : "tv")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color(uiColor: foreground))
            Text(failureMessage.isEmpty ? "正在解析播放地址…" : failureMessage)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(uiColor: foreground))
                .padding(.horizontal, 32)
            Text("点按屏幕可呼出菜单，换一集或稍后重试")
                .font(.footnote)
                .foregroundStyle(Color(uiColor: foreground).opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: background))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// 每个播放地址一个 AVPlayerItem；章节切换时复用同一个播放器实例，
/// 避免反复创建 AVPlayer 导致的黑屏与音频焦点抖动。
private struct VideoPlayerContainer: UIViewControllerRepresentable {
    let url: String
    let progressKey: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = context.coordinator.player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        context.coordinator.load(url: url, progressKey: progressKey)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        context.coordinator.load(url: url, progressKey: progressKey)
    }

    final class Coordinator {
        let player = AVPlayer()
        private var activeURL: String?
        private var activeKey: String?
        private var timeObserver: Any?
        private var statusObservation: NSKeyValueObservation?

        init() {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 5, preferredTimescale: 10), queue: .main
            ) { [weak self] time in
                guard let self, let key = self.activeKey, time.seconds.isFinite, time.seconds > 2 else { return }
                VideoProgressStore.save(time.seconds, for: key)
            }
        }

        deinit {
            if let timeObserver { player.removeTimeObserver(timeObserver) }
        }

        func load(url: String, progressKey: String) {
            guard url != activeURL else {
                activeKey = progressKey
                return
            }
            activeURL = url
            activeKey = progressKey
            statusObservation?.invalidate()
            statusObservation = nil
            guard let address = URL(string: url),
                  ["http", "https"].contains(address.scheme?.lowercased() ?? "") else {
                player.replaceCurrentItem(with: nil)
                return
            }
            let item = AVPlayerItem(url: address)
            statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                guard item.status == .readyToPlay else { return }
                let saved = VideoProgressStore.seconds(for: progressKey)
                let duration = item.duration.seconds
                guard saved > 3, duration.isFinite, saved < duration - 10 else { return }
                self?.player.seek(to: CMTime(seconds: saved, preferredTimescale: 1),
                                  toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 2, preferredTimescale: 1))
                self?.player.play()
            }
            player.replaceCurrentItem(with: item)
            player.play()
        }
    }
}

/// 播放进度按章节地址持久化，重进同一集自动续播。
enum VideoProgressStore {
    private static let storageKey = "reader.video.progress.v1"
    private static let maximumEntries = 512

    static func seconds(for chapterURL: String) -> Double {
        guard !chapterURL.isEmpty else { return 0 }
        return map()[chapterURL] ?? 0
    }

    static func save(_ seconds: Double, for chapterURL: String) {
        guard !chapterURL.isEmpty else { return }
        var values = map()
        if values[chapterURL] == seconds { return }
        values[chapterURL] = seconds
        if values.count > maximumEntries {
            values = Dictionary(uniqueKeysWithValues: values.prefix(maximumEntries / 2).map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(values, forKey: storageKey)
    }

    private static func map() -> [String: Double] {
        UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Double] ?? [:]
    }
}
