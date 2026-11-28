# fStop backlog

## Release preparation

- [ ] **First fStop beta.** Set the version and scope, finish review of the local build, and prepare the installer, release notes, and checksum if a public prerelease is wanted.

## Planned features in effort order

- [ ] **Low · Open in an external editor.** Add an Open in External Editor action for the selected photo. Use the macOS application picker and remember the chosen editor. Keep the action separate from fStop’s export workflow so handing off a file is explicit.
- [ ] **Low · Send to Apple Photos.** Add a Publish action to send selected photos to Apple Photos. Let the user choose between originals and rendered copies with fStop edits applied. Preserve the originals in the fStop library.
- [ ] **Low · Library health check.** Report unreadable files and orphaned .fstop sidecars for review without changing any files.
- [ ] **Low–medium · Import History.** Save a summary of each import with copied, skipped, and failed files, and let the user reopen its destination folders.
- [ ] **Medium · Video library and playback.** Discover video files, including MP4 and AVI, and show them in the Library and Import review with thumbnails. Support in-app playback, seeking, and catalog fields for notes and ratings. Record video metadata where available and report unsupported codecs. Scope is cataloging and playback only.
- [ ] **Medium · Compare photos side by side.** Show two selected photos with linked zoom and pan to compare focus and detail.
- [ ] **Medium · Batch capture-date correction.** Preview camera clock or time-zone corrections across a shoot before applying them. Preserve original photo files.
- [ ] **Medium–high · Photo stacks.** Group RAW+JPEG pairs, bursts, and bracketed exposures under an expandable thumbnail with a selectable representative photo.
- [ ] **Medium–high · Map view.** Group geotagged photos by location and open a selected group in Library.
- [ ] **High · Panorama stitching.** Create a panorama from selected overlapping photos. Align images, compensate for exposure differences, blend seams, and preview the result before saving. Preserve the input photos. Support horizontal and vertical sets.
- [ ] **Highest · AI video cataloging and timestamped search.** Generate timestamped speech transcripts and visual descriptions of scenes. Make both searchable alongside video notes and ratings. Show matching timestamps with transcript or scene snippets. Selecting a result should open the player at the matching moment so the user can review the footage. This builds on video playback and seeking. Processing location and model choice are open decisions.

## Known issues

- [ ] **Noise reduction.** Luminance and color noise controls need improvement on representative noisy NEF and DNG photos. Compare before and after at 100% while checking fine detail and edges.

## Ideas

No additional ideas recorded.

## Completed

- [x] **fStop development branch and baseline.** Created `fstop-development` and verified the 0.16 beta build and checks.
- [x] **fStop branding and appearance.** Added the approved branding, `.fstop` sidecars, and the Light/Dark switch.
- [x] **Folder import and Bento.** Added date-based folder import with thumbnail selection, optional duplicate checking, automatic destination navigation, and a compact Bento layout with ratings.
