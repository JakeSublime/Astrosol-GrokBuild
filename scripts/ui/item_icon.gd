extends RefCounted
## Slot icons are 64. texture_for(id) is that picture.
## A single-output recipe picture stays 32, a nearest half-size copy of the slot picture.
## The ice recipe pair texture stays 64 for the queue: the two tank bottles, cropped and placed closer together.
## The craft row draws that pair in a 32 box, the same size as the other recipe pictures.
## Carried item pictures load from assets/art/items. The converter picture stays in equipment.
## Procedural drawings remain the fallback, and the suit picture stays the drawn one.

const SIZE := 64
const RECIPE_SIZE := 32
const _GAS_ALPHA_CUTOFF := 16
const _GAS_PAIR_GAP := 4
const RATION_FALLBACK := Color(0.64, 0.42, 0.26, 1)
const _CONVERTER_ICON := "res://assets/art/equipment/matter converter/matter_converter_item.png"
const _GameLog := preload("res://scripts/debug/game_log.gd")
const _TerrainSetup := preload("res://scripts/world/terrain_setup.gd")

static var _cache: Dictionary = {}
static var _recipe_cache: Dictionary = {}
static var _pictures: Dictionary = {}
static var _converter_icon_logged := false
static var _item_icon_logged: Dictionary = {}
static var _item_icon_paths: Dictionary = {}
static var _gas_pair_crop_logged: Dictionary = {}


static func texture_for(id: int) -> Texture2D:
	if _cache.has(id):
		return _cache[id] as Texture2D
	var image: Image = null
	if id == MaterialDB.ID_SURVIVAL_MATTER_CONVERTER:
		image = _converter_png()
	if image == null:
		image = _carried_item_png(id)
	if image == null and _is_world_block(id):
		var src := _world_face_image(id)
		# The painted face is used whole. Do not sample a generated fleck map over a png.
		if src != null:
			image = _resized_face(src)
	if image == null:
		image = _redraw_procedural(id)
	var texture := ImageTexture.create_from_image(image)
	_cache[id] = texture
	return texture


## One picture for a recipe row and for that recipe's queue square.
## A single output kind uses that item's icon. The ice recipe uses a pair built from the oxygen and hydrogen icons.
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
			return _recipe_icon(ids[0])
		if picture.is_empty() and _is_gas_pair(ids):
			return _picture("oxygen_hydrogen")
		if not picture.is_empty():
			return _picture(picture)
		if not ids.is_empty():
			return _recipe_icon(ids[0])
	return _recipe_icon(0)


static func _is_gas_pair(ids: Array[int]) -> bool:
	return ids.size() == 2 and ids.has(MaterialDB.ID_OXYGEN) and ids.has(MaterialDB.ID_HYDROGEN)


static func _recipe_icon(id: int) -> Texture2D:
	if _recipe_cache.has(id):
		return _recipe_cache[id] as Texture2D
	var half := _half_copy(texture_for(id))
	_recipe_cache[id] = half
	return half


static func _picture(key: String) -> Texture2D:
	if _pictures.has(key):
		return _pictures[key] as Texture2D
	var slot: Image = null
	if key == "oxygen_hydrogen":
		slot = _gas_pair_from_icons()
	if slot == null:
		var image := _drawing()
		if key == "oxygen_hydrogen":
			_draw_gas_pair(image)
		slot = _as_slot(image)
	# The ice pair stays 64. Every other picture key keeps the 32 half-size copy.
	var kept := slot
	if key != "oxygen_hydrogen":
		kept = slot.duplicate()
		kept.resize(RECIPE_SIZE, RECIPE_SIZE, Image.INTERPOLATE_NEAREST)
	var texture := ImageTexture.create_from_image(kept)
	_pictures[key] = texture
	return texture


## Crop each tank to the drawn bottle, scale those crops up, and center them on the 64 canvas.
static func _gas_pair_from_icons() -> Image:
	var oxygen := _carried_item_png(MaterialDB.ID_OXYGEN)
	var hydrogen := _carried_item_png(MaterialDB.ID_HYDROGEN)
	if oxygen == null or hydrogen == null:
		return null
	var left := _crop_drawn_pixels(oxygen, "oxygen")
	var right := _crop_drawn_pixels(hydrogen, "hydrogen")
	if left == null or right == null:
		return null
	var draw := _gas_pair_draw_size(left.get_width(), left.get_height(), right.get_width(), right.get_height())
	left.resize(draw.x, draw.y, Image.INTERPOLATE_NEAREST)
	right.resize(draw.z, draw.w, Image.INTERPOLATE_NEAREST)
	var slot := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	slot.fill(Color(0, 0, 0, 0))
	var total_w := draw.x + _GAS_PAIR_GAP + draw.z
	var total_h := maxi(draw.y, draw.w)
	var origin_x := int((SIZE - total_w) / 2.0)
	var origin_y := int((SIZE - total_h) / 2.0)
	var right_x := origin_x + draw.x + _GAS_PAIR_GAP
	var left_y := origin_y + int((total_h - draw.y) / 2.0)
	var right_y := origin_y + int((total_h - draw.w) / 2.0)
	slot.blit_rect(left, Rect2i(0, 0, draw.x, draw.y), Vector2i(origin_x, left_y))
	slot.blit_rect(right, Rect2i(0, 0, draw.z, draw.w), Vector2i(right_x, right_y))
	return slot


