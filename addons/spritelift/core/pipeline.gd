@tool
extends RefCounted
## Runs the whole clean-up on one source image and writes the results.
##
## Usage:
##   var opts := Pipeline.Options.new()
##   opts.source = "res://art/raw/hero_sheet.png"
##   opts.output_dir = "res://art/hero"
##   opts.animate = true
##   opts.animation_names = PackedStringArray(["idle", "walk"])
##   var report := Pipeline.run(opts)

const Key := preload("key.gd")
const Objects := preload("objects.gd")
const Edition := preload("edition.gd")
## Full-only scripts are loaded on demand: Spritelift Lite doesn't ship them.
const CORE_DIR := "res://addons/spritelift/core/"
const FULL_ONLY_MESSAGE := "%s is part of Spritelift Full."

enum Split { OBJECTS, GRID }
## Same values as Align.Mode in align.gd.
enum AlignMode { NONE, BOTTOM_CENTER, BASE_OUTLINE }


class Options:
	extends RefCounted
	## Source image: res:// or absolute path (PNG, JPG, WebP).
	var source: String = ""
	## Output folder (res:// recommended so Godot imports the results).
	var output_dir: String = ""
	## Base name for files. Empty: the source file name.
	var base_name: String = ""
	## OBJECTS: find sprites by outline (Full). GRID: even cols x rows cells.
	var split: Split = Split.OBJECTS if Edition.FULL else Split.GRID
	## Grid size; 0 (either one) = detect it from the image.
	var cols: int = 4
	var rows: int = 1
	## Treat each row as one animation and export a SpriteFrames resource (Full).
	var animate: bool = false
	## Names for the animations, one per row (missing ones become anim_1, anim_2, ...).
	var animation_names: PackedStringArray = PackedStringArray()
	var fps: float = 8.0
	var loop: bool = true
	## Animations only (Full): pack all frames into one <base>_atlas.png instead of one PNG each.
	var atlas: bool = false
	## Frame alignment for animations (Full).
	var align: AlignMode = AlignMode.BASE_OUTLINE
	## Transparent margin around every cut-out, in pixels.
	var padding: int = 4
	## Optional: scale results so the longest side is at most this (0 = keep size).
	var max_size: int = 0
	## Write a contact sheet <base>_review.png showing every result on a checkerboard.
	var review_image: bool = true


static func is_full() -> bool:
	return Edition.FULL


static func _full_script(file: String) -> Script:
	return load(CORE_DIR + file) as Script


