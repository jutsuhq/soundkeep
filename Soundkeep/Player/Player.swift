import AVFoundation
import Observation
import os
import SoundCore
import UIKit

@Observable
final class Player {
    enum SleepTimer: Equatable {
        case off
        case minutes(Int)
        case endOfTrack
    }

    static let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    private(set) var queue: PlayQueue?
    /// "Library" or the playlist name, shown as "Playing from …".
    private(set) var sourceName = ""
    private(set) var isPlaying = false
    /// Written by the periodic time observer every 0.25 s.
    private(set) var time: TimeInterval = 0
    private(set) var rate: Float = 1
    private(set) var sleepTimer: SleepTimer = .off
    private(set) var sleepEnd: Date?

    var current: Track? {
        guard let id = queue?.current else { return nil }
        return library.index.track(id)
    }

    var upNext: [Track] {
        (queue?.upNext ?? []).compactMap { library.index.track($0) }
    }

    private let library: Library
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private let log = Logger.soundkeep("Player")
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionTask: Task<Void, Never>?
    @ObservationIgnored private var routeTask: Task<Void, Never>?
    @ObservationIgnored private var hasAudioSession = false
    @ObservationIgnored private lazy var nowPlaying = makeNowPlaying()
    @ObservationIgnored private var envelope: [Float] = []
    @ObservationIgnored private var envelopeTask: Task<Void, Never>?

    private static let envelopeRate: Double = 30
    private static let sessionKey = "playerSession"

    private struct Session: Codable {
        var ids: [UUID]
        var current: UUID
        var time: TimeInterval
        var source: String
        var repeatMode: RepeatMode
    }

