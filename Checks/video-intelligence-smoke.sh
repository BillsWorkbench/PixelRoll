#!/bin/sh
# Writes suggestions/indexes to the supplied TEST library; never approves keywords.
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -ne 2 ]; then
    echo 'Usage: FSTOP_VISUAL_MODELS=/model/cache sh Checks/video-intelligence-smoke.sh TEST_LIBRARY OUTPUT_FOLDER' >&2
    exit 2
fi
fstop_intelligence_dir=$(mktemp -d "${TMPDIR:-/tmp}/fstop-intelligence.XXXXXX")
trap 'rm -rf "$fstop_intelligence_dir"' EXIT
python3 - "$fstop_intelligence_dir" <<'PY'
import shlex, subprocess, sys
from pathlib import Path
line = next(x for x in Path('Checks/run.sh').read_text().splitlines() if x.startswith('xcrun swiftc'))
sources = [x for x in shlex.split(line) if x.startswith('fStop/') and x.endswith('.swift')]
sources += ['fStop/KeywordReviewPanel.swift', 'fStop/VisualSearchPanel.swift', 'Checks/VideoIntelligenceProbe.swift']
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-cache-path', sys.argv[1] + '/modules', *sources, '-o', sys.argv[1] + '/check'], check=True)
PY
"$fstop_intelligence_dir/check" "$1" "$2"
