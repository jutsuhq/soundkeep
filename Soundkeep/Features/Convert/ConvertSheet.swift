import PhotosUI
import SoundCore
import SwiftUI

struct ConvertSheet: View {
    @Environment(ConversionQueue.self) private var queue
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var queue = queue
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    formatPicker
                    if queue.format.usesBitrate {
                        qualityPicker
                    }
                    namesSection
                    tagsSection(artist: $queue.artist, album: $queue.album)
                    footer
                }
                .padding(.horizontal, Space.margin)
                .padding(.top, Space.s)
                .padding(.bottom, Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background {
                Glow(level: 0.35, palette: Theme.palette(queue.format))
                    .ignoresSafeArea()
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        queue.cancelAll()
                        queue.clear()
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                convertButton
            }
        }
    }

    private var isReconvert: Bool {
        queue.jobs.contains { $0.sourceTrack != nil }
    }

    private var navigationTitle: Text {
        let count = queue.jobs.count
        return isReconvert ? Text("^[\(count) Sound](inflect: true)") : Text("^[\(count) Video](inflect: true)")
    }

    private var formatPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                ForEach(AudioFormat.allCases, id: \.self) { format in
                    let selected = queue.format == format
                    Button(format.displayName) { queue.format = format }
                        .buttonStyle(.chip(isOn: selected))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var qualityPicker: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Quality")
                .sectionLabel()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(Bitrate.allCases, id: \.self) { bitrate in
                        let selected = queue.bitrate == bitrate
                        Button {
                            queue.bitrate = bitrate
                        } label: {
                            Text(verbatim: "\(bitrate.rawValue)")
                        }
                        .buttonStyle(.chip(isOn: selected))
                        .accessibilityLabel(Text("\(bitrate.rawValue) kbps"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var namesSection: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Names")
                .sectionLabel()
            ConvertCard {
                ForEach(queue.jobs) { job in
                    JobRow(job: job)
                    if job.id != queue.jobs.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private func tagsSection(artist: Binding<String>, album: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Tags")
                .sectionLabel()
            ConvertCard {
                LabeledContent("Artist") {
                    TextField("Add for all", text: artist)
                        .multilineTextAlignment(.trailing)
                }
                Divider()
                LabeledContent("Album") {
                    TextField("Add for all", text: album)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !isReconvert {
                Text(queue.format == .m4r
                     ? "Trimmed in Photos? Soundkeep uses your trimmed version."
                     : "Trimmed in Photos? Soundkeep uses your trimmed version. No length limit." as LocalizedStringKey)
            }
            if hasLoadingJob {
                Text("Videos kept in iCloud download first. Each one starts converting the moment it arrives — you can leave this screen.")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var hasLoadingJob: Bool {
        queue.jobs.contains { job in
            if case .loading = job.phase { true } else { false }
        }
    }

    private var convertCount: Int {
        queue.jobs.filter { $0.phase != .skipped }.count
    }

    private var convertButton: some View {
        Button {
            prepareRingtones()
            queue.start()
            router.sheet = .queue
        } label: {
            if queue.format.usesBitrate {
                Text("Convert \(convertCount) to \(queue.format.displayName) · \(queue.bitrate.rawValue) kbps")
            } else {
                Text("Convert \(convertCount) to \(queue.format.displayName)")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(convertCount == 0)
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.m)
    }

    private func prepareRingtones() {
        guard queue.format == .m4r else { return }
        for job in queue.jobs where job.range == nil {
            if let length = job.length, length > 30 {
                job.range = 0..<30
            }
        }
    }
}

private struct ConvertCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            content
        }
        .card(vertical: Space.m)
    }
}

private struct JobRow: View {
    @Environment(ConversionQueue.self) private var queue
    let job: Job
    @State private var photo: PhotosPickerItem?

    var body: some View {
        @Bindable var job = job
        VStack(alignment: .leading, spacing: Space.s) {
            switch job.phase {
            case .loading(let progress):
                HStack(spacing: Space.s) {
                    Text("Downloading from iCloud")
                    Spacer(minLength: Space.s)
                    Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(value: progress)
            case .skipped:
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("No audio track — will be skipped")
                        .foregroundStyle(Theme.warning)
                    Spacer(minLength: Space.s)
                    Button {
                        queue.remove(job)
                    } label: {
                        Label("Remove", systemImage: "xmark")
                    }
                    .glassIconButton()
                }
            case .failed(.loadFailed):
                HStack(spacing: Space.s) {
                    Text("Couldn’t load this video")
                        .foregroundStyle(Theme.warning)
                    Spacer(minLength: Space.s)
                    Button("Retry") { queue.retry(job) }
                        .buttonStyle(.chip)
                }
            case .failed:
                HStack(spacing: Space.s) {
                    Text("Couldn’t read this video")
                        .foregroundStyle(Theme.warning)
                    Spacer(minLength: Space.s)
                    Button("Retry") { queue.retry(job) }
                        .buttonStyle(.chip)
                }
            default:
                HStack(alignment: .top, spacing: Space.m) {
                    coverMenu
                    VStack(alignment: .leading, spacing: Space.s) {
                        TextField("Name", text: $job.title)
                        details
                    }
                }
            }
        }
        .task(id: photo) {
            guard let item = photo, let jpeg = await CoverImage.load(item), !Task.isCancelled else { return }
            job.coverChoice = .custom(jpeg)
        }
    }

    private var coverMenu: some View {
        Menu {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose Photo", systemImage: "photo")
            }
            if job.coverChoice != .auto, job.autoCover != nil {
                Button(job.sourceTrack == nil ? "Use Video Frame" : "Use Original Cover",
                       systemImage: "arrow.uturn.backward") {
                    job.coverChoice = .auto
                    photo = nil
                }
            }
            if job.cover != nil {
                Button("Remove Cover", systemImage: "trash", role: .destructive) {
                    job.coverChoice = .none
                    photo = nil
                }
            }
        } label: {
            EditableCover(data: job.cover, size: 64) {
                FormatArtwork(format: queue.format, size: 64)
            }
        }
        .accessibilityLabel("Cover")
    }

    private var details: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Group {
                    if let range = job.range {
                        let length = range.upperBound - range.lowerBound
                        let bytes = Converter.estimatedBytes(queue.format, bitrate: queue.bitrate, duration: length)
                        Text("\(Duration.clock(range.lowerBound)) – \(Duration.clock(range.upperBound)) trimmed · ≈ \(bytes.fileSize)")
                    } else if let duration = job.info?.duration {
                        let bytes = Converter.estimatedBytes(queue.format, bitrate: queue.bitrate, duration: duration)
                        Text("\(Duration.clock(duration)) · ≈ \(bytes.fileSize)")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()

                if showsRingtoneHint {
                    Text("Ringtones are 30 s — tap Trim to pick the part")
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                }
            }
            Spacer(minLength: Space.s)
            NavigationLink {
                TrimView(job: job)
            } label: {
                Text("Trim")
            }
            .buttonStyle(.chip)
        }
    }

    private var showsRingtoneHint: Bool {
        queue.format == .m4r && job.range == nil && (job.length ?? 0) > 30
    }
}
