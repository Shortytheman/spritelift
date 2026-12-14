@tool
extends ScrollContainer
## Spritelift editor dock: pick an image, choose how to split it, press Run.

const Pipeline := preload("../core/pipeline.gd")
const Key := preload("../core/key.gd")
const Objects := preload("../core/objects.gd")
## Dock values are remembered per project under this section of the editor's project metadata.
const SETTINGS := "spritelift"
const IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp"]

var _source: LineEdit
var _output: LineEdit
var _split: OptionButton
var _cols: SpinBox
var _rows: SpinBox
var _animate: CheckBox
var _atlas: CheckBox
var _names: LineEdit
var _fps: SpinBox
var _align: OptionButton
var _padding: SpinBox
var _box: VBoxContainer
var _log: RichTextLabel
var _preview: TextureRect
var _file_dialog: EditorFileDialog
var _full_only: Array[Control] = []


func _ready() -> void:
	# Scrolls, so nothing falls off on small screens.
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)
	_source = _path_row("Source image", "res://", _pick_source)
	_output = _path_row("Output folder", "res://art/sprites", Callable())

	_split = OptionButton.new()
	if Pipeline.is_full():
		_split.add_item("Find sprites by outline", Pipeline.Split.OBJECTS)
	_split.add_item("Even grid", Pipeline.Split.GRID)
	_split.item_selected.connect(func(_i: int) -> void: _update_grid_visibility())
	_labeled("Split", _split)

	var grid := HBoxContainer.new()
	_cols = _spin(1, 64, 4)
	_rows = _spin(1, 64, 1)
	grid.add_child(_cols)
	grid.add_child(Label.new())
	(grid.get_child(1) as Label).text = "x"
	grid.add_child(_rows)
	var detect := Button.new()
	detect.text = "Detect"
	detect.tooltip_text = "Find the grid size from the image"
	detect.pressed.connect(_detect_grid)
	grid.add_child(detect)
	_labeled("Columns x rows", grid)

	_animate = CheckBox.new()
	_animate.text = "Rows are animations (SpriteFrames)"
	_box.add_child(_animate)
	_full_only.append(_animate)
	_atlas = CheckBox.new()
	_atlas.text = "Pack frames into one atlas image"
	_atlas.tooltip_text = "One <name>_atlas.png instead of a PNG per frame"
	_box.add_child(_atlas)
	_full_only.append(_atlas)
	_names = LineEdit.new()
	_names.placeholder_text = "idle, walk, attack"
	_full_only.append(_labeled("Animation names", _names))
	_fps = _spin(1, 60, 8)
	_full_only.append(_labeled("FPS", _fps))

	_align = OptionButton.new()
	_align.add_item("Align on base outline (anti-jitter)", Pipeline.AlignMode.BASE_OUTLINE)
	_align.add_item("Align bottom centre", Pipeline.AlignMode.BOTTOM_CENTER)
	_align.add_item("No alignment", Pipeline.AlignMode.NONE)
	_full_only.append(_labeled("Frame alignment", _align))
	_padding = _spin(0, 64, 4)
	_labeled("Padding (px)", _padding)

	if not Pipeline.is_full():
		for c in _full_only:
			c.visible = false
		var upsell := Label.new()
		upsell.text = "Spritelift Lite. Full adds: finding sprites by outline, anti-jitter frame alignment, SpriteFrames export, sliver cleanup and a command line."
		upsell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		upsell.modulate = Color(1, 1, 1, 0.7)
		_box.add_child(upsell)

	var run := Button.new()
	run.text = "Run"
	run.pressed.connect(_run)
	_box.add_child(run)

	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.fit_content = true
	_log.custom_minimum_size = Vector2(0, 60)
	_log.selection_enabled = true
	_box.add_child(_log)

	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.custom_minimum_size = Vector2(0, 220)
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.tooltip_text = "Every result on a checkerboard (the _review.png file)"
	_preview.visible = false
	_box.add_child(_preview)

	_source.tooltip_text = "Drag an image here from the FileSystem dock"
	_source.set_drag_forwarding(Callable(), _can_drop_file.bind(true), _drop_file.bind(_source, true))
	_output.tooltip_text = "Drag a folder here from the FileSystem dock"
	_output.set_drag_forwarding(Callable(), _can_drop_file.bind(false), _drop_file.bind(_output, false))
	_load_settings()
	_update_grid_visibility()


func _run() -> void:
	var opts := Pipeline.Options.new()
	opts.source = _source.text.strip_edges()
	opts.output_dir = _output.text.strip_edges()
	opts.split = _split.get_selected_id() as Pipeline.Split
	opts.cols = int(_cols.value)
	opts.rows = int(_rows.value)
	opts.animate = _animate.button_pressed
	opts.atlas = _atlas.button_pressed
	var names := PackedStringArray()
	for n in _names.text.split(",", false):
		names.append(n.strip_edges())
	opts.animation_names = names
	opts.fps = _fps.value
	opts.align = _align.get_selected_id() as Pipeline.AlignMode
	opts.padding = int(_padding.value)
	if opts.source.is_empty() or opts.output_dir.is_empty():
		_log.text = "Pick a source image and an output folder."
		return
	_save_settings()
	_log.text = "Working…"
	var report := Pipeline.run(opts)
	var lines := PackedStringArray()
	for w: String in report["warnings"]:
		lines.append("[color=orange]%s[/color]" % w)
	if report["files"].is_empty():
		lines.append("[color=red][b]Nothing was made.[/b][/color] Check the source path and the warnings above.")
	else:
		lines.append("[color=green][b]Done:[/b][/color] %d sprites → %d files in [b]%s[/b]" % [report["objects"], report["files"].size(), opts.output_dir])
	for a: String in report["animations"]:
		lines.append("  %s: %d frames" % [a, report["animations"][a]])
	if not report["sprite_frames"].is_empty():
		lines.append("SpriteFrames: " + report["sprite_frames"])
	_log.text = "\n".join(lines)
	if report.has("grid"):
		_cols.value = report["grid"].x
		_rows.value = report["grid"].y

	_preview.visible = false
	if report.has("review"):
		var img := Image.load_from_file(ProjectSettings.globalize_path(report["review"]))
		if img != null and not img.is_empty():
			_preview.texture = ImageTexture.create_from_image(img)
			_preview.visible = true
			_scroll_to_preview.call_deferred()

	# Import the new files, then show them in the FileSystem dock.
	var target: String = report["sprite_frames"] if not report["sprite_frames"].is_empty() else opts.output_dir
	var fs := EditorInterface.get_resource_filesystem()
	if opts.output_dir.begins_with("res://"):
		fs.filesystem_changed.connect(func() -> void: EditorInterface.get_file_system_dock().navigate_to_path(target), CONNECT_ONE_SHOT)
	fs.scan()


