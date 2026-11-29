import AppKit
import Foundation

/// The app's version, read from Info.plist (CFBundleShortVersionString / CFBundleVersion).
enum AppVersion {
    static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Compares dotted version strings numerically ("1.10" > "1.9"; "1.0" == "1.0.0").
    /// A leading "v" (as in a "v1.2.0" tag) is ignored.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            let trimmed = s.hasPrefix("v") || s.hasPrefix("V") ? String(s.dropFirst()) : s
            // Ignore any pre-release / build suffix ("1.2.0-beta" -> 1.2.0).
            let core = trimmed.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? trimmed
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(candidate), b = parts(installed)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Checks GitHub Releases for a newer HeywoodVNC and installs it.
///
/// A release is picked up when its tag is a version number (e.g. `v1.1.0`) higher than the running app's
/// and it has a `.dmg` asset built by `./build.sh dmg` (or `./release.sh`). Installing downloads the DMG,
/// copies the new HeywoodVNC.app over this one, and relaunches.
@MainActor
final class Updater: ObservableObject {
    static let repository = "GreenFrazer/HeywoodVNC"
    private static let lastCheckKey = "UpdaterLastCheck"
    private static let skippedKey = "UpdaterSkippedVersion"
    private static let autoCheckKey = "UpdaterAutoCheck"

    struct Release: Equatable {
        let version: String
        let notes: String
        let pageURL: URL
        let dmgURL: URL?
    }

    enum State: Equatable {
        case idle
        case checking
        case available(Release)
        case downloading
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// A newer release the user hasn't skipped; drives the banner in the main window.
    @Published private(set) var available: Release?

    var automaticallyChecks: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey); objectWillChange.send() }
    }

    // MARK: Checking

    /// Called at launch: checks at most once a day, silently.
    func checkInBackgroundIfDue() {
        guard automaticallyChecks else { return }
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 24 * 60 * 60 else { return }
        Task { await check(userInitiated: false) }
    }

    /// "Check for Updates…": always checks and always reports the result.
    func checkNow() {
        Task { await check(userInitiated: true) }
    }

    private func check(userInitiated: Bool) async {
        if case .checking = state { return }
        if case .downloading = state { return }
        state = .checking
        do {
            let release = try await fetchLatest()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            state = .idle
            guard let release, AppVersion.isNewer(release.version, than: AppVersion.current) else {
                available = nil
                if userInitiated { showUpToDate() }
                return
            }
            let skipped = UserDefaults.standard.string(forKey: Self.skippedKey)
            if !userInitiated && skipped == release.version { return }
            available = release
            if userInitiated { promptToInstall(release) }
        } catch {
            state = .idle
            if userInitiated { showError("Couldn't check for updates.\n\n\(error.localizedDescription)") }
        }
    }

    private func fetchLatest() async throws -> Release? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HeywoodVNC/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 {
            throw UpdateError("No published release was found at github.com/\(Self.repository). The repository must be public and have at least one release.")
        }
        guard status == 200 else { throw UpdateError("GitHub returned HTTP \(status).") }

        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Payload: Decodable {
            let tag_name: String
            let body: String?
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
            let assets: [Asset]
        }
        let p = try JSONDecoder().decode(Payload.self, from: data)
        if p.draft == true || p.prerelease == true { return nil }
        let version = p.tag_name.hasPrefix("v") ? String(p.tag_name.dropFirst()) : p.tag_name
        let dmg = p.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browser_download_url
        return Release(version: version, notes: p.body ?? "", pageURL: p.html_url, dmgURL: dmg)
    }

    // MARK: Prompts

    func promptToInstall(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = "HeywoodVNC \(release.version) is available"
        var info = "You have version \(AppVersion.current)."
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { info += "\n\nWhat's new:\n" + String(notes.prefix(1200)) }
        alert.informativeText = info
        alert.addButton(withTitle: "Update and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch alert.runModal() {
        case .alertFirstButtonReturn: install(release)
        case .alertThirdButtonReturn: skip(release)
        default: break
        }
    }

    func skip(_ release: Release) {
        UserDefaults.standard.set(release.version, forKey: Self.skippedKey)
        if available == release { available = nil }
    }

    func dismissBanner() { available = nil }

    private func showUpToDate() {
        let alert = NSAlert()
        alert.messageText = "You're up to date"
        alert.informativeText = "HeywoodVNC \(AppVersion.current) is the newest version."
        alert.runModal()
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Update failed"
        alert.informativeText = message
        alert.runModal()
    }

    // MARK: Installing

    func install(_ release: Release) {
        guard let dmgURL = release.dmgURL else {
            // Nothing we can install automatically: send the user to the release page.
            NSWorkspace.shared.open(release.pageURL)
            return
        }
        let appURL = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path) else {
            showError("HeywoodVNC can't replace itself in \(appURL.deletingLastPathComponent().path). The new version will open in your browser so you can install it by hand.")
            NSWorkspace.shared.open(dmgURL)
            return
        }
        Task {
            do {
                state = .downloading
                let dmg = try await download(dmgURL)
                state = .installing
                let newApp = try await Task.detached { try Self.extractApp(fromDMG: dmg) }.value
                try relaunch(replacing: appURL, with: newApp)
            } catch {
                state = .failed(error.localizedDescription)
                showError(error.localizedDescription)
                state = .idle
            }
        }
    }

    private func download(_ url: URL) async throws -> URL {
        let (temp, response) = try await URLSession.shared.download(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw UpdateError("The download failed (HTTP \(status)).") }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeywoodVNC-update-\(UUID().uuidString).dmg")
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    /// Mounts the DMG, copies HeywoodVNC.app out to a temporary folder, and unmounts it.
    nonisolated private static func extractApp(fromDMG dmg: URL) throws -> URL {
        let mount = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeywoodVNC-mount-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noverify", "-mountpoint", mount.path])
        defer {
            _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            try? FileManager.default.removeItem(at: mount)
            try? FileManager.default.removeItem(at: dmg)
        }
        let source = mount.appendingPathComponent("HeywoodVNC.app")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw UpdateError("The downloaded disk image doesn't contain HeywoodVNC.app.")
        }
        let staged = FileManager.default.temporaryDirectory
            .appendingPathComponent("HeywoodVNC-new-\(UUID().uuidString)")
            .appendingPathComponent("HeywoodVNC.app")
        try FileManager.default.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try run("/usr/bin/ditto", [source.path, staged.path])
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
        return staged
    }

    /// Hands over to a small shell script that waits for this process to quit, swaps the app bundle, and reopens it.
    private func relaunch(replacing appURL: URL, with newApp: URL) throws {
        let script = """
        while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done
        backup="$2.old-$$"
        /bin/mv "$2" "$backup" || exit 1
        if /bin/mv "$3" "$2"; then
          /bin/rm -rf "$backup"
        else
          /bin/mv "$backup" "$2"
        fi
        /bin/rm -rf "$(/usr/bin/dirname "$3")"
        /usr/bin/open "$2"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), appURL.path, newApp.path]
        try p.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    nonisolated private static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard p.terminationStatus == 0 else {
            throw UpdateError("\((tool as NSString).lastPathComponent) failed: \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return text
    }
}

struct UpdateError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
