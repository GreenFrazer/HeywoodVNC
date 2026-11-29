import AppKit
import CommonCrypto
import Foundation

/// Starts the bundled TigerVNC viewer (unchanged from the TigerVNC DMG) for a connection.
@MainActor
final class Launcher: ObservableObject {
    /// Connections that currently have a viewer window open, keyed by file URL.
    @Published private(set) var running: [URL: Int] = [:]
    @Published var lastError: String?

    /// Viewer processes that are still running. macOS lets the viewer reach the local network only while
    /// HeywoodVNC is running behind it, so HeywoodVNC hides (no window, no Dock icon) instead of quitting
    /// while any session is open, and quits by itself when the last one ends.
    private var activeViewers = 0
    var hasActiveSessions: Bool { activeViewers > 0 }

    static var viewerURL: URL? {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/HeywoodVNC Viewer.app/Contents/MacOS/vncviewer")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    func isRunning(_ c: Connection) -> Bool { (running[c.url] ?? 0) > 0 }

    /// Opens a saved connection.
    func connect(_ c: Connection) {
        var args: [String] = []
        var passwordFile: URL?
        if let pw = Keychain.password(account: c.keychainAccount), let file = writePasswordFile(pw) {
            args += ["-PasswordFile", file.path]
            passwordFile = file
        }
        args += c.config.commandLineArguments
        args.append(c.url.path)
        launch(args, key: c.url, cleanup: passwordFile)
    }

    /// Opens any .tigervnc file (e.g. double-clicked in Finder) or a bare host address.
    func connect(fileOrHost: String) {
        let extra = (try? ConfigFile(contentsOf: URL(fileURLWithPath: fileOrHost)))?.commandLineArguments ?? []
        launch(extra + [fileOrHost], key: nil, cleanup: nil)
    }

    private func launch(_ args: [String], key: URL?, cleanup: URL?) {
        guard let viewer = Self.viewerURL else {
            lastError = "The TigerVNC viewer is missing from HeywoodVNC.app. Please reinstall."
            return
        }
        let p = Process()
        p.executableURL = viewer
        p.arguments = args
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let key { self.running[key, default: 1] -= 1 }
                if let cleanup { self.removeTemp(cleanup) }
                self.activeViewers -= 1
                if self.activeViewers <= 0, NSApp.activationPolicy() == .accessory { NSApp.terminate(nil) }
            }
        }
        do {
            try p.run()
            if let key { running[key, default: 0] += 1 }
            activeViewers += 1
            bringViewerToFront(pid: p.processIdentifier, attempt: 0)
        } catch {
            if let cleanup { removeTemp(cleanup) }
            lastError = "Couldn't start the viewer: \(error.localizedDescription)"
        }
    }

    /// Brings the viewer's window to the front, then hides HeywoodVNC. The viewer is started as a plain
    /// child process, so macOS doesn't show it by itself once HeywoodVNC's window goes away. Activating it
    /// has to happen while HeywoodVNC is still the active app, so this waits for the viewer to register.
    private func bringViewerToFront(pid: pid_t, attempt: Int) {
        guard hasActiveSessions else { return }   // the viewer already exited
        if let app = NSRunningApplication(processIdentifier: pid), app.isFinishedLaunching {
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: app)
                app.activate()
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.hideWhileSessionsRun() }
        } else if attempt < 24 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.bringViewerToFront(pid: pid, attempt: attempt + 1)
            }
        } else {
            hideWhileSessionsRun()
        }
    }

    /// Closes the window and leaves the Dock, but keeps running until the last session ends.
    func hideWhileSessionsRun() {
        guard hasActiveSessions else { return }   // the viewer already exited (e.g. a failed connection)
        NSApp.setActivationPolicy(.accessory)
        for window in NSApp.windows where window.isVisible && !(window is NSPanel) { window.close() }
    }

    private func removeTemp(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// Writes a short-lived, owner-only password file in the format vncviewer's
    /// `-PasswordFile` expects (VNC's standard DES obfuscation). It is deleted as
    /// soon as the viewer exits (by the viewer wrapper, since HeywoodVNC quits after launching).
    private func writePasswordFile(_ password: String) -> URL? {
        guard let data = Self.obfuscate(password) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("heywoodvnc-\(UUID().uuidString).passwd")
        guard FileManager.default.createFile(atPath: url.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else { return nil }
        return url
    }

    static func obfuscate(_ password: String) -> Data? {
        // VNC's fixed key, with each byte bit-reversed as VNC's d3des expects.
        let key: [UInt8] = [23, 82, 107, 6, 35, 78, 88, 7].map { b in
            var r: UInt8 = 0
            for i in 0..<8 where b & (1 << i) != 0 { r |= 1 << (7 - i) }
            return r
        }
        var input = Array(password.utf8.prefix(8))   // VNC passwords are max 8 characters
        input += Array(repeating: 0, count: 8 - input.count)
        var output = [UInt8](repeating: 0, count: 16)
        var moved = 0
        let status = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmDES), CCOptions(kCCOptionECBMode),
                             key, 8, nil, input, 8, &output, output.count, &moved)
        guard status == kCCSuccess, moved == 8 else { return nil }
        return Data(output.prefix(8))
    }
}
