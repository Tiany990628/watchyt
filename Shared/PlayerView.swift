import SwiftUI
import AVKit
import AVFoundation
import Combine
#if os(watchOS)
import WatchKit
#endif

@MainActor
final class PlayerModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var diagnosticMessage: String?
    @Published var resolvedTitle: String?
    @Published var resolvedAuthor: String?
    @Published var isLive = false
    /// 0...1 while downloading separate tracks for local composition.
    @Published var downloadProgress: Double?
    /// Seconds since the current load started; server HLS first segment can
    /// take ~13-18s, so the waiting screen shows elapsed time + stage text
    /// instead of looking stuck.
    @Published var loadingElapsedSeconds = 0
    /// True once a real frame is on screen; poster+spinner stay until then.
    @Published var hasFirstFrame = false
    /// Buffering stall after first frame (waitingToPlayAtSpecifiedRate).
    @Published var isBuffering = false
    @Published var isPlaying = false {
        didSet { updateDisplayKeepAlive() }
    }
    var showLoadingOverlay: Bool { isLoading || isBuffering || (!hasFirstFrame && errorMessage == nil) }

    var loadingStageText: String {
        switch loadingElapsedSeconds {
        case ..<5:
            return L("載入影片中…")
        case ..<30:
            return L("伺服器準備串流中，第一次載入較久")
        default:
            return L("還在載入，網路慢時會更久，可返回換一部")
        }
    }

    private var info: PlaybackInfo?
    private var currentVideo: VideoItem?
    private var tempFiles: [URL] = []
    private var loadTask: Task<Void, Never>?
    private var loadingClockTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
#if os(watchOS)
    private var extendedRuntimeSession: WKExtendedRuntimeSession?
