import SoundCore
import SwiftUI
import UserNotifications

/// Conversion defaults, appearance, language, storage and licenses.
struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(ConversionQueue.self) private var queue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(AppSettings.defaultFormat) private var defaultFormat = AppSettings.fallbackFormat
    @AppStorage(AppSettings.defaultBitrate) private var defaultBitrate = AppSettings.fallbackBitrate
    @AppStorage(AppSettings.keepPlaying) private var keepPlaying = true
    @AppStorage(AppSettings.appearance) private var appearance = Appearance.dark

    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var cacheSize: Int64 = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Default format", selection: $defaultFormat) {
                        ForEach(AudioFormat.allCases, id: \.self) { format in
                            Text(format.displayName).tag(format)
                        }
                    }
                    Picker("Quality", selection: $defaultBitrate) {
                        ForEach(Bitrate.allCases, id: \.self) { bitrate in
                            Text("\(bitrate.rawValue) kbps").tag(bitrate)
                        }
                    }
                } header: {
                    Text("Converting")
                }

                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    LanguagePicker()
                    Toggle("Keep playing next sound", isOn: $keepPlaying)
                    Button {
                        openAppSettings()
                    } label: {
                        LabeledContent("Notifications") {
                            notificationValue
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text("General")
                }

                Section {
                    LabeledContent("Sounds", value: library.index.totalSize.fileSize)
                    Button("Clear Cache") {
                        AppCache.clear()
                        cacheSize = AppCache.size()
                    }
                    .badge(cacheSize > 0 ? Text(cacheSize.fileSize) : nil)
                    .disabled(cacheSize == 0 || !queue.jobs.allSatisfy(\.isFinished))
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Clears copies of imported videos and temporary files. Your sounds stay.")
                }

                Section {
                    LabeledContent("Version", value: version)
                    NavigationLink("Privacy Policy") {
                        PrivacyView()
                    }
                    NavigationLink("Licenses") {
                        LicensesView()
                    }
                } header: {
                    Text("About")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: scenePhase) {
                notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                cacheSize = await Task.detached { AppCache.size() }.value
            }
        }
        // A sheet that is already presented ignores the root's colour scheme until it is shown again.
        .preferredColorScheme(appearance.colorScheme)
    }

    @ViewBuilder
    private var notificationValue: some View {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            Text("On")
        case .denied:
            Text("Off")
        default:
            Text("Not set")
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}

private struct LanguagePicker: View {
    @Environment(AppLanguage.self) private var language

    var body: some View {
        Picker("Language", selection: Binding(get: { language.override }, set: { language.select($0) })) {
            Text("System").tag(String?.none)
            ForEach(language.available, id: \.self) { code in
                Text(verbatim: AppLanguage.nativeName(code))
                .tag(String?.some(code))
            }
        }
        .pickerStyle(.navigationLink)
    }
}

/// The app's temporary folder and Caches: imported video copies, export leftovers, system caches.
private enum AppCache {
    nonisolated static var folders: [URL] { [.temporaryDirectory, .cachesDirectory] }

    nonisolated static func size() -> Int64 {
        folders.reduce(0) { total, folder in
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
            return total + (files?.reduce(0) { sum, item in
                let size = (item as? URL).flatMap { try? $0.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize }
                return sum + Int64(size ?? 0)
            } ?? 0)
        }
    }

    nonisolated static func clear() {
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
    }
}

private struct LicensesView: View {
    var body: some View {
        List {
            Section {
                Text("Soundkeep uses LAME 3.100 to encode MP3, licensed under the GNU Lesser General Public License 2.")
                Link("Source: https://lame.sourceforge.io", destination: URL(string: "https://lame.sourceforge.io")!)
            }
            Section {
                Text("Soundkeep is free software under the MIT license.")
            }
        }
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: Space.m) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 72, height: 72)
                        .background(.blue.gradient, in: .rect(cornerRadius: 18))
                    Text("Data Not Collected")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.m)
                .listRowBackground(Color.clear)
            }
            Section {
                row("Soundkeep doesn't collect any data. There are no accounts, ads, analytics or tracking, and the app doesn't connect to the internet.",
                    systemImage: "eye.slash")
                row("Your videos and sounds stay on your device. Sounds are saved in Soundkeep's folder in the Files app and are included in your device backups.",
                    systemImage: "iphone")
                row("Notifications are created on your device and only tell you when a conversion finishes.",
                    systemImage: "bell")
                row("Deleting the app deletes all of its data.", systemImage: "trash")
            }
        }
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ text: LocalizedStringKey, systemImage: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.blue)
        }
        .padding(.vertical, Space.xs)
    }
}
