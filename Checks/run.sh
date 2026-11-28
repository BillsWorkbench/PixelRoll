#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
fstop_check_dir=$(mktemp -d "${TMPDIR:-/tmp}/fstop-check.XXXXXX")
trap 'rm -rf "$fstop_check_dir"' EXIT
xcrun swiftc -parse-as-library fStop/PhotoLibrary.swift fStop/BentoLayout.swift fStop/PhotoImporter.swift fStop/PhotoFolder.swift fStop/PhotoDiskCache.swift fStop/PhotoMetadataIndex.swift fStop/ThumbnailService.swift fStop/PreviewService.swift fStop/DevelopRenderer.swift fStop/DevelopEffects.swift fStop/PhotoExport.swift fStop/ExportController.swift fStop/AdjustedThumbnailService.swift fStop/PhotoSelection.swift fStop/LibrarySession.swift fStop/LibraryWorkspace.swift fStop/LibraryModel.swift fStop/PhotoNotes.swift fStop/PhotoAdjustments.swift fStop/PhotoCurves.swift fStop/PhotoCrop.swift fStop/KeywordChanges.swift fStop/PendingNotes.swift fStop/SaveFailure.swift fStop/FolderRenamer.swift fStop/LibraryWatcher.swift fStop/LibraryChanges.swift fStop/PhotoOrdering.swift fStop/SearchIndex.swift fStop/PhotoMetadata.swift Checks/PhotoLibraryChecks.swift Checks/Release09Checks.swift Checks/ReliabilityChecks.swift Checks/DevelopChecks.swift Checks/AdjustmentChecks.swift Checks/Release12Checks.swift Checks/Release13Checks.swift Checks/Release14Checks.swift Checks/Release15Checks.swift Checks/Release16Checks.swift Checks/ImportChecks.swift -o "$fstop_check_dir/check"
FSTOP_CACHE_DIRECTORY="$fstop_check_dir/cache" "$fstop_check_dir/check"
