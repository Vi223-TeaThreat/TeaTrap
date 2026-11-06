extends SceneTree
# =============================================================================
#  ЗАГЛУШКИ ЛИСТА ИЗ КАРТИНОК НЕЙРОСЕТИ — НЕ ЧАСТЬ ИГРЫ
#
#  Её слово 05.11.2026: «генерация через тебя, я только заменяю картинку своей,
#  когда дойдут руки»; манера — пиксельная (третий ряд пробы коры, её выбор).
#
#  Исходники лежат в `art/stubs/src/` (FLUX.1 schnell, Apache-2.0; подсказки и
#  зёрна — в `art/stubs/moss_stub.json`). Папка помечена `.gdignore`: движок её
#  не импортирует, в демку она не идёт.
#
#  От исходника берётся только РИСУНОК. Цвета каждой клетки — с прежней
#  заглушки того же возраста (`art/stubs/ref.png`, снимок листа до заглушек):
#  оттенки растений в игре подобраны по ней, и сдвигать их незачем.
#
#    godot --headless --path E:\vi\pilot --script res://tools/stubs.gd
#        пишет art/stubs/moss_stub.png и art/stubs/preview.png;
#    затем  --script res://Texture.gd -- --stubs   кладёт заглушки в moss.png.
# =============================================================================

const Plants = preload("res://SpacePlants.gd")
const T: int = 32
const S: int = 9
const DIR := "res://art/stubs/"
const LEVELS: int = 5
const ZOOM: int = 5
const BACK := Color(0.16, 0.16, 0.17)

const PLAN := [
	{"col": Plants.BODY_COL, "mode": "solid", "src": [["textures", 0, 8]], "half": 0, "k": [6, 11]},
	{"col": Plants.BARK_COL, "mode": "bark", "src": [["bark", 0, 8]], "k": [22, 11]},
	# Нейросеть нарисовала не то, что заказано (06.11.2026): на petals два
	# лепестка на ножках и два целых цветка мака, на sprouts лист, две коробочки,
	# усик и пучок. Поэтому части берутся рамкой `crop` (точки исходника 1024×1024,
	# лево-верх-право-низ, без ножек и стеблей). `mirror` — рамка держит половину
	# головки, вторая получается отражением: головки мака слиплись краями.
	# `fill` — растянуть по контуру прежней заглушки, не держа пропорций.
	{"col": Plants.BLOOM_COL, "mode": "cut", "src": [["petals", 0, 8]], "crop": [288, 378, 372, 614]},
	{"col": Plants.BLOOM_COL + 1, "mode": "cut", "src": [["petals", 0, 8]], "crop": [288, 378, 372, 614],
		"flip_x": true},
	{"col": Plants.LIA_BODY_COL, "mode": "solid", "src": [["textures", 0, 8]], "half": 1, "k": [8, 12]},
	{"col": Plants.LIA_FUZZ_COL, "mode": "cut", "cover": 0.3, "src": [["sprouts", 0, 8]],
		"crop": [776, 465, 955, 862]},
	{"col": Plants.POPPY_LEAF_COL, "mode": "cut", "src": [["sprouts", 0, 8]], "crop": [66, 95, 198, 545]},
	{"col": Plants.POPPY_LEAF_COL + 1, "mode": "cut", "src": [["sprouts", 0, 8]], "crop": [66, 95, 198, 545],
		"flip_x": true},
	{"col": Plants.POPPY_PETAL_COL, "mode": "cut", "src": [["petals", 0, 8]], "crop": [405, 358, 568, 566],
		"mirror": "left", "fill": true},
	{"col": Plants.POPPY_PETAL_COL + 1, "mode": "cut", "src": [["petals", 0, 8]], "crop": [807, 350, 956, 576],
		"mirror": "right", "fill": true},
]


