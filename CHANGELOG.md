# Changelog

## Unreleased
- README: link to the Full version on itch.io; licence file is now `LICENSE`.

## 0.2.0 (December 2026)
- **Grid auto-detect** (Lite and Full): the **Detect** button in the dock, or `--grid auto`, finds columns x rows from the empty lines between frames, also when a glow or beam crosses one line. Found the right grid on all 12 real test sheets.
- **Smart grid cut** (Full): a beam, spark or smoke puff that crosses a grid line stays whole with the frame it belongs to, instead of being sliced off or leaking into the neighbour. Pieces shared by two frames are cut softly.
- **Soft straight cuts** (Lite): where a cut goes through an effect, it fades out over 8 px instead of a hard edge.
- **Atlas export** (Full): `--atlas` or **Pack frames into one atlas image** writes one `<name>_atlas.png` and a SpriteFrames of AtlasTextures, instead of a PNG per frame.
- **Batch mode** (Full): `--in` can be a folder; every image in it gets its own output folder. 12 real sheets (192 frames) take about a minute.
- Drag an image or folder from the FileSystem dock onto the dock fields.
- The dock remembers its settings per project.
- Anti-jitter: frames whose effect reaches below the base no longer get pulled sideways.

## 0.1.0 (unreleased)
- Soft background removal with spill-based unmixing (magenta/green/blue keys) and least-opacity unmixing for other backgrounds; magenta fringe cleanup.
- Outline-based sprite finding with reading order; even-grid split with neighbour-sliver removal.
- Anti-jitter frame alignment (base outline, bottom centre).
- SpriteFrames export, review contact sheet, editor dock, command line.
- Fixed: anti-jitter could move effect frames 5-7 px when a tall effect changed how a grid frame was trimmed.
- Fixed: faint green fringe on smoke and glow edges from JPG sources.
- Fixed: faint see-through slivers of neighbouring frames survived the grid clean-up.
- The dock scrolls (nothing falls off on small screens) and scrolls to the preview after a run.
- Lite and Full builds (`node build/build.mjs`), each tested in a fresh project (`node tests/editions.mjs`).
- Algorithms generalised from the YouTD art pipeline. Tested on a real AI-generated 4x4 animation sheet.
