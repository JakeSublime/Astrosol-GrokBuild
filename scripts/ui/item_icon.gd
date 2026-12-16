extends RefCounted
## 32px inventory pictures. texture_for(id) is the only entry point; results are cached.

const SIZE := 32
const RATION_FALLBACK := Color(0.64, 0.42, 0.26, 1)

static var _cache: Dictionary = {}


static func texture_for(id: int) -> Texture2D:
	if _cache.has(id):
		return _cache[id] as Texture2D
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	if id == MaterialDB.ID_OXYGEN:
		_draw_bottle(image, Color(0.62, 0.84, 0.94, 1), Color(0, 0, 0, 0), -1)
	elif id == MaterialDB.ID_HYDROGEN:
		_draw_bottle(image, Color(0.94, 0.95, 0.96, 1), Color(0, 0, 0, 0), -1)
	elif id == MaterialDB.ID_WATER:
		_draw_bottle(image, Color(0.78, 0.86, 0.9, 1), Color(0.22, 0.48, 0.88, 1), 20)
	elif id == MaterialDB.ID_ELECTROLYTE:
		_draw_flask(image, _ink(MaterialDB.color_of(id), Color(0.46, 0.74, 0.28, 1)))
	elif id == MaterialDB.ID_REGOLITH_SAND or id == MaterialDB.ID_BASALT_SAND:
		_draw_pile(image, _ink(MaterialDB.color_of(id), Color(0.62, 0.56, 0.46, 1)))
	elif id == MaterialDB.ID_COPPER_INGOT or id == MaterialDB.ID_IRON_INGOT or id == MaterialDB.ID_ALUMINUM_INGOT:
		_draw_bar(image, _ink(MaterialDB.color_of(id), Color(0.72, 0.74, 0.76, 1)))
	elif id == MaterialDB.ID_BASIC_SUIT_RECHARGER:
		_draw_battery(image, _ink(MaterialDB.color_of(id), Color(0.45, 0.62, 0.38, 1)))
	elif _is_emergency_ration(id):
		_draw_ration(image, _ration_color(id))
	else:
		_draw_cube(image, _ink(MaterialDB.color_of(id), Color(0.48, 0.5, 0.48, 1)))
	var texture := ImageTexture.create_from_image(image)
	_cache[id] = texture
	return texture


static func _is_emergency_ration(id: int) -> bool:
	# The constant is preferred once MaterialDB defines it. A missing constant must not be read.
	if not ("ID_EMERGENCY_RATION" in MaterialDB):
		return false
	return id == int(MaterialDB.ID_EMERGENCY_RATION)


static func _ration_color(id: int) -> Color:
	if not _is_emergency_ration(id):
		return RATION_FALLBACK
	return _ink(MaterialDB.color_of(id), RATION_FALLBACK)


static func _ink(color: Color, fallback: Color) -> Color:
	if color.a <= 0.01:
		return fallback
	return Color(color.r, color.g, color.b, 1.0)


static func _mul(color: Color, scale: float) -> Color:
	return Color(
		clampf(color.r * scale, 0.0, 1.0),
		clampf(color.g * scale, 0.0, 1.0),
		clampf(color.b * scale, 0.0, 1.0),
		1.0
	)


static func _px(image: Image, x: int, y: int, color: Color) -> void:
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE or color.a <= 0.0:
		return
	image.set_pixel(x, y, color)


static func _rect(image: Image, x: int, y: int, w: int, h: int, color: Color) -> void:
	for yy in h:
		for xx in w:
			_px(image, x + xx, y + yy, color)


static func _hline(image: Image, x0: int, x1: int, y: int, color: Color) -> void:
	var left := mini(x0, x1)
	var right := maxi(x0, x1)
	for x in range(left, right + 1):
		_px(image, x, y, color)


static func _draw_cube(image: Image, base: Color) -> void:
	var front := _mul(base, 0.8)
	var top := _mul(base, 1.22)
	var side := _mul(base, 0.5)
	var edge := _mul(base, 0.28)
	var x0 := 6
	var y0 := 12
	var w := 14
	var h := 14
	var depth := 5
	for z in range(1, depth + 1):
		for x in w:
			var face := top
			if x == 0 or x == w - 1:
				face = edge
			_px(image, x0 + x + z, y0 - z, face)
	for z in range(1, depth + 1):
		for y in range(1, h):
			var face := side
			if y == h - 1:
				face = edge
			_px(image, x0 + w - 1 + z, y0 + y - z, face)
	for y in h:
		for x in w:
			var face := front
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				face = edge
			elif x <= 2 and y <= 3:
				face = _mul(base, 1.02)
			_px(image, x0 + x, y0 + y, face)


