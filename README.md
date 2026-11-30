# fStop

fStop is a native macOS photo and video library and RAW photo editor. It works with folders you manage in Finder and stores edits alongside photos.

## Install fStop 0.20

**Requirements:** An Apple silicon Mac running macOS 15 or later. RAW support depends on the camera formats macOS can decode.

1. Download [fStop-0.20.dmg](https://github.com/BillsWorkbench/fStop/releases/download/v0.20/fStop-0.20.dmg).
2. Open the disk image and drag **fStop** into **Applications**. If updating, quit the old app first.
3. Launch **fStop** from **Applications**. Choose your top-level photo library folder to browse its photos and subfolders.

This build is ad hoc signed and distributed without Apple notarization. If macOS blocks the first launch, try opening the app once, then go to **System Settings → Privacy & Security** and choose **Open Anyway** for fStop.

See the [latest release](https://github.com/BillsWorkbench/fStop/releases/latest) for release notes, the checksum, and a downloadable copy of the backlog.

## Use fStop

- **Import.** Choose a source folder, review photo and video thumbnails, and uncheck any items you want to leave out. **Check for Duplicates** unchecks exact file matches already in other library folders. fStop copies the selected files to `YYYY/YYYY-MM-DD` or `YYYY/YYYY-MM-DD Event` and opens the first successful destination in Library. Files without a capture date use the fallback date shown during review.
- **Library.** Browse folders, search, rate, and add keywords or captions. Switch between **Grid** and **Bento**. Use the button next to the stars to rotate photos 90° clockwise. To watch a video, double-click its thumbnail and use the player controls. Video playback depends on the codecs supported by macOS.
- **Develop.** Scroll over the photo to zoom and hold the scroll wheel while dragging to pan. In **Red-eye Removal**, place a circle over the pupil, drag it to fit, and adjust darkening before applying. You can also darken the last correction.
- **Publish.** Export JPEG, TIFF, or HEIC copies. **Send to Apple Photos** defaults to full-size edited HEIC copies, with JPEG used when HEIC encoding is unavailable. You can also send originals.
- **Edit History.** In Develop, open the panel beside Before/After. Preview, edit, move, or delete saved steps. Consecutive edits in the same section appear in expandable groups.
- **Map and folders.** Choose Map in Library to browse pins or set a photo’s location. Right-click a folder to show it on the map or choose **Merge Into…**.
- **External editors.** Right-click a photo and choose **Open In** for the original or **Open With Edits In** to save and open a full-size TIFF beside it.
- **Enhanced RAW.** RAW 9 is on by default for supported photos on macOS 27 or later. In Develop → Detail, turn off Enhanced RAW to use the previous decoder.
- **Appearance.** Use the Light or Dark button in the toolbar. fStop remembers your choice.

## Your photos and edits

fStop saves ratings, keywords, captions, and adjustments in `.fstop` sidecar files beside your photos. Keep these files together when moving or backing up your library. Older `.pixelroll` sidecars stay on disk and are neither loaded nor migrated. Import and Publish work on copies.

## Build from source

Get the [source for fStop 0.20](https://github.com/BillsWorkbench/fStop/tree/v0.20) or clone that version:

```sh
git clone --branch v0.20 https://github.com/BillsWorkbench/fStop.git
cd fStop
open fStop.xcodeproj
```

In Xcode, select the **fStop** scheme and choose **Run**.

## Backlog and feedback

- [Browse the design references](docs/design/) for the original icon, appearance concept, and style board.
- [Read BACKLOG.md](https://github.com/BillsWorkbench/fStop/blob/v0.20/BACKLOG.md) for planned features and known issues.
- [Report an issue](https://github.com/BillsWorkbench/fStop/issues) with your fStop version, macOS version, file format, and steps to reproduce it.
