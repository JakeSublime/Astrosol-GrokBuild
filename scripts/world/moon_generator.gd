@tool
extends VoxelGeneratorScript

# Material ids match MaterialDB. These stay integer literals so generation does not
# call autoload singletons: the voxel worker thread may run before MaterialDB exists.
const AIR := 0 # MaterialDB.ID_AIR
const REGOLITH := 1 # MaterialDB.ID_REGOLITH
const BASALT := 2 # MaterialDB.ID_BASALT
const ICE := 3 # MaterialDB.ID_ICE
const IRON := 4 # MaterialDB.ID_IRON
const COPPER := 5 # MaterialDB.ID_COPPER
const BAUXITE := 6 # MaterialDB.ID_BAUXITE
const GOLD := 7 # MaterialDB.ID_GOLD
const URANINITE := 8 # MaterialDB.ID_URANINITE
const ILMENITE := 9 # MaterialDB.ID_ILMENITE
const SILICA := 10 # MaterialDB.ID_SILICA
const NICKEL := 11 # MaterialDB.ID_NICKEL
const CRYSTAL := 12 # MaterialDB.ID_CRYSTAL
const GABBRO := 13 # MaterialDB.ID_GABBRO
const PERIDOTITE := 14 # MaterialDB.ID_PERIDOTITE
const BEDROCK := 15 # MaterialDB.ID_BEDROCK

# Copied from Balance on the main thread in _init. Workers only read these.
const _SessionCache := preload("res://scripts/world/session_cache.gd")

var _cache = null
var _column_depth := 150
var _bedrock_thickness := 6
var _regolith_depth := 3
var _basalt_depth := 40
var _gabbro_depth := 90
var _crater_depth_scale := 0.50
var _crater_min_depth := 2.5
var _hill_amplitude := 3.0
var _world_seed := 0
var _tiers: Array[Dictionary] = []
var _ore_curves: Array = []
# Main thread writes these. Workers only read them. Not guarded by the cache mutex.
var _view_ready := false
var _view_center := Vector3.ZERO
var _view_half := 0


func _init() -> void:
	_copy_balance()


## Terrain setup passes the seed after Balance.world_seed is resolved. Workers only read it.
## The cache opens here, on the main thread, before this generator is attached to the terrain.
func set_world_seed(world_seed: int) -> void:
	_world_seed = world_seed
	var cache := _SessionCache.new()
	if cache.open_session(world_seed):
		_cache = cache


# VoxelMesherBlocky builds cubes from CHANNEL_TYPE ids. An SDF channel is for
# smooth meshers and cannot carry these discrete material ids.
func _get_used_channels_mask() -> int:
	return VoxelBuffer.CHANNEL_TYPE_BIT


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if _cache != null and _cache.try_restore(out_buffer, origin_in_voxels, lod):
		# Restored rock still fills mesher padding. Cap outside the loaded box, and do not store the air.
		_cap_outside_view(out_buffer, origin_in_voxels, lod)
		return
	var step := 1 << lod
	var size := out_buffer.get_size()
	var channel := VoxelBuffer.CHANNEL_TYPE
	var bedrock_top := _bedrock_thickness
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var surface := surface_height(wx, wz)
			var ice_top := (surface <= _hill_height(wx, wz) - 4) and (_hash2(wx, wz + 101) % 3 == 0)
			for y in size.y:
				var wy := origin_in_voxels.y + y * step
				var id := AIR
				# Bedrock is a flat floor. Craters are clamped in surface_height, and this
				# branch never writes air, ore, or a crater through it.
				if wy >= 0 and wy < bedrock_top:
					id = BEDROCK
				elif wy >= bedrock_top and wy < surface:
					id = _solid_id(wx, wy, wz, surface, ice_top)
				out_buffer.set_voxel(id, x, y, z, channel)
	if _cache != null:
		_cache.store_type_channel(origin_in_voxels, lod, out_buffer)
	# Store the real column first. Air outside the loaded box is only for this mesher pass.
	_cap_outside_view(out_buffer, origin_in_voxels, lod)


