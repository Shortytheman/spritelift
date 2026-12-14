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

	for i in w * h:
		var o := i * 4
		var c := PackedFloat32Array([data[o] / 255.0, data[o + 1] / 255.0, data[o + 2] / 255.0])
		# Use the background that explains this pixel with the least opacity.
		var best_alpha := 2.0
		var best: Dictionary = keys[0]
		for k in keys:
			var a := _alpha_for(c, k)
			if a < best_alpha:
				best_alpha = a
				best = k
		var bg: PackedFloat32Array = best["color"]
		if best_alpha <= 0.01:
			data[o] = 0
			data[o + 1] = 0
			data[o + 2] = 0
			data[o + 3] = 0
			continue
		var fg := PackedFloat32Array([0.0, 0.0, 0.0])
		for k in 3:
			fg[k] = clampf(bg[k] + (c[k] - bg[k]) / best_alpha, 0.0, 1.0)
		if best["saturated"] and best_alpha < FRINGE_ALPHA:
			_limit_overshoot(fg, best, 1.0 - best_alpha / FRINGE_ALPHA)
		for k in 3:
			data[o + k] = int(round(fg[k] * 255.0))
		data[o + 3] = int(round(clampf(best_alpha, 0.0, 1.0) * 255.0))

	out.set_data(w, h, false, Image.FORMAT_RGBA8, data)
	for bg in backgrounds:
		if is_magenta(bg):
			_clean_magenta_fringe(out)
			break
	return out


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
		key["key_spill"] = maxf(0.5, _spill(ch, high, low))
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
