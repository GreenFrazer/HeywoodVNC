import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    let launcher = Launcher()
    let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.checkInBackgroundIfDue()
    }

    /// Double-clicking a .tigervnc file in Finder connects straight away.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == Store.fileExtension {
            if let saved = store.connections.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
                launcher.connect(saved)
            } else {
                launcher.connect(fileOrHost: url.path)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { store.reload() }

    // Closing the window quits the app, unless a session is open: then HeywoodVNC hides (no Dock icon) and
    // keeps running behind the viewer, and quits when the last session ends.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if launcher.hasActiveSessions {
            NSApp.setActivationPolicy(.accessory)
            return false
        }
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showMainWindow() }
        return true
    }

    /// Set by ContentView once the window has appeared; reopens the main window.
    var openMainWindow: (() -> Void)?

    func showMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" && $0.isVisible }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
    }

    // MARK: Dock menu (right-click the Dock icon)

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        store.reload()
        let menu = NSMenu()
        if store.connections.isEmpty {
            let empty = NSMenuItem(title: "No saved connections", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for c in store.connections {
            let item = NSMenuItem(title: c.name, action: #selector(connectFromDock(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = c.url
            item.state = launcher.isRunning(c) ? .on : .off
            item.isEnabled = !c.host.isEmpty
            if !c.host.isEmpty { item.toolTip = c.host }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let new = NSMenuItem(title: "New Connection…", action: #selector(newFromDock), keyEquivalent: "")
        new.target = self
        menu.addItem(new)
        let folder = NSMenuItem(title: "Show Connections Folder", action: #selector(showFolderFromDock), keyEquivalent: "")
        folder.target = self
        menu.addItem(folder)
        return menu
    }

    @objc private func connectFromDock(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL, let c = store.connection(url) else { return }
        launcher.connect(c)
    }

    @objc private func newFromDock() {
        store.selection = store.create()
        showMainWindow()
    }

    @objc private func showFolderFromDock() { store.revealInFinder() }
}

@main
struct HeywoodVNCApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("HeywoodVNC", id: "main") {
            ContentView()
                .environmentObject(delegate.store)
                .environmentObject(delegate.launcher)
                .environmentObject(delegate.updater)
                .frame(minWidth: 760, minHeight: 480)
                .background(WindowOpenerBridge(delegate: delegate))
        }
        .commands { AppCommands(store: delegate.store, launcher: delegate.launcher, updater: delegate.updater) }
    }
}

/// Hands SwiftUI's openWindow action to the app delegate, so the Dock icon and Dock menu can
/// bring the main window back after it has been closed.
private struct WindowOpenerBridge: View {
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear.onAppear { delegate.openMainWindow = { openWindow(id: "main") } }
    }
}

struct AppCommands: Commands {
    @ObservedObject var store: Store
    @ObservedObject var launcher: Launcher
    @ObservedObject var updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkNow() }
            Toggle("Check for Updates Automatically", isOn: Binding(
                get: { updater.automaticallyChecks },
                set: { updater.automaticallyChecks = $0 }))
        }
        CommandGroup(replacing: .newItem) {
            Button("New Connection") { store.selection = store.create() }
                .keyboardShortcut("n")
            Button("Import Connection File…") { importFiles() }
                .keyboardShortcut("o")
            Divider()
            Button("Show Connections Folder") { store.revealInFinder() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("Change Connections Folder…") { chooseFolder() }
        }
        CommandMenu("Connection") {
            Button("Connect") {
                if let c = store.connection(store.selection) { launcher.connect(c) }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(store.connection(store.selection) == nil)
            Button("Duplicate") {
                if let c = store.connection(store.selection) { store.selection = store.duplicate(c) }
            }
            .keyboardShortcut("d")
            .disabled(store.selection == nil)
            Button("Show in Finder") {
                if let c = store.connection(store.selection) { store.revealInFinder(c) }
            }
            .disabled(store.selection == nil)
            Divider()
            Button("Delete…") { store.pendingDelete = store.connection(store.selection) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selection == nil)
        }
    }

    private func importFiles() {
        let panel = NSOpenPanel()
        panel.title = "Import TigerVNC connection files"
        panel.allowedContentTypes = [UTType(filenameExtension: Store.fileExtension) ?? .data]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { store.selection = store.importFile(url) ?? store.selection }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose where HeywoodVNC keeps your connections"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = store.folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.changeFolder(to: url)
    }
}
