import SoundCore
import SwiftUI
import UserNotifications

/// First launch: six steps from "what is this" to the first import.
struct OnboardingView: View {
    enum Action {
        case pickVideos, pickFiles, explore
    }

    let onFinish: (Action) -> Void

    @AppStorage(AppSettings.hasOnboarded) private var hasOnboarded = false
    @AppStorage(AppSettings.defaultFormat) private var defaultFormat = AppSettings.fallbackFormat
    @AppStorage(AppSettings.defaultBitrate) private var defaultBitrate = AppSettings.fallbackBitrate

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var isForward = true
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var isRequestingNotifications = false
    @State private var demoRun = 0

    private static let stepCount = 6
    private static let notificationsStep = 4
    private static let lastStep = stepCount - 1

    var body: some View {
        ZStack {
            Glow(level: 0.45, palette: glowPalette)
                .ignoresSafeArea()

            VStack(spacing: Space.m) {
                topBar
                    .padding(.horizontal, Space.xl)

                ZStack {
                    // The margin sits inside the scroll view so tilted art and shadows are not clipped at it.
                    ScrollView {
                        step
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.xl)
                            .padding(.top, Space.m)
                            .padding(.bottom, Space.s)
                    }
                    .scrollIndicators(.hidden)
                    .id(pageID)
                    .transition(pageTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

                footer
                    .padding(.horizontal, Space.xl)
            }
            .padding(.vertical, Space.s)
        }
        .animation(.smooth(duration: 0.35), value: pageID)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await refreshNotificationStatus()
            if index == Self.notificationsStep, notificationsGranted {
                go(to: Self.lastStep)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: Space.m) {
            Button {
                back()
            } label: {
                Label("Back", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
            }
            .glassIconButton()
            .opacity(index == 0 ? 0 : 1)
            .disabled(index == 0)
            .accessibilityHidden(index == 0)

            Spacer(minLength: 0)
            progress
            Spacer(minLength: 0)

            Button("Skip") { finish(.explore) }
                .buttonStyle(QuietButtonStyle())
                .frame(minWidth: 44)
                .opacity(index == Self.lastStep ? 0 : 1)
                .disabled(index == Self.lastStep)
                .accessibilityHidden(index == Self.lastStep)
        }
    }

    private var progress: some View {
        HStack(spacing: Space.xs + Space.xxs) {
            ForEach(0..<Self.stepCount, id: \.self) { step in
                Capsule()
                    .fill(step == index ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .frame(width: step == index ? 20 : 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Step \(index + 1) of \(Self.stepCount)"))
    }

    @ViewBuilder
    private var step: some View {
        switch index {
        case 0:
            IntroStep()
        case 1:
            DemoStep(run: demoRun)
        case 2:
            FormatStep(format: $defaultFormat, bitrate: $defaultBitrate)
        case 3:
            ShareStep()
        case Self.notificationsStep:
            if showDenied {
                DeniedStep()
            } else {
                NotificationsStep()
            }
        default:
            SetupStep(format: defaultFormat, bitrate: defaultBitrate, notificationsOn: notificationsGranted)
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: Space.xs) {
            Button(action: primaryAction) {
                primaryLabel
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isRequestingNotifications)

            switch index {
            case 0:
                Button("Pick a Video Now") { finish(.pickVideos) }
                    .buttonStyle(QuietButtonStyle())
            case 1:
                Button("Watch Again") { demoRun += 1 }
                    .buttonStyle(QuietButtonStyle())
            case Self.notificationsStep:
                Button { advance() } label: { showDenied ? Text("Continue Anyway") : Text("Not Now") }
                    .buttonStyle(QuietButtonStyle())
            case Self.lastStep:
                Button("From Files") { finish(.pickFiles) }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, Space.xs)
                Button("Explore First") { finish(.explore) }
                    .buttonStyle(QuietButtonStyle())
            default:
                // Keeps the primary button at the same height on every step.
                Button("Not Now") {}
                    .buttonStyle(QuietButtonStyle())
                    .hidden()
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var primaryLabel: some View {
        switch index {
        case 0:
            Text("Get Started")
        case Self.notificationsStep:
            showDenied ? Text("Open Settings") : Text("Allow Notifications")
        case Self.lastStep:
            Text("Pick Videos")
        default:
            Text("Continue")
        }
    }

    private var showDenied: Bool {
        notificationStatus == .denied
    }

    private var notificationsGranted: Bool {
        [.authorized, .provisional, .ephemeral].contains(notificationStatus)
    }

    private var pageID: String {
        "\(index)/\(showDenied)"
    }

    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let leading = AnyTransition.move(edge: .leading).combined(with: .opacity)
        let trailing = AnyTransition.move(edge: .trailing).combined(with: .opacity)
        return isForward
            ? .asymmetric(insertion: trailing, removal: leading)
            : .asymmetric(insertion: leading, removal: trailing)
    }

    private var glowPalette: [Color] {
        if index == Self.notificationsStep, showDenied {
            return [Theme.danger, Theme.warning, Theme.danger, Theme.warning]
        }
        if index >= 2 {
            return Theme.palette(defaultFormat)
        }
        return Theme.glow
    }

    private func primaryAction() {
        switch index {
        case Self.notificationsStep:
            if showDenied {
                openAppSettings()
            } else {
                isRequestingNotifications = true
                Task {
                    await requestNotifications()
                    isRequestingNotifications = false
                }
            }
        case Self.lastStep:
            finish(.pickVideos)
        default:
            advance()
        }
    }

    /// Steps over the notifications page when the permission is already granted.
    private func advance() {
        var next = min(index + 1, Self.lastStep)
        if next == Self.notificationsStep, notificationsGranted { next += 1 }
        go(to: next)
    }

    private func back() {
        var previous = max(index - 1, 0)
        if previous == Self.notificationsStep, notificationsGranted { previous -= 1 }
        go(to: previous)
    }

    private func go(to step: Int) {
        isForward = step > index
        index = step
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func requestNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refreshNotificationStatus()
        if notificationsGranted {
            go(to: Self.lastStep)
        }
    }

    private func finish(_ action: Action) {
        hasOnboarded = true
        onFinish(action)
    }
}

private struct StepHeader: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title)
                .font(.heroTitle)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StepNote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

private struct IntroStep: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            if !typeSize.isAccessibilitySize { IntroIllustration() }
            StepHeader(title: "Keep the sound of any video",
                       subtitle: "MP3, M4A, WAV or a ringtone, made on your iPhone. Works offline.")
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) { pill("Free forever"); pill("No ads") }
                    HStack(spacing: Space.s) { pill("No account"); pill("Any length") }
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    pill("Free forever"); pill("No ads"); pill("No account"); pill("Any length")
                }
            }
        }
    }

