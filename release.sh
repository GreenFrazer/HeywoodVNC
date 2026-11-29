#!/bin/zsh
# Publishes a new HeywoodVNC version to GitHub Releases, where the app's updater finds it.
#
#   ./release.sh 1.1.0 "What changed in this version"
#
# Sets the version in Resources/Info.plist (and bumps the build number), builds the DMG,
# commits, tags v<version>, pushes, and creates the GitHub release with the DMG attached.
# Needs the GitHub CLI (gh), signed in.
set -euo pipefail
cd "${0:A:h}"

VERSION=${1:?Usage: ./release.sh <version, e.g. 1.1.0> [release notes]}
NOTES=${2:-"HeywoodVNC $VERSION"}
[[ $VERSION =~ '^[0-9]+(\.[0-9]+){1,2}$' ]] || { echo "Version must look like 1.2 or 1.2.3"; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash your changes first."; exit 1; }
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && { echo "Tag v$VERSION already exists."; exit 1; }

PB=/usr/libexec/PlistBuddy
BUILD=$(( $($PB -c 'Print CFBundleVersion' Resources/Info.plist) + 1 ))
$PB -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" Resources/Info.plist

./build.sh dmg

git add Resources/Info.plist
git commit -m "Release $VERSION"
git tag "v$VERSION"
git push origin HEAD "v$VERSION"
gh release create "v$VERSION" "build/HeywoodVNC-$VERSION.dmg" --title "HeywoodVNC $VERSION" --notes "$NOTES"
echo "Released v$VERSION"
