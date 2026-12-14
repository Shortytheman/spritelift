# Changelog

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
