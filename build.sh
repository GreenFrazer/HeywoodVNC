#!/bin/zsh
# Builds HeywoodVNC.app (and optionally a DMG) using only the Xcode Command Line Tools.
#
#   ./build.sh          -> build/HeywoodVNC.app
#   ./build.sh dmg      -> also build/HeywoodVNC-<version>.dmg
set -euo pipefail
cd "${0:A:h}"

APP=build/HeywoodVNC.app
TIGER=TigerVNC.app            # the unmodified TigerVNC 1.16.2 app from the original DMG
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)

[[ -x $TIGER/Contents/MacOS/vncviewer ]] || { echo "Missing $TIGER (copy it from the TigerVNC DMG)"; exit 1; }

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"

echo "• Compiling (universal: arm64 + x86_64)"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target $arch-apple-macos13.0 \
    -o build/HeywoodVNC-$arch Sources/*.swift
done
lipo -create build/HeywoodVNC-arm64 build/HeywoodVNC-x86_64 -output "$APP/Contents/MacOS/HeywoodVNC"
rm build/HeywoodVNC-*

echo "• Icon"
swift Tools/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset

echo "• Bundling the TigerVNC viewer (rebranded as HeywoodVNC) and its licence"
cp Resources/Info.plist "$APP/Contents/Info.plist"
VIEWER="$APP/Contents/Helpers/HeywoodVNC Viewer.app"
ditto "$TIGER" "$VIEWER"
# Rebrand: name, bundle id and icon shown in the Dock, app switcher and app menu.
# The viewer program itself is not modified.
PB=/usr/libexec/PlistBuddy
VPL="$VIEWER/Contents/Info.plist"
$PB -c "Set :CFBundleName HeywoodVNC" \
    -c "Set :CFBundleDisplayName HeywoodVNC" \
    -c "Set :CFBundleIdentifier uk.heywood.HeywoodVNC.viewer" \
    -c "Set :CFBundleIconFile AppIcon" \
    -c "Set :CFBundleLongVersionString HeywoodVNC Viewer (TigerVNC 1.16.2)" \
    -c "Set :CFBundleGetInfoString HeywoodVNC Viewer, based on TigerVNC 1.16.2 (GPL)" \
    -c "Set :NSHumanReadableCopyright HeywoodVNC Viewer is TigerVNC 1.16.2, Copyright (C) 1999-2026 TigerVNC team and many others. GPL licensed." \
    "$VPL"
$PB -c "Add :NSLocalNetworkUsageDescription string HeywoodVNC connects to computers on your local network." "$VPL"
rm -f "$VIEWER/Contents/Resources/tigervnc.icns"
cp "$APP/Contents/Resources/AppIcon.icns" "$VIEWER/Contents/Resources/AppIcon.icns"
[[ -f Resources/LICENCE.TXT ]] && cp Resources/LICENCE.TXT Resources/README-TigerVNC.rst "$APP/Contents/Resources/" 2>/dev/null || true
# Clicking the viewer's own Dock icon (e.g. from "recent apps") starts it with no connection, which would show
# TigerVNC's bare dialog. Put a tiny wrapper in front: with a connection it runs the real viewer, otherwise it
# opens HeywoodVNC. HeywoodVNC itself always starts the viewer with a connection file or host.
mv "$VIEWER/Contents/MacOS/vncviewer" "$VIEWER/Contents/MacOS/vncviewer-real"
cat > "$VIEWER/Contents/MacOS/vncviewer" <<'WRAP'
#!/bin/sh
dir=$(/usr/bin/dirname "$0")
case "${1:-}" in
  ""|-psn_*) /usr/bin/open -b uk.heywood.HeywoodVNC; exit 0 ;;
esac
# HeywoodVNC quits once a session starts, so this wrapper (not HeywoodVNC) removes the temporary
# password file after the viewer exits. The viewer re-reads it if it reconnects, so it must stay until then.
prev=""
for a in "$@"; do
  [ "$prev" = "-PasswordFile" ] && pwfile=$a
  prev=$a
done
case "${pwfile:-}" in
  */heywoodvnc-*.passwd)
    /usr/bin/nohup /bin/sh -c 'while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 2; done; /bin/rm -f "$2"' sh "$$" "$pwfile" >/dev/null 2>&1 & ;;
esac
# Keep a log of each session (~/Library/Logs/HeywoodVNC/viewer.log) so connection problems can be diagnosed.
logdir="$HOME/Library/Logs/HeywoodVNC"; log="$logdir/viewer.log"
/bin/mkdir -p "$logdir" 2>/dev/null
[ -f "$log" ] && [ "$(/usr/bin/stat -f %z "$log" 2>/dev/null || echo 0)" -gt 1048576 ] && /bin/mv -f "$log" "$log.old"
{ echo; echo "=== $(/bin/date) pid $$ args: $*"; } >> "$log" 2>/dev/null
exec "$dir/vncviewer-real" -Log='*:stderr:100' "$@" >> "$log" 2>&1
WRAP
chmod +x "$VIEWER/Contents/MacOS/vncviewer"

echo "• Signing (ad hoc)"
# Editing Info.plist breaks TigerVNC's original signature, so re-sign the viewer first, then the app.
# Ad hoc signatures normally identify an app by a hash of its exact bytes, which changes every build; macOS
# then treats each release as a new app and forgets its Local Network permission. Fixing the designated
# requirement to the bundle identifier keeps the identity the same from one release to the next.
rm -rf "$VIEWER/Contents/_CodeSignature"
sign() { codesign --force --sign - --identifier "$1" --requirements "=designated => identifier \"$1\"" "${@:2}"; }
sign uk.heywood.HeywoodVNC.viewer "$VIEWER/Contents/MacOS/vncviewer-real"
sign uk.heywood.HeywoodVNC.viewer "$VIEWER"
sign uk.heywood.HeywoodVNC "$APP"
codesign --verify --deep --strict "$APP"

if [[ ${1:-} == dmg ]]; then
  echo "• DMG"
  STAGE=build/dmg && mkdir -p $STAGE
  ditto "$APP" $STAGE/HeywoodVNC.app
  ln -s /Applications $STAGE/Applications
  [[ -f Resources/LICENCE.TXT ]] && cp Resources/LICENCE.TXT $STAGE/
  hdiutil create -quiet -volname "HeywoodVNC $VERSION" -srcfolder $STAGE -ov -format UDZO "build/HeywoodVNC-$VERSION.dmg"
  rm -rf $STAGE
fi

echo "Done: $APP"
