import BackgroundTasks
import Foundation
import Observation
import os
import PhotosUI
import SoundCore
import SwiftUI
import UIKit
import UserNotifications

@Observable final class ConversionQueue {
    private let library: Library

    private(set) var jobs: [Job] = []           // the current batch, in conversion order
    var format: AudioFormat                      // starts from AppSettings.defaultFormat
    var bitrate: Bitrate                         // starts from AppSettings.defaultBitrate
    var artist = ""                              // "Add for all": used when a job's artist is empty
    var album = ""
    private(set) var isRunning = false

    @ObservationIgnored private let log = Logger.soundkeep("ConversionQueue")
    @ObservationIgnored private var conversions: [Job.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var bitrates: [Job.ID: Bitrate] = [:]
    @ObservationIgnored private var claimed: Set<Job.ID> = []
    @ObservationIgnored private var reservedBytes: [Job.ID: Int64] = [:]
    @ObservationIgnored private var background: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var continued: BGContinuedProcessingTask?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var interrupted = false

    init(library: Library) {
        self.library = library
        format = AppSettings.format
        bitrate = AppSettings.bitrate
    }

    // MARK: - Summary

    var progress: Double {
        let counted = jobs.filter { $0.phase != .skipped }
        guard !counted.isEmpty else { return 0 }
        return counted.reduce(0) { $0 + fraction($1) } / Double(counted.count)
    }

    var savedCount: Int {
        jobs.filter { if case .done = $0.phase { true } else { false } }.count
    }

    var problems: [Job] {
        jobs.filter { job in
            switch job.phase {
            case .failed, .skipped: true
            default: false
            }
        }
    }

    private func fraction(_ job: Job) -> Double {
        switch job.phase {
        case .loading(let value), .converting(let value): min(max(value, 0), 1)
        case .done, .failed, .cancelled: 1
        case .ready, .waiting, .skipped: 0
        }
    }

    // MARK: - Import

    nonisolated static func importFolder() -> URL {
        let folder = importRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    nonisolated private static var importRoot: URL {
        URL.temporaryDirectory.appending(path: "Import", directoryHint: .isDirectory)
    }

    func add(photos items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        resetIfFinished()
        for item in items {
            let job = Job(sourceName: String(localized: "Video"), title: String(localized: "New sound"),
                          phase: .loading(0))
            jobs.append(job)
            Task { await loadPhotos(item, into: job) }
        }
    }

    func add(files urls: [URL]) {
        guard !urls.isEmpty else { return }
        resetIfFinished()
        for url in urls {
            let name = url.lastPathComponent
            let job = Job(sourceName: name, title: FileNaming.title(fromSourceName: name), phase: .loading(0))
            jobs.append(job)
            copy(url, into: job)
        }
    }

    func reconvert(_ track: Track, to format: AudioFormat) {
        guard jobs.allSatisfy(\.isFinished) else {
            log.notice("Reconvert ignored while a batch is running")
            return
        }
        resetIfFinished()
        self.format = format
        let job = Job(sourceName: track.sourceName ?? track.fileName, title: track.tags.title, phase: .ready)
        job.source = library.fileURL(track)
        job.sourceTrack = track.id
        job.info = SourceInfo(duration: track.duration, title: track.tags.title)
        job.artist = track.tags.artist
        job.album = track.tags.album
        if track.hasArtwork { job.autoCover = try? Data(contentsOf: library.artworkURL(track.id)) }
        jobs = [job]
    }

    private func copy(_ url: URL, into job: Job) {
        let target = Self.importFolder().appending(path: url.lastPathComponent, directoryHint: .notDirectory)
        Task {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                try await Task.detached { try FileManager.default.copyItem(at: url, to: target) }.value
            } catch {
                log.error("Import failed: \(error.localizedDescription)")
                try? FileManager.default.removeItem(at: target.deletingLastPathComponent())
                job.phase = .failed(.loadFailed)
                return
            }
            job.source = target
            await prepare(job)
        }
    }

    private func loadPhotos(_ item: PhotosPickerItem, into job: Job) async {
        var poll: Task<Void, Never>?
        let movie: ImportedMovie? = await withCheckedContinuation { continuation in
            let progress = item.loadTransferable(type: ImportedMovie.self) { result in
                Task { @MainActor in
                    continuation.resume(returning: try? result.get())
                }
            }
            poll = Task { @MainActor in
                while !progress.isFinished, !Task.isCancelled, job.phase != .cancelled {
                    job.phase = .loading(min(max(progress.fractionCompleted, 0), 1))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
        poll?.cancel()

        guard job.phase != .cancelled else {
            if let movie { try? FileManager.default.removeItem(at: movie.url.deletingLastPathComponent()) }
            return
        }
        guard let movie else {
            job.phase = .failed(.loadFailed)
            return
        }
        job.source = movie.url
        job.sourceName = movie.url.lastPathComponent
        await prepare(job)
    }

    private func prepare(_ job: Job) async {
        guard job.phase != .cancelled else { return }
        guard let source = job.source else {
            job.phase = .failed(.loadFailed)
            return
        }
        do {
            let info = try await Converter.probe(source)
            guard job.phase != .cancelled else { return }
            job.info = info
            job.title = AppSettings.title(info, sourceName: job.sourceName)
            job.phase = started ? .waiting : .ready
            job.autoCover = await Converter.frame(source, at: min(1, info.duration / 2))
        } catch {
            guard job.phase != .cancelled else { return }
            job.phase = error == .noAudioTrack ? .skipped : .failed(.unreadable)
        }
    }

    // MARK: - Run

    func start() {
        started = true
        for job in jobs where job.phase == .ready {
            job.phase = .waiting
        }
        run()
    }

    /// Called when the app comes back: jobs that iOS cut off in the background start again.
    func resumeIfNeeded() {
        for job in jobs where job.phase == .failed(.interrupted) {
            job.phase = .waiting
        }
        guard jobs.contains(where: { $0.phase == .waiting }) else { return }
        started = true
        run()
    }

    // LAME and the AAC encoder are single-threaded, so two jobs use two cores; more would only add memory and heat.
    private static let parallelJobs = 2

    private func run() {
        guard !isRunning else { return }
        guard jobs.contains(where: { isPending($0.phase) }) else { return }
        isRunning = true
        Task { await loop() }
    }

    private func isPending(_ phase: Job.Phase) -> Bool {
        switch phase {
        case .waiting, .loading: true
        default: false
        }
    }

    private func loop() async {
        interrupted = false
        if !submitContinuedProcessing() {
            // Short grace period only (about 30 s); jobs still running when it ends are marked interrupted.
            background = UIApplication.shared.beginBackgroundTask(withName: "Conversion") { [weak self] in
                self?.interrupt()
            }
        }

        while !Task.isCancelled, !interrupted {
            if claimed.count < Self.parallelJobs,
               let job = jobs.first(where: { $0.phase == .waiting && !claimed.contains($0.id) }) {
                claimed.insert(job.id)
                Task {
                    await convert(job)
                    claimed.remove(job.id)
                }
                continue
            }
            guard !claimed.isEmpty || jobs.contains(where: { isPending($0.phase) }) else { break }
            reportContinuedProgress()
            try? await Task.sleep(for: .milliseconds(250))
        }
        while !claimed.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }

        continued?.setTaskCompleted(success: !interrupted)
        continued = nil
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
        isRunning = false
        await notifyFinished()
    }

    private func convert(_ job: Job) async {
        guard let source = job.source else {
            job.phase = .failed(.unreadable)
            return
        }
        let format = format
        let jobBitrate = bitrates[job.id] ?? bitrate
        let duration = job.length ?? 0
        let needed = Converter.estimatedBytes(format, bitrate: jobBitrate, duration: duration)
        let free = freeSpace() - reservedBytes.values.reduce(0, +)
        guard free >= needed else {
            job.phase = .failed(.noSpace(needed: needed, free: max(free, 0)))
            return
        }
        reservedBytes[job.id] = needed
        defer { reservedBytes[job.id] = nil }

        let artwork: Data? = if job.coverChoice != .auto || job.autoCover != nil {
            job.cover
        } else if let id = job.sourceTrack {
            try? Data(contentsOf: library.artworkURL(id))
        } else {
            await Converter.frame(source, at: min(1, duration / 2))
        }
        guard case .waiting = job.phase, !interrupted else { return }

        let destination = library.destination(title: job.title, format: format)
        job.phase = .converting(0)
        let task = Task {
            await perform(job, source: source, format: format, bitrate: jobBitrate,
                          artwork: artwork, destination: destination)
        }
        conversions[job.id] = task
        await task.value
        conversions[job.id] = nil
        library.release(destination)
    }

    private func perform(_ job: Job, source: URL, format: AudioFormat, bitrate: Bitrate,
                         artwork: Data?, destination: URL) async {
        let tags = Tags(title: job.title,
                        artist: job.artist.isEmpty ? artist : job.artist,
                        album: job.album.isEmpty ? album : job.album)
        let request = ConversionJob(source: source, range: job.range, format: format, bitrate: bitrate,
                                    tags: tags, artwork: artwork, fadeIn: job.fadeIn, fadeOut: job.fadeOut,
                                    destination: destination)
        do {
            let duration = try await Converter.convert(request) { value in
                Task { @MainActor in
                    if case .converting = job.phase {
                        job.phase = .converting(value)
                    }
                }
            }
            let track = Track(fileName: destination.lastPathComponent, tags: tags, format: format,
                              bitrate: format.usesBitrate ? bitrate : nil, duration: duration,
                              size: fileSize(destination), sourceName: job.sourceName,
                              hasArtwork: artwork != nil)
            library.add(track, artwork: artwork)
            job.phase = .done(track.id)
            discardFiles(for: job)
        } catch is CancellationError {
            if job.phase != .failed(.interrupted) {
                job.phase = .cancelled
            }
        } catch let error as ConversionError {
            log.error("Conversion failed: \(String(describing: error))")
            job.phase = .failed(error == .encoderFailed ? .encoderFailed : .unreadable)
        } catch {
            log.error("Conversion failed: \(error.localizedDescription)")
            job.phase = .failed(.unreadable)
        }
    }

    /// Asks iOS to keep converting after the app leaves the screen; the system shows the batch's progress meanwhile.
    /// Returns false when the request is refused, e.g. under heavy load.
    private func submitContinuedProcessing() -> Bool {
        // Each batch needs its own identifier: registering one twice kills the app.
        let identifier = "app.soundkeep.convert.\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return }
                guard let self, self.isRunning else {
                    task.setTaskCompleted(success: true)
                    return
                }
                task.expirationHandler = { [weak self] in
                    MainActor.assumeIsolated { self?.interrupt() }
                }
                task.progress.totalUnitCount = 1000
                self.continued = task
                self.reportContinuedProgress()
            }
        }
        guard registered else { return false }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier,
                                                       title: String(localized: "Converting"),
                                                       subtitle: continuedSubtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            return true
        } catch {
            log.info("Continued processing refused: \(error.localizedDescription)")
            return false
        }
    }

