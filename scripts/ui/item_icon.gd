extends RefCounted
## 32px inventory pictures. texture_for(id) and texture_for_recipe(recipe) are the entry points.

const SIZE := 32
const RATION_FALLBACK := Color(0.64, 0.42, 0.26, 1)
const _TerrainSetup := preload("res://scripts/world/terrain_setup.gd")

static var _cache: Dictionary = {}
static var _pictures: Dictionary = {}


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
	elif id == MaterialDB.ID_SURVIVAL_SUIT:
		_draw_suit(image)
	elif id == MaterialDB.ID_SURVIVAL_MATTER_CONVERTER:
		_draw_converter(image)
	elif _is_emergency_ration(id):
		_draw_ration(image, _ration_color(id))
	elif _is_world_block(id):
		var src := _world_face_image(id)
		if src == null:
			_draw_cube(image, _ink(MaterialDB.color_of(id), Color(0.48, 0.5, 0.48, 1)))
			return ImageTexture.create_from_image(image)
		_draw_albedo_cube(image, src)
	else:
		_draw_cube(image, _ink(MaterialDB.color_of(id), Color(0.48, 0.5, 0.48, 1)))
	var texture := ImageTexture.create_from_image(image)
	_cache[id] = texture
	return texture


## One picture for a recipe row and for that recipe's queue square.
## A single output kind uses that item's icon. Oxygen and hydrogen share one pair picture.
static func texture_for_recipe(recipe: Dictionary) -> Texture2D:
	var picture := str(recipe.get("picture", ""))
	if picture == "oxygen_hydrogen":
		return _picture(picture)
	var outputs: Variant = recipe.get("outputs", {})
	if outputs is Dictionary:
		var ids: Array[int] = []
		for key in (outputs as Dictionary).keys():
			if int((outputs as Dictionary)[key]) > 0:
				ids.append(int(key))
		ids.sort()
		if ids.size() == 1:
			return texture_for(ids[0])
		if picture.is_empty() and _is_gas_pair(ids):
			return _picture("oxygen_hydrogen")
		if not picture.is_empty():
			return _picture(picture)
		if not ids.is_empty():
			return texture_for(ids[0])
	return texture_for(0)


static func _is_gas_pair(ids: Array[int]) -> bool:
	return ids.size() == 2 and ids.has(MaterialDB.ID_OXYGEN) and ids.has(MaterialDB.ID_HYDROGEN)


static func _picture(key: String) -> Texture2D:
	if _pictures.has(key):
		return _pictures[key] as Texture2D
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	if key == "oxygen_hydrogen":
		_draw_gas_pair(image)
	var texture := ImageTexture.create_from_image(image)
	_pictures[key] = texture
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


static func _is_world_block(id: int) -> bool:
	# Voxel models stop at bedrock. Later ids are carried items with their own pictures.
	return id > MaterialDB.ID_AIR and id < MaterialDB.model_count()


static func _world_face_image(id: int) -> Image:
	var face: Texture2D = _TerrainSetup.face_texture(id)
	if face == null:
		return null
	var src := face.get_image()
	if src == null or src.is_empty():
		return null
	return src


static func _albedo_texel(src: Image, u: float, v: float) -> Color:
	var width := src.get_width()
	var height := src.get_height()
	if width <= 0 or height <= 0:
		return Color(0.48, 0.5, 0.48, 1)
	var x := clampi(int(round(clampf(u, 0.0, 1.0) * float(width - 1))), 0, width - 1)
	var y := clampi(int(round(clampf(v, 0.0, 1.0) * float(height - 1))), 0, height - 1)
	var color := src.get_pixel(x, y)
	return Color(color.r, color.g, color.b, 1.0)


static func _draw_albedo_cube(image: Image, src: Image) -> void:
	var x0 := 6
	var y0 := 12
	var w := 14
	var h := 14
	var depth := 5
	for z in range(1, depth + 1):
		for x in w:
			var texel := _albedo_texel(src, float(x) / float(w - 1), float(z) / float(depth))
			var face := _mul(texel, 1.22)
			if x == 0 or x == w - 1:
				face = _mul(texel, 0.28)
			_px(image, x0 + x + z, y0 - z, face)
	for z in range(1, depth + 1):
		for y in range(1, h):
			var texel := _albedo_texel(src, float(z) / float(depth), float(y) / float(h - 1))
			var face := _mul(texel, 0.5)
			if y == h - 1:
				face = _mul(texel, 0.28)
			_px(image, x0 + w - 1 + z, y0 + y - z, face)
	for y in h:
		for x in w:
			var texel := _albedo_texel(src, float(x) / float(w - 1), float(y) / float(h - 1))
			var face := _mul(texel, 0.8)
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				face = _mul(texel, 0.28)
			_px(image, x0 + x, y0 + y, face)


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
	_draw_bolt(image, Color(0.98, 0.94, 0.62, 1))
	_rect(image, 11, 23, 10, 2, _mul(charge, 0.7))