## Viewer world position and the loaded box half-extent, in voxels. Main thread only.
func set_loaded_view(center: Vector3, half_extent: int) -> void:
	_view_center = center
	_view_half = half_extent
	_view_ready = true


# The outer layer of the buffer, past the loaded view box, becomes air so the
# outer face is not deleted when the neighbor chunk is unloaded. The core of the
# block stays as generated. Outside means abs(world - viewer) > half on x, y, or z.
func _cap_outside_view(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if not _view_ready:
		return
	var center := _view_center
	var half := float(_view_half)
	var step := 1 << lod
	var size := out_buffer.get_size()
	var channel := VoxelBuffer.CHANNEL_TYPE
	var last_x := size.x - 1
	var last_y := size.y - 1
	var last_z := size.z - 1
	for z in size.z:
		var edge_z := z == 0 or z == last_z
		var wz := origin_in_voxels.z + z * step
		var outside_z := absf(float(wz) - center.z) > half
		for x in size.x:
			var edge_xz := edge_z or x == 0 or x == last_x
			var wx := origin_in_voxels.x + x * step
			var outside_xz := outside_z or absf(float(wx) - center.x) > half
			for y in size.y:
				# Only the buffer's outer layer. The core of a loaded block stays solid.
				if not edge_xz and y != 0 and y != last_y:
					continue
				var wy := origin_in_voxels.y + y * step
				if outside_xz or absf(float(wy) - center.y) > half:
					out_buffer.set_voxel(AIR, x, y, z, channel)


## Y of the first empty voxel above the solid column. Spawn on this Y.
func surface_height(x: int, z: int) -> int:
	var raw := float(_column_depth) + _hills(x, z) - _crater_drop(x, z)
	# Leave the bedrock buried. Bowls and basin floors cannot lower the surface onto it.
	return maxi(_bedrock_thickness + 1, roundi(raw))


func _copy_balance() -> void:
	_tiers = [
		{"cell": 8, "radius_min": 2, "radius_max": 4, "rarity": 0.75, "salt": 41, "flat": false, "rim": 0},
		{"cell": 14, "radius_min": 3, "radius_max": 7, "rarity": 0.90, "salt": 17, "flat": false, "rim": 0},
		{"cell": 32, "radius_min": 6, "radius_max": 15, "rarity": 0.70, "salt": 91, "flat": false, "rim": 0},
		{"cell": 96, "radius_min": 12, "radius_max": 25, "rarity": 0.22, "salt": 240, "flat": false, "rim": 0},
		{"cell": 160, "radius_min": 22, "radius_max": 40, "rarity": 0.08, "salt": 613, "flat": false, "rim": 0},
		{"cell": 360, "radius_min": 90, "radius_max": 150, "rarity": 0.12, "salt": 809, "flat": true, "rim": 10},
	]
	var balance := _balance_node()
	if balance == null:
		_ore_curves = _default_ore_curves()
		return
	_column_depth = maxi(int(balance.get("column_depth")), 8)
	_bedrock_thickness = clampi(int(balance.get("bedrock_thickness")), 1, _column_depth - 2)
	_regolith_depth = maxi(int(balance.get("regolith_depth")), 1)
	_basalt_depth = maxi(int(balance.get("basalt_depth")), _regolith_depth)
	_gabbro_depth = maxi(int(balance.get("gabbro_depth")), _basalt_depth)
	_crater_depth_scale = maxf(float(balance.get("crater_depth_scale")), 0.0)
	_crater_min_depth = maxf(float(balance.get("crater_min_depth")), 0.0)
	_hill_amplitude = maxf(float(balance.get("hill_amplitude")), 0.0)
	var seed_value: Variant = balance.get("world_seed")
	if seed_value != null:
		_world_seed = int(seed_value)
	_ore_curves = _default_ore_curves()
	_copy_ore_curves(balance)
	_tiers = [
		_tier(balance, "micro", 8, 2, 4, 0.75, 41),
		_tier(balance, "small", 14, 3, 7, 0.90, 17),
		_tier(balance, "medium", 32, 6, 15, 0.70, 91),
		_tier(balance, "large", 96, 12, 25, 0.22, 240),
		_tier(balance, "huge", 160, 22, 40, 0.08, 613),
		_tier(balance, "basin", 360, 90, 150, 0.12, 809, true, 10),
	]


func _tier(balance: Node, name: String, cell: int, radius_min: int, radius_max: int, rarity: float, salt: int, flat: bool = false, rim: int = 0) -> Dictionary:
	var used_min := maxi(_read_int(balance, "crater_%s_radius_min" % name, radius_min), 1)
	var used_max := maxi(_read_int(balance, "crater_%s_radius_max" % name, radius_max), used_min)
	var used_rim := 0
	if flat:
		used_rim = maxi(_read_int(balance, "crater_%s_rim" % name, rim), 0)
	return {
		"cell": maxi(_read_int(balance, "crater_%s_cell" % name, cell), 4),
		"radius_min": used_min,
		"radius_max": used_max,
		"rarity": clampf(_read_float(balance, "crater_%s_rarity" % name, rarity), 0.0, 1.0),
		"salt": salt,
		"flat": flat,
		"rim": used_rim,
	}


func _read_int(balance: Node, key: String, fallback: int) -> int:
	var value: Variant = balance.get(key)
	if value == null:
		return fallback
	return int(value)


func _read_float(balance: Node, key: String, fallback: float) -> float:
	var value: Variant = balance.get(key)
	if value == null:
		return fallback
	return float(value)


func _balance_node() -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null(^"Balance")


func _hill_height(x: int, z: int) -> int:
	return maxi(1, roundi(float(_column_depth) + _hills(x, z)))


func _hills(x: int, z: int) -> float:
	var fx := float(x)
	var fz := float(z)
	# Longer wavelengths + softer fine noise → gradual undulation.
	# Weights sum to 1, then scale by Balance.hill_amplitude.
	# Phase stays inside one turn so a large seed does not erase the spatial frequencies.
	var phase := _seed_phase()
	var n := sin(fx * 0.018 + fz * 0.010 + phase) * 0.50
	n += sin(fx * -0.011 + fz * 0.021 + 1.3 + phase) * 0.30
	n += (_value_noise2(x, z, 24) * 2.0 - 1.0) * 0.14
	n += (_value_noise2(x + 13, z - 7, 12) * 2.0 - 1.0) * 0.06
	return n * _hill_amplitude


func _crater_drop(x: int, z: int) -> float:
	var drop := 0.0
	for tier in _tiers:
		drop += _tier_drop(x, z, tier)
	return drop


func _tier_drop(x: int, z: int, tier: Dictionary) -> float:
	var cell := int(tier["cell"])
	if cell <= 0:
		return 0.0
	var cell_x := _floor_div(x, cell)
	var cell_z := _floor_div(z, cell)
	var drop := 0.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			drop += _tier_bowl(x, z, cell_x + dx, cell_z + dz, tier)
	return drop


func _tier_bowl(x: int, z: int, cell_x: int, cell_z: int, tier: Dictionary) -> float:
	var cell := int(tier["cell"])
	var salt := int(tier["salt"])
	var h := _hash2(cell_x + salt, cell_z - salt)
	var rarity := float(tier["rarity"])
	if float(posmod(h, 1000)) / 1000.0 >= rarity:
		return 0.0
	var radius_min := int(tier["radius_min"])
	var radius_max := maxi(radius_min, int(tier["radius_max"]))
	var span := radius_max - radius_min + 1
	var radius := radius_min + posmod(h >> 3, span)
	var cx := cell_x * cell + posmod(h >> 9, cell)
	var cz := cell_z * cell + posmod(h >> 17, cell)
	var depth := maxf(float(radius) * _crater_depth_scale, _crater_min_depth)
	var dx := float(x - cx)
	var dz := float(z - cz)
	var dist := sqrt(dx * dx + dz * dz)
	if dist >= float(radius):
		return 0.0
	# Basins are flagged flat. A rim band drops from 0 at the outer radius to full
	# depth, and everything inside that rim is a flat floor. Other tiers keep the smooth bowl.
	if bool(tier.get("flat", false)):
		var rim := float(maxi(int(tier.get("rim", 0)), 0))
		var outer := float(radius)
		if rim <= 0.0 or dist <= outer - rim:
			return depth
		return depth * (outer - dist) / rim
	var u := 1.0 - dist / float(radius)
	return depth * u * u * (3.0 - 2.0 * u)


func _solid_id(x: int, y: int, z: int, surface: int, ice_top: bool) -> int:
	if y < _bedrock_thickness:
		return BEDROCK
	var depth := surface - y
	if depth <= _regolith_depth:
		if depth == 1 and ice_top:
			return ICE
		return REGOLITH
	# Veins stay world-space so neighboring blocks sample the same noise and borders match.
	# The curve percent is how much of that vein is allowed. Host rock fills the rest.
	var vein := _vein(x, y, z)
	var passed: Array[int] = []
	for curve in _ore_curves:
		if not (curve is Dictionary):
			continue
		var entry: Dictionary = curve
		var ore_id := int(entry.get("id", 0))
		if ore_id <= AIR:
			continue
		if depth < int(entry.get("min_depth", 0)) or depth > int(entry.get("max_depth", -1)):
			continue
		var percent := _curve_percent(entry.get("points", PackedVector2Array()), depth)
		if percent <= 0.0:
			continue
		if vein > 1.0 - percent / 100.0:
			passed.append(ore_id)
	if passed.is_empty():
		return _host_id(depth)
	if passed.size() == 1:
		return passed[0]
	# Stable world hash so a chunk border repeats the same ore.
	return passed[posmod(_hash3(x + 503, y + 911, z + 127), passed.size())]


func _host_id(depth: int) -> int:
	if depth > _gabbro_depth:
		return PERIDOTITE
	if depth > _basalt_depth:
		return GABBRO
	return BASALT


func _curve_percent(points: Variant, depth: int) -> float:
	if not (points is PackedVector2Array):
		return 0.0
	var curve := points as PackedVector2Array
	var count := curve.size()
	if count == 0:
		return 0.0
	if float(depth) < curve[0].x or float(depth) > curve[count - 1].x:
		return 0.0
	if count == 1:
		return clampf(curve[0].y, 0.0, 100.0)
	for i in count - 1:
		var a := curve[i]
		var b := curve[i + 1]
		if float(depth) > b.x:
			continue
		var span := b.x - a.x
		if span <= 0.0:
			return clampf(b.y, 0.0, 100.0)
		var t := (float(depth) - a.x) / span
		return clampf(lerpf(a.y, b.y, t), 0.0, 100.0)
	return 0.0


func _copy_ore_curves(balance: Node) -> void:
	var raw: Variant = balance.get("ore_curves")
	if not (raw is Array) or (raw as Array).is_empty():
		return
	var copied: Array = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var src: Dictionary = entry
		var points := PackedVector2Array()
		var raw_points: Variant = src.get("points", PackedVector2Array())
		if raw_points is PackedVector2Array:
			points = (raw_points as PackedVector2Array).duplicate()
		var ore_id := int(src.get("id", 0))
		if ore_id <= AIR:
			continue
		copied.append({
			"id": ore_id,
			"min_depth": int(src.get("min_depth", 0)),
			"max_depth": int(src.get("max_depth", 0)),
			"points": points,
		})
	if not copied.is_empty():
		_ore_curves = copied


func _default_ore_curves() -> Array:
	var deep := maxi(_column_depth, 90)
	var mid := 90 + (deep - 90) / 2
	var deep_points: Array = [Vector2(90, 12), Vector2(mid, 40), Vector2(deep, 12)]
	return [
		_ore_curve(IRON, 4, 40, [Vector2(4, 12), Vector2(22, 40), Vector2(40, 12)]),
		_ore_curve(COPPER, 4, 40, [Vector2(4, 12), Vector2(22, 40), Vector2(40, 12)]),
		_ore_curve(SILICA, 4, 40, [Vector2(4, 12), Vector2(22, 40), Vector2(40, 12)]),
		_ore_curve(BAUXITE, 40, 90, [Vector2(40, 12), Vector2(65, 40), Vector2(90, 12)]),
		_ore_curve(NICKEL, 40, 90, [Vector2(40, 12), Vector2(65, 40), Vector2(90, 12)]),
		_ore_curve(ILMENITE, 40, 90, [Vector2(40, 12), Vector2(65, 40), Vector2(90, 12)]),
		_ore_curve(GOLD, 90, deep, deep_points),
		_ore_curve(URANINITE, 90, deep, deep_points),
		_ore_curve(CRYSTAL, 90, deep, deep_points),
	]


func _ore_curve(id: int, min_depth: int, max_depth: int, points: Array) -> Dictionary:
	var packed := PackedVector2Array()
	for point in points:
		packed.append(point)
	return {
		"id": id,
		"min_depth": mini(min_depth, max_depth),
		"max_depth": maxi(min_depth, max_depth),
		"points": packed,
	}


func _vein(x: int, y: int, z: int) -> float:
	return _noise3(x, y, z, 6) * 0.65 + _noise3(x + 11, y + 5, z + 19, 3) * 0.35


func _value_noise2(x: int, z: int, period: int) -> float:
	var x0 := _floor_div(x, period)
	var z0 := _floor_div(z, period)
	return _bilinear(x0, z0, _fade_t(x, period), _fade_t(z, period))


func _noise3(x: int, y: int, z: int, period: int) -> float:
	var x0 := _floor_div(x, period)
	var y0 := _floor_div(y, period)
	var z0 := _floor_div(z, period)
	return _trilinear(x0, y0, z0, _fade_t(x, period), _fade_t(y, period), _fade_t(z, period))


func _bilinear(x0: int, z0: int, tx: float, tz: float) -> float:
	var v00 := _unit(_hash2(x0, z0))
	var v10 := _unit(_hash2(x0 + 1, z0))
	var v01 := _unit(_hash2(x0, z0 + 1))
	var v11 := _unit(_hash2(x0 + 1, z0 + 1))
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)


