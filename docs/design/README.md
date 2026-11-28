# fStop design references

## Original artwork

| File | Use |
| --- | --- |
| [Appearance concept](Apperance%20Concept.png) | Reference for the appearance, photographic workspace, and palette. |
| [Dark branding style board](fStop%20Dark%20Branding%20Style%20Board.png) | Reference for the stylized wordmark and brand treatments. |
| [App icon](fStop%20Icon.png) | Master artwork for the macOS application icon. |

The [working app icon set](../../fStop/Assets.xcassets/AppIcon.appiconset) contains the sizes used by Xcode. Keep the master artwork here when generating revised sizes.

## Brand palette

| Color | Hex |
| --- | --- |
| Graphite | `#1B1E24` |
| Slate | `#2E333A` |
| Orange | `#FF8A00` |
| Silver | `#E2E6EA` |

The [asset catalog](../../fStop/Assets.xcassets) contains the adaptive colors used by the app, including a darker accent for contrast in Light mode.

## Approved workspace details

- Place the stylized fStop wordmark at the upper left and center the toolbar across the full window.
- Order the workspaces **Import → Library → Develop → Publish**. Keep Import options in the left panel and photo review in the main area.
- Use one toolbar button to switch between Light and Dark. Remember the selection between launches.
- Offer Grid and Bento in Library. Bento packs photos by aspect ratio, preserves the full frame, uses 4 px tile padding and 2 px gaps, and puts the filename on the left and editable stars on the right in the bottom strip.
- In Import, start with a source folder and check all thumbnails by default. Allow per-photo selection and an optional exact-duplicate check. After a successful import, open the first destination that received a photo.

See [BACKLOG.md](../../BACKLOG.md) for future work.
