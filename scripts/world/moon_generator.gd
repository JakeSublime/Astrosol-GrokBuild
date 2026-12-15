@tool
extends VoxelGeneratorScript

# Material ids match MaterialDB. These stay integer literals so generation does not
# call autoload singletons: the voxel worker thread may run before MaterialDB exists.
const AIR := 0
const REGOLITH := 1
const BASALT := 2
const ICE := 3
const IRON := 4
const COPPER := 5
const BAUXITE := 6
const GOLD := 7
const URANINITE := 8
const ILMENITE := 9
const SILICA := 10
const NICKEL := 11
const CRYSTAL := 12

const BASE_HEIGHT := 56
const CRATER_CELL := 32

# VoxelMesherBlocky builds cubes from CHANNEL_TYPE ids. An SDF channel is for
# smooth meshers and cannot carry these discrete material ids.
func _get_used_channels_mask() -> int:
	return VoxelBuffer.CHANNEL_TYPE_BIT


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	var step := 1 << lod
	var size := out_buffer.get_size()
	var channel := VoxelBuffer.CHANNEL_TYPE
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var surface := surface_height(wx, wz)
			var ice_top := (surface <= _hill_height(wx, wz) - 4) and (_hash2(wx, wz + 101) % 3 == 0)
			for y in size.y:
				var wy := origin_in_voxels.y + y * step
				var id := AIR
				if wy >= 0 and wy < surface:
					id = _solid_id(wx, wy, wz, surface, ice_top)
				out_buffer.set_voxel(id, x, y, z, channel)


## Y of the first empty voxel above the solid column. Spawn on this Y.
static func surface_height(x: int, z: int) -> int:
	return maxi(1, roundi(float(BASE_HEIGHT) + _hills(x, z) - _crater_drop(x, z)))


static func _hill_height(x: int, z: int) -> int:
	return maxi(1, roundi(float(BASE_HEIGHT) + _hills(x, z)))


static func _hills(x: int, z: int) -> float:
	var fx := float(x)
	var fz := float(z)
	# Weights sum to 1, then scale to about +/- 9 blocks.
	var n := sin(fx * 0.031 + fz * 0.017) * 0.40
	n += sin(fx * -0.019 + fz * 0.037 + 1.3) * 0.26
	n += (_value_noise2(x, z, 18) * 2.0 - 1.0) * 0.20
	n += (_value_noise2(x + 13, z - 7, 9) * 2.0 - 1.0) * 0.14
	return n * 9.0


static func _crater_drop(x: int, z: int) -> float:
	var cell_x := _floor_div(x, CRATER_CELL)
	var cell_z := _floor_div(z, CRATER_CELL)
	var drop := 0.0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			drop += _crater_bowl(x, z, cell_x + dx, cell_z + dz)
	return drop


static func _crater_bowl(x: int, z: int, cell_x: int, cell_z: int) -> float:
	var h := _hash2(cell_x + 409, cell_z - 127)
	# Some cells stay empty so the field is not a perfect lattice.
	if (h & 7) == 0:
		return 0.0
	var cx := cell_x * CRATER_CELL + (h % CRATER_CELL)
	var cz := cell_z * CRATER_CELL + ((h >> 8) % CRATER_CELL)
	var radius := 6 + ((h >> 12) % 13)
	var depth := 3.0 + float((h >> 20) & 7) * (5.0 / 7.0)
	var dx := float(x - cx)
	var dz := float(z - cz)
	var dist := sqrt(dx * dx + dz * dz)
	if dist >= float(radius):
		return 0.0
	var u := 1.0 - dist / float(radius)
	return depth * u * u * (3.0 - 2.0 * u)


static func _solid_id(x: int, y: int, z: int, surface: int, ice_top: bool) -> int:
	var depth := surface - y
	if depth <= 3:
		if depth == 1 and ice_top:
			return ICE
		return REGOLITH
	# Rare pockets cut through the deeper bands. Veins stay world-space so
	# neighboring blocks sample the same noise and borders match.
	if depth > 24 and _crystal_pocket(x, y, z):
		return CRYSTAL
	if depth >= 36:
		if _vein(x, y, z) > 0.76:
			if _noise3(x + 21, y + 3, z + 8, 12) < 0.5:
				return GOLD
			return URANINITE
		return BASALT
	if depth >= 16:
		if _vein(x, y, z) > 0.70:
			return _pick3(x, y, z, COPPER, NICKEL, ILMENITE)
		return BASALT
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
	var tx := _smooth(float(posmod(x, period)) / float(period))
	var tz := _smooth(float(posmod(z, period)) / float(period))
	var v00 := _unit2(x0, z0)
	var v10 := _unit2(x0 + 1, z0)
	var v01 := _unit2(x0, z0 + 1)
	var v11 := _unit2(x0 + 1, z0 + 1)
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)


static func _noise3(x: int, y: int, z: int, period: int) -> float:
	var x0 := _floor_div(x, period)
	var y0 := _floor_div(y, period)
	var z0 := _floor_div(z, period)
	var tx := _smooth(float(posmod(x, period)) / float(period))
	var ty := _smooth(float(posmod(y, period)) / float(period))
	var tz := _smooth(float(posmod(z, period)) / float(period))
	var c000 := _unit3(x0, y0, z0)
	var c100 := _unit3(x0 + 1, y0, z0)
	var c010 := _unit3(x0, y0 + 1, z0)
	var c110 := _unit3(x0 + 1, y0 + 1, z0)
	var c001 := _unit3(x0, y0, z0 + 1)
	var c101 := _unit3(x0 + 1, y0, z0 + 1)
	var c011 := _unit3(x0, y0 + 1, z0 + 1)
	var c111 := _unit3(x0 + 1, y0 + 1, z0 + 1)
	var x00 := lerpf(c000, c100, tx)
	var x10 := lerpf(c010, c110, tx)
	var x01 := lerpf(c001, c101, tx)
	var x11 := lerpf(c011, c111, tx)
	return lerpf(lerpf(x00, x10, ty), lerpf(x01, x11, ty), tz)


static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


static func _unit2(x: int, z: int) -> float:
	return float(_hash2(x, z) & 0xffff) / 65535.0


static func _unit3(x: int, y: int, z: int) -> float:
	return float(_hash3(x, y, z) & 0xffff) / 65535.0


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