func _trilinear(x0: int, y0: int, z0: int, tx: float, ty: float, tz: float) -> float:
	var x00 := lerpf(_unit(_hash3(x0, y0, z0)), _unit(_hash3(x0 + 1, y0, z0)), tx)
	var x10 := lerpf(_unit(_hash3(x0, y0 + 1, z0)), _unit(_hash3(x0 + 1, y0 + 1, z0)), tx)
	var x01 := lerpf(_unit(_hash3(x0, y0, z0 + 1)), _unit(_hash3(x0 + 1, y0, z0 + 1)), tx)
	var x11 := lerpf(_unit(_hash3(x0, y0 + 1, z0 + 1)), _unit(_hash3(x0 + 1, y0 + 1, z0 + 1)), tx)
	return lerpf(lerpf(x00, x10, ty), lerpf(x01, x11, ty), tz)


static func _fade_t(v: int, period: int) -> float:
	return _smooth(float(posmod(v, period)) / float(period))


static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


static func _unit(h: int) -> float:
	return float(h & 0xffff) / 65535.0


func _seed_phase() -> float:
	# Fold the whole seed into 16 bits. Seed 0 keeps the original hill phase.
	var folded := _world_seed ^ (_world_seed >> 16)
	return float(folded & 0xffff) * (TAU / 65536.0)


func _mix_seed(n: int) -> int:
	# Seed 0 leaves n unchanged. The shift folds high bits into the mask _mix keeps.
	var seed := _world_seed
	return _mix(n ^ seed ^ (seed >> 17))


func _hash2(x: int, z: int) -> int:
	return _mix_seed(x * 374761393 + z * 668265263 + 1442695041)


func _hash3(x: int, y: int, z: int) -> int:
	return _mix_seed(x * 374761393 + y * 668265263 + z * 1274126177)


static func _mix(n: int) -> int:
	# Stay inside positive 31-bit range so the multiply cannot overflow int64.
	n &= 0x7fffffff
	n = (n ^ (n >> 13)) * 1274126177
	n &= 0x7fffffff
	n = (n ^ (n >> 15)) * 1103515245
	n &= 0x7fffffff
	return n


static func _floor_div(a: int, b: int) -> int:
	return (a - posmod(a, b)) / b