#endif

    /// watchOS has no idle-timer / preventsDisplaySleep API (that
    /// AVPlayer property is iOS/tvOS/macOS only). The supported way to
    /// stop the display going fully black mid-video is a frontmost
    /// extended-runtime session plus the audio background mode and
    /// Always On: the app stays frontmost/onscreen (dimmed at most)
    /// while playing instead of suspending to a black screen with
    /// audio continuing. Released on pause/stop/leave.
    private func updateDisplayKeepAlive() {
#if os(watchOS)
        if isPlaying {
            guard extendedRuntimeSession == nil,
                  WKApplication.shared().applicationState == .active else { return }
            let session = WKExtendedRuntimeSession()
            extendedRuntimeSession = session
            session.start()
        }
        // Buffering flips isPlaying false briefly; don't churn the
        // session for that. Explicit pause/stop releases below.
#endif
    }

    private func releaseDisplayKeepAlive() {
#if os(watchOS)
        extendedRuntimeSession?.invalidate()
        extendedRuntimeSession = nil
#endif
    }

    private func startLoadingClock() {
        loadingClockTask?.cancel()
        loadingElapsedSeconds = 0
        loadingClockTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                self.loadingElapsedSeconds += 1
            }
        }
    }

    private func stopLoadingClock() {
        loadingClockTask?.cancel()
        loadingClockTask = nil
    }

    /// watchOS defaults to a silent/ambient route; without .playback the
    /// video plays with no sound on the Watch speaker.
    static func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    static func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func load(video: VideoItem, quality: Int) {
        currentVideo = video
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

    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause(); isPlaying = false
            releaseDisplayKeepAlive()
            Self.deactivateAudioSession()
        } else {
            Self.activateAudioSession(); player.play(); isPlaying = true
        }
    }

    func stop() {
        loadTask?.cancel()
        monitorTask?.cancel()
        cancellables.removeAll()
        stopLoadingClock()
        player?.pause()
        player = nil
        isPlaying = false
        releaseDisplayKeepAlive()
        Self.deactivateAudioSession()
        downloadProgress = nil
        cleanupTempFiles()
    }

    private func cleanupTempFiles() {
        for url in tempFiles {
            try? FileManager.default.removeItem(at: url)
        }
        tempFiles = []
    }

    private func performLoad(video: VideoItem, quality: Int) async {
        isLoading = true
        startLoadingClock()
        errorMessage = nil
        diagnosticMessage = nil
        do {
            let fetched = try await YouTubeService.fetchPlayback(video: video)
            if Task.isCancelled { return }
            info = fetched
            resolvedTitle = fetched.title.isEmpty ? nil : fetched.title
            resolvedAuthor = fetched.author.isEmpty ? nil : fetched.author
            isLive = fetched.isLive
            await buildPlayer(from: fetched, quality: quality)
        } catch {
            if Task.isCancelled { return }
            isLoading = false
            stopLoadingClock()
            errorMessage = error.localizedDescription
            diagnosticMessage = (error as? YouTubeError)?.diagnostics
        }
    }

    private func buildPlayer(from info: PlaybackInfo, quality: Int) async {
        isLoading = true
        if loadingClockTask == nil { startLoadingClock() }
        errorMessage = nil
        diagnosticMessage = nil
        downloadProgress = nil
        hasFirstFrame = false
        isBuffering = false
        monitorTask?.cancel()
        cancellables.removeAll()
        player?.pause()
        player = nil
        cleanupTempFiles()

        // Candidate order: HLS (adaptive, quality-capped) → muxed progressive
        // → separate video+audio composition. The composition route is last:
        // YouTube's adaptive streams are fragmented MP4 and AVPlayer
        // compositions of them are unreliable. Live is HLS-only in practice.
        var attempts: [(label: String, make: () async throws -> AVPlayerItem)] = []
        if let hlsURL = info.hlsURL {
            attempts.append(("HLS", {
                let item = AVPlayerItem(url: hlsURL)
#if os(iOS)
                // preferredMaximumResolution does not exist on watchOS;
                // the watch relies on HLS adaptive bitrate there.
                if !info.isLive {
                    item.preferredMaximumResolution = CGSize(width: quality * 16 / 9, height: quality)
                }
#endif
                return item
            }))
        }
        if !info.isLive, let muxedURL = pickMuxedURL(info, quality: quality) {
            let headers = info.headers
            attempts.append(("整合串流", {
                if let cached = MediaCache.cachedFile(for: muxedURL) {
                    return AVPlayerItem(url: cached) // replay: no re-download
                }
                MediaCache.storeInBackground(remote: muxedURL, headers: headers)
                if headers.isEmpty {
                    return AVPlayerItem(url: muxedURL)
                }
                let asset = AVURLAsset(url: muxedURL,
                                       options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                return AVPlayerItem(asset: asset)
            }))
        }
        // Server HLS remux: primary route when direct HLS/muxed are absent.
        if !info.isLive, currentVideo?.platform == .youtube,
           let videoID = currentVideo?.id,
           let serverURL = ServerStream.url(videoID: videoID, quality: quality) {
            attempts.append(("伺服器串流", {
                AVPlayerItem(url: serverURL)
            }))
        }
        if !info.isLive, let videoURL = pickVideoURL(info, quality: quality), let audioURL = info.audioURL {
            let duration = info.durationSeconds
            attempts.append(("分離串流", { [weak self] in
                // Remote fragmented-MP4 composition fails on device; download
                // both tracks to local files first, then compose locally.
                guard let self else { throw YouTubeError.noStream }
                return try await self.downloadedCompositionItem(
                    videoURL: videoURL, audioURL: audioURL,
                    durationSeconds: duration)
            }))
        }

        var failures: [String] = []
        for attempt in attempts {
            if Task.isCancelled { return }
            do {
                let item = try await attempt.make()
                // Battery: small forward buffer + bitrate cap; no network
                // use for live while paused.
#if os(watchOS)
                item.preferredForwardBufferDuration = 5
#else
                item.preferredForwardBufferDuration = 10
#endif
                item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
                item.preferredPeakBitRate = quality <= 360 ? 800_000 : (quality <= 480 ? 1_500_000 : 3_000_000)
                let newPlayer = AVPlayer(playerItem: item)
#if os(iOS)
                newPlayer.allowsExternalPlayback = true
#endif
                player = newPlayer
                Self.activateAudioSession()
                newPlayer.isMuted = false
                newPlayer.volume = 1
                newPlayer.play()
                if await waitUntilFirstFrame(player: newPlayer, item: item) {
                    isLoading = false
                    isBuffering = false
                    stopLoadingClock()
                    startStallMonitor(player: newPlayer)
                    if currentVideo?.platform == .douyin {
                        NotificationCenter.default.publisher(
                            for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                            .receive(on: DispatchQueue.main)
                            .sink { [weak newPlayer] _ in
                                newPlayer?.seek(to: .zero)
                                newPlayer?.play()
                            }
                            .store(in: &cancellables)
                    }
                    return
                }
                let code = item.error.map { let e = $0 as NSError; return " \(e.domain) \(e.code)" } ?? ""
                failures.append("\(attempt.label)（播放）載入失敗\(code)")
                newPlayer.pause()
                player = nil
            } catch let stageError as StageError {
                failures.append("\(attempt.label)（\(stageError.stage)）載入失敗 \(stageError.domain) \(stageError.code)")
                continue
            } catch {
                let nsError = error as NSError
                failures.append("\(attempt.label) 載入失敗 \(nsError.domain) \(nsError.code)")
                continue
            }
        }
        if Task.isCancelled { return }
        isLoading = false
        stopLoadingClock()
        if currentVideo?.platform == .douyin, currentVideo?.streamURL != nil {
            errorMessage = L("影片串流載入失敗，抖音連結可能已過期。回推薦列表重新選一部，或按「再試一次」。")
        } else {
            errorMessage = L("影片串流載入失敗，可能是網路不穩或這部影片被限制。按「再試一次」，或換一部影片。")
        }
        let lines = info.diagnostics + failures
        diagnosticMessage = lines.isEmpty ? nil : lines.joined(separator: "・")
    }

    private func pickMuxedURL(_ info: PlaybackInfo, quality: Int) -> URL? {
        let heights = info.muxedURLsByHeight.keys.sorted()
        if let atOrBelow = heights.last(where: { $0 <= quality }) {
            return info.muxedURLsByHeight[atOrBelow]
        }
        if let closest = heights.first {
            return info.muxedURLsByHeight[closest]
        }
        return nil
    }

    private func pickVideoURL(_ info: PlaybackInfo, quality: Int) -> URL? {
        if let exact = info.videoURLsByHeight[quality] { return exact }
        let sorted = info.videoURLsByHeight.keys.sorted()
        if let lower = sorted.last(where: { $0 < quality }) { return info.videoURLsByHeight[lower] }
        if let higher = sorted.first { return info.videoURLsByHeight[higher] }
        return nil
    }

    /// Loading UI stays until a frame is actually playing: readyToPlay
    /// alone still shows black while the first segment buffers (server
    /// HLS can take >20s), so also require playing/currentTime>0.
    /// 60s timeout before declaring failure.
    private func waitUntilFirstFrame(player: AVPlayer, item: AVPlayerItem) async -> Bool {
        for _ in 0..<120 {
            if Task.isCancelled { return false }
            if item.status == .failed { return false }
            let t = player.currentTime().seconds
            if item.status == .readyToPlay,
               player.timeControlStatus == .playing || (t.isFinite && t > 0.1) {
                hasFirstFrame = true
                return true
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }

    private func startStallMonitor(player: AVPlayer) {
        monitorTask?.cancel()
        cancellables.removeAll()
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.isBuffering = status == .waitingToPlayAtSpecifiedRate && self.hasFirstFrame
                self.isPlaying = status == .playing
            }
            .store(in: &cancellables)
    }

    struct StageError: Error {
        let stage: String
        let domain: String
        let code: Int
        init(stage: String, error: Error) {
            self.stage = stage
            let nsError = error as NSError
            domain = nsError.domain
            code = nsError.code
        }
    }

    private func downloadedCompositionItem(videoURL: URL, audioURL: URL,
                                           durationSeconds: Double?) async throws -> AVPlayerItem {
        videoFraction = 0
        audioFraction = 0
        downloadProgress = 0
        defer { downloadProgress = nil }
        let videoFile: URL
        let audioFile: URL
        do {
            async let video = downloadTrack(videoURL, label: "video") { [weak self] fraction in
                Task { @MainActor in self?.updateProgress(video: fraction) }
            }
            async let audio = downloadTrack(audioURL, label: "audio") { [weak self] fraction in
                Task { @MainActor in self?.updateProgress(audio: fraction) }
            }
            (videoFile, audioFile) = try await (video, audio)
        } catch let stageError as StageError {
            throw stageError
        } catch {
            throw StageError(stage: "下載", error: error)
        }
        tempFiles.append(contentsOf: [videoFile, audioFile])
        do {
            return try await Self.compositionItem(videoURL: videoFile, audioURL: audioFile,
                                                  durationSeconds: durationSeconds)
        } catch {
            throw StageError(stage: "合成", error: error)
        }
    }

    private var videoFraction: Double = 0
    private var audioFraction: Double = 0

    private func updateProgress(video: Double? = nil, audio: Double? = nil) {
        if let video { videoFraction = video }
        if let audio { audioFraction = audio }
        // Video track is much larger; weight it heavier.
        downloadProgress = videoFraction * 0.85 + audioFraction * 0.15
    }

    private func downloadTrack(_ url: URL, label: String,
                               onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        var request = URLRequest(url: url)
        request.setValue("com.google.ios.youtube/20.30.4 (iPhone17,1; U; CPU iOS 18_3_2 like Mac OS X;)",
                         forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchyt-\(label)-\(UUID().uuidString).mp4")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw NSError(domain: "WatchYTDownload", code: http.statusCode)
            }
            FileManager.default.createFile(atPath: destination.path, contents: nil)
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() }
            let expected = response.expectedContentLength
            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(256 * 1024)
            for try await byte in bytes {
                buffer.append(byte)
                received += 1
                if buffer.count >= 256 * 1024 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if expected > 0 {
                        onProgress(min(1, Double(received) / Double(expected)))
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            onProgress(1)
            return destination
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw StageError(stage: label == "video" ? "下載影片" : "下載音訊", error: error)
        }
    }

    private static func compositionItem(videoURL: URL, audioURL: URL,
                                        durationSeconds: Double?) async throws -> AVPlayerItem {
        // String literal: the AVURLAssetHTTPHeaderFieldsKey symbol is not
        // exported to Swift in this SDK, but the option key string is stable.
        let headers = ["User-Agent":
            "com.google.ios.youtube/20.30.4 (iPhone17,1; U; CPU iOS 18_3_2 like Mac OS X;)"]
        let options: [String: Any]? = ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let videoAsset = AVURLAsset(url: videoURL, options: options)
        let audioAsset = AVURLAsset(url: audioURL, options: options)
        async let videoTracks = videoAsset.loadTracks(withMediaType: .video)
        async let audioTracks = audioAsset.loadTracks(withMediaType: .audio)
        let (loadedVideoTracks, loadedAudioTracks) = try await (videoTracks, audioTracks)
        guard let videoTrack = loadedVideoTracks.first, let audioTrack = loadedAudioTracks.first else {
            throw YouTubeError.noStream
        }
        // Fragmented-MP4 asset durations misread (often double), so trust the
        // length YouTube reports, clamped to each track's own range.
        let reported = durationSeconds.flatMap {
            $0 > 0 ? CMTime(seconds: $0, preferredTimescale: 600) : nil
        }
        let assetDuration = try await videoAsset.load(.duration)
        let target = reported ?? assetDuration

        let composition = AVMutableComposition()
        guard let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw YouTubeError.noStream
        }
        let videoRange = CMTimeRange(start: .zero,
                                     duration: await clampedDuration(target, track: videoTrack))
        try compositionVideo.insertTimeRange(videoRange, of: videoTrack, at: .zero)
        let audioRange = CMTimeRange(start: .zero,
                                     duration: await clampedDuration(target, track: audioTrack))
        try compositionAudio.insertTimeRange(audioRange, of: audioTrack, at: .zero)
        if let transform = try? await videoTrack.load(.preferredTransform) {
            compositionVideo.preferredTransform = transform
        }
        return AVPlayerItem(asset: composition)
    }

    private static func clampedDuration(_ target: CMTime, track: AVAssetTrack) async -> CMTime {
        guard let trackDuration = try? await track.load(.timeRange).duration,
              trackDuration.isNumeric, trackDuration > .zero else { return target }
        return min(target, trackDuration)
    }
}

struct PlayerView: View {
    let video: VideoItem
    @EnvironmentObject private var library: LibraryStore
    @StateObject private var model = PlayerModel()
#if os(watchOS)
    @State private var overlayVisible = true
    @State private var overlayTask: Task<Void, Never>?
    @State private var crownVolume = 1.0
    @State private var volumeVisible = false
    @State private var volumeTask: Task<Void, Never>?
    @FocusState private var crownFocused: Bool
#endif

    var body: some View {
        Group {
#if os(watchOS)
            watchBody
#else
            phoneBody
#endif
        }
        .onAppear {
            model.load(video: video, quality: library.quality)
        }
        .task(id: video.id) {
            // Record after the push settles; mutating history during the
            // navigation transition pops back to the history list.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { library.recordHistory(video) }
        }
        .onDisappear {
            model.stop()
        }
        .onChange(of: library.quality) { _, newQuality in
            model.changeQuality(video: video, quality: newQuality)
        }
    }

    // MARK: - Watch: fullscreen playback

#if os(watchOS)
    private var watchBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player = model.player {
                // Native VideoPlayer chrome conflicts with our overlay:
                // its centre play button stopped responding after pause.
                // Disable its hit testing; custom controls below own taps.
                VideoPlayer(player: player)
                    .ignoresSafeArea()
                    .opacity(model.hasFirstFrame ? 1 : 0)
                    .allowsHitTesting(false)
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture {
                        crownFocused = true
                        withAnimation(.easeInOut(duration: 0.2)) { overlayVisible.toggle() }
                        if overlayVisible && model.isPlaying { scheduleOverlayHide() }
                    }
                if overlayVisible { watchOverlay }
                if volumeVisible {
                    VStack {
                        HStack(spacing: 6) {
                            Image(systemName: crownVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            Text("\(Int(crownVolume * 100))%")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.5), in: Capsule())
                        Spacer()
                    }
                    .padding(.top, 6)
                }
                if model.showLoadingOverlay {
                    VStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text(model.loadingStageText)
                            .font(.caption2).foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        if !model.hasFirstFrame {
                            Text(L10nFormat.waited(seconds: model.loadingElapsedSeconds))
                                .font(.caption2).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .padding(10)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 12)
                }
            } else if model.isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text(model.resolvedTitle ?? video.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Text(model.downloadProgress.map { L10nFormat.loading(percent: Int($0 * 100)) } ?? model.loadingStageText)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Text(L10nFormat.waited(seconds: model.loadingElapsedSeconds))
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText.opacity(0.8))
                }
                .padding(.horizontal, 12)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        Image(systemName: "play.slash.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.accent)
                        Text(model.resolvedTitle ?? video.title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if let errorMessage = model.errorMessage {
                            Text(errorMessage)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        if let diagnosticMessage = model.diagnosticMessage {
                            Text(diagnosticMessage)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondaryText.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                        }
                        Button {
                            model.load(video: video, quality: library.quality)
                        } label: {
                            Label(L("再試一次"), systemImage: "arrow.clockwise")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.chrome)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
        .navigationTitle("")
        // Crown = volume in the player. Focus must stay on this view:
        // toggling focusable with isPlaying let VideoPlayer steal the
        // crown and volume never changed on device. Lists are separate
        // views, so crown scrolling there is unaffected.
        .focusable(true)
        .focused($crownFocused)
        .digitalCrownRotation($crownVolume, from: 0, through: 1, by: 0.05,
                              sensitivity: .medium, isContinuous: false)
        .onChange(of: crownVolume) { _, v in
            model.player?.volume = Float(v)
            volumeVisible = true
            volumeTask?.cancel()
            volumeTask = Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if !Task.isCancelled { volumeVisible = false }
            }
        }
        .onChange(of: model.isPlaying) { _, playing in
            crownFocused = true
            if playing { model.player?.volume = Float(crownVolume) }
        }
        .onChange(of: model.hasFirstFrame) { _, ready in
            if ready { scheduleOverlayHide() }
        }
        .onAppear { scheduleOverlayHide(); crownFocused = true }
    }

    private func scheduleOverlayHide() {
        overlayTask?.cancel()
        overlayTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled && model.isPlaying {
                withAnimation(.easeInOut(duration: 0.25)) { overlayVisible = false }
            }
        }
    }

    /// Custom controls: tap video shows/hides (never pauses directly);
    /// pause + favorite together in one bar; quality lives on watch home.
    private var watchOverlay: some View {
        ZStack {
            VStack {
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        model.togglePlayPause()
                        if model.isPlaying { scheduleOverlayHide() }
                        else { overlayTask?.cancel(); overlayVisible = true }
                    } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.isPlaying ? L("暫停") : L("播放"))
                    Button {
                        library.toggleFavorite(video)
                    } label: {
                        Image(systemName: library.isFavorite(video) ? "heart.fill" : "heart")
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(library.isFavorite(video) ? Theme.accent : .white)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(library.isFavorite(video) ? L("取消收藏") : L("收藏"))
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(.bottom, 4)
            }
        }
    }