    private var continuedSubtitle: String {
        let counted = jobs.filter { $0.phase != .skipped }
        let finished = counted.filter { fraction($0) == 1 && !isPending($0.phase) }.count
        return String(localized: "\(finished) of \(counted.count)")
    }

    private func reportContinuedProgress() {
        guard let continued else { return }
        continued.progress.completedUnitCount = Int64(progress * 1000)
        continued.updateTitle(continued.title, subtitle: continuedSubtitle)
    }

    private func interrupt() {
        interrupted = true
        for job in jobs where conversions[job.id] != nil {
            conversions[job.id]?.cancel()
            conversions[job.id] = nil
            job.phase = .failed(.interrupted)
        }
    }

    func cancel(_ job: Job) {
        switch job.phase {
        case .converting:
            conversions[job.id]?.cancel()
        case .loading, .ready, .waiting:
            job.phase = .cancelled
        case .done, .skipped, .failed, .cancelled:
            break
        }
    }

    func cancelAll() {
        for job in jobs {
            cancel(job)
        }
    }

    func retry(_ job: Job, bitrate: Bitrate? = nil) {
        guard case .failed = job.phase else { return }
        if let bitrate { bitrates[job.id] = bitrate }
        job.phase = .waiting
        started = true
        run()
    }

    func clear() {
        guard !isRunning, jobs.allSatisfy(\.isFinished) else { return }
        resetBatch()
    }

    func remove(_ job: Job) {
        guard job.phase == .ready || job.phase == .waiting else { return }
        bitrates[job.id] = nil
        discardFiles(for: job)
        jobs.removeAll { $0.id == job.id }
    }

    // MARK: - Helpers

    private func resetIfFinished() {
        guard jobs.allSatisfy(\.isFinished) else { return }
        resetBatch()
    }

    private func resetBatch() {
        for job in jobs { discardFiles(for: job) }
        jobs.removeAll()
        bitrates.removeAll()
        started = false
    }

    private func discardFiles(for job: Job) {
        guard let source = job.source, source.path.hasPrefix(Self.importRoot.path) else { return }
        try? FileManager.default.removeItem(at: source.deletingLastPathComponent())
    }

    private func freeSpace() -> Int64 {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    private func fileSize(_ url: URL) -> Int64 {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return 0 }
        return Int64(size)
    }

    private func notifyFinished() async {
        guard savedCount > 0, UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = String(AttributedString(localized: "^[\(savedCount) sound](inflect: true) ready").characters)
        if !problems.isEmpty {
            content.body = String(localized: "\(problems.count) skipped")
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            log.error("Notification failed: \(error.localizedDescription)")
        }
    }
}
