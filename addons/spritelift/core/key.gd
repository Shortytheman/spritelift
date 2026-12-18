@tool
extends RefCounted
## Background detection and soft background removal for AI-generated sprite art.
##
## Every pixel is treated as the sprite's colour mixed with the background colour. For saturated
## key colours (magenta, green, blue screens, as image generators are usually asked for) the
## amount of key colour in a pixel ("spill") gives its transparency, and the sprite colour is
## assumed to contain no key colour itself. Grey smoke and mist stay grey and see-through, glows
## keep their hue, and edges lose the coloured halo. Other backgrounds (white, grey, dark) use the
## least opacity that explains each pixel.

## A border colour covering at least this share of the border counts as a background.
const BACKGROUND_SHARE: float = 0.12
## Saturated keys: spill (share of key colour) at or above this is pure background (JPG noise
## keeps real backgrounds a bit below 1).
const SPILL_FULL: float = 0.85
## Saturated keys: spill at or below this is fully the sprite.
const SPILL_NONE: float = 0.12
## Other backgrounds: differences below this are noise (JPG/WebP artefacts).
const NOISE: float = 0.1
## Other backgrounds: pixels at least this different from the background are fully opaque.
const SOLID: float = 0.45
## Per-channel differences below this are ignored (noise on a near-0 channel).
const CHANNEL_NOISE: float = 0.06
## Fringe cleanup looks this many pixels away for transparent neighbours.
const FRINGE_REACH: int = 3
## Saturated keys: below this opacity, colour that overshoots towards the key's opposite colour
## (green on magenta) is pulled back. JPG colour bleeding at edges causes it.
const FRINGE_ALPHA: float = 0.6
## A colour this close to the line between two background colours is background.
const BETWEEN_TOLERANCE: float = 0.07
## Opacity dips up to this radius inside solid art are filled.
const DIP_RADIUS: int = 2
## Only pixels at least this opaque are raised (gaps between lightning strands stay open).
const DIP_MIN: float = 0.3
## ...and only where the art around them is this solid (soft glows keep their own opacity).
const DIP_SOLID: float = 0.92
## A pixel with at least 7 of its 8 neighbours this solid is a pinhole, filled at any depth.
const PIN_SOLID: float = 0.85
## How strongly the key tint is pulled out of see-through pixels.
const TINT_PULL: float = 1.0
## Edge pixels take this share of their colour from the solid pixels next to them.
const EDGE_INSIDE_SHARE: float = 0.6
## Soft-edge fit (step 2b): pixels this close (px) to the background...
const MATTE_EDGE: int = 6
## ...are fitted against the densest pixel within this reach...
const MATTE_REACH: int = 6
## ...that is at least this many times farther from the background colour...
const MATTE_DENSER: float = 1.25
## ...and this far from the background colour.
const MATTE_SPAN: float = 0.2
## A pixel off the background-to-effect line by more than this is not a mix of the two.
const MATTE_FIT: float = 0.06


## Every colour that covers at least BACKGROUND_SHARE of the image border, most common first.
## Image generators sometimes mix backgrounds (e.g. magenta and a dark purple).
static func detect_backgrounds(img: Image) -> Array[Color]:
	var w := img.get_width()
	var h := img.get_height()
	var counts: Dictionary = {}
	var sums: Dictionary = {}
	var total := 0
	for p in _border_points(w, h):
		var c := img.get_pixelv(p)
		var key := Vector3i(c.r8 / 16, c.g8 / 16, c.b8 / 16)
		counts[key] = counts.get(key, 0) + 1
		sums[key] = sums.get(key, Vector3.ZERO) + Vector3(c.r, c.g, c.b)
		total += 1
	var keys: Array = counts.keys()
	keys.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return counts[a] > counts[b])
	var result: Array[Color] = []
	for key: Vector3i in keys:
		if counts[key] < total * BACKGROUND_SHARE:
			break
		var avg: Vector3 = sums[key] / float(counts[key])
		result.append(Color(avg.x, avg.y, avg.z))
	return result


