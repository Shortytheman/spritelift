@tool
extends RefCounted
## Even-grid splitting and cutting.

## Grid detection: the dividing lines may carry at most this share of an average line's opacity
## on average, and at most GRID_LINE_MAX on any one line (an effect may cross one line).
const GRID_LINE_EMPTY: float = 0.25
const GRID_LINE_MAX: float = 0.7
## Straight cuts fade out over this many pixels, so an effect cut by a cell line has no hard edge.
const FEATHER: int = 8
## Clipped ends: content ending in a straight line at most this many px from a cell edge...
## Art counts as cut off by the sheet's outer edge only if it ends this close to it (px).
const SHEET_EDGE_REACH: int = 2
const CLIP_REACH: int = 8
## ...over at least this length, with at most this much wobble, counts as cut off.
const CLIP_MIN_LENGTH: int = 8
const CLIP_STRAIGHT: int = 2
## Opacity (0-255) at which a pixel counts as content for finding cut-offs.
const CLIP_ALPHA: int = 16
## Cut-offs fade over this share of their length, kept between DISSOLVE_MIN and DISSOLVE_MAX px.
const DISSOLVE_SHARE: float = 0.6
const DISSOLVE_MIN: float = 8.0
const DISSOLVE_MAX: float = 44.0
## Solid art (stone, metal) that was cut off keeps its end. Content near a cut counts as soft (smoke, glow, beams) if at least this share of it is see-through.
## Content less opaque than this (0..255) counts as see-through when telling smoke from stone.
## Bright and coloured is glow, not stone (always from 190 bright and 90 colour). A little
## dimmer and less colourful still counts when its texture is fine-grained like light, not
## leaves: an aurora ribbon is (125, 209, 175) at roughness 14-18. Only cool light (green
## or blue strongest): warm shiny metal (a gold hammer head) has the same brightness and grain.
const GLOW_BRIGHT: int = 180
const GLOW_COLOUR: int = 70
const GLOW_ROUGH: float = 20.0
const SOFT_ALPHA: int = 215
const SOFT_SHARE: float = 0.25
## Softness along a cut is judged over this many px each way.
const SOFT_WINDOW: int = 4
## Bright content smoother than this (brightness spread, 0..255) is a glow, not stone.
const SMOOTH_GLOW: float = 6.0
## Soft stretches this short (px) between solid ones count as solid.
const SOLID_GAP: int = 12
## Beside solid art the fade eases in over this many px.
const SOLID_EASE: int = 4
## Solid stretches narrower than this (px) are streaks in soft content, not objects.
const SOLID_MIN: int = 14
## Fade depth (px) at most where the sheet's outer border cuts art.
const OUTER_DISSOLVE_MAX: float = 36.0
## There, the fade is this share of the cut's length.
const OUTER_DISSOLVE_SHARE: float = 0.3
## The same, for art that ends at the sheet's outer edge.
const OUTER_SOFT_SHARE: float = 0.6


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


## Image generators often clip smoke, beams and glows at the frame border: they end in a straight
## line next to a cell edge. Such clipped ends are found (content ending in a straight line at most
## [constant CLIP_REACH] px from a cell edge, along at least [constant CLIP_MIN_LENGTH] px) and
## dissolved: they fade out over a band as wide as the cut is long (up to [constant DISSOLVE_MAX]
## px), with a ragged, noisy front so they thin out like smoke instead of ending in a line.
static func dissolve_clipped_edges(img: Image, cols: int, rows: int) -> Image:
	var out := img.duplicate() as Image
	out.convert(Image.FORMAT_RGBA8)
	var w := out.get_width()
	var h := out.get_height()
	var data := out.get_data()
	var reach := maxi(CLIP_REACH, mini(w / maxi(1, cols), h / maxi(1, rows)) / 50)
	# at the sheet's outer edge there is no grid line to keep out: art cut off there touches it
	var outer := SHEET_EDGE_REACH
	var cuts: Array[Dictionary] = []
	for c in cols + 1:
		var line := w * c / cols
		if c > 0:
			cuts.append_array(_find_cuts(data, w, h, true, line - 1, -1, outer if c == cols else reach))
		if c < cols:
			cuts.append_array(_find_cuts(data, w, h, true, line, 1, outer if c == 0 else reach))
	for r in rows + 1:
		var line := h * r / rows
		if r > 0:
			cuts.append_array(_find_cuts(data, w, h, false, line - 1, -1, outer if r == rows else reach))
		if r < rows:
			cuts.append_array(_find_cuts(data, w, h, false, line, 1, outer if r == 0 else reach))
	if cuts.is_empty():
		return out
	for cut in cuts:
		_dissolve(data, w, h, cut)
	out.set_data(w, h, false, Image.FORMAT_RGBA8, data)
	return out


