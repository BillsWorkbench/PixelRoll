# Video keywords and visual search

This development preview adds two local cataloging tools. Open the sparkle/magnifying-glass menu in the top toolbar, or right-click a video.

## Suggested Keywords

Transcribe a video, then choose **Suggested Keywords…**. Generate suggestions for selected videos or transcribed videos in the current view. fStop extracts repeated noun phrases with Apple's NaturalLanguage framework. These are transcript phrases, not generated scene labels.

Every suggestion includes a real transcript excerpt and a clickable timestamp. Edit the phrase if desired and choose **Approve** to add it to the clip's keywords. **Dismiss** keeps it out of the keyword list. Decisions survive regeneration and reopening. **Show reviewed** includes earlier approvals and dismissals. User edits support Undo. Changed transcripts or video files require refreshed suggestions before approval. Vocabulary hints are considered only when actually present in the transcript.

The suggestion list, evidence, and review decisions live in the video's existing `.fstop` sidecar. Generating suggestions never adds manual keywords. Captions are not changed by review decisions.

## Visual Video Search

Choose **Visual Video Search…**. On first use, **Download Search Models** retrieves approximately 270 MB of pinned, integrity-checked model files. Models remain in fStop's Application Support directory and are shared by its libraries. Videos and queries are processed locally. Internet access is needed for model setup, not indexing or subsequent searches.

Select the current view or selected videos, then choose **Index Videos**. Completed, unchanged videos are skipped unless **Reindex existing** is enabled. Indexing samples approximately every 20 seconds, with at most 180 frames distributed over each entire clip. The normalized frame vectors and actual sample timestamps are saved in `.fstop`, preserving other metadata. Brief action between samples may be missed. Cancellation keeps completed clips and any prior index of an unfinished clip.

Describe visible content in English, such as “hands working on electronics,” “a radio controlled truck,” or “a person speaking to the camera.” Results show the closest frames in the chosen scope. Click a result to open the video at that moment. Changed source files are excluded until reindexed. Nearby samples from a single shot are reduced to avoid crowding the list.

Search is approximate and always ranks the closest indexed pictures; it does not prove that a requested object exists. There is no confidence percentage. Technical component names and tiny objects may be difficult to distinguish. The source video is not edited. This feature supplies searchable visual embeddings, not generated scene captions or automatic manual keywords.

## Model and attribution

- Model: [OpenAI CLIP ViT-B/32](https://huggingface.co/openai/clip-vit-base-patch32), [MIT license](https://github.com/openai/CLIP/blob/main/LICENSE).
- [Core ML conversion](https://huggingface.co/veszelovszki/cmdr-clip-vit-b32-coreml), model-card license MIT, revision `d75098e638ead36ef9bf1a86ec866aae1f066ea0`.
- Image package SHA-256: `61ff585ef207495b435e57b4f73e353d11a1820358f8c6fc3155257fb2b7d396`.
- Text package SHA-256: `d48091c587b32033920870dfb9db3d30866162e46f3e69d07e79df1a99e5d7d3`.
- Original tokenizer vocabulary/merges pinned at `f330785f9a2435f10d525312e9c0408703b80cfa`, verified separately at download.
- The full OpenAI license ships in `fStop/VisualSearchModel-LICENSE.txt`.

Model weights are downloaded dependencies and are not committed to this repository. Search is capped at CLIP's 77-token input; short visual descriptions work best. The image pipeline resizes/center-crops to 224 pixels and applies CLIP RGB normalization. Search quality should be measured against each library, especially footage requiring fine technical distinctions.

## Siri and Shortcuts on Mac

fStop exposes two foreground App Intents: **Search Video Pictures in fStop** (natural visual descriptions) and **Search Notes and Transcripts in fStop** (catalog words). Both search the current library, including subfolders, and show results in its foreground fStop window. Picture searches use existing indexes and do not start indexing or change sidecars. Missing libraries, busy reviews, missing models and missing indexes produce an instruction to resolve that condition. Siri does not choose a different library.

macOS supports App Intent actions in custom shortcuts; it does not support the automatic App Shortcuts phrase registration used on iPhone. See [Apple's App Shortcuts guidance](https://developer.apple.com/design/human-interface-guidelines/app-shortcuts) and [running shortcuts with Siri on Mac](https://support.apple.com/guide/shortcuts-mac/run-shortcuts-with-siri-apd07c25bb38/mac).

To set up voice searching:

1. In Shortcuts, create a shortcut named **Search fStop**.
2. Add **Search Video Pictures in fStop**. Set **Description** to **Ask Each Time**.
3. Close fStop's setup panel, activate Siri and say **Search fStop**. Answer with a description, such as **hands connecting a battery**.

The toolbar's sparkle/magnifying-glass menu includes **Search with Siri…**, with setup instructions and an **Open Shortcuts** button. To search notes or spoken words instead, create another shortcut with **Search Notes and Transcripts in fStop**, with **Words** set to **Ask Each Time**. You can also use macOS Dictation directly in either fStop search field.

Siri handles voice recognition according to the Mac's Siri settings; fStop's picture search runs locally. Natural visual descriptions do not interpret rating/date/category filters. Catalog search continues to match words in filenames, notes, keywords and transcripts. Actual spoken Siri invocation needs testing by the user with Siri enabled; automated checks cover the compiled action metadata, intent dispatch, current-window routing, query validation, scope and local search results.
