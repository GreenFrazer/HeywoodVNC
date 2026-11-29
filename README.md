# HeywoodVNC

A lightweight, friendlier front end for the TigerVNC 1.16.2 viewer.

The TigerVNC DMG (kept here as `TigerVNC.app`) is a single FLTK `vncviewer`. It saves connections as
`.tigervnc` files, but you have to save and load them through file dialogs that start wherever they last were.
HeywoodVNC wraps that same viewer, unchanged, and adds:

- **Saved connections with friendly names.** Each one is a `<Name>.tigervnc` file in
  `~/Documents/HeywoodVNC Connections/`, which the app creates and lists on launch.
  *File ▸ Change Connections Folder…* moves that folder elsewhere.
- **One-click / double-click connect.** You can also press ⌘↩ or Return in the list, or double-click a `.tigervnc` file in Finder.
- **Quick Connect.** Type an address and press Return; *Save as connection…* keeps it.
- **Auto-save.** Edits save straight away, and renaming a connection renames its file.
- **Optional saved password.** It's stored in the macOS Keychain, never in the connection file. At connect time it goes to the viewer through a
  temporary owner-only `-PasswordFile` that is deleted when the viewer exits.
- **The same options as TigerVNC's Options dialog.** That covers display, input and clipboard, compression, security
  (encryption and authentication), and the SSH gateway, shared session, reconnect and error dialogs.
- Delete moves files to the Trash. *File ▸ Import Connection File…* copies existing `.tigervnc` files in.

Files stay compatible with the original TigerVNC app. Keys HeywoodVNC doesn't recognise are kept as they are.
`ReconnectOnError`, `AlertOnFatalError` and `DesktopSize` can only be set on the viewer's command line, so they're stored as
`#HeywoodVNC Key=value` comment lines (vncviewer ignores these) and passed to the viewer as flags.

## Build

Needs only the Xcode Command Line Tools.

```bash
./build.sh        # build/HeywoodVNC.app
./build.sh dmg    # also build/HeywoodVNC-<version>.dmg
```

The SDK's `@State` macro needs Xcode's SwiftUI macro plugin, so the views keep their state in small `ObservableObject`s
and the app builds with plain `swiftc`.

## Versions and updates

The version is `CFBundleShortVersionString` in `Resources/Info.plist`. It shows in *HeywoodVNC ▸ About HeywoodVNC* and at the
bottom of the sidebar.

The app checks GitHub Releases for `GreenFrazer/HeywoodVNC` once a day at launch (turn this off in the HeywoodVNC menu) and
on *HeywoodVNC ▸ Check for Updates…*. When a newer version exists, a banner in the main window offers **Update Now**, which
downloads the release's DMG, swaps in the new HeywoodVNC.app and relaunches. *Skip* hides that version until the next one.
If the app's folder isn't writable, the DMG opens in the browser instead.

The check uses GitHub's public API with no sign-in, so **the repository must be public** for it to see releases.

To publish a version (needs the `gh` CLI, signed in, and a clean working tree):

```bash
./release.sh 1.1.0 "What changed"
```

That sets the version and build number, builds the DMG, commits, tags `v1.1.0`, pushes, and creates the release with the DMG
attached. Release tags must be version numbers (`v1.1.0`); drafts and pre-releases are ignored.

## Layout

| Path | Purpose |
|---|---|
| `Sources/ConfigFile.swift` | Reads and writes `.tigervnc` files |
| `Sources/Connection.swift` | Typed access to viewer options, security-type mapping |
| `Sources/Store.swift` | Connections folder: list, create, rename, delete, import |
| `Sources/Launcher.swift` | Starts the bundled viewer, password file |
| `Sources/Keychain.swift` | Saved passwords |
| `Sources/Updater.swift` | Version number, GitHub release check, download and self-install |
| `Sources/Views.swift`, `App.swift` | SwiftUI interface and menus |
| `TigerVNC.app` | Viewer from the TigerVNC DMG. The build copies it to `Contents/Helpers/HeywoodVNC Viewer.app` and renames it (bundle name, ID and icon); the program itself is unchanged |

## Branding

The bundled viewer shows up as **HeywoodVNC** in the Dock, the app switcher and its app menu.
Some wording is compiled into the TigerVNC program and still says TigerVNC: the window title ("<desktop> - TigerVNC"),
the title bar of its error pop-ups, and the About box, which also credits the TigerVNC team as the GPL requires.
Removing it means recompiling TigerVNC from source.

## Licence

The embedded TigerVNC viewer is GPL (see `Resources/LICENCE.TXT`, which ships inside the app and the DMG). If you distribute
HeywoodVNC, you must also offer the TigerVNC source (https://github.com/TigerVNC/tigervnc, tag v1.16.2).