    private func pill(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .chip()
            .fixedSize()
    }
}

/// A video turning into sounds: the whole app in one picture.
private struct IntroIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            video
            TimelineView(.animation(paused: reduceMotion)) { context in
                wave(time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
            .frame(maxWidth: .infinity)
            sounds
        }
        .padding(.horizontal, Space.xs)
        .frame(height: 210)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    private var video: some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(LinearGradient(colors: [Theme.glow[0], Theme.glow[2], Theme.glow[1]],
                                 startPoint: .top,
                                 endPoint: .bottom))
            .overlay(alignment: .topTrailing) {
                // A sun over a horizon: a frame from a holiday video.
                Circle()
                    .fill(.white.opacity(0.8))
                    .frame(width: 22)
                    .padding(Space.m)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(.black.opacity(0.35))
                    .frame(height: 46)
            }
            .overlay {
                Image(systemName: "play.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .glassEffect(.clear, in: .circle)
            }
            .overlay(alignment: .bottomTrailing) {
                Text(verbatim: "4:12")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(Space.s)
            }
            .clipShape(.rect(cornerRadius: Radius.card))
            .frame(width: 104, height: 150)
            .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
    }

    private func wave(time: TimeInterval) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<9, id: \.self) { bar in
                let phase = time * 3 + Double(bar) * 0.7
                let envelope = sin(Double(bar) / 8 * .pi)
                Capsule()
                    .fill(.primary.opacity(0.35 + 0.5 * envelope))
                    .frame(width: 3, height: 8 + 44 * envelope * (0.55 + 0.45 * sin(phase)))
            }
        }
    }

    private var sounds: some View {
        ZStack {
            tile(.m4r, offset: CGSize(width: 14, height: 44))
            tile(.m4a, offset: .zero)
            tile(.mp3, offset: CGSize(width: -14, height: -44))
        }
        .frame(width: 104)
    }

    private func tile(_ format: AudioFormat, offset: CGSize) -> some View {
        FormatArtwork(format: format, size: 64)
            .overlay(alignment: .bottomTrailing) {
                FormatBadge(format: format)
                    .padding(Space.xs)
            }
            .offset(offset)
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}

