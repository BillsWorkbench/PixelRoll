#!/bin/sh
# Package an already-built, signed arm64 Release app. Does not publish to GitHub.
set -eu
if [ "$#" -ne 3 ]; then
    echo 'Usage: sh Checks/package-release.sh APP_PATH VERSION OUTPUT_FOLDER' >&2
    exit 2
fi
fstop_app=$1
fstop_release_version=$2
fstop_release_output=$3
case "$fstop_release_version" in *[!A-Za-z0-9.-]*|'') echo 'Invalid release version' >&2; exit 2;; esac
mkdir -p "$fstop_release_output"
fstop_release_output=$(cd "$fstop_release_output" && pwd)
fstop_stage=$(mktemp -d "${TMPDIR:-/tmp}/fstop-package.XXXXXX")
trap 'rm -rf "$fstop_stage"' EXIT
codesign --verify --deep --strict "$fstop_app"
ditto --norsrc --noextattr "$fstop_app" "$fstop_stage/fStop.app"
ln -s /Applications "$fstop_stage/Applications"
codesign --verify --deep --strict "$fstop_stage/fStop.app"
hdiutil create -volname "fStop $fstop_release_version" -srcfolder "$fstop_stage" -format UDZO -ov "$fstop_release_output/fStop-$fstop_release_version.dmg"
hdiutil verify "$fstop_release_output/fStop-$fstop_release_version.dmg"
cd "$fstop_release_output"
shasum -a 256 "fStop-$fstop_release_version.dmg" > "fStop-$fstop_release_version.sha256"
