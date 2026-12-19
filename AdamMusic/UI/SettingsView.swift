import SwiftUI
import UniformTypeIdentifiers

/// Music folders (SpotiFLAC plus any number of others), the SpotiFLAC backup and playback settings.
struct SettingsView: View {
    private enum Pick { case spotiflac, extra, backup }

    @Environment(LibraryController.self) private var library
    @Environment(PlayerController.self) private var player
    @State private var pick: Pick?
    @State private var pickFiles = false

    /// Ogg is not always filed under „audio“ by iOS, so its extensions are named as well.
    private static let importTypes: [UTType] = [.audio] + OggPacketReader.extensions.sorted().compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        Form {
            Section {
                Button { pick = .spotiflac } label: {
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
                Button { pick = .extra } label: { Label("Ordner hinzufügen", systemImage: "plus") }
                    .accessibilityIdentifier("settings.addFolder")
                // Own importer on its own row: two importers on one view would cancel each other out.
                Button { pickFiles = true } label: { Label("Einzelne Dateien importieren", systemImage: "doc.badge.plus") }
                    .fileImporter(isPresented: $pickFiles, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
                        if case .success(let urls) = result, !urls.isEmpty { Task { await library.importFiles(urls) } }
                    }
            } header: {
                Text("Musikordner")
            } footer: {
                Text("Songs aus allen Ordnern erscheinen in der Bibliothek. Playlists entstehen aus den Unterordnern des SpotiFLAC-Ordners. Ordner zum Entfernen nach links wischen. Einzelne Dateien werden in die App kopiert.")
            }

            Section("SpotiFLAC") {
                Button { pick = .backup } label: { Label("Backup importieren", systemImage: "square.and.arrow.down") }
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
        }
        .navigationTitle("Einstellungen")
        .fileImporter(isPresented: Binding(get: { pick != nil }, set: { if !$0 { pick = nil } }),
                      allowedContentTypes: pick == .backup ? [.zip] : [.folder]) { result in
            let mode = pick
            guard case .success(let url) = result else { return }
            Task {
                switch mode {
                case .spotiflac: await library.setFolder(url)
                case .extra: await library.addFolder(url)
                case .backup: await library.importBackup(from: url)
                case nil: break
                }
            }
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
