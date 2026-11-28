# fStop backlog

## Planned features in effort order

- [ ] **Low · Open in an external editor.** Add an Open in External Editor action for the selected photo. Use the macOS application picker and remember the chosen editor. Keep the action separate from fStop’s export workflow so handing off a file is explicit.
- [ ] **Low · Library health check.** Report unreadable files and orphaned .fstop sidecars for review without changing any files.
- [ ] **Low–medium · Import History.** Save a summary of each import with copied, skipped, and failed files, and let the user reopen its destination folders.
- [ ] **Medium · Edit saved red-eye corrections.** When Red-eye Removal opens, show all saved correction circles on the current photo. Select any circle to move it, resize it, adjust darkening, or remove it.
- [ ] **Medium · Compare photos side by side.** Show two selected photos with linked zoom and pan to compare focus and detail.
- [ ] **Medium · Batch capture-date correction.** Preview camera clock or time-zone corrections across a shoot before applying them. Preserve original photo files.
- [ ] **Medium–high · Photo stacks.** Group RAW+JPEG pairs, bursts, and bracketed exposures under an expandable thumbnail with a selectable representative photo.
- [ ] **Medium–high · Map view.** Group geotagged photos by location and open a selected group in Library.
- [ ] **High · Develop edit history.** Add an Edit History toggle immediately to the right of the Before/After button in Develop. When enabled, open a right-hand panel with a scrollable list of edits. Selecting an entry previews the image with that edit and every preceding edit applied. Save the ordered edit history with the photo in its .fstop sidecar. Always apply edits in the saved order for previews and final output. Reordering or removing a step updates the saved sequence and the rendered image. When opening a sidecar that predates edit history, use its existing adjustments as the starting state.
- [ ] **High · Panorama stitching.** Create a panorama from selected overlapping photos. Align images, compensate for exposure differences, blend seams, and preview the result before saving. Preserve the input photos. Support horizontal and vertical sets.
- [ ] **Highest · AI video cataloging and timestamped search.** Generate timestamped speech transcripts and visual descriptions of scenes. Make both searchable alongside video notes and ratings. Show matching timestamps with transcript or scene snippets. Selecting a result should open the player at the matching moment so the user can review the footage. This builds on video playback and seeking. Processing location and model choice are open decisions.

## Known issues

- [ ] **Noise reduction RAW review.** Edge preservation is implemented and covered by synthetic image checks. Compare before and after at 100% on representative noisy NEF and DNG copies.

## Ideas

No additional ideas recorded.

## Completed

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
