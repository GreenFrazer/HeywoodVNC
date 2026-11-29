import AppKit
import Foundation

/// Owns the connections folder and everything in it.
@MainActor
final class Store: ObservableObject {
    static let fileExtension = "tigervnc"
    private static let folderKey = "ConnectionsFolder"

    @Published private(set) var connections: [Connection] = []
    @Published private(set) var folder: URL
    @Published var lastError: String?
    /// The connection selected in the sidebar (its file URL).
    @Published var selection: URL?
    /// A connection waiting for the user to confirm deletion.
    @Published var pendingDelete: Connection?

    init() {
        if let path = UserDefaults.standard.string(forKey: Self.folderKey) {
            folder = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            folder = Self.defaultFolder
        }
        reload()
    }

    static var defaultFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HeywoodVNC Connections", isDirectory: true)
    }

    func changeFolder(to url: URL) {
        folder = url
        UserDefaults.standard.set(url.path, forKey: Self.folderKey)
        reload()
    }

    func reload() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension.lowercased() == Self.fileExtension }
            connections = files.compactMap { try? Connection(url: $0, config: ConfigFile(contentsOf: $0)) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connection(_ id: URL?) -> Connection? {
        guard let id else { return nil }
        return connections.first { $0.id == id }
    }

    // MARK: Editing

    /// Saves settings in place (name unchanged).
    func save(_ c: Connection) {
        do {
            try c.config.write(to: c.url)
            if let i = connections.firstIndex(where: { $0.id == c.id }) { connections[i] = c }
        } catch {
            lastError = "Couldn't save “\(c.name)”: \(error.localizedDescription)"
        }
    }

    /// Creates a new connection and returns its id.
    @discardableResult
    func create(name: String = "New Connection", host: String = "", basedOn template: ConfigFile? = nil) -> URL? {
        var config = template ?? ConfigFile()
        config["ServerName"] = host
        let url = uniqueURL(for: name)
        do {
            try config.write(to: url)
            reload()
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func duplicate(_ c: Connection) -> URL? {
        create(name: c.name + " copy", host: c.host, basedOn: c.config)
    }

    /// Renames the file on disk. Returns the new id (or the old one if nothing changed).
    func rename(_ c: Connection, to newName: String) -> URL {
        let cleaned = Self.sanitize(newName)
        guard !cleaned.isEmpty, cleaned != c.name else { return c.url }
        let target = uniqueURL(for: cleaned, ignoring: c.url)
        do {
            if target.path.lowercased() == c.url.path.lowercased() {
                // Case-only rename: go via a temporary name so case-insensitive disks accept it.
                let temp = folder.appendingPathComponent(UUID().uuidString)
                try FileManager.default.moveItem(at: c.url, to: temp)
                try FileManager.default.moveItem(at: temp, to: target)
            } else {
                try FileManager.default.moveItem(at: c.url, to: target)
            }
            Keychain.move(from: c.keychainAccount, to: target.lastPathComponent)
            reload()
            return target
        } catch {
            lastError = "Couldn't rename: \(error.localizedDescription)"
            return c.url
        }
    }

    /// Moves the file to the Trash (recoverable) and forgets its saved password.
    func delete(_ c: Connection) {
        do {
            try FileManager.default.trashItem(at: c.url, resultingItemURL: nil)
            Keychain.delete(account: c.keychainAccount)
            reload()
        } catch {
            lastError = "Couldn't delete: \(error.localizedDescription)"
        }
    }

    /// Copies an existing .tigervnc file into the connections folder.
    @discardableResult
    func importFile(_ src: URL) -> URL? {
        do {
            let config = try ConfigFile(contentsOf: src)
            if src.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL { return src }
            let url = uniqueURL(for: src.deletingPathExtension().lastPathComponent)
            try config.write(to: url)
            reload()
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func revealInFinder(_ c: Connection? = nil) {
        if let c {
            NSWorkspace.shared.activateFileViewerSelecting([c.url])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    // MARK: Helpers

    static func sanitize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    private func uniqueURL(for name: String, ignoring: URL? = nil) -> URL {
        let base = Self.sanitize(name).isEmpty ? "Connection" : Self.sanitize(name)
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(Self.fileExtension)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path),
              candidate.standardizedFileURL != ignoring?.standardizedFileURL {
            // A case-only rename on a case-insensitive disk points at the same file.
            if let ignoring, candidate.path.lowercased() == ignoring.path.lowercased() { break }
            candidate = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(Self.fileExtension)
            n += 1
        }
        return candidate
    }
}