func _init() -> void:
	var ref := _reference()
	var out := Image.create(T * Plants.COLS, T * S, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cols="):
			for c in a.substr(7).split(","):
				only.append(int(c) - 1)
	for p in PLAN:
		var col: int = int(p["col"])
		if not only.is_empty() and not only.has(col):
			continue
		for s in range(S):
			var name := _source_for(p, s)
			var src := Image.load_from_file(ProjectSettings.globalize_path(DIR + "src/" + name + ".webp"))
			if src == null:
				print("НЕТ ИСХОДНИКА ", name, " — столбец ", col + 1, " пропущен")
				break
			var cell: Image
			match String(p["mode"]):
				"bark":
					cell = _bark_cell(src, ref, col, s, p)
				"solid":
					cell = _solid_cell(src, ref, col, s, p)
				_:
					cell = _cut_cell(src, ref, col, s, p)
			out.blit_rect(cell, Rect2i(0, 0, T, T), Vector2i(col * T, s * T))
		print("Столбец ", col + 1, " собран")
	var old_path := ProjectSettings.globalize_path(DIR + "moss_stub.png")
	if not only.is_empty() and FileAccess.file_exists(old_path):
		var was := Image.load_from_file(old_path)
		if was != null and was.get_width() == out.get_width():
			was.convert(Image.FORMAT_RGBA8)
			for c in only:
				was.blit_rect(out, Rect2i(int(c) * T, 0, T, T * S), Vector2i(int(c) * T, 0))
			out = was
	out.save_png(ProjectSettings.globalize_path(DIR + "moss_stub.png"))
	_preview(ref, out).save_png(ProjectSettings.globalize_path(DIR + "preview.png"))
	print("Записано: art/stubs/moss_stub.png, art/stubs/preview.png")
	quit()


func _reference() -> Image:
	var g := ProjectSettings.globalize_path(DIR + "ref.png")
	if FileAccess.file_exists(g):
		var img := Image.load_from_file(g)
		img.convert(Image.FORMAT_RGBA8)
		return img
	var plants := Plants.new()
	var sheet: Image = plants._blade_texture().get_image()
	plants.free()
	if sheet.is_compressed():
		sheet.decompress()
	sheet.convert(Image.FORMAT_RGBA8)
	sheet.save_png(g)
	print("Снимок прежнего листа записан: art/stubs/ref.png")
	return sheet


func _source_for(p: Dictionary, s: int) -> String:
	for r in p["src"]:
		if s >= int(r[1]) and s <= int(r[2]):
			return String(r[0])
	return String(p["src"][0][0])


func _lum(c: Color) -> float:
	return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722


func _mean_std(v: PackedFloat32Array) -> Vector2:
	var m := 0.0
	for x in v:
		m += x
	m /= float(maxi(v.size(), 1))
	var d := 0.0
	for x in v:
		d += (x - m) * (x - m)
	return Vector2(m, sqrt(d / float(maxi(v.size(), 1))))


func _seam_region(src: Image, s: int, k: int, half: int = -1) -> Dictionary:
	src.convert(Image.FORMAT_RGB8)
	var w: int = src.get_width()
	var h: int = src.get_height()
	var data: PackedByteArray = src.get_data()
	var c: int = T * k
	@warning_ignore("integer_division")
	var b: int = c / 4
	var lo: int = 0
	var span: int = w
	if half >= 0:
		@warning_ignore("integer_division")
		span = w / 2 - 32
		@warning_ignore("integer_division")
		lo = half * (w / 2) + 16
	var x0: int = lo + int(float(maxi(span - c - b, 0)) * fmod(0.13 + 0.37 * s, 1.0))
	var y0: int = int(float(h - c - b) * fmod(0.71 + 0.29 * s, 1.0))
	var lum := PackedFloat32Array()
	lum.resize(T * T)
	var rgb := PackedColorArray()
	rgb.resize(T * T)
	for oy in range(T):
		for ox in range(T):
			var acc := Vector3.ZERO
			for yy in range(k):
				for xx in range(k):
					acc += _seamless(data, w, x0, y0, ox * k + xx, oy * k + yy, c, b)
			acc /= float(k * k)
			rgb[oy * T + ox] = Color(acc.x, acc.y, acc.z)
			lum[oy * T + ox] = acc.x * 0.2126 + acc.y * 0.7152 + acc.z * 0.0722
	return {"lum": lum, "rgb": rgb}


func _grey_region(src: Image, s: int, k: int) -> PackedFloat32Array:
	var img := src.duplicate() as Image
	img.convert(Image.FORMAT_L8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	var data: PackedByteArray = img.get_data()
	var c: int = T * k
	@warning_ignore("integer_division")
	var b: int = c / 4
	var x0: int = int(float(w - c - b) * fmod(0.13 + 0.37 * s, 1.0))
	var y0: int = int(float(h - c - b) * fmod(0.71 + 0.29 * s, 1.0))
	var vals := PackedFloat32Array()
	vals.resize(T * T)
	for oy in range(T):
		for ox in range(T):
			var sum := 0.0
			for yy in range(k):
				for xx in range(k):
					sum += _grey(data, w, x0, y0, ox * k + xx, oy * k + yy, c, b)
			vals[oy * T + ox] = sum / float(k * k)
	return vals


func _grey(data: PackedByteArray, w: int, x0: int, y0: int, x: int, y: int,
		c: int, b: int) -> float:
	if y < b:
		return lerpf(_grow(data, w, x0, y0 + y + c, x, c, b),
			_grow(data, w, x0, y0 + y, x, c, b), float(y) / float(b))
	return _grow(data, w, x0, y0 + y, x, c, b)


func _grow(data: PackedByteArray, w: int, x0: int, yy: int, x: int, c: int, b: int) -> float:
	var here: float = float(data[yy * w + x0 + x]) / 255.0
	if x < b:
		return lerpf(float(data[yy * w + x0 + x + c]) / 255.0, here, float(x) / float(b))
	return here


func _seamless(data: PackedByteArray, w: int, x0: int, y0: int, x: int, y: int,
		c: int, b: int) -> Vector3:
	if y < b:
		var t: float = float(y) / float(b)
		return _hrow(data, w, x0, y0 + y + c, x, c, b).lerp(_hrow(data, w, x0, y0 + y, x, c, b), t)
	return _hrow(data, w, x0, y0 + y, x, c, b)


func _hrow(data: PackedByteArray, w: int, x0: int, yy: int, x: int, c: int, b: int) -> Vector3:
	var here := _px(data, w, x0 + x, yy)
	if x < b:
		return _px(data, w, x0 + x + c, yy).lerp(here, float(x) / float(b))
	return here


func _px(data: PackedByteArray, w: int, x: int, y: int) -> Vector3:
	var i: int = (y * w + x) * 3
	return Vector3(data[i], data[i + 1], data[i + 2]) / 255.0


func _k_for(p: Dictionary, s: int) -> int:
	return int(round(lerpf(float(p["k"][0]), float(p["k"][1]), float(s) / float(S - 1))))


func _bark_cell(src: Image, ref: Image, col: int, s: int, p: Dictionary) -> Image:
	var vals := _grey_region(src, s, _k_for(p, s))
	var rv := PackedFloat32Array()
	for y in range(T):
		for x in range(T):
			rv.append(ref.get_pixel(col * T + x, s * T + y).r)
	var target := _mean_std(rv)
	var ms := _mean_std(vals)
	var tone := PackedFloat32Array()
	tone.resize(T * T)
	var lo := 1.0
	var hi := 0.0
	for i in range(T * T):
		var z: float = (vals[i] - ms.x) / maxf(ms.y, 0.0001)
		tone[i] = clampf(target.x + z * target.y, 0.30, 1.0)
		lo = minf(lo, tone[i])
		hi = maxf(hi, tone[i])
	var cell := Image.create(T, T, false, Image.FORMAT_RGBA8)
	for i in range(T * T):
		var q: float = tone[i]
		if hi - lo > 0.001:
			q = lo + round((q - lo) / (hi - lo) * float(LEVELS - 1)) / float(LEVELS - 1) * (hi - lo)
		@warning_ignore("integer_division")
		cell.set_pixel(i % T, i / T, Color(q, q, q, 1.0))
	return cell


func _palette(ref: Image, col: int, s: int) -> PackedColorArray:
	var px: Array = []
	for y in range(T):
		for x in range(T):
			var c: Color = ref.get_pixel(col * T + x, s * T + y)
			if c.a > 0.5:
				px.append(c)
	px.sort_custom(func(a: Color, b: Color) -> bool: return _lum(a) < _lum(b))
	var pal := PackedColorArray()
	for l in range(LEVELS):
		var from: int = int(float(px.size()) * float(l) / float(LEVELS))
		var to: int = maxi(from + 1, int(float(px.size()) * float(l + 1) / float(LEVELS)))
		var acc := Color(0, 0, 0, 0)
		var n := 0
		for i in range(from, mini(to, px.size())):
			acc += px[i]
			n += 1
		pal.append(Color(acc.r / n, acc.g / n, acc.b / n, 1.0) if n > 0 else Color(0, 0, 0, 1))
	return pal


func _ranked(lum: PackedFloat32Array, opaque: PackedByteArray, pal: PackedColorArray) -> PackedColorArray:
	var idx: Array = []
	for i in range(lum.size()):
		if opaque[i] != 0:
			idx.append(i)
	idx.sort_custom(func(a: int, b: int) -> bool: return lum[a] < lum[b])
	var out := PackedColorArray()
	out.resize(lum.size())
	for r in range(idx.size()):
		var lvl: int = mini(LEVELS - 1, int(float(r) * float(LEVELS) / float(idx.size())))
		out[idx[r]] = pal[lvl]
	return out


func _solid_cell(src: Image, ref: Image, col: int, s: int, p: Dictionary) -> Image:
	var reg := _seam_region(src, s, _k_for(p, s), int(p.get("half", -1)))
	var opaque := PackedByteArray()
	opaque.resize(T * T)
	opaque.fill(1)
	var colors := _ranked(reg["lum"], opaque, _palette(ref, col, s))
	var cell := Image.create(T, T, false, Image.FORMAT_RGBA8)
	for i in range(T * T):
		@warning_ignore("integer_division")
		cell.set_pixel(i % T, i / T, colors[i])
	return cell


const KEY: int = 256

func _cut_source(src: Image, p: Dictionary) -> Dictionary:
	var img := src.duplicate() as Image
	img.convert(Image.FORMAT_RGB8)
	var full := img.duplicate() as Image
	full.resize(KEY, KEY, Image.INTERPOLATE_LANCZOS)
	var bg := _border_color(full)
	if not p.has("crop"):
		return {"img": full, "bg": bg}
	var r: Array = p["crop"]
	var part := img.get_region(Rect2i(int(r[0]), int(r[1]), int(r[2]) - int(r[0]), int(r[3]) - int(r[1])))
	if p.has("mirror"):
		var pw: int = part.get_width()
		var twin := part.duplicate() as Image
		twin.flip_x()
		var whole := Image.create(pw * 2, part.get_height(), false, Image.FORMAT_RGB8)
		var left: Image = part if String(p["mirror"]) == "left" else twin
		var right: Image = twin if String(p["mirror"]) == "left" else part
		whole.blit_rect(left, Rect2i(0, 0, pw, part.get_height()), Vector2i(0, 0))
		whole.blit_rect(right, Rect2i(0, 0, pw, part.get_height()), Vector2i(pw, 0))
		part = whole
	if bool(p.get("flip_x", false)):
		part.flip_x()
	if bool(p.get("flip_y", false)):
		part.flip_y()
	# Целиком в квадрат KEY×KEY с прежними пропорциями, поля — цвет фона.
	var f: float = float(KEY) / float(maxi(part.get_width(), part.get_height()))
	var nw: int = clampi(int(round(part.get_width() * f)), 1, KEY)
	var nh: int = clampi(int(round(part.get_height() * f)), 1, KEY)
	part.resize(nw, nh, Image.INTERPOLATE_LANCZOS)
	var canvas := Image.create(KEY, KEY, false, Image.FORMAT_RGB8)
	canvas.fill(bg)
	@warning_ignore("integer_division")
	canvas.blit_rect(part, Rect2i(0, 0, nw, nh), Vector2i((KEY - nw) / 2, (KEY - nh) / 2))
	return {"img": canvas, "bg": bg}


func _cut_cell(src: Image, ref: Image, col: int, s: int, p: Dictionary) -> Image:
	var prep := _cut_source(src, p)
	var img: Image = prep["img"]
	var bg: Color = prep["bg"]
	var mask := PackedByteArray()
	mask.resize(KEY * KEY)
	var lum := PackedFloat32Array()
	lum.resize(KEY * KEY)
	for y in range(KEY):
		for x in range(KEY):
			var c: Color = img.get_pixel(x, y)
			var d: float = Vector3(c.r - bg.r, c.g - bg.g, c.b - bg.b).length()
			mask[y * KEY + x] = 1 if d > 0.35 else 0
			lum[y * KEY + x] = _lum(c)
	mask = _despeckle(mask)
	if p.has("parts"):
		var part = p["part"]
		if part is Array:
			part = part[_range_index(p, s)]
		mask = _one_part(mask, int(p["parts"]), int(part))
	var bb := _bbox(mask, KEY)
	var cell := Image.create(T, T, false, Image.FORMAT_RGBA8)
	cell.fill(Color(0, 0, 0, 0))
	if bb.size.x <= 0:
		return cell
	var rb := _ref_bbox(ref, col, s)
	if rb.size.x <= 0:
		return cell
	var scale_x: float = float(rb.size.x) / float(bb.size.x)
	var scale_y: float = float(rb.size.y) / float(bb.size.y)
	if not bool(p.get("fill", false)):
		scale_x = minf(scale_x, scale_y)
		scale_y = scale_x
	var dw: int = maxi(1, int(round(float(bb.size.x) * scale_x)))
	var dh: int = maxi(1, int(round(float(bb.size.y) * scale_y)))
	@warning_ignore("integer_division")
	var dx0: int = rb.position.x + (rb.size.x - dw) / 2
	var dy0: int = rb.position.y + rb.size.y - dh
	var cover: float = float(p.get("cover", 0.5))
	var cl := PackedFloat32Array()
	cl.resize(T * T)
	var op := PackedByteArray()
	op.resize(T * T)
	for ty in range(dh):
		for tx in range(dw):
			var sx0: int = bb.position.x + int(float(tx) / scale_x)
			var sx1: int = maxi(sx0 + 1, bb.position.x + int(float(tx + 1) / scale_x))
			var sy0: int = bb.position.y + int(float(ty) / scale_y)
			var sy1: int = maxi(sy0 + 1, bb.position.y + int(float(ty + 1) / scale_y))
			var hit := 0
			var all := 0
			var acc := 0.0
			for yy in range(sy0, mini(sy1, KEY)):
				for xx in range(sx0, mini(sx1, KEY)):
					all += 1
					if mask[yy * KEY + xx] != 0:
						hit += 1
						acc += lum[yy * KEY + xx]
			var cx: int = dx0 + tx
			var cy: int = dy0 + ty
			if cx < 1 or cx > T - 2 or cy < 1 or cy > T - 1:
				continue
			if all > 0 and float(hit) / float(all) >= cover:
				op[cy * T + cx] = 1
				cl[cy * T + cx] = acc / float(hit)
	var colors := _ranked(cl, op, _palette(ref, col, s))
	for i in range(T * T):
		if op[i] != 0:
			@warning_ignore("integer_division")
			cell.set_pixel(i % T, i / T, colors[i])
	return cell


func _range_index(p: Dictionary, s: int) -> int:
	var src: Array = p["src"]
	for i in range(src.size()):
		if s >= int(src[i][1]) and s <= int(src[i][2]):
			return i
	return 0


func _one_part(mask: PackedByteArray, want: int, part: int) -> PackedByteArray:
	var label := PackedInt32Array()
	label.resize(KEY * KEY)
	label.fill(-1)
	var area: Array = []
	var sum_x: Array = []
	var stack := PackedInt32Array()
	for start in range(KEY * KEY):
		if mask[start] == 0 or label[start] >= 0:
			continue
		var id: int = area.size()
		area.append(0)
		sum_x.append(0)
		stack.clear()
		stack.append(start)
		label[start] = id
		while stack.size() > 0:
			var i: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			area[id] += 1
			sum_x[id] += i % KEY
			var x: int = i % KEY
			@warning_ignore("integer_division")
			var y: int = i / KEY
			for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var nx: int = x + int(d[0])
				var ny: int = y + int(d[1])
				if nx < 0 or ny < 0 or nx >= KEY or ny >= KEY:
					continue
				var j: int = ny * KEY + nx
				if mask[j] != 0 and label[j] < 0:
					label[j] = id
					stack.append(j)
	var order: Array = range(area.size())
	order.sort_custom(func(a: int, b: int) -> bool: return area[a] > area[b])
	var big: Array = order.slice(0, mini(want, order.size()))
	big.sort_custom(func(a: int, b: int) -> bool:
		return float(sum_x[a]) / area[a] < float(sum_x[b]) / area[b])
	var out := PackedByteArray()
	out.resize(KEY * KEY)
	if part >= big.size():
		return out
	var owner := PackedInt32Array()
	owner.resize(area.size())
	for id in range(area.size()):
		var cx: float = float(sum_x[id]) / area[id]
		var best: int = 0
		var gap := INF
		for b in range(big.size()):
			var d: float = absf(cx - float(sum_x[big[b]]) / area[big[b]])
			if d < gap:
				gap = d
				best = b
		owner[id] = best
	for i in range(KEY * KEY):
		if label[i] >= 0 and owner[label[i]] == part:
			out[i] = 1
	return out


func _border_color(img: Image) -> Color:
	var acc := Color(0, 0, 0, 0)
	var n := 0
	for i in range(KEY):
		for c in [img.get_pixel(i, 0), img.get_pixel(i, KEY - 1), img.get_pixel(0, i), img.get_pixel(KEY - 1, i)]:
			acc += c
			n += 1
	return Color(acc.r / n, acc.g / n, acc.b / n)


func _despeckle(mask: PackedByteArray) -> PackedByteArray:
	var out := mask.duplicate()
	for y in range(1, KEY - 1):
		for x in range(1, KEY - 1):
			if mask[y * KEY + x] == 0:
				continue
			var n := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					n += mask[(y + dy) * KEY + x + dx]
			if n < 4:
				out[y * KEY + x] = 0
	return out


func _bbox(mask: PackedByteArray, side: int) -> Rect2i:
	var x0 := side
	var y0 := side
	var x1 := -1
	var y1 := -1
	for y in range(side):
		for x in range(side):
			if mask[y * side + x] != 0:
				x0 = mini(x0, x)
				y0 = mini(y0, y)
				x1 = maxi(x1, x)
				y1 = maxi(y1, y)
	if x1 < 0:
		return Rect2i(0, 0, 0, 0)
	return Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)


func _ref_bbox(ref: Image, col: int, s: int) -> Rect2i:
	var m := PackedByteArray()
	m.resize(T * T)
	for y in range(T):
		for x in range(T):
			m[y * T + x] = 1 if ref.get_pixel(col * T + x, s * T + y).a > 0.5 else 0
	return _bbox(m, T)


func _preview(ref: Image, stub: Image) -> Image:
	var cell: int = T * ZOOM
	var gap: int = 2 * ZOOM
	var rows: int = PLAN.size()
	var wide: int = 2 * (S * (cell + gap)) + 6 * ZOOM
	var high: int = rows * (cell + gap) + gap
	var img := Image.create(wide, high, false, Image.FORMAT_RGBA8)
	img.fill(BACK)
	for r in range(rows):
		var col: int = int(PLAN[r]["col"])
		var oy: int = gap + r * (cell + gap)
		for s in range(S):
			_blow(img, ref, col * T, s * T, s * (cell + gap), oy)
			_blow(img, stub, col * T, s * T, S * (cell + gap) + 6 * ZOOM + s * (cell + gap), oy)
	return img


func _blow(dst: Image, src: Image, sx: int, sy: int, dx: int, dy: int) -> void:
	for y in range(T * ZOOM):
		for x in range(T * ZOOM):
			@warning_ignore("integer_division")
			var c: Color = src.get_pixel(sx + x / ZOOM, sy + y / ZOOM)
			if c.a > 0.5:
				dst.set_pixel(dx + x, dy + y, Color(c.r, c.g, c.b, 1.0))