#endif

    // MARK: - iPhone: 16:9 player page

#if os(iOS)
    @State private var showDiagnostic = false

    private var phoneBody: some View {
        VStack(spacing: 0) {
            // Video pinned edge-to-edge under the nav bar, 16:9.
            ZStack {
                Color.black
                if !model.hasFirstFrame, let thumb = video.thumbnailURL {
                    AsyncImage(url: thumb) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Color.black }
                    .opacity(0.55)
                    .clipped()
                }
                if let player = model.player {
                    VideoPlayer(player: player)
                        .opacity(model.hasFirstFrame ? 1 : 0)
                }
                if model.showLoadingOverlay {
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text(model.downloadProgress.map { L10nFormat.loading(percent: Int($0 * 100)) } ?? model.loadingStageText)
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        if !model.hasFirstFrame {
                            Text(L10nFormat.waited(seconds: model.loadingElapsedSeconds))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .padding(12)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                } else if model.errorMessage != nil {
                    // Compact error inside the video area.
                    VStack(spacing: 8) {
                        Image(systemName: "play.slash.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.secondaryText)
                        Text(model.errorMessage ?? L("影片串流載入失敗。"))
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, 24)
                        Button {
                            model.load(video: video, quality: library.quality)
                        } label: {
                            Label(L("再試一次"), systemImage: "arrow.clockwise")
                                .font(.footnote.weight(.semibold))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.chrome)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 12)
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipped()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.resolvedTitle ?? video.title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            if model.isLive || video.isLive {
                                Text(L("直播中"))
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.accent)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                            Text(model.resolvedAuthor ?? video.channel)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            library.toggleFavorite(video)
                        } label: {
                            Label(library.isFavorite(video) ? L("已收藏") : L("收藏"),
                                  systemImage: library.isFavorite(video) ? "heart.fill" : "heart")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .tint(library.isFavorite(video) ? Theme.accent : .primary)

                        Spacer()

                        Text(L("畫質"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker(L("畫質"), selection: $library.quality) {
                            Text("360p").tag(360)
                            Text("480p").tag(480)
                            Text("720p").tag(720)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 168)
                    }

                    if let diagnosticMessage = model.diagnosticMessage {
                        DisclosureGroup(isExpanded: $showDiagnostic) {
                            Text(diagnosticMessage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } label: {
                            Text(L("診斷"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle(L("播放"))
        .navigationBarTitleDisplayMode(.inline)
    }
#endif
}