## Returns a copy of [param img] with the background(s) removed. If [param backgrounds] is empty
## they are detected from the border. Image size is unchanged.
static func remove_background(img: Image, backgrounds: Array[Color] = []) -> Image:
	var out := img.duplicate() as Image
	out.convert(Image.FORMAT_RGBA8)
	if out.detect_alpha() != Image.ALPHA_NONE and _border_is_transparent(out):
		return out # already keyed
	if backgrounds.is_empty():
		backgrounds = detect_backgrounds(out)
	if backgrounds.is_empty():
		push_warning("Spritelift: no solid background found on the image border")
		return out

	var w := out.get_width()
	var h := out.get_height()
	var data := out.get_data()
	var keys: Array[Dictionary] = []
	for b in backgrounds:
		keys.append(_make_key(b))

	# 1. Opacity and unmixed colour per pixel.
	var n := w * h
	var alpha := PackedFloat32Array()
	alpha.resize(n)
	var key_of := PackedInt32Array()
	key_of.resize(n)
	for i in n:
		var o := i * 4
		var c := PackedFloat32Array([data[o] / 255.0, data[o + 1] / 255.0, data[o + 2] / 255.0])
		# Use the background that explains this pixel with the least opacity.
		var best_alpha := 2.0
		for ki in keys.size():
			var a := _alpha_for(c, keys[ki])
			if a < best_alpha:
				best_alpha = a
				key_of[i] = ki
		alpha[i] = best_alpha
		# A blend of two background colours (the soft edge of a grid line) is background too.
		if best_alpha > 0.0 and keys.size() > 1 and _between_backgrounds(c, keys):
			alpha[i] = 0.0
	# 2. JPG noise and coloured light make single pixels inside solid art look partly like the
	# background. Fill such small dips (closing), but never open holes or gaps between strands.
	var closed := _close(alpha, w, h, DIP_RADIUS)
	var raised := PackedByteArray()
	raised.resize(n)
	for i in n:
		if alpha[i] >= DIP_MIN and closed[i] >= DIP_SOLID and closed[i] > alpha[i] + 0.01:
			alpha[i] = closed[i]
			raised[i] = 1
	# A pinhole (one or two pixels) with solid art all around is a JPG blot too, however deep.
	var before := alpha.duplicate()
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := y * w + x
			if before[i] >= DIP_MIN or closed[i] < DIP_SOLID:
				continue
			var solid := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if (dx != 0 or dy != 0) and before[(y + dy) * w + x + dx] >= PIN_SOLID:
						solid += 1
			if solid >= 7:
				alpha[i] = closed[i]
				raised[i] = 1
	# 2b. Soft edges of effects (a ribbon of light, a glow): a pixel there is the background mixed
	# with the denser effect next to it. Fit it on that line: the fit gives its true opacity, and its
	# colour is the effect's (unmixing it alone gives grey and dark rims).
	var matte_share := PackedFloat32Array()
	var matte_from := _soft_edge_matte(data, alpha, matte_share, w, h)
	var src := data.duplicate()
	for i in n:
		var o := i * 4
		var a := alpha[i]
		if a <= 0.01:
			data[o] = 0
			data[o + 1] = 0
			data[o + 2] = 0
			data[o + 3] = 0
			continue
		var key: Dictionary = keys[key_of[i]]
		var bg: PackedFloat32Array = key["color"]
		var fg := PackedFloat32Array([0.0, 0.0, 0.0])
		for k in 3:
			fg[k] = clampf(bg[k] + (src[o + k] / 255.0 - bg[k]) / a, 0.0, 1.0)
		if key["saturated"] and a < FRINGE_ALPHA:
			_limit_overshoot(fg, key, 1.0 - a / FRINGE_ALPHA)
		if key["saturated"] and a < 0.95:
			# See-through pixels still tinted like the key (smoke over magenta keeps a lavender
			# cast after unmixing, because JPG colours aren't exactly linear): pull them to neutral,
			# more the more transparent they are.
			var cast := _spill(fg, key["high"], key["low"])
			if cast > 0.0:
				for k: int in key["high"]:
					fg[k] = maxf(0.0, fg[k] - cast * clampf((0.95 - a) / 0.35, 0.0, 1.0) * TINT_PULL)
		if key["saturated"] and raised[i] == 1:
			# A filled dip is solid art lit by the background: remove the key tint.
			var tint := _spill(fg, key["high"], key["low"])
			if tint > 0.0:
				for k: int in key["high"]:
					fg[k] = maxf(0.0, fg[k] - tint)
		for k in 3:
			data[o + k] = int(round(fg[k] * 255.0))
		data[o + 3] = int(round(clampf(a, 0.0, 1.0) * 255.0))
	for i in n:
		var f := matte_from[i]
		if f >= 0 and data[f * 4 + 3] > 0:
			for k in 3:
				data[i * 4 + k] = int(round(lerpf(data[i * 4 + k], data[f * 4 + k], matte_share[i])))
	# 3. Edge pixels of solid art: JPG stores colour at half resolution, so their colour is
	# smeared with the background and unmixing overshoots (green rims on magenta). Take their
	# colour mostly from the solid pixels next to them.
	_edge_colour_from_inside(data, w, h)

	out.set_data(w, h, false, Image.FORMAT_RGBA8, data)
	for bg in backgrounds:
		if is_magenta(bg):
			_clean_magenta_fringe(out)
			break
	return out