private struct DemoStep: View {
    let run: Int

    @State private var stage = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "Video in, sound out",
                       subtitle: "Pick videos from Photos or Files. Nothing is uploaded, and we never ask for your whole library.")

            VStack(alignment: .leading, spacing: Space.m) {
                videoRow
                convertRow
                    .opacity(stage >= 1 ? 1 : 0)
                soundRow
                    .opacity(stage >= 2 ? 1 : 0)
            }
            .card()
        }
        .task(id: run) {
            stage = 0
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.4)) { stage = 1 }
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.4)) { stage = 2 }
        }
    }

    private var videoRow: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "play.rectangle.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 44 * 0.22))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(verbatim: "IMG_4120.MOV")
                    .font(.body)
                Text(verbatim: "4:12 · 182 MB")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var convertRow: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "arrow.down")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44)
                .accessibilityHidden(true)
            Text("on your iPhone · about 6 s")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private var soundRow: some View {
        HStack(spacing: Space.m) {
            FormatArtwork(format: .mp3)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Sunset at Big Sur")
                    .font(.body)
                Text("Ocean waves · 4:12 · 9.7 MB")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: Space.s)
            FormatBadge(format: .mp3)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FormatStep: View {
    @Binding var format: AudioFormat
    @Binding var bitrate: Bitrate

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "What will you make most?",
                       subtitle: "This sets your default format. You can switch it on every conversion.")

            VStack(spacing: Space.s) {
                option(.mp3, title: "Music & podcasts", detail: "320 kbps · plays everywhere")
                option(.m4a, title: "Best quality, small files", detail: "AAC 256 kbps")
                option(.wav, title: "Editing & production", detail: "Lossless, large files")
                option(.m4r, title: "Ringtones", detail: "Up to 30 s")
            }

            StepNote("Not sure? MP3 works everywhere.")
        }
        .onAppear { select(format) }
    }

    private static let suggestedBitrate: [AudioFormat: Bitrate] = [.mp3: .k320, .m4a: .k256, .m4r: .k256]

    /// The bitrate a card promises becomes the default together with its format.
    private func select(_ target: AudioFormat) {
        format = target
        if let suggested = Self.suggestedBitrate[target] { bitrate = suggested }
    }

    private func option(
        _ target: AudioFormat,
        title: LocalizedStringKey,
        detail: LocalizedStringKey
    ) -> some View {
        let isSelected = format == target
        return Button {
            select(target)
        } label: {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title)
                        .font(.body.weight(.semibold))
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Space.s)
                FormatBadge(format: target)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? .primary : .tertiary)
                    .accessibilityHidden(true)
            }
            .card(vertical: Space.m)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.card)
                        .strokeBorder(.primary, lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ShareStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "Straight from Photos",
                       subtitle: "Open a video → Share → Soundkeep. It converts right there — no need to open the app.")

            VStack(alignment: .leading, spacing: Space.m) {
                instruction(1, "Open a video in Photos") {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(LinearGradient(colors: [.orange, .pink, .purple],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: .rect(cornerRadius: 7))
                }
                instruction(2, "Tap Share") {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 30, height: 30)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 7))
                }
                instruction(3, "Choose Soundkeep") {
                    ShareAppIcon.soundkeep(size: 30)
                }
            }

            ShareSheetPreview()

            StepNote("Tip: scroll the app row to the end → More → Edit, and pin Soundkeep to Favorites.")
        }
    }

    private func instruction(_ number: Int, _ text: LocalizedStringKey,
                             @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: Space.m) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 16)
            icon()
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The system share sheet as Photos presents it, with Soundkeep picked in the app row.
private struct ShareSheetPreview: View {
    var body: some View {
        VStack(spacing: Space.l) {
            Capsule()
                .fill(Color(.tertiaryLabel))
                .frame(width: 36, height: 5)

            HStack(spacing: Space.m) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [Theme.glow[0], Theme.glow[2]],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Sunset at Big Sur")
                        .font(.subheadline.weight(.semibold))
                    Text("Video")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: Space.s)
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color(.tertiarySystemFill), in: .circle)
            }

            HStack(alignment: .top, spacing: 0) {
                app("Messages", icon: ShareAppIcon.symbol("message.fill",
                                                          colors: [Color(red: 0.40, green: 0.88, blue: 0.40),
                                                                   Color(red: 0.13, green: 0.72, blue: 0.27)]))
                app("Mail", icon: ShareAppIcon.symbol("envelope.fill",
                                                      colors: [Color(red: 0.25, green: 0.65, blue: 1.0),
                                                               Color(red: 0.07, green: 0.42, blue: 0.95)]))
                app("Soundkeep", icon: ShareAppIcon.soundkeep(size: 56), selected: true)
                app("Notes", icon: ShareAppIcon.symbol("note.text",
                                                       colors: [Color(red: 1.0, green: 0.86, blue: 0.30),
                                                                Color(red: 0.98, green: 0.76, blue: 0.10)]))
            }

            VStack(spacing: 0) {
                action("Copy", symbol: "doc.on.doc")
                Divider().padding(.leading, Space.l)
                action("Save to Files", symbol: "folder")
            }
            .background(Color(.systemBackground), in: .rect(cornerRadius: 12))
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Choose Soundkeep"))
    }

    private func app(_ name: LocalizedStringKey, icon: some View, selected: Bool = false) -> some View {
        VStack(spacing: Space.s) {
            icon
                .padding(3)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 17)
                            .strokeBorder(.tint, lineWidth: 2.5)
                    }
                }
            Text(name)
                .font(.caption2)
                .foregroundStyle(selected ? .primary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private func action(_ title: LocalizedStringKey, symbol: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: symbol)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
    }
}

