# Spritelift Lite: clean AI-generated sprite sheets in Godot 4

> Free, MIT licensed. Not affiliated with the Godot Foundation.

![Background removal: magenta original to clean sprites](media/keying.gif)

Image generators give you a sheet of sprites on a magenta (or green) background. Spritelift Lite
removes that background inside the Godot editor and cuts the sheet into separate PNGs:

- **Soft background removal that keeps smoke and glows.** Grey smoke stays grey and see-through,
  glows keep their hue, and edges lose the pink or green halo. Works with magenta, green and blue
  backgrounds, plus plain white, grey or dark ones.
- **Even-grid cutting:** columns × rows, one PNG per sprite. **Detect** finds the grid size for you.
- **Review sheet and preview** of every result in the dock.

Tested on Godot 4.7. Editor only: nothing is added to your exported game.

## Install
1. Copy `addons/spritelift` into your project (or download this repository as a zip and take that folder).
2. Enable **Spritelift Lite** in Project → Project Settings → Plugins.
3. The **Spritelift** dock appears at the top left, next to Scene and Import.

## Use
1. **Source image:** your sheet (PNG, JPG or WebP; the `…` button browses anywhere on disk).
2. **Output folder:** for example `res://art/sprites`.
3. **Columns x rows:** how the sheet is laid out, for example 4 × 4. Press **Detect** to fill it in.
   You can also drag the image and the folder in from the FileSystem dock; the dock remembers them.
4. Press **Run**. The PNGs and a `_review.png` contact sheet are written, and a preview shows in the dock.

## Tips for prompting image generators
- Ask for a **solid flat magenta (#FF00FF) background**, or green if your sprites are purple or pink.
- Ask for the same spacing for every sprite, in an even grid.
- Don't use the background colour in the sprite itself: those parts become see-through.

## Spritelift Full
The Full edition adds what turns a sheet into a game-ready animation:
- **Anti-jitter alignment:** AI generators draw every frame a few pixels off. Full lines each frame up on
  the sprite's base (feet, platform), ignoring smoke and attack effects, so animations stand still.
- **SpriteFrames export:** one animation per row, ready for `AnimatedSprite2D`.
- **Smart grid cut:** beams and sparks that cross a grid line stay whole with their own frame.
- **Finding sprites by outline** (uneven spacing is fine) and **removing slivers** of neighbouring frames.
- **Atlas export:** one packed PNG per sheet.
- **Command line with batch mode:** a whole folder of sheets in one go.

**Get Spritelift Full on itch.io:** https://shortytheman.itch.io/spritelift. All three tools are also sold together as a bundle, linked from that page.

## Known limits
- Faint specks of JPG noise can stay at very low opacity. Export PNG from the generator if you can.
- Faint edges of green sprites on a magenta background lose a little green.

## More free tools for Godot 4
- [Tilewright](https://github.com/Shortytheman/tilewright): make any texture tile seamlessly
- [Themewright](https://github.com/Shortytheman/themewright): turn UI art into StyleBoxTextures with automatic 9-slice margins

## License
MIT, see the `LICENSE` file. The example GIF shows AI-generated tower art from the author's own game.