## Re-fits the opacity of pixels at an effect's soft edge (see step 2b). Returns, per pixel, the
## pixel whose colour it takes, or -1.
static func _soft_edge_matte(data: PackedByteArray, alpha: PackedFloat32Array, share: PackedFloat32Array, w: int, h: int) -> PackedInt32Array:
	var n := w * h
	var from := PackedInt32Array()
	from.resize(n)
	from.fill(-1)
	var clear := PackedByteArray()
	clear.resize(n)
	for i in n:
		clear[i] = 1 if alpha[i] <= 0.01 else 0
	var new_alpha := alpha.duplicate()
	share.resize(n)
	for y in h:
		for x in w:
			var i := y * w + x
			var a := alpha[i]
			if a <= 0.01:
				continue
			# only at the edge: background within reach (d: how far); the background as it is here
			var d := MATTE_EDGE + 1
			var bsum := Vector3.ZERO
			var bcount := 0
			for dy in range(-MATTE_EDGE, MATTE_EDGE + 1):
				var ny := y + dy
				if ny < 0 or ny >= h:
					continue
				for dx in range(-MATTE_EDGE, MATTE_EDGE + 1):
					var nx := x + dx
					if nx >= 0 and nx < w and clear[ny * w + nx] == 1:
						d = mini(d, maxi(absi(dx), absi(dy)))
						var bo2 := (ny * w + nx) * 4
						bsum += Vector3(data[bo2], data[bo2 + 1], data[bo2 + 2])
						bcount += 1
			if d > MATTE_EDGE:
				continue
			bsum /= 255.0 * bcount
			var bg := PackedFloat32Array([bsum.x, bsum.y, bsum.z])
			var o := i * 4
			var cx := data[o] / 255.0 - bg[0]
			var cy := data[o + 1] / 255.0 - bg[1]
			var cz := data[o + 2] / 255.0 - bg[2]
			# the denser effect next to it: of the neighbours clearly farther from the background colour,
			# the one this pixel is most exactly a mix with (not just the brightest: a cannonball next to
			# a stone edge must not lend the stone its colour)
			var best := -1
			var best_res := INF
			var near2 := (cx * cx + cy * cy + cz * cz) * MATTE_DENSER * MATTE_DENSER
			for dy in range(-MATTE_REACH, MATTE_REACH + 1, 2):
				var ny := y + dy
				if ny < 0 or ny >= h:
					continue
				for dx in range(-MATTE_REACH, MATTE_REACH + 1, 2):
					var nx := x + dx
					if nx < 0 or nx >= w:
						continue
					var q := ny * w + nx
					if alpha[q] < 0.3:
						continue
					var qo := q * 4
					var fx := data[qo] / 255.0 - bg[0]
					var fy := data[qo + 1] / 255.0 - bg[1]
					var fz := data[qo + 2] / 255.0 - bg[2]
					var l2 := fx * fx + fy * fy + fz * fz
					if l2 <= near2 or l2 < MATTE_SPAN * MATTE_SPAN:
						continue
					var tt := clampf((cx * fx + cy * fy + cz * fz) / l2, 0.0, 1.0)
					var ex := cx - tt * fx
					var ey := cy - tt * fy
					var ez := cz - tt * fz
					var res := ex * ex + ey * ey + ez * ez
					if res < best_res:
						best_res = res
						best = q
			if best < 0:
				continue
			var bo := best * 4
			var dx2 := data[bo] / 255.0 - bg[0]
			var dy2 := data[bo + 1] / 255.0 - bg[1]
			var dz2 := data[bo + 2] / 255.0 - bg[2]
			var len2 := dx2 * dx2 + dy2 * dy2 + dz2 * dz2
			if len2 < MATTE_SPAN * MATTE_SPAN:
				continue
			var t := clampf((cx * dx2 + cy * dy2 + cz * dz2) / len2, 0.0, 1.0)
			var rx := cx - t * dx2
			var ry := cy - t * dy2
			var rz := cz - t * dz2
			# how well the pixel is a mix of the two (fades out between MATTE_FIT and twice that)
			var fit := clampf(2.0 - sqrt(rx * rx + ry * ry + rz * rz) / MATTE_FIT, 0.0, 1.0)
			# fully fitted at the rim, handing over to the key's own opacity further in
			fit *= clampf(1.0 - float(d - 1) / MATTE_EDGE, 0.0, 1.0)
			var fitted := lerpf(a, minf(a, t * alpha[best]), fit)
			if fit <= 0.0:
				continue
			new_alpha[i] = fitted
			from[i] = best
			share[i] = fit
	for i in n:
		alpha[i] = new_alpha[i]
	return from