    init(library: Library) {
        self.library = library
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] position in
            MainActor.assumeIsolated {
                guard let self, position.seconds.isFinite else { return }
                self.time = max(0, position.seconds)
            }
        }
        observeInterruptions()
        observeRouteLoss()
    }

    func play(_ ids: [UUID], startAt id: UUID?, from source: String) {
        guard !ids.isEmpty else { return }
        var queue = PlayQueue(ids, startAt: id)
        queue.repeatMode = self.queue?.repeatMode ?? .off
        self.queue = queue
        sourceName = source
        load()
        start()
    }

    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            start()
        }
    }

    func next() {
        guard var queue else { return }
        guard queue.advance(auto: false) != nil else {
            stopAtEnd()
            return
        }
        self.queue = queue
        reload()
    }

    func previous() {
        if time > 3 {
            seek(to: 0)
            return
        }
        guard var queue, queue.back() != nil else { return }
        self.queue = queue
        reload()
    }

    func seek(to seconds: TimeInterval) {
        guard player.currentItem != nil, let duration = current?.duration else { return }
        let target = min(max(0, seconds), max(0, duration))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        time = target
        publish()
    }

    /// Stops playback and empties the queue, which hides the mini player.
    func close() {
        stop()
        queue = nil
        sourceName = ""
        saveState()
    }

    /// Persists the current queue, track, position and repeat mode for the next launch.
    func saveState() {
        guard let queue, let current = queue.current else {
            AppSettings.store.removeObject(forKey: Self.sessionKey)
            return
        }
        let session = Session(ids: queue.items, current: current, time: time,
                              source: sourceName, repeatMode: queue.repeatMode)
        guard let data = try? JSONEncoder().encode(session) else { return }
        AppSettings.store.set(data, forKey: Self.sessionKey)
    }

    /// Restores the saved session paused, without starting playback.
    func restore() {
        guard queue == nil, let data = AppSettings.store.data(forKey: Self.sessionKey),
              let session = try? JSONDecoder().decode(Session.self, from: data) else { return }
        let kept = session.ids.filter { library.index.track($0) != nil }
        guard kept.contains(session.current) else { return }
        var queue = PlayQueue(kept, startAt: session.current)
        queue.repeatMode = session.repeatMode
        self.queue = queue
        sourceName = session.source
        load()
        if session.time > 0 { seek(to: session.time) }
    }

    func setRate(_ newRate: Float) {
        guard Self.rates.contains(newRate) else { return }
        rate = newRate
        player.defaultRate = rate
        if isPlaying { player.rate = rate }
        publish()
    }

    func cycleRepeat() {
        guard var queue else { return }
        switch queue.repeatMode {
        case .off: queue.repeatMode = .all
        case .all: queue.repeatMode = .one
        case .one: queue.repeatMode = .off
        }
        self.queue = queue
    }

    func setShuffled(_ on: Bool) {
        guard var queue else { return }
        var generator = SystemRandomNumberGenerator()
        queue.setShuffled(on, using: &generator)
        self.queue = queue
    }

    func moveUpNext(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard var queue else { return }
        queue.moveUpNext(fromOffsets: source, toOffset: destination)
        self.queue = queue
    }

    func clearUpNext() {
        guard var queue else { return }
        queue.clearUpNext()
        self.queue = queue
    }

    func remove(_ ids: Set<UUID>) {
        guard var queue, !ids.isEmpty else { return }
        let currentWentAway = queue.current.map(ids.contains) ?? false
        queue.remove(ids)
        self.queue = queue.items.isEmpty ? nil : queue
        if currentWentAway { stop() }
    }

    func setSleepTimer(_ timer: SleepTimer) {
        sleepTask?.cancel()
        sleepTask = nil
        player.volume = 1
        sleepTimer = timer
        sleepEnd = nil
        guard case .minutes(let minutes) = timer else { return }
        let end = Date.now.addingTimeInterval(TimeInterval(minutes) * 60)
        sleepEnd = end
        sleepTask = Task { [weak self] in
            await self?.sleep(until: end)
        }
    }

    private func load() {
        endTask?.cancel()
        endTask = nil
        guard let track = current else {
            stop()
            return
        }
        let item = AVPlayerItem(url: library.fileURL(track))
        player.replaceCurrentItem(with: item)
        player.defaultRate = rate
        time = 0
        observeEnd(of: item)
        loadEnvelope(track)
        publish()
    }

    /// Loudness at the current playback position, 0...1, for visuals that pulse with the sound.
    /// Read it every frame: it is not observable.
    var level: Float {
        guard isPlaying, !envelope.isEmpty else { return 0 }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return 0 }
        return envelope[min(envelope.count - 1, max(0, Int(seconds * Self.envelopeRate)))]
    }

    private func loadEnvelope(_ track: Track) {
        envelopeTask?.cancel()
        envelope = []
        let url = library.fileURL(track)
        let count = Int(track.duration * Self.envelopeRate)
        envelopeTask = Task { [weak self] in
            guard let peaks = try? await Converter.peaks(url, count: count), !Task.isCancelled else { return }
            self?.envelope = Self.normalized(peaks)
        }
    }

    /// Stretches the 10th–99th percentile to 0...1: mastered music peaks near full scale
    /// almost everywhere, so raw peaks would barely move.
    nonisolated static func normalized(_ peaks: [Float]) -> [Float] {
        let sorted = peaks.sorted()
        guard let first = sorted.first else { return [] }
        let low = sorted[sorted.count / 10]
        let high = max(sorted[sorted.count * 99 / 100], first + 0.0001)
        let span = max(high - low, 0.0001)
        return peaks.map { min(1, max(0, ($0 - low) / span)) }
    }

    private func reload() {
        let playing = isPlaying
        load()
        if playing { start() }
    }

    private func start() {
        if player.currentItem == nil { load() }
        guard player.currentItem != nil else { return }
        activateAudioSession()
        player.play()
        player.rate = rate
        isPlaying = true
        publish()
    }

    private func pause() {
        player.pause()
        isPlaying = false
        publish()
        saveState()
    }

    private func stop() {
        endTask?.cancel()
        endTask = nil
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        time = 0
        nowPlaying.clear()
    }

    private func stopAtEnd() {
        player.pause()
        isPlaying = false
        seek(to: 0)
    }

    private func observeEnd(of item: AVPlayerItem) {
        endTask = Task { [weak self] in
            let ended = NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            for await _ in ended {
                self?.trackEnded()
                return
            }
        }
    }

    private func trackEnded() {
        if sleepTimer == .endOfTrack {
            setSleepTimer(.off)
            stopAtEnd()
            return
        }
        let keepPlaying = AppSettings.isOn(AppSettings.keepPlaying)
        guard keepPlaying || queue?.repeatMode == .one, var queue, queue.advance(auto: true) != nil else {
            stopAtEnd()
            return
        }
        self.queue = queue
        load()
        start()
    }

    private func activateAudioSession() {
        guard !hasAudioSession else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            hasAudioSession = true
        } catch {
            log.error("Audio session failed: \(error)")
        }
    }

    private func observeInterruptions() {
        interruptionTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification)
            for await notification in notifications {
                guard let self, let info = notification.userInfo,
                      let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { continue }
                if type == .began {
                    self.pause()
                } else if let options = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                          AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                    self.start()
                }
            }
        }
    }

    /// iOS pauses AVPlayer itself when headphones, Bluetooth or AirPlay go away; mirror it so the UI and lock screen agree.
    private func observeRouteLoss() {
        routeTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification)
            for await notification in notifications {
                guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable,
                      let self, self.isPlaying else { continue }
                self.pause()
            }
        }
    }

    /// Fades out over the last 10 s, then pauses.
    private func sleep(until end: Date) async {
        let fadeLength: TimeInterval = 10
        let lead = end.addingTimeInterval(-fadeLength).timeIntervalSinceNow
        if lead > 0 {
            try? await Task.sleep(for: .seconds(lead))
            guard !Task.isCancelled else { return }
        }
        let span = min(fadeLength, max(0, end.timeIntervalSinceNow))
        let steps = 40
        for step in 1...steps {
            guard !Task.isCancelled else { return }
            player.volume = 1 - Float(step) / Float(steps)
            if span > 0 { try? await Task.sleep(for: .seconds(span / Double(steps))) }
        }
        player.pause()
        player.volume = 1
        isPlaying = false
        sleepTimer = .off
        sleepEnd = nil
        publish()
    }

    private func publish() {
        guard let track = current else {
            nowPlaying.clear()
            return
        }
        let artwork = track.hasArtwork ? UIImage(contentsOfFile: library.artworkURL(track.id).path) : nil
        nowPlaying.update(title: track.tags.title, artist: track.tags.artist, duration: track.duration,
                          time: time, rate: isPlaying ? rate : 0, artwork: artwork)
    }

    private func makeNowPlaying() -> NowPlaying {
        NowPlaying(
            play: { [weak self] in self?.start() },
            pause: { [weak self] in self?.pause() },
            next: { [weak self] in self?.next() },
            previous: { [weak self] in self?.previous() },
            seek: { [weak self] seconds in self?.seek(to: seconds) }
        )
    }
}
