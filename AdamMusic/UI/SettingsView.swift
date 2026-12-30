import SwiftUI
import UniformTypeIdentifiers

/// The backup file (favourites and playlists) for the system's save dialog.
private struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Music folders (SpotiFLAC plus any number of others), the SpotiFLAC backup and playback settings.
struct SettingsView: View {
    private enum Pick { case spotiflac, extra }

    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    /// Stays set when the picker closes: the result may arrive after that, and then still has to know what it is for.
    @State private var pick = Pick.spotiflac
    @State private var showPicker = false
    @State private var pickBackup = false
    @State private var pickFiles = false
    @State private var backupFile: BackupFile?

    /// Ogg is not always filed under „audio“ by iOS, so its extensions are named as well.
    private static let importTypes: [UTType] = [.audio] + OggPacketReader.extensions.sorted().compactMap { UTType(filenameExtension: $0) }
    /// Everything that holds playlists goes through one button, so no file is greyed out for the wrong one.
    private static let backupTypes: [UTType] = [.zip, .json, .m3uPlaylist]
        + M3UPlaylist.extensions.sorted().compactMap { UTType(filenameExtension: $0) }

    private func choose(_ pick: Pick) {
        self.pick = pick
        showPicker = true
    }

    var body: some View {
        Form {
            Section {
                Button { choose(.spotiflac) } label: {
                    folderRow(name: library.spotiflacRoot?.lastPathComponent ?? "Nicht gewählt", detail: "SpotiFLAC",
                              icon: "folder.fill", lost: library.folderAccessLost)
                }
                .accessibilityIdentifier("settings.spotiflacFolder")
                ForEach(library.userData.extraFolders) { folder in
                    folderRow(name: folder.name, detail: nil, icon: "folder", lost: !library.isReachable(folder))
                        .swipeActions {
                            Button("Entfernen", role: .destructive) { library.removeFolder(folder.id) }
                        }
                }
                Button { choose(.extra) } label: { Label("Ordner hinzufügen", systemImage: "plus") }
                    .accessibilityIdentifier("settings.addFolder")
                // Own importer on its own row: two importers on one view would cancel each other out.
                Button { pickFiles = true } label: { Label("Einzelne Dateien importieren", systemImage: "doc.badge.plus") }
                    .fileImporter(isPresented: $pickFiles, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
                        if case .success(let urls) = result, !urls.isEmpty { Task { await library.importFiles(urls) } }
                    }
            } header: {
                Text("Musikordner")
            } footer: {
                Text("Songs aus allen Ordnern erscheinen in der Bibliothek. Playlists entstehen aus den Unterordnern des SpotiFLAC-Ordners und aus .m3u8-Dateien in allen Ordnern. Ordner zum Entfernen nach links wischen. Einzelne Dateien werden in die App kopiert.")
            }

            Section("SpotiFLAC") {
                // A picker of its own: one that switches between folders and files can hang on „Open“.
                Button { pickBackup = true } label: { Label("Backup oder Playlists importieren", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("settings.importBackup")
                    .fileImporter(isPresented: $pickBackup, allowedContentTypes: Self.backupTypes, allowsMultipleSelection: true) { result in
                        switch result {
                        case .success(let urls): if !urls.isEmpty { Task { await library.importBackupFiles(urls) } }
                        case .failure: library.message = "Die Auswahl konnte nicht geöffnet werden."
                        }
                    }
                Button { Task { await library.rescan() } } label: {
                    HStack {
                        Label("Neu einlesen", systemImage: "arrow.clockwise")
                        Spacer()
                        if let progress = library.progress {
                            Text(progress).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                                .accessibilityIdentifier("settings.progress")
                        }
                        if library.isScanning || library.isConverting { ProgressView() }
                    }
                }
            }

            let hidden = library.userData.hiddenFolders.sorted()
            let hiddenByKey = library.userData.hiddenPlaylists.sorted { $0.value < $1.value }
            if !hidden.isEmpty || !hiddenByKey.isEmpty {
                Section("Ausgeblendete Playlists") {
                    ForEach(hidden, id: \.self) { name in hiddenRow(name) { library.showFolder(name) } }
                    ForEach(hiddenByKey, id: \.key) { key, name in hiddenRow(name) { library.showPlaylist(key) } }
                }
            }

            Section {
                Toggle(isOn: Binding(get: { player.crossfade }, set: { player.setCrossfade($0) })) {
                    Label("Überblenden", systemImage: "circle.circle")
                }
                .accessibilityIdentifier("settings.crossfade")
                if player.crossfade {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Dauer: \(Int(player.crossfadeSeconds)) Sekunden").font(.subheadline)
                        HStack {
                            Text("1 s").font(.caption).foregroundStyle(.secondary)
                            Slider(value: Binding(get: { player.crossfadeSeconds }, set: { player.setCrossfadeSeconds($0) }),
                                   in: PlayerController.crossfadeRange, step: 1)
                                .accessibilityLabel("Dauer der Überblendung")
                                .accessibilityValue("\(Int(player.crossfadeSeconds)) Sekunden")
                                .accessibilityIdentifier("settings.crossfadeSeconds")
                            Text("12 s").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Toggle(isOn: Binding(get: { player.autoplay }, set: { player.setAutoplay($0) })) {
                    Label("Endlos weiterspielen", systemImage: "infinity")
                }
            } header: {
                Text("Wiedergabe")
            } footer: {
                Text("Überblenden: Das Ende eines Songs geht fließend in den nächsten über. Endlos: Ist die Warteschlange leer, geht es mit Songs aus deiner Bibliothek weiter.")
            }

            Section {
                Button { backupFile = BackupFile(data: library.backupData()) } label: {
                    Label("Sicherung speichern", systemImage: "externaldrive.badge.plus")
                }
                .fileExporter(isPresented: Binding(get: { backupFile != nil }, set: { if !$0 { backupFile = nil } }),
                              document: backupFile, contentType: .json, defaultFilename: "Adam Music Sicherung") { result in
                    if case .failure = result { library.message = "Die Sicherung konnte nicht gespeichert werden." }
                }
                Button { pickBackup = true } label: { Label("Sicherung einlesen", systemImage: "externaldrive.badge.checkmark") }
            } header: {
                Text("Favoriten und Playlists sichern")
            } footer: {
                Text("Enthält alle Playlists, auch die aus SpotiFLAC. Speichere die Datei außerhalb der App, z. B. in iCloud Drive. Beim Einlesen kommt nur dazu, was fehlt. Songs und eigene Playlist-Bilder sind nicht enthalten. Zusätzlich sichert die App bei Änderungen höchstens einmal am Tag von selbst: Dateien-App → Adam Music → Sicherungen. Wird die App gelöscht, gehen diese verloren.")
            }
        }
        .navigationTitle("Einstellungen")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            let mode = pick
            switch result {
            case .success(let url):
                Task {
                    switch mode {
                    case .spotiflac: await library.setFolder(url)
                    case .extra: await library.addFolder(url)
                    }
                }
            case .failure:
                library.message = "Die Auswahl konnte nicht geöffnet werden."
            }
        }
    }

    private func hiddenRow(_ name: String, show: @escaping () -> Void) -> some View {
        HStack {
            Text(name).lineLimit(1)
            Spacer()
            Button("Einblenden", action: show).buttonStyle(.borderless)
        }
    }

    private func folderRow(name: String, detail: String?, icon: String, lost: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: lost ? "exclamationmark.triangle.fill" : icon)
                .foregroundStyle(lost ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(.primary)
                if lost {
                    Text("Kein Zugriff – neu auswählen").font(.caption).foregroundStyle(.secondary)
                } else if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
