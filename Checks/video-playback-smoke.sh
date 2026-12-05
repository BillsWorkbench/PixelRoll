#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -ne 1 ]; then
    echo 'Usage: sh Checks/video-playback-smoke.sh /path/to/fStop.app' >&2
    exit 2
fi
fstop_app_binary="$1/Contents/MacOS/fStop"
if [ -f "$1/Contents/MacOS/fStop.debug.dylib" ]; then
    fstop_app_binary="$1/Contents/MacOS/fStop.debug.dylib"
fi
if ! otool -L "$fstop_app_binary" | rg -q '/AVKit.framework/'; then
    echo 'FAIL: built fStop does not link AVKit; opening SwiftUI VideoPlayer can crash.' >&2
    exit 1
fi
fstop_smoke_dir=$(mktemp -d "${TMPDIR:-/tmp}/fstop-playback-smoke.XXXXXX")
trap 'rm -rf "$fstop_smoke_dir"' EXIT
xcrun swiftc -parse-as-library -module-cache-path "$fstop_smoke_dir/modules" \
    -framework AVKit Checks/VideoPlaybackSmoke.swift -o "$fstop_smoke_dir/check"
"$fstop_smoke_dir/check"
