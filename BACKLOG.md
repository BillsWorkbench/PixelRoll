# fStop backlog

## Planned features in effort order

- [ ] **Low · Library health check.** Report unreadable files and orphaned .fstop sidecars for review without changing any files.
- [ ] **Low–medium · Import History.** Save a summary of each import with copied, skipped, and failed files, and let the user reopen its destination folders.
- [ ] **Medium · Edit saved red-eye corrections.** When Red-eye Removal opens, show all saved correction circles on the current photo. Select any circle to move it, resize it, adjust darkening, or remove it.
- [ ] **Medium · Autofocus point indicator.** Add a toggle to overlay the camera-recorded autofocus point in Library’s single-photo preview and Develop. Start with Nikon NEF MakerNotes and verify placement on a copy of the Nikon D700 sample SHA_7005.NEF, which records primary point E1. Keep the marker aligned through orientation, crop, zoom, and pan. Show the primary point when tracking points are absent.
- [ ] **Medium · Compare photos side by side.** Show two selected photos with linked zoom and pan to compare focus and detail.
- [ ] **Medium · Batch capture-date correction.** Preview camera clock or time-zone corrections across a shoot before applying them. Preserve original photo files.
- [ ] **Medium–high · Photo stacks.** Group RAW+JPEG pairs, bursts, and bracketed exposures under an expandable thumbnail with a selectable representative photo.
- [ ] **High · Adjustment brushes in Develop.** Use Aperture 3 as a workflow reference for painting local adjustments such as exposure, contrast, saturation, and sharpness directly onto a photo. Include brush size, softness, and strength, plus erase mode and a mask overlay. Support multiple editable masks per photo, save them in the .fstop sidecar, and include their effects in previews and exports. Integrate brush edits with Develop edit history when available.
- [ ] **High · Develop edit history.** Add an Edit History toggle immediately to the right of the Before/After button in Develop. When enabled, open a right-hand panel with a scrollable list of edits. Selecting an entry previews the image with that edit and every preceding edit applied. Save the ordered edit history with the photo in its .fstop sidecar. Always apply edits in the saved order for previews and final output. Reordering or removing a step updates the saved sequence and the rendered image. When opening a sidecar that predates edit history, use its existing adjustments as the starting state. Saved history, step previews, drag and keyboard reordering, and removal are implemented. Reordering reapplies adjustment values in the saved sequence. Consecutive edits from a Develop section appear in expandable groups. Use the group pencil to edit with that section’s controls. Reordering the rendering stages themselves remains open.
- [ ] **High · Panorama stitching.** Create a panorama from selected overlapping photos. Align images, compensate for exposure differences, blend seams, and preview the result before saving. Preserve the input photos. Support horizontal and vertical sets.
- [ ] **Highest · AI video cataloging and timestamped search.** Generate timestamped speech transcripts and visual descriptions of scenes. Make both searchable alongside video notes and ratings. Show matching timestamps with transcript or scene snippets. Selecting a result should open the player at the matching moment so the user can review the footage. This builds on video playback and seeking. Local speech transcription and timed transcript search are implemented with Apple SpeechTranscriber. Reviewable transcript keyword suggestions and local CLIP visual frame search are also implemented. Generated scene descriptions remain open.
- [ ] **After AI video · On-device photo tagging, captions, and search.** Prototype MobileCLIP2-S0 for thumbnail-based search and suggested tags, and SmolVLM2 500M for photo captions. Keep indexing local, let users review suggestions before saving them to .fstop sidecars, and measure search quality and peak memory on Apple silicon.

## Known issues

- **SMB stalls on another Mac need confirmation with build 37.** The reported indefinite folder read has not been reproduced on this Mac. Network reads now have a 15-second no-progress deadline, cancellation, and visible incomplete-scan recovery; verify this behavior on the affected Mac.

## Ideas

No additional ideas recorded.

## Completed

- [x] **Skip packages and ZIP archives.** Exclude recognized file packages, including Final Cut libraries, and ZIP files/folders during initial discovery and refresh. Apply explicit common package exclusions regardless of installed editors, and use macOS package flags for other packages. Do not unpack archives or modify their contents.

- [x] **Exclude Camtasia projects from cataloging.** Skip .tscproj, .cmproj, and .tccamproj project contents during local/network discovery and incremental refresh, regardless of whether Camtasia is installed. Continue cataloging standalone footage alongside projects; preserve all project contents and sidecars.