func _scroll_to_preview() -> void:
	await get_tree().process_frame
	ensure_control_visible(_preview)



func _detect_grid() -> void:
	var path := _source.text.strip_edges()
	var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	if img == null or img.is_empty():
		_log.text = "[color=orange]Pick a source image first.[/color]"
		return
	var found := Objects.detect_grid(Key.remove_background(img))
	_cols.value = found.x
	_rows.value = found.y
	_log.text = "Detected grid: [b]%d x %d[/b]" % [found.x, found.y] if found != Vector2i.ONE \
		else "[color=orange]No even grid found.[/color] Set columns x rows by hand."


func _first_drop(data: Variant, want_file: bool) -> String:
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("files"):
		return ""
	for p: String in data["files"]:
		if want_file and p.get_extension().to_lower() in IMAGE_EXTENSIONS:
			return p
		if not want_file and p.ends_with("/"):
			return p.trim_suffix("/") if p != "res://" else p
	return ""


func _can_drop_file(_at: Vector2, data: Variant, want_file: bool) -> bool:
	return not _first_drop(data, want_file).is_empty()


func _drop_file(_at: Vector2, data: Variant, edit: LineEdit, want_file: bool) -> void:
	edit.text = _first_drop(data, want_file)


func _save_settings() -> void:
	var s := EditorInterface.get_editor_settings()
	s.set_project_metadata(SETTINGS, "source", _source.text)
	s.set_project_metadata(SETTINGS, "output", _output.text)
	s.set_project_metadata(SETTINGS, "split", _split.get_selected_id())
	s.set_project_metadata(SETTINGS, "grid", Vector2i(int(_cols.value), int(_rows.value)))
	s.set_project_metadata(SETTINGS, "animate", _animate.button_pressed)
	s.set_project_metadata(SETTINGS, "atlas", _atlas.button_pressed)
	s.set_project_metadata(SETTINGS, "names", _names.text)
	s.set_project_metadata(SETTINGS, "fps", _fps.value)
	s.set_project_metadata(SETTINGS, "align", _align.get_selected_id())
	s.set_project_metadata(SETTINGS, "padding", _padding.value)


func _load_settings() -> void:
	var s := EditorInterface.get_editor_settings()
	_source.text = s.get_project_metadata(SETTINGS, "source", _source.text)
	_output.text = s.get_project_metadata(SETTINGS, "output", _output.text)
	var split_index := _split.get_item_index(s.get_project_metadata(SETTINGS, "split", _split.get_selected_id()))
	if split_index >= 0:
		_split.select(split_index)
	var grid: Vector2i = s.get_project_metadata(SETTINGS, "grid", Vector2i(int(_cols.value), int(_rows.value)))
	_cols.value = grid.x
	_rows.value = grid.y
	_animate.button_pressed = s.get_project_metadata(SETTINGS, "animate", _animate.button_pressed)
	_atlas.button_pressed = s.get_project_metadata(SETTINGS, "atlas", _atlas.button_pressed)
	_names.text = s.get_project_metadata(SETTINGS, "names", _names.text)
	_fps.value = s.get_project_metadata(SETTINGS, "fps", _fps.value)
	var align_index := _align.get_item_index(s.get_project_metadata(SETTINGS, "align", _align.get_selected_id()))
	if align_index >= 0:
		_align.select(align_index)
	_padding.value = s.get_project_metadata(SETTINGS, "padding", _padding.value)


func _pick_source() -> void:
	if _file_dialog == null:
		_file_dialog = EditorFileDialog.new()
		_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
		_file_dialog.file_selected.connect(func(p: String) -> void: _source.text = ProjectSettings.localize_path(p))
		_box.add_child(_file_dialog)
	_file_dialog.popup_file_dialog()


func _update_grid_visibility() -> void:
	var grid_row := _cols.get_parent().get_parent() as Control
	grid_row.visible = _split.get_selected_id() == Pipeline.Split.GRID


func _path_row(label: String, value: String, on_browse: Callable) -> LineEdit:
	var row := HBoxContainer.new()
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(edit)
	if on_browse.is_valid():
		var b := Button.new()
		b.text = "…"
		b.pressed.connect(on_browse)
		row.add_child(b)
	_labeled(label, row)
	return edit


func _labeled(label: String, control: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	var l := Label.new()
	l.text = label
	box.add_child(l)
	box.add_child(control)
	_box.add_child(box)
	return box


func _spin(lo: float, hi: float, value: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = value
	return s