## Result summary: {"files": [...], "sprite_frames": path or "", "animations": {name: frame count},
## "objects": count, "warnings": [...], "review": path (if written)}
static func run(opts: Options) -> Dictionary:
	var report := {"files": [], "sprite_frames": "", "animations": {}, "objects": 0, "warnings": []}
	if not Edition.FULL:
		if opts.split == Split.OBJECTS:
			report["warnings"].append(FULL_ONLY_MESSAGE % "Finding sprites by outline" + " Use an even grid.")
			return report
		if opts.animate:
			report["warnings"].append(FULL_ONLY_MESSAGE % "Frame alignment and SpriteFrames export" + " Frames were saved as PNGs.")
			opts.animate = false
	var src_path := _abs(opts.source)
	var img := Image.load_from_file(src_path)
	if img == null or img.is_empty():
		report["warnings"].append("Could not load image: " + opts.source)
		return report
	var base := opts.base_name if not opts.base_name.is_empty() else opts.source.get_file().get_basename()
	DirAccess.make_dir_recursive_absolute(_abs(opts.output_dir))

	var keyed := Key.remove_background(img)
	var outline: Script = _full_script("outline.gd") if Edition.FULL else null

	var rows_of_boxes: Array[Array] = []
	if opts.split == Split.GRID:
		if opts.cols <= 0 or opts.rows <= 0:
			var found := Objects.detect_grid(keyed)
			opts.cols = found.x if opts.cols <= 0 else opts.cols
			opts.rows = found.y if opts.rows <= 0 else opts.rows
			if found == Vector2i.ONE:
				report["warnings"].append("No even grid found, so the sheet was kept whole. Set columns x rows by hand.")
		report["grid"] = Vector2i(opts.cols, opts.rows)
		keyed = Objects.dissolve_clipped_edges(keyed, opts.cols, opts.rows)
		var cells := Objects.grid_cells(keyed.get_size(), opts.cols, opts.rows)
		for r in opts.rows:
			rows_of_boxes.append(cells.slice(r * opts.cols, (r + 1) * opts.cols))
	else:
		var boxes: Array[Rect2i] = []
		boxes.assign(outline.call("find_objects", keyed))
		if opts.animate:
			rows_of_boxes.assign(outline.call("group_rows", boxes))
		else:
			rows_of_boxes.append(boxes)
	for row in rows_of_boxes:
		report["objects"] += row.size()
	if opts.animate and opts.split == Split.OBJECTS and rows_of_boxes.size() > 0:
		var single_rows := rows_of_boxes.filter(func(r: Array) -> bool: return r.size() == 1).size()
		if single_rows * 2 >= rows_of_boxes.size():
			report["warnings"].append("Most rows have only one sprite: the frames probably touch. Use an even grid (--grid <cols>x<rows>).")

	# Full cuts a grid by object (pieces crossing a line stay whole); Lite cuts straight, softly.
	var smart: Array[Image] = []
	if opts.split == Split.GRID and outline != null:
		smart.assign(outline.call("smart_cells", keyed, opts.cols, opts.rows))
	var align: Script = _full_script("align.gd") if opts.animate else null
	var animations: Array[Dictionary] = []
	var index := 0
	for r in rows_of_boxes.size():
		var frames: Array[Image] = []
		for i in rows_of_boxes[r].size():
			var box: Rect2i = rows_of_boxes[r][i]
			var piece: Image
			if opts.split != Split.GRID:
				piece = Objects.cut(keyed, box, opts.padding)
			else:
				if not smart.is_empty():
					piece = smart[r * opts.cols + i]
				else:
					piece = Objects.feather_cut_edges(Objects.cut(keyed, box, 0))
				piece = _pad(_trim_or_keep(piece), opts.padding)
			frames.append(piece)
		if align != null:
			frames.assign(align.call("align_frames", frames, int(opts.align)))
		var anim_name := opts.animation_names[r] if r < opts.animation_names.size() else "anim_%d" % (r + 1)
		if opts.animate and opts.atlas:
			var sized: Array[Image] = []
			for fr in frames:
				sized.append(_limit_size(fr, opts.max_size))
			animations.append({"name": anim_name, "frames": sized})
			report["animations"][anim_name] = sized.size()
			continue
		var paths: Array[String] = []
		for f in frames.size():
			var frame := _limit_size(frames[f], opts.max_size)
			index += 1
			var file := ("%s_%s_%02d.png" % [base, anim_name, f + 1]) if opts.animate else ("%s_%02d.png" % [base, index])
			var path := opts.output_dir.path_join(file)
			frame.save_png(_abs(path))
			paths.append(path)
			report["files"].append(path)
		if opts.animate:
			animations.append({"name": anim_name, "paths": paths})
			report["animations"][anim_name] = paths.size()

	if opts.animate and not animations.is_empty():
		var tres := opts.output_dir.path_join(base + "_frames.tres")
		if opts.atlas:
			var atlas_path := opts.output_dir.path_join(base + "_atlas.png")
			_full_script("sprite_frames.gd").call("write_atlas_sprite_frames", tres, atlas_path, animations, opts.fps, opts.loop)
			report["files"].append(atlas_path)
		else:
			_full_script("sprite_frames.gd").call("write_sprite_frames", tres, animations, opts.fps, opts.loop)
		report["sprite_frames"] = tres
		report["files"].append(tres)
	if opts.review_image and not report["files"].is_empty():
		var review := opts.output_dir.path_join(base + "_review.png")
		_write_review(report["files"], review)
		report["review"] = review
	return report


static func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path


static func _pad(img: Image, padding: int) -> Image:
	if padding <= 0:
		return img
	var out := Image.create(img.get_width() + padding * 2, img.get_height() + padding * 2, false, Image.FORMAT_RGBA8)
	var src := img
	if src.get_format() != Image.FORMAT_RGBA8:
		src = img.duplicate() as Image
		src.convert(Image.FORMAT_RGBA8)
	out.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i(padding, padding))
	return out


static func _trim_or_keep(img: Image) -> Image:
	var used := img.get_used_rect()
	return img if used.size == Vector2i.ZERO else img.get_region(used)


static func _limit_size(img: Image, max_size: int) -> Image:
	if max_size <= 0 or maxi(img.get_width(), img.get_height()) <= max_size:
		return img
	var s := float(max_size) / maxi(img.get_width(), img.get_height())
	var out := img.duplicate() as Image
	out.resize(maxi(1, int(img.get_width() * s)), maxi(1, int(img.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	return out


static func _write_review(files: Array, review_path: String) -> void:
	var images: Array[Image] = []
	for p: String in files:
		if p.ends_with(".png"):
			images.append(Image.load_from_file(_abs(p)))
	if images.is_empty():
		return
	var cell := Vector2i.ZERO
	for im in images:
		cell = cell.max(im.get_size())
	cell += Vector2i(8, 8)
	var cols := mini(images.size(), 8)
	var rows := ceili(images.size() / float(cols))
	var sheet := Image.create(cell.x * cols, cell.y * rows, false, Image.FORMAT_RGBA8)
	for y in sheet.get_height():
		for x in sheet.get_width():
			var light := ((x / 8) + (y / 8)) % 2 == 0
			sheet.set_pixel(x, y, Color(0.8, 0.8, 0.8) if light else Color(0.6, 0.6, 0.6))
	for i in images.size():
		var im := images[i]
		var pos := Vector2i((i % cols) * cell.x + 4, (i / cols) * cell.y + 4)
		sheet.blend_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), pos)
	sheet.save_png(_abs(review_path))