private enum ShareAppIcon {
    static func soundkeep(size: CGFloat) -> some View {
        Image("AppLogo")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
    }

    static func symbol(_ name: String, colors: [Color]) -> some View {
        Image(systemName: name)
            .font(.title2)
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: 56 * 0.225, style: .continuous))
    }
}

private struct NotificationsStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "Know when it’s done",
                       subtitle: "Long videos take a few minutes. One notification when a batch finishes — nothing else, ever.")

            HStack(alignment: .top, spacing: Space.m) {
                FormatArtwork(format: .m4a, size: 38)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack {
                        Text(verbatim: "Soundkeep")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: Space.s)
                        Text("now")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text("10 sounds ready · 1 skipped")
                        .font(.subheadline)
                }
            }
            .card(vertical: Space.m)
            .accessibilityElement(children: .combine)

            StepNote("Batches finish in the background either way.")
        }
    }
}

private struct DeniedStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "Notifications are off",
                       subtitle: "That’s fine — conversion still runs in the background. Turn them on in Settings if you want a heads-up.")
            StepNote("Settings → Soundkeep → Notifications")
        }
    }
}

private struct SetupStep: View {
    let format: AudioFormat
    let bitrate: Bitrate
    let notificationsOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            StepHeader(title: "You’re all set",
                       subtitle: "Pick your first videos — or look around first.")

            VStack(alignment: .leading, spacing: Space.s) {
                Text("Your Setup")
                    .sectionLabel()
                VStack(spacing: Space.m) {
                    LabeledContent("Default format") { formatValue }
                    Divider()
                    LabeledContent("Notifications") { notificationsOn ? Text("On") : Text("Off") }
                    Divider()
                    LabeledContent("Share from Photos") { Text("Ready") }
                    Divider()
                    LabeledContent("Processing") { Text("On-device") }
                }
                .card(vertical: Space.m)
            }

            StepNote("You can change these in Settings. The introduction is there too.")
        }
    }

    @ViewBuilder
    private var formatValue: some View {
        if format.usesBitrate {
            Text("\(format.displayName) · \(bitrate.rawValue) kbps")
        } else {
            Text(verbatim: format.displayName)
        }
    }
}
