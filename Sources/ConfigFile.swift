import Foundation

/// Reads and writes TigerVNC `.tigervnc` configuration files.
///
/// Format (as written by vncviewer itself):
///
///     TigerVNC Configuration file Version 1.0
///
///     ServerName=host:1
///     FullScreen=1
///     ...
///
/// Keys are case-insensitive. Keys we don't understand are preserved untouched,
/// so files created by the original TigerVNC viewer round-trip safely.
struct ConfigFile: Equatable {
    static let header = "TigerVNC Configuration file Version 1.0"

    /// vncviewer accepts these only on the command line, not in a file. We keep them in the
    /// file as `#HeywoodVNC Key=value` comments (ignored by vncviewer) and pass them as flags.
    static let commandLineOnly: Set<String> = ["reconnectonerror", "alertonfatalerror", "desktopsize"]
    private static let commentPrefix = "#HeywoodVNC "

    struct Entry: Equatable {
        var key: String
        var value: String
    }

    private(set) var entries: [Entry] = []

    init() {}

    init(contentsOf url: URL) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        var lines = text.components(separatedBy: .newlines)
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces),
              first == Self.header else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "\(url.lastPathComponent) is not a TigerVNC configuration file."
            ])
        }
        lines.removeFirst()
        for line in lines {
            var trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if trimmed.hasPrefix(Self.commentPrefix) { trimmed.removeFirst(Self.commentPrefix.count) }
            else if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            var value = String(trimmed[trimmed.index(after: eq)...])
            if key.caseInsensitiveCompare("ServerName") == .orderedSame {
                value = Self.unescape(value)
            }
            entries.append(Entry(key: key, value: value))
        }
    }

    func write(to url: URL) throws {
        var out = Self.header + "\n\n"
        // ServerName first, like vncviewer does.
        if let server = self["ServerName"] {
            out += "ServerName=\(Self.escape(server))\n"
        }
        for e in entries where e.key.caseInsensitiveCompare("ServerName") != .orderedSame {
            let prefix = Self.commandLineOnly.contains(e.key.lowercased()) ? Self.commentPrefix : ""
            out += "\(prefix)\(e.key)=\(e.value)\n"
        }
        try out.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Settings that must be given to vncviewer as `-Key=value` flags.
    var commandLineArguments: [String] {
        entries.filter { Self.commandLineOnly.contains($0.key.lowercased()) }.map { "-\($0.key)=\($0.value)" }
    }

    subscript(key: String) -> String? {
        get { entries.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value }
        set {
            if let i = entries.firstIndex(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame }) {
                if let newValue { entries[i].value = newValue } else { entries.remove(at: i) }
            } else if let newValue {
                entries.append(Entry(key: key, value: newValue))
            }
        }
    }

    // vncviewer escapes backslashes and line breaks in ServerName only.
    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    private static func unescape(_ s: String) -> String {
        var out = ""
        var it = s.makeIterator()
        while let c = it.next() {
            guard c == "\\", let n = it.next() else { out.append(c); continue }
            switch n {
            case "n": out.append("\n")
            case "r": out.append("\r")
            default: out.append(n)
            }
        }
        return out
    }
}