static func _crop_drawn_pixels(image: Image, tank: String) -> Image:
	var bounds := _drawn_pixel_bounds(image)
	if bounds.size.x < 1 or bounds.size.y < 1:
		_log_gas_pair_crop(tank)
		return null
	return image.get_region(bounds)


static func _drawn_pixel_bounds(image: Image) -> Rect2i:
	var width := image.get_width()
	var height := image.get_height()
	var min_x := width
	var min_y := height
	var max_x := -1
	var max_y := -1
	for y in height:
		for x in width:
			if int(round(image.get_pixel(x, y).a * 255.0)) <= _GAS_ALPHA_CUTOFF:
				continue
			min_x = mini(min_x, x)
			min_y = mini(min_y, y)
			max_x = maxi(max_x, x)
			max_y = maxi(max_y, y)
	if max_x < min_x or max_y < min_y:
		return Rect2i()
	return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)


## Full 64 height when both bottles and the gap fit. Otherwise the largest integer height that fits.
static func _gas_pair_draw_size(lw: int, lh: int, rw: int, rh: int) -> Vector4i:
	var tall := maxi(1, maxi(lh, rh))
	var target := SIZE
	while target >= 1:
		var slh := maxi(1, int(round(float(lh) * float(target) / float(tall))))
		var srh := maxi(1, int(round(float(rh) * float(target) / float(tall))))
		if lh == tall:
			slh = target
		if rh == tall:
			srh = target
		var slw := maxi(1, int(round(float(lw) * float(slh) / float(maxi(1, lh)))))
		var srw := maxi(1, int(round(float(rw) * float(srh) / float(maxi(1, rh)))))
		if slw + _GAS_PAIR_GAP + srw <= SIZE and slh <= SIZE and srh <= SIZE:
			return Vector4i(slw, slh, srw, srh)
		target -= 1
	return Vector4i(1, 1, 1, 1)


static func _log_gas_pair_crop(tank: String) -> void:
	if _gas_pair_crop_logged.has(tank):
		return
	_gas_pair_crop_logged[tank] = true
	var message := "ItemIcon gas pair: the %s tank icon has no drawn pixels above the alpha cutoff. Falling back to the drawn pair." % tank
	push_warning(message)
	_GameLog.append_line(message)