## Straight cut-offs facing a cell edge. [param vertical]: the edge is a column; [param edge] is the
## first pixel inside the cell, [param inward] the direction into the cell (+1 or -1).
static func _find_cuts(data: PackedByteArray, w: int, h: int, vertical: bool, edge: int, inward: int, reach: int) -> Array[Dictionary]:
	var length := h if vertical else w
	var limit := w if vertical else h
	var ends := PackedInt32Array()
	ends.resize(length)
	for u in length:
		ends[u] = -1
		for d in reach:
			var v := edge + inward * d
			if v < 0 or v >= limit:
				break
			var i := (u * w + v) if vertical else (v * w + u)
			if data[i * 4 + 3] >= CLIP_ALPHA:
				# Content that goes on across the cell edge (a crown reaching into the next cell) is
				# not cut off. The first 2 px past the line don't count: JPG smears a cut edge a
				# pixel or two over it.
				var crosses := false
				for k in range(3, reach + 3):
					var vo := edge - inward * k
					if vo < 0 or vo >= limit:
						break
					var io := (u * w + vo) if vertical else (vo * w + u)
					if data[io * 4 + 3] >= CLIP_ALPHA:
						crosses = true
						break
				if crosses:
					break
				# Content must go on inwards (not a 1-2 px speck or line).
				var v2 := v + inward * 3
				if v2 >= 0 and v2 < limit:
					var i2 := (u * w + v2) if vertical else (v2 * w + u)
					if data[i2 * 4 + 3] >= CLIP_ALPHA:
						ends[u] = v
				break
	var cuts: Array[Dictionary] = []
	var start := -1
	var lo := 0
	var hi := 0
	for u in length + 1:
		var e := ends[u] if u < length else -1
		var go_on := start >= 0 and e >= 0 and absi(e - ends[u - 1]) <= 1 and maxi(hi, e) - mini(lo, e) <= CLIP_STRAIGHT
		if go_on:
			lo = mini(lo, e)
			hi = maxi(hi, e)
			continue
		if start >= 0 and u - start >= CLIP_MIN_LENGTH:
			cuts.append({"vertical": vertical, "inward": inward, "from": start, "to": u - 1, "at": ends.slice(start, u)})
		start = u if e >= 0 else -1
		lo = e
		hi = e
	return cuts


