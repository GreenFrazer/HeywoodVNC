import Foundation

/// A saved connection: one `.tigervnc` file in the connections folder.
/// The file name (minus extension) is the friendly name shown to the user.
struct Connection: Identifiable, Equatable {
    var url: URL
    var config: ConfigFile

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }

    var host: String {
        get { config["ServerName"] ?? "" }
        set { config["ServerName"] = newValue }
    }

    /// Account name for the Keychain entry holding this connection's password.
    var keychainAccount: String { url.lastPathComponent }

    // MARK: Typed access to vncviewer parameters (defaults match vncviewer 1.16)

    func bool(_ key: String, _ def: Bool) -> Bool {
        guard let v = config[key]?.lowercased() else { return def }
        return ["1", "true", "on", "yes"].contains(v)
    }
    mutating func setBool(_ key: String, _ v: Bool) { config[key] = v ? "1" : "0" }

    func int(_ key: String, _ def: Int) -> Int { config[key].flatMap { Int($0) } ?? def }
    mutating func setInt(_ key: String, _ v: Int) { config[key] = String(v) }

    func string(_ key: String, _ def: String) -> String { config[key] ?? def }
    mutating func setString(_ key: String, _ v: String) { config[key] = v.isEmpty ? nil : v }
}

// MARK: - Security types (mirrors the TigerVNC options dialog)

enum Encryption: String, CaseIterable, Identifiable {
    case none = "None", tlsAnon = "TLS (anonymous)", tlsX509 = "TLS (X509 certificates)", rsaAES = "RSA-AES"
    var id: String { rawValue }
}

enum Authentication: String, CaseIterable, Identifiable {
    case none = "None", vnc = "Standard VNC (password)", plain = "Username and password"
    var id: String { rawValue }
}

enum SecurityTypes {
    /// Every security type vncviewer knows, with the encryption/authentication it implies.
    static let all: [(name: String, enc: Encryption, auth: Authentication)] = [
        ("None", .none, .none), ("VncAuth", .none, .vnc), ("Plain", .none, .plain),
        ("TLSNone", .tlsAnon, .none), ("TLSVnc", .tlsAnon, .vnc), ("TLSPlain", .tlsAnon, .plain),
        ("X509None", .tlsX509, .none), ("X509Vnc", .tlsX509, .vnc), ("X509Plain", .tlsX509, .plain),
        ("RA2", .rsaAES, .plain), ("RA2ne", .none, .plain),
        ("RA2_256", .rsaAES, .plain), ("RA2ne_256", .none, .plain),
        ("DH", .none, .plain), ("MSLogonII", .none, .plain),
    ]

    static func enabled(in c: Connection) -> Set<String> {
        guard let raw = c.config["SecurityTypes"] else { return Set(all.map(\.name)) }
        let wanted = Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return Set(all.map(\.name).filter { wanted.contains($0.lowercased()) })
    }

    static func encryptions(in c: Connection) -> Set<Encryption> {
        let on = enabled(in: c)
        return Set(all.filter { on.contains($0.name) }.map(\.enc))
    }

    static func authentications(in c: Connection) -> Set<Authentication> {
        let on = enabled(in: c)
        return Set(all.filter { on.contains($0.name) }.map(\.auth))
    }

    static func set(_ c: inout Connection, enc: Set<Encryption>, auth: Set<Authentication>) {
        let names = all.filter { enc.contains($0.enc) && auth.contains($0.auth) }.map(\.name)
        c.config["SecurityTypes"] = names.joined(separator: ",")
    }
}
