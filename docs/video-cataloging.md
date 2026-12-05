# Video cataloging

This development iteration supports manually cataloging A-roll, B-roll, and published videos for a channel. Local speech transcription is available; visual scene analysis remains later work.

## Review and find footage

1. Open the top-level folder holding your video library. Search includes its subfolders. Choose Video in the format filter to focus on footage.
2. Double-click a video. The native player provides playback controls; the additional scrubber shows elapsed time and duration and seeks while you drag.
3. Open Video Details for the clip's category, keywords, general notes, and rating. A clip has one category: Unassigned, A-roll, B-roll, or Published. Use episode/project keywords to connect related files.
4. Pause or scrub to a moment and choose Add Note at the displayed time. Enter a note, comma-separated keywords, or both. Save Note adds it to the timeline list; Cancel leaves the catalog unchanged. Playback stays paused while annotating.
5. Select any timestamp to seek to that moment. Notes are shown chronologically and can be edited or deleted. Command-Z uses the existing catalog undo system.
6. Search the library for words in filenames, general notes, clip keywords, timeline notes, or timeline keywords. Open a result to see its timestamped notes. Search matches only narrows the note list; a video may also match clip-level information without a matching individual note.
7. Use category and keyword filters together. The keyword filter includes clip and timeline keywords. Selecting a video category excludes photos.
8. Select several videos and use Set Video Category in the Information panel. Mixed photo/video selections categorize only the videos. The existing bulk Add/Remove Keywords buttons affect whole-clip keywords.

## Storage and compatibility

Categories and timestamped notes are optional fields in the existing version-1 `.fstop` sidecar. Older sidecars default to Unassigned with no timeline notes. Times are stored in fractional seconds; the display uses mm:ss or h:mm:ss. The original video is never rewritten. Keep its sidecar with it when moving or backing up files.

Writes use the existing atomic, revision-checked save path, draft recovery, conflict reporting, and retry controls. Rating and keyword changes retain timeline notes; unrelated compatible top-level sidecar fields are preserved. Invalid timestamps or duplicate marker identifiers are rejected. Clip playback still depends on macOS codec support; catalog notes remain visible when playback fails.

Timeline keywords can be edited in the timeline note editor and found through search/filtering. The global keyword manager and bulk clip-keyword operations continue to manage whole-file keywords.

This iteration does not modify videos or Camtasia projects. Automatic visual tagging and YouTube publishing remain outside this iteration.

## Saved searches and visual review experiment

Episode folders remain the organizing structure. Saved Searches remembers the selected folder relative to its library, words, rating/category/format/keyword filters, recursion, and sort order. Running a saved search evaluates the current catalog. Renaming and deletion are available in Save or Manage Searches. If its episode folder is unavailable, fStop reports that rather than silently searching a wider folder.

The visual timeline samples ten small frames across the opened video. Click or drag across the strip to seek; playback resumes if it was playing when scrubbing began. The standard slider remains available. Frame extraction honors rotation, limits image dimensions to 160 × 90, cancels obsolete requests, and retains at most twelve strips in memory. It does not index every frame or detect scenes.

The information summary displays duration, oriented resolution, nominal frame rate, codec, and file size. Audio details distinguish a missing audio track and show codec, channels, and sample rate. Nominal frame rate does not assert that a clip has a constant frame rate. Unknown codecs retain their format code.

### Verification

`sh Checks/run.sh` includes saved-search persistence/scope tests and generated-video thumbnail/metadata tests. To read and sample an authorized test library, set `FSTOP_VIDEO_TEST_LIBRARY` to its folder and `FSTOP_VIDEO_EXPERIMENT_OUTPUT` to an output folder when running it. This writes contact sheets and a JSON metadata report to the output folder and verifies video fingerprints and existing sidecar bytes remain unchanged.

`sh Checks/video-preview-smoke.sh LIBRARY VIDEO OUTPUT_FOLDER` renders the actual video preview and saved-search panels, exercises muted playback and seeking, and writes UI snapshots. The snapshots may omit the hardware-rendered video surface; the player readiness and seek results are checked separately. It uses isolated preferences and does not edit catalog notes.

## Local transcription and batch captions

The new transcription panel processes selected clips or videos in the current view serially. It offers language selection, vocabulary hints, progress, cancellation, and explicit replacement of existing transcripts. Source media is read only. Audio is streamed to a temporary 16 kHz mono PCM file; initial offsets and gaps are retained so recognition timecodes stay on the source video timeline. Temporary audio is removed after success, failure, or cancellation. Apple's SpeechTranscriber is gated to supported hardware and macOS 26+; the rest of fStop keeps its macOS 15 minimum.

Transcripts and job state are optional version-1 `.fstop` fields. Each cue keeps its identifier, start/end times, original recognized text and current corrected text. The transcript records language, engine, vocabulary, generation date, source fingerprint and subtitle export bookkeeping. Invalid, duplicate, out-of-order, or overlapping cue data is rejected. Existing notes, keywords, ratings, adjustments, history, and compatible unrelated fields are retained. Background job updates do not enter the user's undo stack. Undo restores the fields changed by that user edit, so it retains newer background transcription and current subtitle ownership.

SRT output is UTF-8, numbered from 1, with `HH:MM:SS,mmm` timestamps and blank-line-separated cues. Captions save beside their source with the same basename and `.srt` extension. Phrase grouping uses audio time attributes and splits on length, duration, pauses, and sentence boundaries. The main library search includes transcript text; the Transcript tab filters passages and seeks on timestamp selection. Caption corrections trigger atomic SRT regeneration after their sidecar save. Undo of corrections regenerates the previous captions while preserving the latest known managed-file checksum.

Subtitle writes are atomic and revision-protected by a recorded SHA-256 digest. Unknown or externally edited subtitle files and symbolic links are kept. An exact existing match is accepted without rewriting it, allowing recovery if the SRT write finished before its acknowledgement reached the sidecar. Explicit Export/Retry recreates deleted captions. Repeated batches keep current completed transcripts and recheck/export their captions without running recognition again. Re-transcription is opt-in because it replaces transcript corrections.

Jobs persist queued/preparing/transcribing/completed/skipped/cancelled/failed state, progress, language, message and timestamp. The current batch is cancelled before library switching; unrelated catalog edits remain available. Application-interrupted active jobs are displayed as interrupted and can be retried. No-audio clips are skipped. No-speech results produce no empty SRT; a prior useful transcript is retained if a later recognition pass detects no speech.

On the current MN82 test library, the first real batch processed Intro, Electronics, and the published MP4 in about 44 seconds, creating 196, 165, and 363 cues respectively. The pre-existing catalog fields and video fingerprints were verified unchanged. A sandboxed signed probe using fStop's actual permissions also successfully transcribed a generated speech fixture. See the transcription verification folder for logs and UI snapshots.
