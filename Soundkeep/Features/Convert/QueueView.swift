import SoundCore
import SwiftUI

struct QueueView: View {
    @Environment(ConversionQueue.self) private var queue
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.xl) {
                    if queue.isRunning {
                        runningHeader
                        jobList
                    } else {
                        finishedContent
                    }
                }
                .padding(.horizontal, Space.margin)
                .padding(.vertical, Space.l)
            }
            .background {
                Glow(level: Float(queue.progress), palette: Theme.palette(queue.format))
                    .ignoresSafeArea()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if queue.isRunning {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel all") { queue.cancelAll() }
                    }
                } else if !isRingtoneDone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .onDisappear {
            if !queue.isRunning { queue.clear() }
        }
    }

    private var isRingtoneDone: Bool {
        queue.format == .m4r && queue.savedCount > 0
    }

    private var runningHeader: some View {
        VStack(spacing: Space.s) {
            Text("\(percent(queue.progress))%")
                .font(.counter)
                .monospacedDigit()
            Text("Converting \(currentPosition) of \(queue.jobs.count)")
                .font(.headline)
            Text("keeps going if you leave the app")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var currentPosition: Int {
        if let index = queue.jobs.firstIndex(where: { job in
            if case .converting = job.phase { true } else { false }
        }) {
            return index + 1
        }
        let finished = queue.jobs.filter(\.isFinished).count
        return min(max(1, finished + 1), max(1, queue.jobs.count))
    }

    private var jobList: some View {
        VStack(spacing: 0) {
            ForEach(queue.jobs) { job in
                QueueJobRow(job: job)
                if job.id != queue.jobs.last?.id {
                    Divider()
                }
            }
        }
        .card(vertical: Space.xs)
    }

    private var hasFailedJob: Bool {
        queue.problems.contains { job in
            if case .failed = job.phase { true } else { false }
        }
    }

    private var showsProblemsHeader: Bool {
        !queue.problems.isEmpty && (hasFailedJob || queue.savedCount == 0)
    }

    @ViewBuilder
    private var finishedContent: some View {
        if showsProblemsHeader {
            problemsHeader
            problemsList
        }
        if queue.savedCount > 0 {
            if isRingtoneDone {
                ringtoneDone
            } else {
                if !showsProblemsHeader {
                    doneHeader
                }
                doneNames
                doneButtons
            }
        } else if queue.problems.isEmpty {
            Text("Nothing was saved")
                .foregroundStyle(.secondary)
        }
    }

    private var problemsHeader: some View {
        VStack(spacing: Space.s) {
            Text("Finished with ^[\(queue.problems.count) problem](inflect: true)")
                .font(.screenTitle)
            Text("\(queue.savedCount) of \(queue.jobs.count)")
                .font(.counter)
                .monospacedDigit()
            Text("saved to your library · nothing was lost")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var problemsList: some View {
        VStack(spacing: 0) {
            ForEach(queue.problems) { job in
                ProblemRow(job: job)
                if job.id != queue.problems.last?.id {
                    Divider()
                }
            }
        }
        .card(vertical: Space.xs)
    }

    private var skippedCount: Int {
        queue.problems.filter { $0.phase == .skipped }.count
    }

    private var doneHeader: some View {
        VStack(spacing: Space.s) {
            Text("^[\(queue.savedCount) sound](inflect: true) saved")
                .font(.screenTitle)
            if skippedCount > 0 {
                Text("\(skippedCount) skipped — no audio track")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
    }

    private var doneTrackIDs: [UUID] {
        queue.jobs.compactMap { job in
            if case .done(let id) = job.phase { id } else { nil }
        }
    }

    private var doneTracks: [Track] {
        doneTrackIDs.compactMap { library.index.track($0) }
    }

    private var savedURLs: [URL] {
        doneTracks.map { library.fileURL($0) }
    }

    private var doneNames: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(doneTracks.count == 1 ? "Give it a name" : "Give them names" as LocalizedStringKey)
                .sectionLabel()
            VStack(spacing: 0) {
                ForEach(doneTracks) { track in
                    NameField(trackID: track.id, title: track.tags.title)
                    if track.id != doneTracks.last?.id {
                        Divider()
                    }
                }
            }
            .card(vertical: Space.xs)
        }
    }

    private var doneButtons: some View {
        VStack(spacing: Space.m) {
            ShareLink(items: savedURLs) {
                Text("Share")
            }
            .buttonStyle(SecondaryButtonStyle())

            Button(doneTracks.count == 1 ? "Play" : "Play all" as LocalizedStringKey) {
                player.play(doneTracks.map(\.id), startAt: nil, from: "Library")
                router.sheet = .player
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(doneTracks.isEmpty)
        }
    }

    private var ringtoneDone: some View {
        VStack(spacing: Space.l) {
            VStack(spacing: Space.s) {
                Text("^[\(doneTracks.count) ringtone](inflect: true) ready")
                    .font(.screenTitle)
                if doneTracks.count == 1, let track = doneTracks.first {
                    Text("“\(track.tags.title)” · \(Duration.clock(track.duration)) · \(track.format.displayName)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)

            // "Use as Ringtone" is offered only when a single file is shared.
            if doneTracks.count > 1 {
                VStack(spacing: 0) {
                    ForEach(doneTracks) { track in
                        HStack {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(track.tags.title)
                                Text(Duration.clock(track.duration))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            ShareLink(item: library.fileURL(track)) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .accessibilityLabel("Share \(track.tags.title)")
                        }
                        .padding(.vertical, Space.m)
                        if track.id != doneTracks.last?.id {
                            Divider()
                        }
                    }
                }
                .card(vertical: Space.xs)
            }

            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.m) {
                    stepNumber("1")
                    Text(doneTracks.count == 1 ? "Tap Share below" : "Tap Share next to a ringtone" as LocalizedStringKey)
                }
                HStack(spacing: Space.m) {
                    stepNumber("2")
                    Text("Choose Use as Ringtone")
                }
                HStack(spacing: Space.m) {
                    stepNumber("3")
                    Text("Pick it in Settings → Sounds")
                }
            }
            .card()

            VStack(spacing: Space.m) {
                if doneTracks.count == 1 {
                    ShareLink(items: savedURLs) {
                        Text("Share Ringtone")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }

                Button("Done") { dismiss() }
                    .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private func stepNumber(_ number: String) -> some View {
        Text(number)
            .font(.footnote.weight(.bold))
            .frame(width: 24, height: 24)
            .background(Color(.tertiarySystemFill), in: .circle)
    }

}

private func percent(_ value: Double) -> Int {
    Int((min(max(value, 0), 1) * 100).rounded())
}

private struct QueueJobRow: View {
    @Environment(Library.self) private var library
    @Environment(ConversionQueue.self) private var queue
    let job: Job

    var body: some View {
        HStack(spacing: Space.m) {
            leading
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(displayTitle)
                    .font(.body)
                    .lineLimit(1)
                status
            }
            Spacer(minLength: Space.xs)
            if isCancellable {
                Button {
                    queue.cancel(job)
                } label: {
                    Label("Cancel", systemImage: "xmark")
                }
                .glassIconButton()
            }
        }
        .padding(.vertical, Space.s)
    }

    private var displayTitle: String {
        if case .done(let id) = job.phase, let track = library.index.track(id) {
            return track.tags.title
        }
        return job.title
    }

    private var isCancellable: Bool {
        switch job.phase {
        case .loading, .ready, .waiting, .converting: true
        default: false
        }
    }

    @ViewBuilder
    private var leading: some View {
        switch job.phase {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.ok)
                .font(.title3)
        case .converting(let progress):
            ProgressView(value: progress)
                .progressViewStyle(.circular)
                .frame(width: 22, height: 22)
        case .loading:
            ProgressView()
                .frame(width: 22, height: 22)
        case .skipped:
            Image(systemName: "minus.circle.fill")
                .foregroundStyle(Theme.warning)
                .font(.title3)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
                .font(.title3)
        case .cancelled:
            Image(systemName: "slash.circle")
                .foregroundStyle(.secondary)
                .font(.title3)
        case .ready, .waiting:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
                .font(.title3)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch job.phase {
        case .done(let id):
            if let track = library.index.track(id) {
                Text("\(track.format.displayName) · \(track.size.fileSize)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Done")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        case .converting(let progress):
            Text("\(percent(progress))%")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        case .waiting:
            Text("Waiting · \(Duration.clock(job.length ?? 0))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .skipped:
            Text("Skipped · this video has no sound")
                .font(.subheadline)
                .foregroundStyle(Theme.warning)
        case .loading(let progress):
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Downloading from iCloud · \(percent(progress))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            }
        case .failed(let failure):
            Text(failureText(failure))
                .font(.subheadline)
                .foregroundStyle(Theme.warning)
        case .ready:
            Text("Ready")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .cancelled:
            Text("Cancelled")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func failureText(_ failure: Job.Failure) -> String {
        switch failure {
        case .noSpace: String(localized: "Not enough space")
        case .interrupted: String(localized: "Interrupted — app was closed")
        case .unreadable, .encoderFailed: String(localized: "Couldn’t read this video")
        case .loadFailed: String(localized: "Couldn’t load this video")
        }
    }
}

private struct ProblemRow: View {
    @Environment(ConversionQueue.self) private var queue
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(job.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                reason
                    .font(.subheadline)
                Spacer(minLength: Space.s)
                action
            }
        }
        .padding(.vertical, Space.m)
    }

    @ViewBuilder
    private var reason: some View {
        switch job.phase {
        case .failed(.noSpace(let needed, let free)):
            Text("Not enough space: needs \(needed.fileSize), \(free.fileSize) free")
                .foregroundStyle(Theme.warning)
        case .failed(.interrupted):
            Text("Interrupted — app was closed")
                .foregroundStyle(Theme.warning)
        case .failed(.unreadable), .failed(.encoderFailed):
            Text("Couldn’t read this video")
                .foregroundStyle(Theme.warning)
        case .failed(.loadFailed):
            Text("Couldn’t load this video")
                .foregroundStyle(Theme.warning)
        case .skipped:
            Text("Skipped · this video has no sound")
                .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var action: some View {
        switch job.phase {
        case .failed(.noSpace):
            Button("Use 128 kbps") { queue.retry(job, bitrate: .k128) }
                .buttonStyle(.chip)
        case .failed:
            Button("Retry") { queue.retry(job) }
                .buttonStyle(.chip)
        default:
            EmptyView()
        }
    }
}

private struct NameField: View {
    let trackID: UUID
    @Environment(Library.self) private var library
    @State private var title: String

    init(trackID: UUID, title: String) {
        self.trackID = trackID
        _title = State(initialValue: title)
    }

    var body: some View {
        TextField("Name", text: $title)
            .font(.body)
            .submitLabel(.done)
            .onSubmit(submit)
            .padding(.vertical, Space.s)
    }

    private func submit() {
        guard let track = library.index.track(trackID) else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            title = track.tags.title
            return
        }
        let tags = Tags(title: name, artist: track.tags.artist, album: track.tags.album)
        Task { try? await library.update(trackID, tags: tags, artwork: .keep) }
    }
}