static func _draw_bottle(image: Image, glass: Color, liquid: Color, liquid_top: int) -> void:
	var outline := _mul(glass, 0.28)
	var cap := Color(0.42, 0.34, 0.24, 1)
	var highlight := _mul(glass, 1.28)
	_rect(image, 12, 4, 8, 3, cap)
	_rect(image, 13, 5, 6, 1, _mul(cap, 1.35))
	_rect(image, 14, 7, 4, 6, outline)
	_rect(image, 15, 7, 2, 6, glass)
	_rect(image, 10, 12, 12, 16, outline)
	_rect(image, 11, 13, 10, 14, glass)
	_px(image, 11, 13, outline)
	_px(image, 20, 13, outline)
	if liquid.a > 0.0 and liquid_top >= 0:
		var top := clampi(liquid_top, 13, 26)
		_rect(image, 11, top, 10, 27 - top, liquid)
		_rect(image, 11, top, 10, 1, _mul(liquid, 0.72))
		_rect(image, 11, 25, 10, 2, _mul(liquid, 0.78))
	else:
		_rect(image, 11, 25, 10, 2, _mul(glass, 0.72))
	_rect(image, 12, 15, 1, 8, highlight)


static func _draw_flask(image: Image, juice: Color) -> void:
	var glass := Color(0.86, 0.92, 0.84, 1)
	var outline := _mul(juice, 0.32)
	_rect(image, 14, 3, 4, 3, outline)
	_rect(image, 15, 4, 2, 1, glass)
	_rect(image, 14, 6, 4, 6, outline)
	_rect(image, 15, 6, 2, 6, glass)
	for y in range(12, 29):
		var t := float(y - 12) / 16.0
		var half := 2 + int(round(t * 9.0))
		_hline(image, 16 - half, 16 + half, y, outline)
		if half > 1:
			var fill := glass
			if y >= 18:
				fill = juice if y > 18 else _mul(juice, 0.7)
			if y >= 26:
				fill = _mul(juice, 0.72)
			_hline(image, 17 - half, 15 + half, y, fill)
	_rect(image, 14, 16, 1, 6, _mul(glass, 1.2))


static func _draw_pile(image: Image, sand: Color) -> void:
	var base_y := 27
	var height := 14
	var max_half := 11
	for y in range(base_y - height, base_y + 1):
		var dy := float(base_y - y) / float(height)
		var half := int(round(float(max_half) * sqrt(maxf(0.0, 1.0 - dy * dy))))
		for x in range(16 - half, 17 + half):
			var grain := _grain(x, y)
			var scale := 0.72 + grain * 0.5
			if y > base_y - 3:
				scale *= 0.78
			_px(image, x, y, _mul(sand, scale))
	_hline(image, 6, 26, 28, _mul(sand, 0.45))


static func _grain(x: int, y: int) -> float:
	var n := (x * 17 + y * 31) * 13
	return float(absi(n % 7)) / 6.0


static func _draw_bar(image: Image, metal: Color) -> void:
	var edge := _mul(metal, 0.35)
	var shine := _mul(metal, 1.35)
	var shade := _mul(metal, 0.62)
	for y in range(14, 19):
		var shift := y - 14
		_hline(image, 7 + shift, 22 + shift, y, edge)
		_hline(image, 8 + shift, 21 + shift, y, shine if y <= 15 else _mul(metal, 1.05))
	for y in range(19, 26):
		_hline(image, 7, 22, y, edge)
		var face := metal if y < 24 else shade
		_hline(image, 8, 21, y, face)
	for y in range(19, 26):
		var shift := y - 19
		_px(image, 23 + mini(shift, 4), y - mini(shift, 4), shade)
		_px(image, 24 + mini(shift, 4), y - mini(shift, 4), edge)


static func _draw_battery(image: Image, tint: Color) -> void:
	var body := Color(0.16, 0.18, 0.16, 1)
	var metal := Color(0.78, 0.8, 0.74, 1)
	var charge := _mul(tint, 1.05)
	_rect(image, 13, 4, 6, 4, _mul(metal, 0.7))
	_rect(image, 14, 5, 4, 2, metal)
	_rect(image, 9, 8, 14, 19, _mul(body, 1.4))
	_rect(image, 10, 9, 12, 17, body)
	_rect(image, 12, 12, 8, 9, charge)
	_rect(image, 15, 13, 2, 6, metal)
	_rect(image, 13, 15, 6, 2, metal)
	_rect(image, 11, 23, 10, 2, _mul(charge, 0.7))


static func _draw_ration(image: Image, wrap: Color) -> void:
	var edge := _mul(wrap, 0.4)
	var band := Color(0.93, 0.9, 0.8, 1)
	var fold := _mul(wrap, 0.62)
	_rect(image, 5, 12, 22, 11, edge)
	_rect(image, 6, 13, 20, 9, wrap)
	_rect(image, 5, 14, 3, 7, fold)
	_rect(image, 24, 14, 3, 7, fold)
	_rect(image, 11, 15, 10, 5, band)
	_rect(image, 15, 15, 1, 5, edge)
	for i in 6:
		_px(image, 8 + i, 14 + (i % 2), band)
		_px(image, 18 + i, 19 - (i % 2), band)
	_hline(image, 8, 23, 21, edge)
