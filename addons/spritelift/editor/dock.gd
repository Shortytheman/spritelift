@tool
extends ScrollContainer
## Spritelift editor dock: pick an image, choose how to split it, press Run.

const Pipeline := preload("../core/pipeline.gd")

var _source: LineEdit
var _output: LineEdit
var _split: OptionButton
var _cols: SpinBox
var _rows: SpinBox
var _animate: CheckBox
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
	_labeled("Columns x rows", grid)

	_animate = CheckBox.new()
	_animate.text = "Rows are animations (SpriteFrames)"
	_box.add_child(_animate)
	_full_only.append(_animate)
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
	_update_grid_visibility()


func _run() -> void:
	var opts := Pipeline.Options.new()
	opts.source = _source.text.strip_edges()
	opts.output_dir = _output.text.strip_edges()
	opts.split = _split.get_selected_id() as Pipeline.Split
	opts.cols = int(_cols.value)
	opts.rows = int(_rows.value)
	opts.animate = _animate.button_pressed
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
