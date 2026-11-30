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
- [ ] **Highest · AI video cataloging and timestamped search.** Generate timestamped speech transcripts and visual descriptions of scenes. Make both searchable alongside video notes and ratings. Show matching timestamps with transcript or scene snippets. Selecting a result should open the player at the matching moment so the user can review the footage. This builds on video playback and seeking. Processing location and model choice are open decisions.

## Known issues

No open issues recorded.

## Ideas

No additional ideas recorded.

## Completed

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
- [x] **Library rotation.** Rotate a photo 90° clockwise from Grid or Bento.

- [x] **fStop development branch and baseline.** Created `fstop-development` and verified the 0.16 beta build and checks.
- [x] **fStop branding and appearance.** Added the approved branding, `.fstop` sidecars, and the Light/Dark switch.
- [x] **Folder import and Bento.** Added date-based folder import with thumbnail selection, optional duplicate checking, automatic destination navigation, and a compact Bento layout with ratings.