static func _draw_bolt(image: Image, bolt: Color) -> void:
	var shade := _mul(bolt, 0.72)
	# Jagged diagonal. A cross would read as a plus.
	_hline(image, 17, 19, 11, bolt)
	_hline(image, 16, 18, 12, bolt)
	_hline(image, 15, 17, 13, shade)
	_hline(image, 13, 18, 14, bolt)
	_hline(image, 13, 16, 15, bolt)
	_hline(image, 14, 16, 16, shade)
	_hline(image, 15, 17, 17, bolt)
	_hline(image, 16, 18, 18, bolt)
	_hline(image, 17, 18, 19, shade)


static func _draw_suit(image: Image) -> void:
	var cloth := Color(0.24, 0.28, 0.32, 1)
	var plate := Color(0.68, 0.72, 0.76, 1)
	var dark := Color(0.08, 0.09, 0.11, 1)
	var visor := Color(0.32, 0.78, 0.9, 1)
	var visor_hi := Color(0.82, 0.96, 1.0, 1)
	var trim := Color(0.78, 0.46, 0.24, 1)
	_ellipse(image, 16, 22, 6, 7, cloth, dark)
	_ellipse(image, 8, 17, 4, 3, plate, dark)
	_ellipse(image, 24, 17, 4, 3, plate, dark)
	_rect(image, 14, 13, 4, 3, dark)
	_ellipse(image, 16, 8, 6, 5, plate, dark)
	_ellipse(image, 16, 9, 4, 2, visor, Color(0, 0, 0, 0))
	_hline(image, 14, 16, 8, visor_hi)
	_rect(image, 15, 18, 2, 5, visor)
	_px(image, 15, 18, visor_hi)
	_rect(image, 12, 19, 1, 6, trim)


static func _draw_converter(image: Image) -> void:
	var body := Color(0.22, 0.24, 0.27, 1)
	var metal := Color(0.7, 0.74, 0.76, 1)
	var dark := Color(0.08, 0.09, 0.1, 1)
	var plasma := Color(0.4, 0.86, 1.0, 1)
	var core := Color(0.9, 0.98, 1.0, 1)
	# Grip under the housing so the silhouette is a tool, not a block.
	_rect(image, 6, 18, 7, 10, dark)
	_rect(image, 7, 19, 5, 8, body)
	_rect(image, 8, 20, 1, 6, metal)
	# Short body and barrel, muzzle to the right.
	_rect(image, 5, 12, 14, 8, dark)
	_rect(image, 6, 13, 12, 6, metal)
	_rect(image, 17, 14, 8, 5, dark)
	_rect(image, 18, 15, 6, 3, body)
	_hline(image, 8, 20, 16, plasma)
	_rect(image, 24, 13, 5, 7, plasma)
	_rect(image, 27, 15, 2, 3, core)
	_px(image, 30, 16, core)


static func _draw_gas_pair(image: Image) -> void:
	_draw_mini_bottle(image, 1, Color(0.62, 0.84, 0.94, 1), Color(0.35, 0.7, 0.9, 1), 18)
	_draw_mini_bottle(image, 17, Color(0.94, 0.95, 0.96, 1), Color(0, 0, 0, 0), -1)


static func _draw_mini_bottle(image: Image, ox: int, glass: Color, liquid: Color, liquid_top: int) -> void:
	var outline := _mul(glass, 0.28)
	var cap := Color(0.42, 0.34, 0.24, 1)
	var highlight := _mul(glass, 1.28)
	_rect(image, ox + 4, 3, 6, 3, cap)
	_rect(image, ox + 5, 4, 4, 1, _mul(cap, 1.3))
	_rect(image, ox + 5, 6, 4, 4, outline)
	_rect(image, ox + 6, 6, 2, 4, glass)
	_rect(image, ox + 2, 10, 10, 16, outline)
	_rect(image, ox + 3, 11, 8, 14, glass)
	if liquid.a > 0.0 and liquid_top >= 0:
		var top := clampi(liquid_top, 11, 24)
		_rect(image, ox + 3, top, 8, 25 - top, liquid)
	_rect(image, ox + 4, 14, 1, 7, highlight)


static func _ellipse(image: Image, cx: int, cy: int, rx: int, ry: int, fill: Color, edge: Color) -> void:
	if rx <= 0 or ry <= 0:
		return
	for y in range(cy - ry, cy + ry + 1):
		for x in range(cx - rx, cx + rx + 1):
			var nx := float(x - cx) / float(rx)
			var ny := float(y - cy) / float(ry)
			var dist := nx * nx + ny * ny
			if dist > 1.0:
				continue
			_px(image, x, y, edge if dist > 0.78 else fill)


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
