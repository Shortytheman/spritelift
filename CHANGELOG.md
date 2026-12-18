# Changelog

## 0.3.0 (December 2026)
- README: link to the Full version on itch.io; licence file is now `LICENSE`.
- Cleaner edges (Lite and Full): solid art stays fully opaque with no green or magenta shading at its rim; edge colours come from inside the sprite (no JPG colour speckles); the faint lines left where two background colours meet are removed; see-through smoke and glow lose the key colour cast.
- Clipped effects (Lite and Full): smoke, beams and glows cut off by a grid line now fade out naturally instead of ending in a straight edge. Solid art (stone, metal) keeps a crisp end, also at the sheet's outer edge.
- Projectiles over the next frame (Full): a cannonball or bolt that flies in front of the next frame's tower stays whole in the frame that fired it, and the part of the tower it covered is filled in from the other frames of the row.
- Glows cut flat by the sheet (Lite and Full): glow sliced at a grid line now fades out even where JPG smeared it a pixel over the line; solid parts of the same cut (a hammer head) keep their edge. Art that runs into the sheet's outer border while fading out ends smoothly instead of in a hard step.
- Smarter grid cutting (Full): an effect that crosses into the next frame (a bolt, a blast, a cloud) goes back to the frame it comes from; parts of a tree crown that reach into the row above stay with the tree; frames joined at their bases are no longer dropped.
- Effects of neighbouring frames (Full): a burst that only touches the next frame's effect (an ice shard against a vortex) stays with its own frame; solid art that crosses a cell line is never split there.
- Projectiles over the next tower (Full): the cannonball keeps a clean, soft edge; the next tower's stone around it (lit by its glow) is cut away along the stone's outline instead of showing as speckled pixels.
- Soft edges of light (Lite and Full): the faint rim of a glow or ribbon of light is fitted as a mix of the local background and the effect itself, so it fades in the effect's own colour instead of leaving a grey line or a hollow notch.
- Loose bits (Full): embers and sparks of the next row that float below a frame's base are dropped; a spark or ember is kept or dropped whole, never cut in half; the light of a projectile over the next frame's edge is taken back off.
- Pinholes (Lite and Full): one- or two-pixel JPG blots inside solid art are filled; the faint ghost outline a removed spark leaves behind is cleared (Full), while faint rain and mist stay.
- Spray of the next frame (Full): burning leaves or shards flying out of one frame that land beside the next are removed from it when their colour is foreign to that frame; the frame's own sparks and the tips of its own blast stay.
- Textured light (Lite and Full): aurora ribbons and other bright, coloured, fine-grained effects cut at a grid line fade out like smoke instead of keeping a straight edge.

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