static func _dissolve(data: PackedByteArray, w: int, h: int, cut: Dictionary) -> void:
	var vertical: bool = cut["vertical"]
	var inward: int = cut["inward"]
	var from: int = cut["from"]
	var to: int = cut["to"]
	var at: PackedInt32Array = cut["at"]
	var length := w if not vertical else h
	var limit := w if vertical else h
	var span := to - from + 1
	var width := clampf(span * DISSOLVE_SHARE, DISSOLVE_MIN, DISSOLVE_MAX)
	# at the sheet's outer edge a cut is rarer than art that just reaches it: ask for more proof
	var outer := (at[0] == 0 or at[0] == limit - 1)
	# How see-through is the content next to the cut?
	var seen := 0
	var soft := 0
	var col_seen := PackedInt32Array()
	col_seen.resize(span)
	var col_soft := PackedInt32Array()
	col_soft.resize(span)
	for u in range(from, to + 1):
		var e0 := at[u - from]
		# skip the outermost 2 px: keying leaves even stone a little see-through right at a cut
		for d in range(2, mini(int(width), 16)):
			var v := e0 + inward * d
			if v < 0 or v >= limit:
				break
			var pi := ((u * w + v) if vertical else (v * w + u)) * 4
			var al := data[pi + 3]
			if al > 12:
				seen += 1
				col_seen[u - from] += 1
				var hi := maxi(data[pi], maxi(data[pi + 1], data[pi + 2]))
				var lo := mini(data[pi], mini(data[pi + 1], data[pi + 2]))
				# See-through, or glowing (bright and saturated, or near white): energy, not stone.
				# or a bright, smooth wash (pale glow has no texture; stone does)
				if al < SOFT_ALPHA or (hi >= 190 and hi - lo >= 90) or (data[pi] < hi and hi >= GLOW_BRIGHT and hi - lo >= GLOW_COLOUR and _roughness(data, w, h, (v if vertical else u), (u if vertical else v)) < GLOW_ROUGH) or lo >= 225 or (hi >= 120 and _roughness(data, w, h, (v if vertical else u), (u if vertical else v)) < SMOOTH_GLOW):
					soft += 1
					col_soft[u - from] += 1
	var solid := seen > 0 and soft < (OUTER_SOFT_SHARE if outer else SOFT_SHARE) * seen
	if solid:
		return
	if outer:
		# art cut by the sheet border loses only a little: the border is not a frame line
		width = clampf(span * OUTER_DISSOLVE_SHARE, DISSOLVE_MIN, OUTER_DISSOLVE_MAX)
	# A cut through both (a glowing hammer whose stone head is cut too): only the soft stretches
	# fade; solid art keeps its edge rather than melting.
	var solid_col := PackedByteArray()
	solid_col.resize(span)
	for k in span:
		var cs := 0
		var cf := 0
		for j in range(maxi(0, k - SOFT_WINDOW), mini(span, k + SOFT_WINDOW + 1)):
			cs += col_seen[j]
			cf += col_soft[j]
		solid_col[k] = 1 if cs > 0 and float(cf) / cs < 0.3 else 0
	# a short soft stretch between solid ones is a smooth patch of the same object
	var k0 := 0
	while k0 < span:
		if solid_col[k0] == 1:
			k0 += 1
			continue
		var k1 := k0
		while k1 < span and solid_col[k1] == 0:
			k1 += 1
		if k0 > 0 and k1 < span and k1 - k0 <= SOLID_GAP:
			for k in range(k0, k1):
				solid_col[k] = 1
		k0 = k1
	# a solid stretch too narrow to be an object (one streak in smoke or a beam) is soft
	k0 = 0
	while k0 < span:
		if solid_col[k0] == 0:
			k0 += 1
			continue
		var k1 := k0
		while k1 < span and solid_col[k1] == 1:
			k1 += 1
		if k1 - k0 < SOLID_MIN:
			for k in range(k0, k1):
				solid_col[k] = 0
		k0 = k1
	# the fade eases in beside solid art
	var col_weight := PackedFloat32Array()
	col_weight.resize(span)
	for k in span:
		var near := 1 << 20
		for j in range(maxi(0, k - SOLID_EASE), mini(span, k + SOLID_EASE + 1)):
			if solid_col[j] == 1:
				near = mini(near, absi(j - k))
		col_weight[k] = 1.0 if near > SOLID_EASE else smoothstep(0.0, float(SOLID_EASE), float(near))
	var seed := from * 7919 + (at[0] * 104729) + (1 if vertical else 0)
	var u0 := maxi(0, from - int(width))
	var u1 := mini(length - 1, to + int(width))
	for u in range(u0, u1 + 1):
		# Along the cut: full strength on it, easing out past its ends.
		var outside := maxi(from - u, u - to)
		var strength := 1.0 if outside <= 0 else 1.0 - smoothstep(0.0, width, float(outside))
		if strength <= 0.0:
			continue
		strength *= col_weight[clampi(u - from, 0, span - 1)]
		if strength <= 0.0:
			continue
		var e := at[clampi(u - from, 0, span - 1)]
		# The faint strip between the cell edge and the cut goes too.
		var gap := e - inward * (CLIP_REACH + 1)
		var v_gap := gap
		while v_gap != e:
			if v_gap >= 0 and v_gap < limit:
				var gi := ((u * w + v_gap) if vertical else (v_gap * w + u)) * 4 + 3
				data[gi] = int(round(data[gi] * (1.0 - strength)))
			v_gap += inward
		# the fade starts at a wandering depth so its end is no ruler line
		var reach := width * (0.45 + 1.1 * _noise1(seed, u / 18.0))
		for d in int(ceilf(reach)) + 1:
			var v := e + inward * d
			if v < 0 or v >= limit:
				break
			var i := ((u * w + v) if vertical else (v * w + u)) * 4 + 3
			if data[i] == 0:
				continue
			var t := d / reach + 0.28 * (_noise2(seed, u / 12.0, v / 12.0) - 0.5) + 0.04 * (_noise2(seed + 1, u / 5.0, v / 5.0) - 0.5)
			var keep := smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0))
			data[i] = int(round(data[i] * lerpf(1.0, keep, strength)))


## Spread (standard deviation) of brightness in the 5 x 5 pixels around x, y.
static func _roughness(data: PackedByteArray, w: int, h: int, x: int, y: int) -> float:
	var sum := 0.0
	var sq := 0.0
	var n := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var px := clampi(x + dx, 0, w - 1)
			var py := clampi(y + dy, 0, h - 1)
			var i := (py * w + px) * 4
			var l := 0.3 * data[i] + 0.59 * data[i + 1] + 0.11 * data[i + 2]
			sum += l
			sq += l * l
			n += 1
	var m := sum / n
	return sqrt(maxf(0.0, sq / n - m * m))


static func _hash(seed: int, x: int, y: int) -> float:
	var n := (x * 374761393 + y * 668265263 + seed * 2147483647) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n & 0xffff) / 65535.0


static func _noise1(seed: int, x: float) -> float:
	var i := floori(x)
	var f := x - i
	return lerpf(_hash(seed, i, 0), _hash(seed, i + 1, 0), f * f * (3.0 - 2.0 * f))


static func _noise2(seed: int, x: float, y: float) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := lerpf(_hash(seed, ix, iy), _hash(seed, ix + 1, iy), fx)
	var b := lerpf(_hash(seed, ix, iy + 1), _hash(seed, ix + 1, iy + 1), fx)
	return lerpf(a, b, fy)
