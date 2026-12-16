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
var _column_depth := 150
var _bedrock_thickness := 6
var _regolith_depth := 3
var _basalt_depth := 40
var _gabbro_depth := 90
var _crater_depth_scale := 0.25
var _tiers: Array[Dictionary] = []


func _init() -> void:
	_copy_balance()


# VoxelMesherBlocky builds cubes from CHANNEL_TYPE ids. An SDF channel is for
# smooth meshers and cannot carry these discrete material ids.
func _get_used_channels_mask() -> int:
	return VoxelBuffer.CHANNEL_TYPE_BIT


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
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
				# branch never writes air, ore, or a bowl through it.
				if wy >= 0 and wy < bedrock_top:
					id = BEDROCK
				elif wy >= bedrock_top and wy < surface:
					id = _solid_id(wx, wy, wz, surface, ice_top)
				out_buffer.set_voxel(id, x, y, z, channel)


## Y of the first empty voxel above the solid column. Spawn on this Y.
func surface_height(x: int, z: int) -> int:
	var raw := float(_column_depth) + _hills(x, z) - _crater_drop(x, z)
	# Leave the bedrock buried. The bowl sum cannot lower the surface onto it.
	return maxi(_bedrock_thickness + 1, roundi(raw))


func _copy_balance() -> void:
	_tiers = [
		{"cell": 28, "radius_min": 3, "radius_max": 7, "rarity": 0.85, "salt": 17},
		{"cell": 48, "radius_min": 6, "radius_max": 15, "rarity": 0.45, "salt": 91},
		{"cell": 96, "radius_min": 12, "radius_max": 25, "rarity": 0.22, "salt": 240},
		{"cell": 160, "radius_min": 22, "radius_max": 40, "rarity": 0.08, "salt": 613},
	]
	var balance := _balance_node()
	if balance == null:
		return
	_column_depth = maxi(int(balance.get("column_depth")), 8)
	_bedrock_thickness = clampi(int(balance.get("bedrock_thickness")), 1, _column_depth - 2)
	_regolith_depth = maxi(int(balance.get("regolith_depth")), 1)
	_basalt_depth = maxi(int(balance.get("basalt_depth")), _regolith_depth)
	_gabbro_depth = maxi(int(balance.get("gabbro_depth")), _basalt_depth)
	_crater_depth_scale = maxf(float(balance.get("crater_depth_scale")), 0.0)
	_tiers = [
		_tier(balance, "small", 28, 3, 7, 0.85, 17),
		_tier(balance, "medium", 48, 6, 15, 0.45, 91),
		_tier(balance, "large", 96, 12, 25, 0.22, 240),
		_tier(balance, "huge", 160, 22, 40, 0.08, 613),
	]


func _tier(balance: Node, name: String, cell: int, radius_min: int, radius_max: int, rarity: float, salt: int) -> Dictionary:
	var used_min := maxi(_read_int(balance, "crater_%s_radius_min" % name, radius_min), 1)
	var used_max := maxi(_read_int(balance, "crater_%s_radius_max" % name, radius_max), used_min)
	return {
		"cell": maxi(_read_int(balance, "crater_%s_cell" % name, cell), 4),
		"radius_min": used_min,
		"radius_max": used_max,
		"rarity": clampf(_read_float(balance, "crater_%s_rarity" % name, rarity), 0.0, 1.0),
		"salt": salt,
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


static func _hills(x: int, z: int) -> float:
	var fx := float(x)
	var fz := float(z)
	# Weights sum to 1, then scale to about +/- 9 blocks.
	var n := sin(fx * 0.031 + fz * 0.017) * 0.40
	n += sin(fx * -0.019 + fz * 0.037 + 1.3) * 0.26
	n += (_value_noise2(x, z, 18) * 2.0 - 1.0) * 0.20
	n += (_value_noise2(x + 13, z - 7, 9) * 2.0 - 1.0) * 0.14
	return n * 9.0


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
	var depth := float(radius) * _crater_depth_scale
	var dx := float(x - cx)
	var dz := float(z - cz)
	var dist := sqrt(dx * dx + dz * dz)
	if dist >= float(radius):
		return 0.0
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
	# Rare pockets cut through gabbro and peridotite. Veins stay world-space so
	# neighboring blocks sample the same noise and borders match.
	if depth > _basalt_depth and _crystal_pocket(x, y, z):
		return CRYSTAL
	if depth > _gabbro_depth:
		if _vein(x, y, z) > 0.76:
			if _noise3(x + 21, y + 3, z + 8, 12) < 0.5:
				return GOLD
			return URANINITE
		return PERIDOTITE
	if depth > _basalt_depth:
		if _vein(x, y, z) > 0.70:
			return _pick3(x, y, z, COPPER, NICKEL, ILMENITE)
		return GABBRO
	if _vein(x, y, z) > 0.64:
		return _pick3(x, y, z, IRON, BAUXITE, SILICA)
	return BASALT


static func _crystal_pocket(x: int, y: int, z: int) -> bool:
	return _noise3(x, y, z, 5) > 0.86 and _noise3(x + 4, y + 9, z + 2, 3) > 0.74


static func _vein(x: int, y: int, z: int) -> float:
	return _noise3(x, y, z, 6) * 0.65 + _noise3(x + 11, y + 5, z + 19, 3) * 0.35


static func _pick3(x: int, y: int, z: int, a: int, b: int, c: int) -> int:
	var t := _noise3(x + 100, y - 17, z + 40, 10)
	if t < 0.34:
		return a
	if t < 0.67:
		return b
	return c


static func _value_noise2(x: int, z: int, period: int) -> float:
	var x0 := _floor_div(x, period)
	var z0 := _floor_div(z, period)
	return _bilinear(x0, z0, _fade_t(x, period), _fade_t(z, period))


static func _noise3(x: int, y: int, z: int, period: int) -> float:
	var x0 := _floor_div(x, period)
	var y0 := _floor_div(y, period)
	var z0 := _floor_div(z, period)
	return _trilinear(x0, y0, z0, _fade_t(x, period), _fade_t(y, period), _fade_t(z, period))


static func _bilinear(x0: int, z0: int, tx: float, tz: float) -> float:
	var v00 := _unit(_hash2(x0, z0))
	var v10 := _unit(_hash2(x0 + 1, z0))
	var v01 := _unit(_hash2(x0, z0 + 1))
	var v11 := _unit(_hash2(x0 + 1, z0 + 1))
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)


static func _trilinear(x0: int, y0: int, z0: int, tx: float, ty: float, tz: float) -> float:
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


static func _hash2(x: int, z: int) -> int:
	return _mix(x * 374761393 + z * 668265263 + 1442695041)


static func _hash3(x: int, y: int, z: int) -> int:
	return _mix(x * 374761393 + y * 668265263 + z * 1274126177)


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
