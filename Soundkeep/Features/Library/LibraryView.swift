import SoundCore
import SwiftUI

/// The root screen: every sound with a format filter, sort, search, multi-select and the undo toast.
struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ConversionQueue.self) private var queue
    @Environment(Router.self) private var router

    @AppStorage(AppSettings.librarySort) private var sortRaw = TrackSort.newest.rawValue
    @State private var formats: Set<AudioFormat> = []
    @State private var showsPlaylists = false
    @State private var selection: Set<UUID> = []
    @State private var isSelecting = false
    @State private var query = ""
    @State private var showsSearch = false
    @State private var isSearching = false
    @State private var addTarget: [UUID]?
    @State private var isNamingPlaylist = false

    var body: some View {
        Group {
            if library.index.tracks.isEmpty {
                emptyState
            } else {
                content
            }
        }
        .navigationTitle("Sounds")
        .modifier(SearchDrawer(isShown: showsSearch, query: $query, isPresented: $isSearching))
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting { selectionBar }
        }
        .overlay(alignment: .bottom) { undoToast }
        .animation(.smooth(duration: 0.3), value: library.pendingDeletion.isEmpty)
        .animation(.smooth(duration: 0.25), value: isSelecting)
        .sheet(isPresented: $addTarget.isPresent()) {
            if let ids = addTarget { PlaylistPicker(trackIDs: ids) }
        }
        .newPlaylistAlert(isPresented: $isNamingPlaylist)
        .onChange(of: isSearching) { _, presented in
            if !presented {
                query = ""
                showsSearch = false
            }
        }
        .onChange(of: presentFormats) { _, present in
            formats.formIntersection(present)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.m) {
                chipRow
                if !(showsPlaylists && query.isEmpty) && !isSelecting { infoRow }
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.xs)
            .padding(.bottom, Space.s)
            if showsPlaylists, query.isEmpty {
                playlistList
            } else {
                trackList
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No sounds yet", systemImage: "waveform")
        } description: {
            Text("Tap + or pick videos below. Everything you convert lands here and in the Files app.")
        } actions: {
            ImportButtons(style: .buttons)
        }
    }

    /// One line while it fits; at large text sizes it scrolls sideways instead of truncating.
    private var chipRow: some View {
        ViewThatFits(in: .horizontal) {
            chips(spaced: true)
            ScrollView(.horizontal) { chips(spaced: false) }
                .scrollIndicators(.hidden)
        }
        .allowsHitTesting(!isSelecting)
    }

    private func chips(spaced: Bool) -> some View {
        HStack(spacing: Space.s) {
            Button("All \(library.index.tracks.count)") {
                formats.removeAll()
                showSounds()
            }
            .buttonStyle(.chip(isOn: !showsPlaylists && formats.isEmpty))
            Button("Playlists") {
                selection.removeAll()
                showsPlaylists = true
            }
            .buttonStyle(.chip(isOn: showsPlaylists))
            if spaced { Spacer(minLength: Space.s) }
            if presentFormats.count > 1 { formatMenu }
        }
        .fixedSize(horizontal: !spaced, vertical: false)
    }

    private var formatMenu: some View {
        Menu {
            ForEach(presentFormats, id: \.self) { format in
                Toggle(format.displayName, isOn: formatBinding(format))
            }
            if !formats.isEmpty {
                Divider()
                Button("Show All Formats") { formats.removeAll() }
            }
        } label: {
            HStack(spacing: Space.xs) {
                formatMenuTitle
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
            .chip(isOn: !showsPlaylists && !formats.isEmpty, interactive: true)
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityLabel("Formats")
    }

    @ViewBuilder
    private var formatMenuTitle: some View {
        let chosen = presentFormats.filter(formats.contains)
        switch chosen.count {
        case 0: Text("Formats")
        case 1, 2: Text(verbatim: chosen.map(\.displayName).formatted(.list(type: .and, width: .narrow)))
        default: Text("^[\(chosen.count) format](inflect: true)")
        }
    }

    private var infoRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) {
                sortMenu.fixedSize()
                countLabel.fixedSize()
                Spacer(minLength: Space.xs)
                selectButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    countLabel
                    Spacer(minLength: Space.xs)
                    selectButton.fixedSize()
                }
                sortMenu
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: sortSelection) {
                ForEach(TrackSort.allCases, id: \.self) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: Space.xs) {
                Text(sort.label)
                Image(systemName: "arrow.up.arrow.down")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
        }
    }

    private var countLabel: some View {
        Text("^[\(shownTracks.count) sound](inflect: true) · \(shownSize)")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var selectButton: some View {
        Button("Select") { isSelecting = true }
            .buttonStyle(.chip)
    }

    private var trackList: some View {
        List(selection: $selection) {
            if !matchedPlaylists.isEmpty {
                Section("Playlists") {
                    ForEach(matchedPlaylists) { playlist in
                        NavigationLink(value: Route.playlist(playlist.id)) {
                            playlistRow(playlist)
                        }
                    }
                }
            }
            Section {
                trackRows
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        .overlay { noResults }
    }

    @ViewBuilder
    private var trackRows: some View {
        if isManualOrder {
            ForEach(shownTracks) { track in
                row(track)
            }
            .onMove { source, destination in
                library.moveTracks(fromOffsets: source, toOffset: destination)
            }
        } else {
            ForEach(shownTracks) { track in
                row(track)
            }
        }
    }

    private var playlistList: some View {
        List {
            ForEach(library.index.playlists) { playlist in
                NavigationLink(value: Route.playlist(playlist.id)) {
                    playlistRow(playlist)
                }
            }
            Button {
                isNamingPlaylist = true
            } label: {
                Label("New Playlist", systemImage: "plus")
                    .foregroundStyle(.primary)
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var noResults: some View {
        if !query.isEmpty, shownTracks.isEmpty, matchedPlaylists.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }

    private func row(_ track: Track) -> some View {
        NavigationLink(value: Route.track(track.id)) {
            TrackRow(track: track)
        }
        .tag(track.id)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete([track.id])
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                addTarget = [track.id]
            } label: {
                Label("Add to…", systemImage: "text.badge.plus")
            }
        }
        .contextMenu {
            Button {
                play(track)
            } label: {
                Label("Play", systemImage: "play.fill")
            }
            ShareLink(item: library.fileURL(track)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Button {
                addTarget = [track.id]
            } label: {
                Label("Add to…", systemImage: "text.badge.plus")
            }
            Divider()
            Button(role: .destructive) {
                delete([track.id])
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func playlistRow(_ playlist: Playlist) -> some View {
        LabeledContent {
            Text("^[\(library.tracks(in: playlist).count) sound](inflect: true)")
        } label: {
            Text(playlist.name)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                if allShownSelected {
                    Button("Deselect All") { toggleAll() }
                } else {
                    Button("Select All") { toggleAll() }
                }
            }
            ToolbarItem(placement: .principal) {
                Text("\(selection.count) Selected")
                    .font(.headline)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { endSelecting() }
                    .fontWeight(.semibold)
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    router.sheet = .settings
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .glassIconButton()
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !library.index.tracks.isEmpty {
                    Button {
                        showsSearch = true
                    } label: {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    .glassIconButton()
                }
                ImportButtons(style: .menu)
                    .glassIconButton()
            }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 0) {
            ShareLink(items: selectedURLs) {
                barItem("Share", systemImage: "square.and.arrow.up")
            }
            .disabled(selection.isEmpty)

            Button {
                addTarget = Array(selection)
            } label: {
                barItem("Playlist", systemImage: "music.note.list")
            }
            .disabled(selection.isEmpty)

            Menu {
                ForEach(AudioFormat.allCases, id: \.self) { format in
                    Button(format.displayName) { convertSelected(to: format) }
                }
            } label: {
                barItem("Convert", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(selection.count != 1)

            Button(role: .destructive) {
                delete(selection)
            } label: {
                barItem("Delete", systemImage: "trash")
                    .foregroundStyle(Theme.danger)
            }
            .disabled(selection.isEmpty)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 56)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.s)
    }

    private func barItem(_ title: LocalizedStringKey, systemImage: String) -> some View {
        VStack(spacing: Space.xxs) {
            Image(systemName: systemImage)
                .font(.body)
            Text(title)
                .font(.caption2)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var undoToast: some View {
        if !library.pendingDeletion.isEmpty {
            HStack(spacing: Space.m) {
                Text("\(library.pendingDeletion.count) deleted · \(freedSize) freed")
                    .font(.subheadline)
                Spacer(minLength: Space.s)
                Button("Undo") { library.undoDelete() }
                    .buttonStyle(.chip(isOn: true))
            }
            .padding(.leading, Space.margin)
            .padding(.trailing, Space.s + Space.xs)
            .frame(minHeight: 52)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.s)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var sort: TrackSort {
        TrackSort(rawValue: sortRaw) ?? .newest
    }

    private var sortSelection: Binding<TrackSort> {
        Binding {
            sort
        } set: {
            sortRaw = $0.rawValue
        }
    }

    private var shownTracks: [Track] {
        let all = library.index.tracks(.all, sort: sort, query: query)
        return formats.isEmpty ? all : all.filter { formats.contains($0.format) }
    }

    private var shownSize: String {
        shownTracks.reduce(0) { $0 + $1.size }.fileSize
    }

    private var presentFormats: [AudioFormat] {
        AudioFormat.allCases.filter { format in
            library.index.tracks.contains { $0.format == format }
        }
    }

    private var matchedPlaylists: [Playlist] {
        query.isEmpty ? [] : library.index.playlists(matching: query)
    }

    private var isManualOrder: Bool {
        sort == .manual && formats.isEmpty && query.isEmpty && !showsPlaylists
    }

    private var allShownSelected: Bool {
        !shownTracks.isEmpty && shownTracks.allSatisfy { selection.contains($0.id) }
    }

    private var selectedURLs: [URL] {
        library.index.tracks
            .filter { selection.contains($0.id) }
            .map { library.fileURL($0) }
    }

    private var freedSize: String {
        library.pendingDeletion.reduce(0) { $0 + $1.size }.fileSize
    }

    private func showSounds() {
        showsPlaylists = false
        selection.removeAll()
    }

    private func formatBinding(_ format: AudioFormat) -> Binding<Bool> {
        Binding {
            formats.contains(format)
        } set: { isOn in
            showSounds()
            if isOn { formats.insert(format) } else { formats.remove(format) }
        }
    }

    private func toggleAll() {
        if allShownSelected {
            selection.subtract(shownTracks.map(\.id))
        } else {
            selection.formUnion(shownTracks.map(\.id))
        }
    }

    private func endSelecting() {
        selection.removeAll()
        isSelecting = false
    }

    private func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        library.delete(ids)
        player.remove(ids)
        endSelecting()
    }

    private func convertSelected(to format: AudioFormat) {
        guard selection.count == 1, let id = selection.first, let track = library.index.track(id) else { return }
        queue.reconvert(track, to: format)
    }

    private func play(_ track: Track) {
        player.play(shownTracks.map(\.id), startAt: track.id, from: "Library")
    }
}

private extension TrackSort {
    var label: LocalizedStringKey {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .name: "Name A–Z"
        case .length: "Length"
        case .size: "Size"
        case .manual: "Manual order"
        }
    }
}

/// The field exists only while searching: any `.searchable` placement on iPhone keeps a permanent
/// field (the toolbar one sits under the mini player), but search starts from the toolbar icon.
/// Focus is requested after mounting: a field mounted already presented resets the flag.
private struct SearchDrawer: ViewModifier {
    let isShown: Bool
    @Binding var query: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if isShown {
            content
                .searchable(text: $query, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search sounds")
                .task { isPresented = true }
        } else {
            content
        }
    }
}
