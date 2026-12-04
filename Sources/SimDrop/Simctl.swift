import Foundation

struct Simulator: Identifiable, Hashable {
    let id: String      // UDID
    let name: String
    let runtime: String
}

enum SimctlError: LocalizedError {
    case failed(command: String, message: String)
    case noLocalStorage

    var errorDescription: String? {
        switch self {
        case .failed(let command, let message):
            return "\(command) fehlgeschlagen: \(message)"
        case .noLocalStorage:
            return "Speicherort der Dateien-App nicht gefunden. Öffne die Dateien-App im Simulator einmal und versuche es erneut."
        }
    }
}

// MARK: - Prozess-Helfer

enum Shell {
    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                // stderr parallel lesen, damit keine Pipe volläuft
                var errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()

                let output = String(decoding: outData, as: UTF8.self)
                if process.terminationStatus == 0 {
                    continuation.resume(returning: output)
                } else {
                    let message = String(decoding: errData, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let command = ([URL(fileURLWithPath: executable).lastPathComponent] + arguments.prefix(2)).joined(separator: " ")
                    continuation.resume(throwing: SimctlError.failed(
                        command: command,
                        message: message.isEmpty ? "Exit-Code \(process.terminationStatus)" : message
                    ))
                }
            }
        }
    }
}

// MARK: - simctl

enum Simctl {
    private static let xcrun = "/usr/bin/xcrun"

    private struct DeviceList: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
        }
        let devices: [String: [Device]]
    }

    /// Alle aktuell gebooteten Simulatoren.
    static func bootedSimulators() async throws -> [Simulator] {
        let json = try await Shell.run(xcrun, ["simctl", "list", "-j", "devices", "booted"])
        let list = try JSONDecoder().decode(DeviceList.self, from: Data(json.utf8))

        return list.devices
            .flatMap { runtimeKey, devices in
                devices
                    .filter { $0.state == "Booted" }
                    .map { Simulator(id: $0.udid, name: $0.name, runtime: prettyRuntime(runtimeKey)) }
            }
            .sorted { ($0.runtime, $0.name) < ($1.runtime, $1.name) }
    }

    /// "com.apple.CoreSimulator.SimRuntime.iOS-26-0" → "iOS 26.0"
    private static func prettyRuntime(_ key: String) -> String {
        guard let last = key.components(separatedBy: "SimRuntime.").last else { return key }
        let parts = last.split(separator: "-")
        guard let platform = parts.first else { return last }
        let version = parts.dropFirst().joined(separator: ".")
        return version.isEmpty ? String(platform) : "\(platform) \(version)"
    }

    /// Ordner, der in der Dateien-App als „Auf meinem iPhone/iPad“ erscheint.
    static func filesStorageDirectory(for udid: String) async throws -> URL {
        let output = try await Shell.run(xcrun, ["simctl", "get_app_container", udid, "com.apple.DocumentsApp", "groups"])

        for line in output.split(separator: "\n") {
            guard line.hasPrefix("group.com.apple.FileProvider.LocalStorage") else { continue }
            let path: Substring
            if let tab = line.firstIndex(of: "\t") {
                path = line[line.index(after: tab)...]
            } else if let space = line.firstIndex(of: " ") {
                path = line[line.index(after: space)...]
            } else {
                continue
            }
            let base = URL(fileURLWithPath: path.trimmingCharacters(in: .whitespaces), isDirectory: true)
            let storage = base.appendingPathComponent("File Provider Storage", isDirectory: true)
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            return storage
        }
        throw SimctlError.noLocalStorage
    }

    /// Kopiert Datei oder Ordner per rsync (cp/Finder hinterlassen dort 0-Byte-Dateien).
    static func copyToFiles(_ source: URL, into directory: URL) async throws {
        try await Shell.run("/usr/bin/rsync", ["-r", source.path, directory.path + "/"])
    }

    /// Installiert ein Zertifikat im Schlüsselbund des Simulators.
    static func addCertificate(_ file: URL, to udid: String, asRoot: Bool) async throws {
        try await Shell.run(xcrun, ["simctl", "keychain", udid, asRoot ? "add-root-cert" : "add-cert", file.path])
    }

    /// Fotos, Videos oder Kontakte (.vcf) in die passende App.
    static func addMedia(_ file: URL, to udid: String) async throws {
        try await Shell.run(xcrun, ["simctl", "addmedia", udid, file.path])
    }
}
