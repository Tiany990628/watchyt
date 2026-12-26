import SwiftUI
import AVKit
import AVFoundation

@MainActor
final class PlayerModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var resolvedTitle: String?
    @Published var resolvedAuthor: String?
    @Published var isLive = false

    private var info: PlaybackInfo?
    private var loadTask: Task<Void, Never>?

    func load(video: VideoItem, quality: Int) {
        loadTask?.cancel()
        loadTask = Task { await performLoad(video: video, quality: quality) }
    }

    func changeQuality(video: VideoItem, quality: Int) {
        guard let info else {
            load(video: video, quality: quality)
            return
        }
        loadTask?.cancel()
        loadTask = Task { await buildPlayer(from: info, quality: quality) }
    }

    func stop() {
        loadTask?.cancel()
        player?.pause()
        player = nil
    }

    private func performLoad(video: VideoItem, quality: Int) async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await YouTubeService.fetchPlayback(videoID: video.id)
            if Task.isCancelled { return }
            info = fetched
            resolvedTitle = fetched.title.isEmpty ? nil : fetched.title
            resolvedAuthor = fetched.author.isEmpty ? nil : fetched.author
            isLive = fetched.isLive
            await buildPlayer(from: fetched, quality: quality)
        } catch {
            if Task.isCancelled { return }
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    private func buildPlayer(from info: PlaybackInfo, quality: Int) async {
        isLoading = true
        errorMessage = nil
        player?.pause()
        player = nil

        // Preferred route per platform. Live always uses HLS.
        // Watch: separate video+audio composition so the chosen quality is exact.
        // iPhone: HLS with a resolution cap (most reliable seeking/buffering).
        var attempts: [() async throws -> AVPlayerItem] = []
        #if os(watchOS)
        if !info.isLive, let videoURL = pickVideoURL(info, quality: quality), let audioURL = info.audioURL {
            attempts.append { try await Self.compositionItem(videoURL: videoURL, audioURL: audioURL) }
        }
        if let hlsURL = info.hlsURL {
            attempts.append { AVPlayerItem(url: hlsURL) }
        }
        if let muxedURL = info.muxedURL {
            attempts.append { AVPlayerItem(url: muxedURL) }
        }
        #else
        if let hlsURL = info.hlsURL {
            attempts.append {
                let item = AVPlayerItem(url: hlsURL)
                item.preferredMaximumResolution = CGSize(width: quality * 16 / 9, height: quality)
                return item
            }
        }
        if let videoURL = pickVideoURL(info, quality: quality), let audioURL = info.audioURL {
            attempts.append { try await Self.compositionItem(videoURL: videoURL, audioURL: audioURL) }
        }
        if let muxedURL = info.muxedURL {
            attempts.append { AVPlayerItem(url: muxedURL) }
        }
        #endif

        for attempt in attempts {
            if Task.isCancelled { return }
            do {
                let item = try await attempt()
                let newPlayer = AVPlayer(playerItem: item)
#if os(iOS)
                newPlayer.allowsExternalPlayback = true
#endif
                player = newPlayer
                newPlayer.play()
                if await waitUntilReady(item: item) {
                    isLoading = false
                    return
                }
                newPlayer.pause()
                player = nil
            } catch {
                continue
            }
        }
        if Task.isCancelled { return }
        isLoading = false
        errorMessage = "影片串流載入失敗，可能是網路不穩或這部影片被限制。按「再試一次」，或換一部影片。"
    }

    private func pickVideoURL(_ info: PlaybackInfo, quality: Int) -> URL? {
        if let exact = info.videoURLsByHeight[quality] { return exact }
        let sorted = info.videoURLsByHeight.keys.sorted()
        if let lower = sorted.last(where: { $0 < quality }) { return info.videoURLsByHeight[lower] }
        if let higher = sorted.first { return info.videoURLsByHeight[higher] }
        return nil
    }

    private func waitUntilReady(item: AVPlayerItem) async -> Bool {
        for _ in 0..<60 {
            if Task.isCancelled { return false }
            switch item.status {
            case .readyToPlay:
                return true
            case .failed:
                return false
            default:
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        return item.status == .readyToPlay
    }

    private static func compositionItem(videoURL: URL, audioURL: URL) async throws -> AVPlayerItem {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)
        async let videoTracks = videoAsset.loadTracks(withMediaType: .video)
        async let audioTracks = audioAsset.loadTracks(withMediaType: .audio)
        async let duration = videoAsset.load(.duration)
        let (loadedVideoTracks, loadedAudioTracks, loadedDuration) = try await (videoTracks, audioTracks, duration)
        guard let videoTrack = loadedVideoTracks.first, let audioTrack = loadedAudioTracks.first else {
            throw YouTubeError.noStream
        }
        let composition = AVMutableComposition()
        guard let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw YouTubeError.noStream
        }
        let range = CMTimeRange(start: .zero, duration: loadedDuration)
        try compositionVideo.insertTimeRange(range, of: videoTrack, at: .zero)
        let audioDuration = try await audioAsset.load(.duration)
        let audioRange = CMTimeRange(start: .zero, duration: min(audioDuration, loadedDuration))
        try compositionAudio.insertTimeRange(audioRange, of: audioTrack, at: .zero)
        compositionVideo.preferredTransform = try await videoTrack.load(.preferredTransform)
        return AVPlayerItem(asset: composition)
    }
}

struct PlayerView: View {
    let video: VideoItem
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var model = PlayerModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    Color.black
                    if let player = model.player {
                        VideoPlayer(player: player)
                    } else if model.isLoading {
                        VStack(spacing: 10) {
                            ProgressView()
                                .tint(.white)
                            Text("載入影片中…")
                                .font(.footnote)
                                .foregroundStyle(.white)
                        }
                    } else {
                        Image(systemName: "play.slash.fill")
                            .font(.largeTitle)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                if let errorMessage = model.errorMessage {
                    ErrorStateView(message: errorMessage) {
                        model.load(video: video, quality: library.quality)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.resolvedTitle ?? video.title)
                        .font(titleFont)
                        .foregroundStyle(.white)
                    HStack(spacing: 8) {
                        if model.isLive || video.isLive {
                            Text("直播中")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Text(model.resolvedAuthor ?? video.channel)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        library.toggleFavorite(video)
                    } label: {
                        Label(library.isFavorite(video) ? "已收藏" : "收藏",
                              systemImage: library.isFavorite(video) ? "heart.fill" : "heart")
                    }
                    .buttonStyle(.bordered)
                    .tint(library.isFavorite(video) ? Theme.accent : .white)

                    Spacer()

                    Text("畫質")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                    Picker("畫質", selection: $library.quality) {
                        Text("360p").tag(360)
                        Text("480p").tag(480)
                        #if os(iOS)
                        Text("720p").tag(720)
                        #endif
                    }
#if os(iOS)
                    .pickerStyle(.segmented)
#endif
                    .frame(maxWidth: qualityPickerWidth)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 10)
        }
        .background(Theme.background)
        .navigationTitle("播放")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            library.recordHistory(video)
            model.load(video: video, quality: library.quality)
        }
        .onDisappear {
            model.stop()
        }
        .onChange(of: library.quality) { _, newQuality in
            model.changeQuality(video: video, quality: newQuality)
        }
    }

    private var titleFont: Font {
        #if os(watchOS)
        return .footnote.weight(.semibold)
        #else
        return .headline
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(watchOS)
        return 4
        #else
        return 16
        #endif
    }

    private var qualityPickerWidth: CGFloat {
        #if os(watchOS)
        return 110
        #else
        return 190
        #endif
    }
}