## How a background colour is keyed. Saturated keys get a spill measure: the lowest of the
## channels the key has, minus the highest of the channels it lacks (magenta: min(r, b) - g,
## green: g - max(r, b)).
static func _make_key(bg: Color) -> Dictionary:
	var ch := PackedFloat32Array([bg.r, bg.g, bg.b])
	var high: Array[int] = []
	var low: Array[int] = []
	for k in 3:
		if ch[k] > 0.6:
			high.append(k)
		elif ch[k] < 0.4:
			low.append(k)
	var key := {"color": ch, "saturated": false}
	if not high.is_empty() and not low.is_empty() and high.size() + low.size() == 3:
		key["saturated"] = true
		key["high"] = high
		key["low"] = low
		key["key_spill"] = maxf(0.25, _spill(ch, high, low))
	return key


## In a faint edge pixel, the channels the key lacks (green for magenta) may not rise above the
## channels it has; [param amount] 0..1 is how strongly they are pulled back.
static func _limit_overshoot(fg: PackedFloat32Array, key: Dictionary, amount: float) -> void:
	var lo_of_high := 1.0
	for k: int in key["high"]:
		lo_of_high = minf(lo_of_high, fg[k])
	for k: int in key["low"]:
		if fg[k] > lo_of_high:
			fg[k] = lerpf(fg[k], lo_of_high, amount)


static func _spill(c: PackedFloat32Array, high: Array[int], low: Array[int]) -> float:
	var lo_of_high := 1.0
	for k in high:
		lo_of_high = minf(lo_of_high, c[k])
	var hi_of_low := 0.0
	for k in low:
		hi_of_low = maxf(hi_of_low, c[k])
	return lo_of_high - hi_of_low


## Opacity of colour c over the key's background.
static func _alpha_for(c: PackedFloat32Array, key: Dictionary) -> float:
	if key["saturated"]:
		# Share of key colour in the pixel; the sprite itself is assumed to have none, so the
		# opacity is at most 1 - spill (no tint left after unmixing).
		var spill: float = _spill(c, key["high"], key["low"]) / float(key["key_spill"])
		var alpha := clampf((SPILL_FULL - spill) / (SPILL_FULL - SPILL_NONE), 0.0, 1.0)
		if spill > 0.02:
			alpha = minf(alpha, 1.0 - spill)
		return clampf(alpha, 0.0, 1.0)
	return smoothstep(NOISE, SOLID, _min_alpha(c, key["color"]))


## True if the colour is (close to) pure magenta, the most common AI-art key colour.
static func is_magenta(c: Color) -> bool:
	return c.r > 0.75 and c.b > 0.75 and c.g < 0.25


## Least opacity at which colour c can be "sprite colour over background bg".
static func _min_alpha(c: PackedFloat32Array, bg: PackedFloat32Array) -> float:
	var a := 0.0
	for k in 3:
		var diff := c[k] - bg[k]
		if absf(diff) < CHANNEL_NOISE:
			continue
		if diff > 0.0:
			a = maxf(a, diff / maxf(0.25, 1.0 - bg[k]))
		else:
			a = maxf(a, -diff / maxf(0.25, bg[k]))
	return a


## True if c lies (almost) on the line between two background colours.
static func _between_backgrounds(c: PackedFloat32Array, keys: Array[Dictionary]) -> bool:
	for i in keys.size():
		var p: PackedFloat32Array = keys[i]["color"]
		for j in range(i + 1, keys.size()):
			var q: PackedFloat32Array = keys[j]["color"]
			var d := Vector3(q[0] - p[0], q[1] - p[1], q[2] - p[2])
			var v := Vector3(c[0] - p[0], c[1] - p[1], c[2] - p[2])
			var t := clampf(v.dot(d) / maxf(d.length_squared(), 0.0001), 0.0, 1.0)
			if (v - d * t).length() < BETWEEN_TOLERANCE:
				return true
	return false


