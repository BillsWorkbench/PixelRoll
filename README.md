# fStop

fStop is a native macOS photo and video library and RAW photo editor. It works with folders you manage in Finder and stores edits alongside photos.

## Install fStop 0.21 beta 6

**Requirements:** An Apple silicon Mac running macOS 15 or later. RAW support depends on the camera formats macOS can decode. New on-device transcription requires macOS 26 or later. Visual search downloads approximately 270 MB of models on first use on each Mac. This beta adds video cataloging, transcription, reviewable keywords, visual search and Siri/Shortcuts actions; [0.20 remains available](https://github.com/BillsWorkbench/fStop/releases/tag/v0.20).

1. Download [fStop-0.21-beta.6.dmg](https://github.com/BillsWorkbench/fStop/releases/download/v0.21-beta.6/fStop-0.21-beta.6.dmg).
2. Open the disk image and drag **fStop** into **Applications**. If updating, quit the old app first.
3. Launch **fStop** from **Applications**. Choose your top-level photo library folder to browse its photos and subfolders.

This build is ad hoc signed and distributed without Apple notarization. If macOS blocks the first launch, try opening the app once, then go to **System Settings → Privacy & Security** and choose **Open Anyway** for fStop.

See the [0.21 beta 6 release](https://github.com/BillsWorkbench/fStop/releases/tag/v0.21-beta.6) for release notes, the checksum, and a downloadable copy of the backlog.

Library scans skip file packages (including Camtasia projects, Final Cut libraries, and application bundles) and ZIP archives. They browse ordinary folders without unpacking archives.

## Use fStop

- **Import.** Choose a source folder, review photo and video thumbnails, and uncheck any items you want to leave out. **Check for Duplicates** unchecks exact file matches already in other library folders. fStop copies the selected files to `YYYY/YYYY-MM-DD` or `YYYY/YYYY-MM-DD Event` and opens the first successful destination in Library. Files without a capture date use the fallback date shown during review.
- **Library.** Browse folders, search, rate, and add keywords or captions. Use **Grid** for thumbnails or **Map** for located photos. Use the button next to the stars to rotate photos 90° clockwise. To watch a video, double-click its thumbnail and use the player controls. Video playback depends on the codecs supported by macOS.
- **Develop.** Scroll over the photo to zoom and hold the scroll wheel while dragging to pan. In **Red-eye Removal**, place a circle over the pupil, drag it to fit, and adjust darkening before applying. You can also darken the last correction.
- **Publish.** Export JPEG, TIFF, or HEIC copies. **Send to Apple Photos** defaults to full-size edited HEIC copies, with JPEG used when HEIC encoding is unavailable. You can also send originals.
- **Edit History.** In Develop, open the panel beside Before/After. Preview, edit, move, or delete saved steps. Consecutive edits in the same section appear in expandable groups.
- **Map and folders.** Choose Map in Library to browse pins or set a photo’s location. Right-click a folder to show it on the map or choose **Merge Into…**.
- **External editors.** Right-click a photo and choose **Open In** for the original or **Open With Edits In** to save and open a full-size TIFF beside it.
- **Enhanced RAW.** RAW 9 is on by default for supported photos on macOS 27 or later. In Develop → Detail, turn off Enhanced RAW to use the previous decoder.
- **Appearance.** Use the Light or Dark button in the toolbar. fStop remembers your choice.

## Rating shortcuts

While browsing photos or videos in Library, Develop, or Publish, press **1–5** to set that many stars, **0** for no stars, or **9** to reject. Shortcuts apply to the selected items, including during video playback. Pressing 9 again keeps an item rejected; setting 1–5 stars clears rejection. Numbers typed in search, notes, keywords, or other text fields remain ordinary text. Ratings save automatically, and Command-Z undoes the change. In Develop, open **Ratings, Keywords & Notes** above the adjustment sections to rate and keyword the current item. If several items are selected, the section provides batch rating and keyword controls.

## Switch libraries

Use **Switch Library** at the top of the sidebar to open another folder or return to a recent library. Each library remembers its selected folder, search, filters, selection, and panels. Unsaved catalog changes stay on this Mac and resume saving when that library is reopened. Library switching is briefly unavailable while a sidecar write, keyword operation, or folder-access request is in progress.

## Catalog your video library

Open a folder containing your footage in Library and select **Video** in the format filter. Double-click a video to review it.

- Open **Video Details** to choose **A-roll**, **B-roll**, or **Published**, and add clip keywords or general notes. Use a shared keyword such as an episode name to connect footage and its published video across folders.
- Drag the scrubber below the player to review any moment. Choose **Add Note at…** to save a timestamped note, keywords, or both. Select a note's timestamp to jump back to it; notes can be edited or deleted.
- Search finds clip notes, timeline notes, and both sets of keywords. Open a matching video and use **Search matches only** to narrow its timeline notes, then select a timestamp.
- **Saved Searches** above the library grid remembers the current episode folder, query, filters, and sort order. Use **Save or Manage Searches…** to name a search, rename it, or delete it. Searches belong to the current library and return current matches rather than freezing a list of files.
- The preview now includes a row of sampled frames. Click or drag along it to scrub through the clip. Previews are generated only for the opened clip and kept in a bounded memory cache.
- **Video Information** and **Video Details** show duration, resolution, nominal frame rate, video codec, file size, and audio track/codec/channel/sample-rate details when available.
- Category and keyword filters narrow the results. Select several videos and use **Set Video Category** in Information to categorize them together. Bulk clip keywords use the existing Add/Remove Keywords controls.

Catalog details save automatically in `.fstop` sidecars beside the videos. Original videos remain unchanged. This workflow does not require transcription. See [video cataloging](docs/video-cataloging.md) for details.

## Transcribe videos and export captions

Right-click a video and choose **Transcribe Video…**, or use the speech-bubble button in the top toolbar. The transcription panel can process selected videos or all videos in the current view. Select a language and optionally supply names or technical terms. Processing runs locally on supported Apple silicon Macs with macOS 26 or later; first use may download Apple-managed speech assets.

The **Transcript** tab under the video player displays searchable caption passages. Select a timestamp to seek to that passage, or use the pencil to correct its text. Corrections save in the existing `.fstop` sidecar and update captions automatically. Library searches include the transcript's spoken words.

Captions use plain UTF-8 **SubRip (.srt)**, supported by Camtasia and YouTube. Files use the video's basename in its folder: `Episode.mp4` → `Episode.srt`; `Footage.MOV` → `Footage.srt`. Transcript text, original recognition, corrections, timing, engine/language/vocabulary/source details, job status, and managed subtitle checksums live in the `.fstop` sidecar. Original videos are not rewritten.

Completed transcripts are kept unless **Re-transcribe completed videos** is selected. A repeat batch checks or recreates its SRT without redoing recognition. **Cancel Batch** stops processing and keeps completed results. A panel can be closed while processing continues; reopen it from the toolbar. Cancel before switching libraries. Jobs interrupted by app closure can be retried.

SRT files that fStop did not create, or that were changed externally, are left unchanged unless their bytes already match the requested export. The Transcript panel reports the conflict and provides **Retry SRT** after you move/rename the conflicting file. **Export SRT** also recreates a deleted managed caption file. Two videos with the same basename in one folder need distinct names to avoid sharing an SRT destination. Videos without audio are skipped; videos without detected speech do not produce empty SRT files. The first audio track is used.

Format references: [Camtasia macOS caption formats](https://support.techsmith.com/hc/en-us/articles/203727178-Camtasia-Editor-Supported-File-Formats-on-macOS) and [YouTube subtitle formats](https://support.google.com/youtube/answer/2734698).

## Your photos and edits

fStop saves ratings, keywords, captions, and adjustments in `.fstop` sidecar files beside your photos. Keep these files together when moving or backing up your library. Older `.pixelroll` sidecars stay on disk and are neither loaded nor migrated. Import and Publish work on copies.

## Build from source

Get the [source for fStop 0.21 beta 6](https://github.com/BillsWorkbench/fStop/tree/v0.21-beta.6) or clone that version:

```sh
git clone --branch v0.21-beta.6 https://github.com/BillsWorkbench/fStop.git
cd fStop
open fStop.xcodeproj
```

In Xcode, select the **fStop** scheme and choose **Run**.

The application explicitly links AVKit because SwiftUI's video player requires its native player-view class at runtime. After building, run `sh Checks/video-playback-smoke.sh /path/to/fStop.app` from the repository to verify the built dependency and player-view startup. This smoke check opens isolated empty player windows and does not access your library.

## Backlog and feedback

- [Browse the design references](docs/design/) for the original icon, appearance concept, and style board.
- [Read BACKLOG.md](https://github.com/BillsWorkbench/fStop/blob/v0.21-beta.6/BACKLOG.md) for planned features and known issues.
- [Report an issue](https://github.com/BillsWorkbench/fStop/issues) with your fStop version, macOS version, file format, and steps to reproduce it.

### Suggested keywords and visual search

Use the sparkle/magnifying-glass toolbar menu for **Suggested Keywords…** and **Visual Video Search…**. Review transcript phrases before approving them as keywords. Index selected/current-view video frames, describe a picture, and click a matching timestamp to open that moment. First use downloads approximately 270 MB of local models; video processing stays on your Mac. Indexes and keyword review decisions save in `.fstop`. See [the workflow and model details](docs/video-keywords-and-visual-search.md).

The same toolbar menu includes **Search with Siri…**. Create a Mac shortcut named **Search fStop** using **Search Video Pictures in fStop**, with **Description** set to **Ask Each Time**. Say the shortcut name to Siri, then describe the picture. A second action searches catalog notes, keywords and transcripts. See [Siri setup and scope](docs/video-keywords-and-visual-search.md#siri-and-shortcuts-on-mac).
