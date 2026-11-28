# fStop

fStop is a native macOS photo library and RAW editor. It works with folders you manage in Finder and stores edits alongside photos.

## Install fStop 0.17

**Requirements:** An Apple silicon Mac running macOS 15 or later. RAW support depends on the camera formats macOS can decode.

1. Download [fStop-0.17.dmg](https://github.com/BillsWorkbench/fStop/releases/download/v0.17/fStop-0.17.dmg).
2. Open the disk image and drag **fStop** into **Applications**. If updating, quit the old app first.
3. Launch **fStop** from **Applications**. Choose your top-level photo library folder to browse its photos and subfolders.

This build is ad hoc signed and distributed without Apple notarization. If macOS blocks the first launch, try opening the app once, then go to **System Settings → Privacy & Security** and choose **Open Anyway** for fStop.

See the [latest release](https://github.com/BillsWorkbench/fStop/releases/latest) for release notes, the checksum, and a downloadable copy of the backlog.

## Use fStop

- **Import.** Choose a source folder, review the thumbnails, and uncheck any photos you want to leave out. **Check for Duplicates** unchecks exact file matches already in other library folders. fStop copies the selected photos to `YYYY/YYYY-MM-DD` or `YYYY/YYYY-MM-DD Event` and opens the first successful destination in Library. Photos without a capture date use the fallback date shown during review.
- **Library.** Browse folders, search, rate, and add keywords or captions. Switch between **Grid** and **Bento**. Bento shows the full frame and puts editable star ratings beneath each thumbnail.
- **Develop.** Adjust selected photos and preview edits.
- **Publish.** Export JPEG, TIFF, or HEIF copies with your edits applied.
- **Appearance.** Use the Light or Dark button in the toolbar. fStop remembers your choice.

## Your photos and edits

fStop saves ratings, keywords, captions, and adjustments in `.fstop` sidecar files beside your photos. Keep these files together when moving or backing up your library. Older `.pixelroll` sidecars stay on disk and are neither loaded nor migrated. Import and Publish work on copies.

## Build from source

Get the [source for fStop 0.17](https://github.com/BillsWorkbench/fStop/tree/v0.17) or clone that version:

```sh
git clone --branch v0.17 https://github.com/BillsWorkbench/fStop.git
cd fStop
open fStop.xcodeproj
```

In Xcode, select the **fStop** scheme and choose **Run**.

## Backlog and feedback

- [Browse the design references](docs/design/) for the original icon, appearance concept, and style board.
- [Read BACKLOG.md](https://github.com/BillsWorkbench/fStop/blob/v0.17/BACKLOG.md) for planned features and known issues.
- [Report an issue](https://github.com/BillsWorkbench/fStop/issues) with your fStop version, macOS version, file format, and steps to reproduce it.