- [x] **Bounded server reads and incomplete-scan recovery.** Run network directory and sidecar reads in an isolated read-only worker; stop stalled reads after 15 seconds without progress. Show skipped folders with Retry Scan, stop after repeated server timeouts, and retain previously known media and notes when a folder cannot be read.

- [x] **Network directory discovery and scan diagnostics.** Discover server media from directory entries without file-content/package inspection. Keep standalone footage in scope, show the current folder and elapsed/waiting state, avoid blocking discovery on cache invalidation, and keep movies out of photo metadata decoding.

- [x] **Large server libraries and Grid browsing.** Remove Bento and its full-library image inspection; replace repeated network path resolution while grouping/restoring the workspace, find sidecars during enumeration, and show scan progress with cancellation.

- [x] **Siri search actions for Mac.** Add custom-shortcut actions for local visual descriptions and catalog words. Route to the current library/window, search across folders, and provide setup help in the video search toolbar menu. Spoken Siri invocation requires the user's one-time shortcut and Siri setup.

- [x] **Reviewable video keywords and local visual search.** Suggest transcript phrases with timed evidence; approve/edit/dismiss without automatic tagging. Index video frames in `.fstop`, search visible content locally, and open matching timestamps.

- [x] **Local video transcription and batch SRT captions.** Transcribe selected/current-view videos on device, save same-basename UTF-8 SRT captions beside each video for Camtasia/YouTube, and retain transcript text/timing/corrections/job details in .fstop. Search spoken words, seek by transcript timestamp, correct text, update managed captions, cancel batches, and keep prior completed transcripts by default.

- [x] **Saved searches and visual video review.** Save episode-folder searches with filters and sort order; reopen, rename, or delete them per library. Show a draggable sampled-frame timeline and expanded video/audio metadata. Verified against the 12-video test library.

- [x] **Switch libraries.** Open another photo or video library from a persistent sidebar menu, reopen recent libraries with their own workspace, and retain pending sidecar changes across switching and relaunch.

- [x] **Manual video cataloging and timeline notes.** Categorize A-roll, B-roll, and Published videos individually or in batches. Scrub footage, add/edit/delete timestamped notes and keywords, search clip and timeline notes, and jump to matching moments. Save catalog data in existing .fstop sidecars while preserving original videos. Transcription and automatic scene descriptions remain planned.

- [x] **RAW noise reduction.** Enhanced RAW (RAW 9) is the default for supported photos. It handles sharpening and positive Clarity where supported. Verified preview and full-resolution rendering on a noisy NEF copy. DNG testing remains additional coverage.

- [x] **Library Map.** Show photo and folder locations in Apple Maps, switch to Satellite, and place or drag a pin to save a sidecar GPS override. Exports include the location when requested.

- [x] **Merge Folders.** Choose Merge Into from a Library folder. Move all files with their sidecars, preserve subfolders, and keep both files when names collide.

- [x] **Open in an external editor.** Right-click a Library item, the Develop image, or a filmstrip thumbnail. Choose an application once and pick it by name in either menu. Open In opens the original. Open With Edits In saves a full-size TIFF beside the original and opens that copy in the selected app.
- [x] **Develop toolbar.** Centered the folder controls and kept the wordmark visible.
- [x] **Library rename selection.** Select and reveal the renamed folder after renaming from Library.
- [x] **Library folder navigation.** Use Up and Down to select visible folders when the sidebar has focus.
- [x] **Library empty results.** Keep the controls and sidebars at their normal size and location when a filter returns zero matches.
- [x] **Red-eye placement and darkening.** Drag a draft correction to move or resize it. Darken the draft or the latest saved correction for the current photo.
- [x] **Send to Apple Photos.** Send edited copies by default from Publish. Use HEIC when available and JPEG otherwise. Originals are also available.
- [x] **Video library and playback.** Review and import videos, play and seek through supported clips, and catalog them with notes, keywords and ratings.
- [x] **Red-eye removal.** Correct selected pupils in Develop and save the edits to the .fstop sidecar.
- [x] **Library rotation.** Rotate a photo 90° clockwise from Grid.

- [x] **fStop development branch and baseline.** Created `fstop-development` and verified the 0.16 beta build and checks.
- [x] **fStop branding and appearance.** Added the approved branding, `.fstop` sidecars, and the Light/Dark switch.
- [x] **Folder import and Bento.** Added date-based folder import with thumbnail selection, optional duplicate checking, automatic destination navigation, and a compact Bento layout with ratings. Bento was retired in 0.21 beta 2 in favor of Grid.
