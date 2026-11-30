import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var launcher: Launcher
    @EnvironmentObject var updater: Updater

    var body: some View {
        VStack(spacing: 0) {
            if updater.available != nil || updater.state == .downloading || updater.state == .installing {
                UpdateBanner()
                Divider()
            }
            splitView
        }
        .alert("Something went wrong", isPresented: errorShown) {
            Button("OK") { store.lastError = nil; launcher.lastError = nil }
        } message: {
            Text(store.lastError ?? launcher.lastError ?? "")
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let c = store.connection(store.selection) {
                ConnectionEditor(original: c).id(c.id)
            } else if store.connections.isEmpty {
                EmptyState()
            } else {
                Text("Select a connection, or double-click one to connect.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var errorShown: Binding<Bool> {
        Binding(get: { store.lastError != nil || launcher.lastError != nil },
                set: { if !$0 { store.lastError = nil; launcher.lastError = nil } })
    }
}

// MARK: - Update banner

struct UpdateBanner: View {
    @EnvironmentObject var updater: Updater

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
                .font(.title3)
            switch updater.state {
            case .downloading, .installing:
                ProgressView().controlSize(.small)
                Text(updater.state == .installing ? "Installing update…" : "Downloading update…")
                Spacer()
            default:
                if let r = updater.available {
                    Text("HeywoodVNC \(r.version) is available").fontWeight(.medium)
                    Text("You have \(AppVersion.current)").foregroundStyle(.secondary)
                    Spacer()
                    Button("What's New") { NSWorkspace.shared.open(r.pageURL) }
                    Button("Skip") { updater.skip(r) }
                    Button("Later") { updater.dismissBanner() }
                    Button("Update Now") { updater.install(r) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var launcher: Launcher
    @StateObject private var ui = SidebarState()
    private var quickAddress: String { get { ui.quickAddress } nonmutating set { ui.quickAddress = newValue } }
    private var filter: String { ui.filter }
    private var pendingDelete: Connection? { get { store.pendingDelete } nonmutating set { store.pendingDelete = newValue } }

    private var shown: [Connection] {
        guard !filter.isEmpty else { return store.connections }
        return store.connections.filter {
            $0.name.localizedCaseInsensitiveContains(filter) || $0.host.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            quickConnect
            Divider()
            List(selection: $store.selection) {
                Section("Saved Connections") {
                    ForEach(shown) { c in
                        ConnectionRow(connection: c, running: launcher.isRunning(c)).tag(c.id)
                    }
                }
            }
            .contextMenu(forSelectionType: URL.self) { ids in
                if let id = ids.first, let c = store.connection(id) {
                    Button("Connect") { launcher.connect(c) }
                    Button("Duplicate") { store.selection = store.duplicate(c) }
                    Button("Show in Finder") { store.revealInFinder(c) }
                    Divider()
                    Button("Delete…", role: .destructive) { pendingDelete = c }
                }
            } primaryAction: { ids in
                // Double-click or Return connects.
                for id in ids { if let c = store.connection(id) { launcher.connect(c) } }
            }
            .searchable(text: $ui.filter, placement: .sidebar, prompt: "Filter")
            .onDeleteCommand {
                if let c = store.connection(store.selection) { pendingDelete = c }
            }
            Divider()
            HStack {
                Button { store.selection = store.create() } label: { Image(systemName: "plus") }
                    .help("New connection (⌘N)")
                Button { store.revealInFinder() } label: { Image(systemName: "folder") }
                    .help("Show the connections folder in Finder")
                Spacer()
                Text("\(store.connections.count) saved · v\(AppVersion.current)").font(.caption).foregroundStyle(.secondary)
                    .help("HeywoodVNC version \(AppVersion.current) (build \(AppVersion.build))")
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
        .confirmationDialog("Delete “\(pendingDelete?.name ?? "")”?", isPresented: deleteShown, presenting: pendingDelete) { c in
            Button("Move to Trash", role: .destructive) {
                store.delete(c)
                if store.selection == c.id { store.selection = nil }
            }
        } message: { _ in
            Text("The connection file goes to the Trash, so you can get it back. Any saved password is removed.")
        }
    }

    private var deleteShown: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var quickConnect: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Quick Connect").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("Address, e.g. 192.168.1.20:1", text: $ui.quickAddress)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(quickGo)
                Button("Go", action: quickGo).disabled(trimmed.isEmpty)
            }
            Button("Save as connection…") {
                store.selection = store.create(name: trimmed, host: trimmed)
                quickAddress = ""
            }
            .buttonStyle(.link)
            .font(.caption)
            .disabled(trimmed.isEmpty)
        }
        .padding(10)
    }

    private var trimmed: String { quickAddress.trimmingCharacters(in: .whitespaces) }

    private func quickGo() {
        guard !trimmed.isEmpty else { return }
        launcher.connect(fileOrHost: trimmed)
    }
}

struct ConnectionRow: View {
    let connection: Connection
    let running: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "display")
                .foregroundStyle(.secondary)
                .overlay(alignment: .bottomTrailing) {
                    if running {
                        Circle().fill(.green).frame(width: 7, height: 7).offset(x: 2, y: 2)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(connection.name).lineLimit(1)
                Text(connection.host.isEmpty ? "No address" : connection.host)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .help(running ? "Connected" : connection.host)
    }
}

struct EmptyState: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "display.2").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("No saved connections yet").font(.title2)
            Text("Save the computers you connect to under friendly names.\nThey're kept in \(store.folder.path).")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("New Connection") { store.selection = store.create() }
                .controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Editor

struct ConnectionEditor: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var launcher: Launcher

    let original: Connection
    @StateObject private var model: EditorState
    @FocusState private var nameFocused: Bool

    init(original: Connection) {
        self.original = original
        _model = StateObject(wrappedValue: EditorState(original))
    }

    private var draft: Connection { get { model.draft } nonmutating set { model.draft = newValue } }
    private var name: String { get { model.name } nonmutating set { model.name = newValue } }
    private var password: String { get { model.password } nonmutating set { model.password = newValue } }
    private var hasSavedPassword: Bool { get { model.hasSavedPassword } nonmutating set { model.hasSavedPassword = newValue } }

    var body: some View {
        Form {
            connectionSection
            displaySection
            inputSection
            compressionSection
            securitySection
            Section("Other") {
                Toggle("Shared session (don't disconnect other viewers)", isOn: bool("Shared", false))
                Toggle("Offer to reconnect if the connection drops", isOn: bool("ReconnectOnError", true))
                Toggle("Show a dialog on connection errors", isOn: bool("AlertOnFatalError", true))
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    commitName()
                    if let c = store.connection(store.selection) { launcher.connect(c) }
                } label: {
                    Label("Connect", systemImage: "play.fill")
                }
                .help("Connect (⌘↩)")
                .disabled(draft.host.isEmpty)
            }
        }
        .navigationTitle(draft.name)
        .onChange(of: draft.config) { _ in store.save(draft) }
        .onChange(of: nameFocused) { focused in if !focused { commitName() } }
        .onAppear { if original.name.hasPrefix("New Connection") { nameFocused = true } }
        .onDisappear { commitName() }
    }

    // MARK: Sections

    private var connectionSection: some View {
        Section {
            TextField("Name", text: $model.name, prompt: Text("e.g. Office iMac"))
                .focused($nameFocused)
                .onSubmit(commitName)
            TextField("Address", text: Binding(get: { draft.host }, set: { draft.host = $0 }),
                      prompt: Text("host, host:display or host::port"))
            HStack {
                SecureField("Password", text: $model.password,
                            prompt: Text(hasSavedPassword ? "Saved in Keychain" : "Ask each time"))
                    .onSubmit(savePassword)
                if !password.isEmpty {
                    Button("Save", action: savePassword)
                } else if hasSavedPassword {
                    Button("Forget") {
                        Keychain.delete(account: draft.keychainAccount)
                        hasSavedPassword = false
                    }
                }
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("Saved as “\(draft.url.lastPathComponent)” in your connections folder. Changes save automatically. The password (standard VNC authentication) is kept in your Keychain, not in the file.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var displaySection: some View {
        Section("Display") {
            Toggle("Resize the remote session to fit the window", isOn: bool("RemoteResize", true))
            Toggle("Start in full screen", isOn: bool("FullScreen", false))
            Picker("Full-screen monitors", selection: string("FullScreenMode", "Current")) {
                Text("Current monitor").tag("Current")
                Text("All monitors").tag("All")
                Text("Selected monitors").tag("Selected")
            }
            if draft.string("FullScreenMode", "Current").lowercased() == "selected" {
                TextField("Monitors", text: string("FullScreenSelectedMonitors", ""), prompt: Text("e.g. 1,2"))
            }
            TextField("Remote desktop size", text: string("DesktopSize", ""), prompt: Text("Unchanged (e.g. 1920x1080)"))
        }
    }

    private var inputSection: some View {
        Section {
            Toggle("View only (don't send mouse or keyboard)", isOn: bool("ViewOnly", false))
            Toggle("Emulate middle button (press left + right)", isOn: bool("EmulateMiddleButton", false))
            Picker("Local cursor", selection: string("CursorType", "Dot")) {
                Text("Dot").tag("Dot")
                Text("System arrow").tag("System")
            }
            Toggle("Show local cursor when the server hides it", isOn: bool("AlwaysCursor", false))
            Toggle("Pass system keys (⌘Tab etc.) in full screen", isOn: bool("FullscreenSystemKeys", true))
            LabeledContent("Viewer shortcut keys") {
                HStack {
                    ForEach(["Ctrl", "Shift", "Alt", "Super"], id: \.self) { m in
                        Toggle(m, isOn: modifier(m))
                    }
                }
                .toggleStyle(.checkbox)
            }
            Toggle("Accept clipboard from the server", isOn: bool("AcceptClipboard", true))
            Toggle("Send clipboard to the server", isOn: bool("SendClipboard", true))
        } header: {
            Text("Input & Clipboard")
        } footer: {
            Text("Virtual machines (Unraid, Proxmox, libvirt/QEMU) only share the clipboard when the VM has a qemu-vdagent channel with clipboard copy and paste turned on, and spice-vdagent is running inside the guest. Without both, copy and paste does nothing, whatever these settings are.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var compressionSection: some View {
        let autoDefault = draft.config["PreferredEncoding"] == nil && draft.config["FullColor"] == nil
        let auto = draft.bool("AutoSelect", autoDefault)
        let customDefault = draft.config["CompressLevel"] != nil
        let jpeg = !draft.bool("NoJPEG", false)
        return Section("Quality & Compression") {
            Toggle("Choose automatically", isOn: bool("AutoSelect", autoDefault))
            if !auto {
                Picker("Preferred encoding", selection: string("PreferredEncoding", "Tight")) {
                    ForEach(["Tight", "ZRLE", "Hextile", "JPEG", "Raw"], id: \.self) { Text($0).tag($0) }
                }
                Picker("Colour level", selection: colourLevel) {
                    Text("Full").tag(3)
                    Text("Medium (256 colours)").tag(2)
                    Text("Low (64 colours)").tag(1)
                    Text("Very low (8 colours)").tag(0)
                }
            }
            Toggle("Custom compression level", isOn: bool("CustomCompressLevel", customDefault))
            if draft.bool("CustomCompressLevel", customDefault) {
                Stepper("Compression: \(draft.int("CompressLevel", 2)) (0 fast … 9 small)",
                        value: int("CompressLevel", 2), in: 0...9)
            }
            Toggle("Allow JPEG compression", isOn: Binding(get: { jpeg }, set: { draft.setBool("NoJPEG", !$0) }))
            if jpeg {
                Stepper("JPEG quality: \(draft.int("QualityLevel", 8)) (0 low … 9 high)",
                        value: int("QualityLevel", 8), in: 0...9)
            }
        }
    }

    private var securitySection: some View {
        let enc = SecurityTypes.encryptions(in: draft)
        let auth = SecurityTypes.authentications(in: draft)
        return Section {
            LabeledContent("Encryption") {
                VStack(alignment: .leading) {
                    ForEach(Encryption.allCases) { e in
                        Toggle(e.rawValue, isOn: Binding(
                            get: { enc.contains(e) },
                            set: { on in
                                let next = on ? enc.union([e]) : enc.subtracting([e])
                                if !next.isEmpty { SecurityTypes.set(&draft, enc: next, auth: auth) }
                            }))
                    }
                }
            }
            LabeledContent("Authentication") {
                VStack(alignment: .leading) {
                    ForEach(Authentication.allCases) { a in
                        Toggle(a.rawValue, isOn: Binding(
                            get: { auth.contains(a) },
                            set: { on in
                                let next = on ? auth.union([a]) : auth.subtracting([a])
                                if !next.isEmpty { SecurityTypes.set(&draft, enc: enc, auth: next) }
                            }))
                    }
                }
            }
            .toggleStyle(.checkbox)
            if enc.contains(.tlsX509) {
                TextField("Certificate authority", text: string("X509CA", ""), prompt: Text("~/.config/tigervnc/x509_ca.pem"))
                TextField("Revocation list", text: string("X509CRL", ""), prompt: Text("~/.config/tigervnc/x509_crl.pem"))
            }
            TextField("SSH gateway", text: string("via", ""), prompt: Text("None (e.g. user@gateway)"))
        } header: {
            Text("Security")
        }
        .toggleStyle(.checkbox)
    }

    // MARK: Actions

    private func commitName() {
        let newID = store.rename(draft, to: name)
        if newID != draft.url {
            draft.url = newID
            store.selection = newID
        }
        name = draft.name
    }

    private func savePassword() {
        guard !password.isEmpty else { return }
        Keychain.setPassword(password, account: draft.keychainAccount)
        password = ""
        hasSavedPassword = true
    }

    // MARK: Bindings into the config file

    private func bool(_ key: String, _ def: Bool) -> Binding<Bool> {
        Binding(get: { draft.bool(key, def) }, set: { draft.setBool(key, $0) })
    }

    private func int(_ key: String, _ def: Int) -> Binding<Int> {
        Binding(get: { draft.int(key, def) }, set: { draft.setInt(key, $0) })
    }

    private func string(_ key: String, _ def: String) -> Binding<String> {
        Binding(get: { draft.string(key, def) }, set: { draft.setString(key, $0) })
    }

    private var colourLevel: Binding<Int> {
        Binding(
            get: { draft.bool("FullColor", true) ? 3 : draft.int("LowColorLevel", 2) },
            set: { v in
                draft.setBool("FullColor", v == 3)
                if v < 3 { draft.setInt("LowColorLevel", v) }
            })
    }

    private func modifier(_ m: String) -> Binding<Bool> {
        let current = draft.string("ShortcutModifiers", "Ctrl,Alt")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return Binding(
            get: { current.contains(m.lowercased()) },
            set: { on in
                let all = ["Ctrl", "Shift", "Alt", "Super"]
                let next = all.filter { $0 == m ? on : current.contains($0.lowercased()) }
                draft.config["ShortcutModifiers"] = next.joined(separator: ",")
            })
    }
}

// MARK: - View state (plain ObservableObjects: builds without Xcode's SwiftUI macro plugin)

final class SidebarState: ObservableObject {
    @Published var quickAddress = ""
    @Published var filter = ""
}

final class EditorState: ObservableObject {
    @Published var draft: Connection
    @Published var name: String
    @Published var password = ""
    @Published var hasSavedPassword: Bool

    init(_ c: Connection) {
        draft = c
        name = c.name
        hasSavedPassword = Keychain.hasPassword(account: c.keychainAccount)
    }
}