static func _drawing() -> Image:
	var image := Image.create(RECIPE_SIZE, RECIPE_SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	return image


## Existing 32 picture, nearest-doubled so every original pixel is a 2x2 block.
static func _as_slot(image: Image) -> Image:
	var slot := image.duplicate()
	if slot.get_width() != SIZE or slot.get_height() != SIZE:
		slot.resize(SIZE, SIZE, Image.INTERPOLATE_NEAREST)
	return slot


static func _half_copy(texture: Texture2D) -> Texture2D:
	if texture == null:
		return texture
	var image := texture.get_image()
	if image == null or image.is_empty():
		return texture
	var copy := image.duplicate()
	if copy.get_width() != RECIPE_SIZE or copy.get_height() != RECIPE_SIZE:
		copy.resize(RECIPE_SIZE, RECIPE_SIZE, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(copy)


static func _redraw_procedural(id: int) -> Image:
	var image := _drawing()
	if id == MaterialDB.ID_OXYGEN:
		_draw_bottle(image, Color(0.62, 0.84, 0.94, 1), Color(0, 0, 0, 0), -1)
	elif id == MaterialDB.ID_HYDROGEN:
		_draw_bottle(image, Color(0.94, 0.95, 0.96, 1), Color(0, 0, 0, 0), -1)
	elif id == MaterialDB.ID_WATER:
		_draw_bottle(image, Color(0.78, 0.86, 0.9, 1), Color(0.22, 0.48, 0.88, 1), 20)
	elif id == MaterialDB.ID_ELECTROLYTE:
		_draw_flask(image, _ink(MaterialDB.color_of(id), Color(0.46, 0.74, 0.28, 1)))
	elif id == MaterialDB.ID_REGOLITH_SAND:
		_draw_regolith_sand(image, _ink(MaterialDB.color_of(id), Color(0.68, 0.62, 0.52, 1)))
	elif id == MaterialDB.ID_BASALT_SAND:
		_draw_basalt_sand(image, _ink(MaterialDB.color_of(id), Color(0.38, 0.38, 0.42, 1)))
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
	else:
		_draw_cube(image, _ink(MaterialDB.color_of(id), Color(0.48, 0.5, 0.48, 1)))
	return _as_slot(image)


static func _converter_png() -> Image:
	return _load_slot_png(_CONVERTER_ICON, true)


static func _carried_item_png(id: int) -> Image:
	var path := _item_icon_path(id)
	if path.is_empty():
		return null
	return _load_slot_png(path, false)


static func _item_icon_path(id: int) -> String:
	if _item_icon_paths.is_empty():
		_item_icon_paths = {
			MaterialDB.ID_ALUMINUM_INGOT: "res://assets/art/items/ingots/aluminum_ingot/aluminum_ingot_item.png",
			MaterialDB.ID_COPPER_INGOT: "res://assets/art/items/ingots/copper_ingot/copper_ingot_item.png",
			MaterialDB.ID_IRON_INGOT: "res://assets/art/items/ingots/iron_ingot/iron_ingot_item.png",
			MaterialDB.ID_OXYGEN: "res://assets/art/items/rechargers/oxygen/oxygen_item.png",
			MaterialDB.ID_HYDROGEN: "res://assets/art/items/rechargers/hydrogen/hydrogen_item.png",
			MaterialDB.ID_BASIC_SUIT_RECHARGER: "res://assets/art/items/rechargers/basic_suit_recharger/basic_suit_recharger_item.png",
			MaterialDB.ID_REGOLITH_SAND: "res://assets/art/items/sands/regolith_sand/regolith_sand_item.png",
			MaterialDB.ID_BASALT_SAND: "res://assets/art/items/sands/basalt_sand/basalt_sand_item.png",
			MaterialDB.ID_WATER: "res://assets/art/items/supplies/water/water_item.png",
			MaterialDB.ID_ELECTROLYTE: "res://assets/art/items/supplies/electrolyte/electrolyte_item.png",
			MaterialDB.ID_EMERGENCY_RATION: "res://assets/art/items/supplies/emergency_ration/emergency_ration_item.png",
		}
	if not _item_icon_paths.has(id):
		return ""
	return str(_item_icon_paths[id])


static func _load_slot_png(path: String, converter: bool) -> Image:
	var image := Image.new()
	var err := image.load(path)
	if err != OK or image.get_width() < 1 or image.get_height() < 1:
		var reason := error_string(err) if err != OK else "the image is empty"
		if converter:
			_log_converter_icon_failure(reason)
		else:
			_log_item_icon_failure(path, reason)
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	if image.get_width() != SIZE or image.get_height() != SIZE:
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return image


static func _log_converter_icon_failure(reason: String) -> void:
	if _converter_icon_logged:
		return
	_converter_icon_logged = true
	var message := "ItemIcon converter png: failed to load %s because %s. Falling back to the drawn converter." % [_CONVERTER_ICON, reason]
	push_warning(message)
	_GameLog.append_line(message)


static func _log_item_icon_failure(path: String, reason: String) -> void:
	if _item_icon_logged.has(path):
		return
	_item_icon_logged[path] = true
	var message := "ItemIcon item png: failed to load %s because %s. Falling back to the drawn icon." % [path, reason]
	push_warning(message)
	_GameLog.append_line(message)


static func _resized_face(src: Image) -> Image:
	var copy := src.duplicate()
	if copy.get_format() != Image.FORMAT_RGBA8:
		copy.convert(Image.FORMAT_RGBA8)
	if copy.get_width() != SIZE or copy.get_height() != SIZE:
		copy.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return copy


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
	if x < 0 or y < 0 or x >= image.get_width() or y >= image.get_height() or color.a <= 0.0:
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


static func _hash01(x: int, y: int) -> float:
	var n := (x * 53 + y * 97 + 11) * 13
	return float(absi(n % 100)) / 99.0


static func _sand_grain(x: int, y: int, dark: Color, mid: Color, light: Color, fleck: Color, rocky: bool) -> Color:
	var n := _hash01(x, y)
	if rocky:
		if n > 0.9:
			return fleck
		if n > 0.74:
			return light
		if n > 0.42:
			return dark
		return mid
	if n > 0.88:
		return fleck
	if n > 0.62:
		return light
	if n > 0.36:
		return dark
	return mid


## Wide low dune. Specks stay near the tan material color.
static func _draw_regolith_sand(image: Image, sand: Color) -> void:
	var dark := _mul(sand, 0.74)
	var light := _mul(sand, 1.18)
	var fleck := _mul(sand, 1.36)
	_hline(image, 3, 29, 29, _mul(sand, 0.42))
	for y in range(20, 29):
		var t := float(28 - y) / 8.0
		var half := int(round(12.0 * sqrt(maxf(0.0, 1.0 - t * t))))
		for x in range(16 - half, 17 + half):
			_px(image, x, y, _sand_grain(x, y, dark, sand, light, fleck, false))
	for y in range(16, 24):
		var t := float(23 - y) / 7.0
		var half := int(round(5.0 * sqrt(maxf(0.0, 1.0 - t * t))))
		for x in range(11 - half, 12 + half):
			_px(image, x, y, _sand_grain(x, y, dark, sand, light, fleck, false))


## Steep jagged heap. Dark grains and a few pale chips, not a tinted copy of the dune.
static func _draw_basalt_sand(image: Image, sand: Color) -> void:
	var dark := _mul(sand, 0.42)
	var chip := _mul(sand, 1.45)
	var pale := Color(
		clampf(sand.r + 0.34, 0.0, 1.0),
		clampf(sand.g + 0.34, 0.0, 1.0),
		clampf(sand.b + 0.36, 0.0, 1.0),
		1.0
	)
	_hline(image, 7, 27, 29, _mul(sand, 0.32))
	var cx := 18
	for y in range(11, 29):
		var t := float(y - 11) / 17.0
		var half := int(round(lerpf(1.0, 7.0, t)))
		for x in range(cx - half, cx + half + 1):
			if absi(x - cx) == half and _hash01(x, y) > 0.55:
				continue
			_px(image, x, y, _sand_grain(x, y, dark, sand, chip, pale, true))
	for y in range(22, 29):
		var t := float(y - 22) / 6.0
		var half := int(round(lerpf(1.0, 4.0, t)))
		for x in range(9 - half, 10 + half):
			_px(image, x, y, _sand_grain(x + 4, y, dark, sand, chip, pale, true))


static func _draw_bar(image: Image, metal: Color) -> void:
	var outline := _mul(metal, 0.28)
	var shade := _mul(metal, 0.46)
	var side := _mul(metal, 0.64)
	var bevel := _mul(metal, 1.16)
	var hi := metal.lerp(Color(1, 1, 1, 1), 0.58)
	for y in range(14, 25):
		var inset := 0
		if y == 14:
			inset = 2
		elif y == 15:
			inset = 1
		for x in range(5 + inset, 27 - inset):
			var color := metal
			if y == 14:
				color = hi
			elif y == 15:
				color = bevel
			elif x >= 24:
				color = side
			elif x <= 7:
				color = bevel
			elif y >= 23:
				color = shade
			if x == 5 + inset or x == 26 - inset or y == 24:
				color = outline
			_px(image, x, y, color)
	for y in range(16, 24):
		_px(image, 26, y, shade)
		_px(image, 27, y, outline)


static func _draw_battery(image: Image, tint: Color) -> void:
	var body := Color(0.16, 0.18, 0.16, 1)
	var metal := Color(0.78, 0.8, 0.74, 1)
	var charge := _mul(tint, 1.05)
	_rect(image, 13, 4, 6, 4, _mul(metal, 0.7))
	_rect(image, 14, 5, 4, 2, metal)
	_rect(image, 9, 8, 14, 19, _mul(body, 1.4))
	_rect(image, 10, 9, 12, 17, body)
	_rect(image, 12, 12, 8, 9, charge)
	_rect(image, 11, 23, 10, 2, _mul(charge, 0.7))
	_draw_bolt(image, Color(1.0, 0.97, 0.72, 1))


static func _draw_bolt(image: Image, bolt: Color) -> void:
	var core := bolt.lerp(Color(1, 1, 1, 1), 0.78)
	# Four segments: down-left, back right, down-left, down-right.
	var pts: Array[Vector2i] = [
		Vector2i(18, 12),
		Vector2i(13, 15),
		Vector2i(18, 16),
		Vector2i(13, 19),
		Vector2i(17, 21),
	]
	for i in range(pts.size() - 1):
		_thick_segment(image, pts[i], pts[i + 1], bolt, core)


static func _thick_segment(image: Image, a: Vector2i, b: Vector2i, edge: Color, core: Color) -> void:
	var x0 := a.x
	var y0 := a.y
	var x1 := b.x
	var y1 := b.y
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var guard := 0
	while guard < 40:
		guard += 1
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				if absi(ox) + absi(oy) <= 1:
					_px(image, x0 + ox, y0 + oy, edge)
		_px(image, x0, y0, core)
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy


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
