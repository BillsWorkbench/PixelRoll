#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -ne 3 ]; then
    echo 'Usage: sh Checks/video-preview-smoke.sh LIBRARY VIDEO OUTPUT_FOLDER' >&2
    exit 2
fi
fstop_ui_smoke_dir=$(mktemp -d "${TMPDIR:-/tmp}/fstop-video-preview.XXXXXX")
trap 'rm -rf "$fstop_ui_smoke_dir"' EXIT
python3 - "$fstop_ui_smoke_dir" <<'PY'
import shlex, subprocess, sys
from pathlib import Path
line = next(x for x in Path('Checks/run.sh').read_text().splitlines() if x.startswith('xcrun swiftc'))
sources = [x for x in shlex.split(line) if x.startswith('fStop/') and x.endswith('.swift')]
sources += ['fStop/VideoPreview.swift', 'fStop/VideoMetadataSummary.swift', 'fStop/PhotoNotesEditor.swift',
            'fStop/StarRatingControl.swift', 'fStop/ExternalEditorMenu.swift', 'fStop/SavedSearchPanel.swift', 'fStop/VideoTranscriptPanel.swift', 'fStop/TranscriptionPanel.swift',
            'Checks/VideoPreviewSmoke.swift']
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-cache-path', sys.argv[1] + '/modules',
                '-framework', 'AVKit', '-framework', 'Speech', *sources, '-o', sys.argv[1] + '/check'], check=True)
PY
"$fstop_ui_smoke_dir/check" "$1" "$2" "$3"