## Grey-scale closing (max then min filter) of a float image, separable square window.
static func _close(v: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array:
	return _filter(_filter(v, w, h, r, true), w, h, r, false)


static func _filter(v: PackedFloat32Array, w: int, h: int, r: int, take_max: bool) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	for y in h:
		var row := y * w
		for x in w:
			var m := v[row + x]
			for d in range(maxi(0, x - r), mini(w, x + r + 1)):
				m = maxf(m, v[row + d]) if take_max else minf(m, v[row + d])
			tmp[row + x] = m
	var out := PackedFloat32Array()
	out.resize(w * h)
	for y in h:
		for x in w:
			var m := tmp[y * w + x]
			for d in range(maxi(0, y - r), mini(h, y + r + 1)):
				m = maxf(m, tmp[d * w + x]) if take_max else minf(m, tmp[d * w + x])
			out[y * w + x] = m
	return out


static func _edge_colour_from_inside(data: PackedByteArray, w: int, h: int) -> void:
	var src := data.duplicate()
	for y in h:
		for x in w:
			var o := (y * w + x) * 4
			var a := src[o + 3]
			if a == 0 or a >= 250:
				continue
			var sum := Vector3.ZERO
			var count := 0
			for dy in range(-2, 3):
				var ny := y + dy
				if ny < 0 or ny >= h:
					continue
				for dx in range(-2, 3):
					var nx := x + dx
					if nx < 0 or nx >= w:
						continue
					var q := (ny * w + nx) * 4
					if src[q + 3] >= 250:
						sum += Vector3(src[q], src[q + 1], src[q + 2])
						count += 1
			if count == 0:
				continue
			var inside := sum / float(count)
			var t := EDGE_INSIDE_SHARE * minf(1.0, count / 4.0)
			data[o] = int(round(lerpf(src[o], inside.x, t)))
			data[o + 1] = int(round(lerpf(src[o + 1], inside.y, t)))
			data[o + 2] = int(round(lerpf(src[o + 2], inside.z, t)))


## Removes the pink rim that magenta leaves on anti-aliased edges.
static func _clean_magenta_fringe(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var src := img.get_data()
	var data := src.duplicate()
	for y in h:
		for x in w:
			var o := (y * w + x) * 4
			if src[o + 3] == 0:
				continue
			var r := src[o] / 255.0
			var g := src[o + 1] / 255.0
			var b := src[o + 2] / 255.0
			var magenta := minf(r, b) - g
			if magenta <= 0.02:
				continue
			var near_edge := false
			for off: Vector2i in [Vector2i(-FRINGE_REACH, 0), Vector2i(FRINGE_REACH, 0), Vector2i(0, -FRINGE_REACH), Vector2i(0, FRINGE_REACH)]:
				var nx := clampi(x + off.x, 0, w - 1)
				var ny := clampi(y + off.y, 0, h - 1)
				if src[(ny * w + nx) * 4 + 3] < 128:
					near_edge = true
					break
			if near_edge:
				data[o] = int(clampf(r - magenta, 0.0, 1.0) * 255.0)
				data[o + 2] = int(clampf(b - magenta, 0.0, 1.0) * 255.0)
				data[o + 3] = int(src[o + 3] * clampf(1.0 - magenta * 1.5, 0.0, 1.0))
	img.set_data(w, h, false, Image.FORMAT_RGBA8, data)


static func _border_is_transparent(img: Image) -> bool:
	var transparent := 0
	var points := _border_points(img.get_width(), img.get_height())
	for p in points:
		if img.get_pixelv(p).a < 0.1:
			transparent += 1
	return transparent > points.size() * 0.8


static func _border_points(w: int, h: int) -> Array[Vector2i]:
	var points: Array[Vector2i] = []
	var inset_x := mini(2, w - 1)
	var inset_y := mini(2, h - 1)
	for x in range(0, w, 3):
		points.append(Vector2i(x, inset_y))
		points.append(Vector2i(x, h - 1 - inset_y))
	for y in range(0, h, 3):
		points.append(Vector2i(inset_x, y))
		points.append(Vector2i(w - 1 - inset_x, y))
	return points
