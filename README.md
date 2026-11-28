# fStop
fStop is a native macOS photo library and RAW editor inspired by Apple Aperture. Featuring Finder-based organization, non-destructive editing, and a streamlined photographic workflow.


## Install fStop 0.17 beta

Download **fStop-0.17.dmg** from the [0.17 prerelease](https://github.com/BillsWorkbench/PixelRoll/releases/tag/v0.17). Open the disk image and drag **fStop** to **Applications**. The app targets Apple silicon Macs running macOS 15 or later.

The beta is ad hoc signed and distributed without Apple notarization. If macOS blocks the first launch, use **Privacy & Security** in System Settings to review and approve this specific app after attempting to open it.

The [backlog](BACKLOG.md) records planned features and known issues.

## Build and run locally

Open `fStop.xcodeproj` in Xcode, select the **fStop** scheme, and choose **Run**. The app targets Apple silicon Macs running macOS 15 or later. RAW support depends on the camera formats macOS can decode.

Choose your top photo folder when fStop opens. For the earlier public beta, see the [0.16 release](https://github.com/BillsWorkbench/PixelRoll/releases/tag/v0.16).

## Your photos and edits

fStop saves ratings, keywords, captions and adjustments in **.fstop sidecar files beside the photos**. Existing `.pixelroll` sidecars remain on disk and fStop does not load or migrate them. Keep .fstop sidecars with their photos when moving or backing up a library. Try development builds with copies of photos first.

Open **Import** and choose a folder in the left panel to review photos from that folder and its subfolders. Import saves selected copies under `YYYY/YYYY-MM-DD` or `YYYY/YYYY-MM-DD Event`. The importer uses the capture day recorded in the photo and shows an editable fallback date when that information is missing. You can select an existing dated folder or use one date for the whole batch. All photos start selected. Uncheck individual previews to leave them out, or use **Check for Duplicates** to uncheck exact matches already in other library folders. After a successful import, Library opens the first folder that received a photo. Original files are kept in place.

Use **Grid** or **Bento** in Library to change the photo layout. fStop remembers your layout. Bento packs photos by aspect ratio and shows each full frame, with a filename and editable star rating under each thumbnail.

Use the **Light** or **Dark** button in the toolbar to switch appearance. fStop remembers your choice.

## Report a problem

Open a [GitHub issue](https://github.com/BillsWorkbench/PixelRoll/issues) with the fStop version, macOS version, Mac model, photo format/camera model, and steps to reproduce the problem. Include the exact error message or a screenshot when useful. Avoid posting private photos or personal metadata.
