@tool
extends RefCounted
## Even-grid splitting and cutting.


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
