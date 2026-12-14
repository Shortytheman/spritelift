@tool
extends RefCounted
## Even-grid splitting and cutting.

## Grid detection: the dividing lines may carry at most this share of an average line's opacity
## on average, and at most GRID_LINE_MAX on any one line (an effect may cross one line).
const GRID_LINE_EMPTY: float = 0.25
const GRID_LINE_MAX: float = 0.7
## Straight cuts fade out over this many pixels, so an effect cut by a cell line has no hard edge.
const FEATHER: int = 8


## Even grid split: returns cell rects row by row.
static func grid_cells(size: Vector2i, cols: int, rows: int) -> Array[Rect2i]:
	var cells: Array[Rect2i] = []
	for r in rows:
		for c in cols:
			var x0 := size.x * c / cols
			var y0 := size.y * r / rows
			var x1 := size.x * (c + 1) / cols
			var y1 := size.y * (r + 1) / rows
			cells.append(Rect2i(x0, y0, x1 - x0, y1 - y0))
	return cells


## Cuts a region out with [param padding] pixels of transparent margin.
static func cut(img: Image, box: Rect2i, padding: int = 0) -> Image:
	var padded := box.grow(padding)
	var out := Image.create(padded.size.x, padded.size.y, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var src_rect := padded.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	out.blit_rect(img, src_rect, src_rect.position - padded.position)
	return out


## Guesses an even grid (columns, rows) for a keyed sheet: the most cells whose dividing lines all
## run through (nearly) empty space. Works when frames touch, as long as only effects cross
## one line. Returns (1, 1) if nothing fits.
static func detect_grid(img: Image, max_cells: int = 16) -> Vector2i:
	var rgba := img.duplicate() as Image
	rgba.convert(Image.FORMAT_RGBA8)
	var w := rgba.get_width()
	var h := rgba.get_height()
	var data := rgba.get_data()
	var cols := PackedFloat32Array()
	cols.resize(w)
	var rows := PackedFloat32Array()
	rows.resize(h)
	for y in h:
		var row_sum := 0.0
		var o := y * w * 4 + 3
		for x in w:
			var a := data[o + x * 4] / 255.0
			cols[x] += a
			row_sum += a
		rows[y] = row_sum
	return Vector2i(_best_count(cols, max_cells), _best_count(rows, max_cells))


## Largest n such that the lines at k * size / n (k = 1..n-1) are close to empty.
static func _best_count(profile: PackedFloat32Array, max_cells: int) -> int:
	var size := profile.size()
	var total := 0.0
	for v in profile:
		total += v
	if total <= 0.0:
		return 1
	var mean := total / size
	var best := 1
	for n in range(2, max_cells + 1):
		if size / n < 8:
			break
		var reach := maxi(1, size / (n * 25))
		var worst := 0.0
		var sum := 0.0
		for k in range(1, n):
			var at := k * size / n
			var lowest := INF
			for d in range(-reach, reach + 1):
				lowest = minf(lowest, profile[clampi(at + d, 0, size - 1)])
			worst = maxf(worst, lowest)
			sum += lowest
		if sum / (n - 1) <= mean * GRID_LINE_EMPTY and worst <= mean * GRID_LINE_MAX:
			best = n
	return best


## Softens straight cuts: in every row or column where content runs into the image border, opacity
## fades to 0 towards that border over [param feather] px. Parts that don't touch the border stay.
static func feather_cut_edges(img: Image, feather: int = FEATHER) -> Image:
	var out := img.duplicate() as Image
	out.convert(Image.FORMAT_RGBA8)
	var w := out.get_width()
	var h := out.get_height()
	if feather <= 0 or w < 2 or h < 2:
		return out
	var data := out.get_data()
	var a := func(x: int, y: int) -> int: return data[(y * w + x) * 4 + 3]
	var changed := false
	for y in h:
		for side: int in [0, w - 1]:
			if a.call(side, y) <= 8:
				continue
			changed = true
			for d in mini(feather, w):
				var x := d if side == 0 else w - 1 - d
				var i := (y * w + x) * 4 + 3
				data[i] = int(data[i] * (d + 0.5) / feather)
	for x in w:
		for side: int in [0, h - 1]:
			if a.call(x, side) <= 8:
				continue
			changed = true
			for d in mini(feather, h):
				var y := d if side == 0 else h - 1 - d
				var i := (y * w + x) * 4 + 3
				data[i] = int(data[i] * (d + 0.5) / feather)
	if changed:
		out.set_data(w, h, false, Image.FORMAT_RGBA8, data)
	return out
