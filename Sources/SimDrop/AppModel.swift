import Foundation
import Observation
import UniformTypeIdentifiers

enum TransferMode: String, CaseIterable, Identifiable {
    case auto, files, rootCert, cert, photos

    var id: Self { self }

    var label: String {
        switch self {
        case .auto: "Automatisch"
        case .files: "Dateien-App"
        case .rootCert: "Root-Zertifikat"
        case .cert: "Zertifikat"
        case .photos: "Fotos"
        }
    }

    var hint: String {
        switch self {
        case .auto:
            "Zertifikate (.cer, .crt, .pem, .der) werden als vertrauenswürdige Root-Zertifikate installiert, Bilder und Videos landen in Fotos, alles andere in der Dateien-App."
        case .files:
            "Landet in der Dateien-App unter „Auf meinem iPhone“. Ordner werden komplett kopiert, gleichnamige Dateien überschrieben."
        case .rootCert:
            "simctl keychain add-root-cert: Das Zertifikat wird installiert und als Root-CA vertraut."
        case .cert:
            "simctl keychain add-cert: Das Zertifikat wird installiert, aber nicht als Root-CA vertraut."
        case .photos:
            "simctl addmedia: Bilder und Videos gehen in Fotos, .vcf-Dateien in Kontakte."
        }
    }

    var symbol: String {
        switch self {
        case .auto: "wand.and.stars"
        case .files: "folder"
        case .rootCert, .cert: "checkmark.seal"
        case .photos: "photo"
        }
    }

    private static let certificateExtensions: Set<String> = ["cer", "crt", "pem", "der"]

    /// Löst „Automatisch“ für eine konkrete Datei auf.
    static func resolved(for url: URL, mode: TransferMode) -> TransferMode {
        guard mode == .auto else { return mode }

        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return .files
        }

        let ext = url.pathExtension.lowercased()
        if certificateExtensions.contains(ext) { return .rootCert }
        if let type = UTType(filenameExtension: ext),
           type.conforms(to: .image) || type.conforms(to: .movie) {
            return .photos
        }
        return .files
    }
}

struct LogEntry: Identifiable {
    enum Status: Equatable {
        case running
        case success
        case failure(String)
    }

    let id = UUID()
    let fileName: String
    let simulatorName: String
    let mode: TransferMode
    var status: Status = .running
}

@Observable
@MainActor
final class AppModel {
    var simulators: [Simulator] = []
    var selection: Set<String> = []
    var mode: TransferMode = .auto
    var log: [LogEntry] = []
    var isBusy = false
    var listError: String?
    var errorMessage: String?

    func refresh() async {
        do {
            let sims = try await Simctl.bootedSimulators()
            let newIDs = Set(sims.map(\.id)).subtracting(simulators.map(\.id))
            if sims != simulators { simulators = sims }
            selection.formIntersection(sims.map(\.id))
            // Bei genau einem neu gebooteten Simulator direkt vorauswählen
            if selection.isEmpty, sims.count == 1, !newIDs.isEmpty {
                selection = [sims[0].id]
            }
            listError = nil
        } catch {
            listError = error.localizedDescription
        }
    }

    func transfer(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        let targets = simulators.filter { selection.contains($0.id) }
        guard !targets.isEmpty else {
            errorMessage = "Bitte zuerst mindestens einen gebooteten Simulator auswählen."
            return
        }

        isBusy = true
        defer { isBusy = false }

        var storageCache: [String: URL] = [:]

        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            let resolved = TransferMode.resolved(for: url, mode: mode)

            for sim in targets {
                let entry = LogEntry(fileName: url.lastPathComponent, simulatorName: sim.name, mode: resolved)
                log.insert(entry, at: 0)

                do {
                    switch resolved {
                    case .files:
                        let directory: URL
                        if let cached = storageCache[sim.id] {
                            directory = cached
                        } else {
                            directory = try await Simctl.filesStorageDirectory(for: sim.id)
                            storageCache[sim.id] = directory
                        }
                        try await Simctl.copyToFiles(url, into: directory)
                    case .rootCert:
                        try await Simctl.addCertificate(url, to: sim.id, asRoot: true)
                    case .cert:
                        try await Simctl.addCertificate(url, to: sim.id, asRoot: false)
                    case .photos:
                        try await Simctl.addMedia(url, to: sim.id)
                    case .auto:
                        break // wird oben bereits aufgelöst
                    }
                    setStatus(entry.id, .success)
                } catch {
                    setStatus(entry.id, .failure(error.localizedDescription))
                }
            }
        }
    }

    func clearLog() {
        log.removeAll { $0.status != .running }
    }

    private func setStatus(_ id: UUID, _ status: LogEntry.Status) {
        guard let index = log.firstIndex(where: { $0.id == id }) else { return }
        log[index].status = status
    }
}
