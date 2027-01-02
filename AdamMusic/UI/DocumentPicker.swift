import UIKit
import UniformTypeIdentifiers

/// The system's file picker, presented directly. SwiftUI's `fileImporter` is not reliable with several of them on one
/// screen: the second one did not open, or hung on „Öffnen“. Every call here gets its own picker and its own answer.
@MainActor
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    /// Keeps the delegate alive while its picker is open.
    private static var current: DocumentPicker?
    private let picked: ([URL]) async -> Void

    private init(picked: @escaping ([URL]) async -> Void) { self.picked = picked }

    /// A folder stays where it is and the app gets lasting access to it.
    static func openFolder(picked: @escaping (URL) async -> Void) {
        open([.folder], copy: false, multiple: false) { await picked($0[0]) }
    }

    /// Files are only read once, so iOS hands over copies: no access rights needed, and files in iCloud are loaded first.
    static func openFiles(_ types: [UTType], picked: @escaping ([URL]) async -> Void) {
        open(types, copy: true, multiple: true) { urls in
            await picked(urls)
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
            for url in urls where url.resolvingSymlinksInPath().path.hasPrefix(temporary) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func open(_ types: [UTType], copy: Bool, multiple: Bool, picked: @escaping ([URL]) async -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = (scene?.keyWindow ?? scene?.windows.first)?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        // A quick second tap must not open a second picker.
        guard !(top is UIDocumentPickerViewController) else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: copy)
        picker.allowsMultipleSelection = multiple
        let delegate = DocumentPicker(picked: picked)
        picker.delegate = delegate
        current = delegate
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Self.current = nil
        guard !urls.isEmpty else { return }
        Task {
            // The answer often shows an alert, which iOS drops while the picker is still closing.
            for _ in 0..<60 where controller.presentingViewController != nil {
                try? await Task.sleep(for: .milliseconds(50))
            }
            await picked(urls)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { Self.current = nil }
}
