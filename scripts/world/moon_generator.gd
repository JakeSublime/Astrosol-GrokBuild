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

## VoxelShutdown sets this on quit and quit-to-menu. Workers return immediately.
## set_world_seed clears it so the next world generates again.
static var shutting_down := false

## Play band and skipped blocks. Workers read this copy. They do not touch the scene tree.
## VoxelTerrain only requests a box. There is no API to cancel that request, so a block
## outside the horizontal radius or the vertical band is remembered here and left as air.
## A pool task fills it once the center enters. Several fills may run at once. The frame
## pastes one finished buffer when a task has left one ready, and does not wait on the others.
## A later LOD pass replaces this with VoxelLodTerrain's octree. This is not that pass.
static var _view_mutex := Mutex.new()
static var _view_center := Vector3.ZERO
static var _view_radius := 0.0
static var _view_sphere_set := false
## Key is Vector4i(origin.x, origin.y, origin.z, lod). Value is the block size on X.
## One entry per key. _inflight is a key whose noise fill is already running.
static var _skipped := {}
static var _inflight := {}
## Buffers a pool task has finished. The frame pastes one when one is already waiting.
static var _paste_mutex := Mutex.new()
static var _pending_pastes: Array = []
static var _epoch := 0
## WorkerThreadPool fills in flight. Capped so the pool is not flooded.
## The frame may paste one buffer while these are still running.
static var _task_mutex := Mutex.new()
static var _outstanding := 0

const _TAKE_SKIP := 0
const _TAKE_FILL := 1
const _TAKE_WAIT := 2
## How many skipped-block fills may run on the pool together.
const _MAX_CONCURRENT_FILLS := 4
## Block center must sit in this band around the viewer, in voxels (one voxel is one meter).
const _BAND_ABOVE := 48.0
const _BAND_BELOW := 64.0
## Extra voxels above column depth, hill amplitude, and the tallest raised crater rim. That high is sky, so the fill writes air.
const _HILL_SKY_MARGIN := 2.0

# One site is a 10-block cell. A separate salt keeps each ore's cells from matching.
const _ORE_SITE := 10
const _POCKET_PERIOD := 3
const _POCKET_THRESHOLD := 0.82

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
var _crater_rim_min_radius := 8
var _crater_rim_gain := 0.08
var _crater_rim_height_max := 8
var _crater_rim_width_scale := 0.22
var _crater_rim_width_min := 2
var _crater_rim_width_max := 28
var _hill_amplitude := 1.0
var _world_seed := 0
var _tiers: Array[Dictionary] = []
var _ore_curves: Array = []


func _init() -> void:
	_copy_balance()


## Terrain setup passes the seed after Balance.world_seed is resolved. Workers only read it.
## The cache opens here, on the main thread, before this generator is attached to the terrain.
func set_world_seed(world_seed: int) -> void:
	shutting_down = false
	_clear_view_state()
	_world_seed = world_seed
	var cache := _SessionCache.new()
	if cache.open_session(world_seed):
		_cache = cache


# VoxelMesherBlocky builds cubes from CHANNEL_TYPE ids. An SDF channel is for
# smooth meshers and cannot carry these discrete material ids.
func _get_used_channels_mask() -> int:
	return VoxelBuffer.CHANNEL_TYPE_BIT


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if shutting_down:
		return
	if _restore_cached(out_buffer, origin_in_voxels, lod):
		return
	var block_size := out_buffer.get_size().x
	var key := _block_key(origin_in_voxels, lod)
	var take := _take_block(origin_in_voxels, lod, block_size)
	if take == _TAKE_SKIP:
		# Buffer stays at the air the engine handed us. No mesh, no collision,
		# and that air is not written into the session map.
		return
	if take == _TAKE_WAIT:
		# Another task already owns this key. Copy the cache if it landed.
		# Otherwise leave the air. Do not block this voxel thread.
		_restore_cached(out_buffer, origin_in_voxels, lod)
		return
	if shutting_down:
		_release_inflight(key)
		return
	_fill_block(out_buffer, origin_in_voxels, lod)
	if shutting_down:
		_release_inflight(key)
		return
	if _cache != null:
		_cache.store_type_channel(origin_in_voxels, lod, out_buffer)
	_release_inflight(key)


## Stores the viewer copy workers read. Does not touch the scene tree.
static func set_view_sphere(center: Vector3, radius: float) -> void:
	_view_mutex.lock()
	_view_center = center
	_view_radius = radius
	_view_sphere_set = true
	_view_mutex.unlock()


## True when the block center (origin + half the block size on each axis) is inside the
## horizontal view radius and within 48 m above and 64 m below the viewer center.
## Until set_view_sphere has been called at least once, returns true so setup requests are not left as air.
static func block_in_view_sphere(origin: Vector3i, block_size: int) -> bool:
	# One play test. A later LOD octree can replace this box-and-reject path.
	_view_mutex.lock()
	var ready := _view_sphere_set
	var center := _view_center
	var radius := _view_radius
	_view_mutex.unlock()
	if not ready:
		return true
	return _block_within(origin, block_size, center, radius)


## Main thread. Queues up to max_count skipped blocks whose centers are now inside the band.
## Each block is filled on WorkerThreadPool. A running fill or paste does not refuse the next.
## This does not run noise and does not paste.
static func schedule_entered_blocks(terrain: VoxelTerrain, max_count: int) -> void:
	if shutting_down or max_count <= 0 or terrain == null or not is_instance_valid(terrain):
		return
	if not _has_skipped():
		return
	if not terrain.has_method(&"get_generator"):
		return
	var generator: Variant = terrain.call(&"get_generator")
	if not (generator is Object):
		return
	var moon := generator as Object
	if not moon.has_method(&"_fill_skipped_on_worker"):
		return
	var room := mini(max_count, _fill_room())
	if room <= 0:
		return
	var epoch := _epoch_now()
	var claimed := _claim_entered(room)
	for entry in claimed:
		if shutting_down or epoch != _epoch_now() or not block_in_view_sphere(entry["origin"], int(entry["block_size"])):
			if epoch == _epoch_now() and not shutting_down:
				_restore_skipped(entry)
			continue
		_note_fill_started()
		WorkerThreadPool.add_task(
			Callable(moon, &"_fill_skipped_on_worker").bind(
				entry["origin"],
				int(entry["lod"]),
				int(entry["block_size"]),
				entry["key"],
				epoch
			),
			false,
			"Moon block fill"
		)


## Pool thread. Same fill as a voxel request. Does not paste, does not touch the terrain node,
## and does not wait on the frame. The frame later pastes the copied bytes.
func _fill_skipped_on_worker(origin: Vector3i, lod: int, block_size: int, key: Vector4i, epoch: int) -> void:
	_run_skipped_fill(origin, lod, block_size, key, epoch)
	_note_fill_done()


func _run_skipped_fill(origin: Vector3i, lod: int, block_size: int, key: Vector4i, epoch: int) -> void:
	if epoch != _epoch_now():
		return
	if shutting_down or block_size <= 0:
		_release_inflight(key)
		return
	if not block_in_view_sphere(origin, block_size):
		_restore_skipped({"key": key, "block_size": block_size})
		return
	var buffer := VoxelBuffer.new()
	buffer.create(block_size, block_size, block_size)
	if not _restore_cached(buffer, origin, lod):
		if shutting_down or epoch != _epoch_now():
			if epoch == _epoch_now():
				_release_inflight(key)
			return
		_fill_block(buffer, origin, lod)
		if shutting_down or epoch != _epoch_now():
			if epoch == _epoch_now():
				_release_inflight(key)
			return
		if not block_in_view_sphere(origin, block_size):
			_restore_skipped({"key": key, "block_size": block_size})
			return
		if _cache != null:
			_cache.store_type_channel(origin, lod, buffer)
	if shutting_down or epoch != _epoch_now():
		if epoch == _epoch_now():
			_release_inflight(key)
		return
	var bytes := buffer.get_channel_as_byte_array(VoxelBuffer.CHANNEL_TYPE)
	_enqueue_paste(origin, block_size, key, bytes, epoch)


func _enqueue_paste(origin: Vector3i, block_size: int, key: Vector4i, bytes: PackedByteArray, epoch: int) -> void:
	if epoch != _epoch_now() or shutting_down:
		if epoch == _epoch_now():
			_release_inflight(key)
		return
	_paste_mutex.lock()
	_pending_pastes.append({
		"origin": origin,
		"block_size": block_size,
		"key": key,
		"bytes": bytes,
		"epoch": epoch,
	})
	_paste_mutex.unlock()


## Main thread. Pastes one buffer a worker already finished. Returns immediately when none is waiting.
## Does not generate terrain and does not wait on a worker. Other fills may still be running.
static func hand_off_ready_block(terrain: VoxelTerrain) -> void:
	if shutting_down:
		_drop_pending_pastes(true)
		return
	if terrain == null or not is_instance_valid(terrain):
		return
	var job := _pop_pending_paste()
	if job.is_empty():
		return
	_commit_paste(terrain, job)


static func _fill_room() -> int:
	_task_mutex.lock()
	var room := _MAX_CONCURRENT_FILLS - _outstanding
	_task_mutex.unlock()
	return maxi(room, 0)


static func _note_fill_started() -> void:
	_task_mutex.lock()
	_outstanding += 1
	_task_mutex.unlock()


static func _note_fill_done() -> void:
	_task_mutex.lock()
	_outstanding = maxi(_outstanding - 1, 0)
	_task_mutex.unlock()


static func _pop_pending_paste() -> Dictionary:
	_paste_mutex.lock()
	var job := {}
	if not _pending_pastes.is_empty():
		var next: Variant = _pending_pastes.pop_front()
		if next is Dictionary:
			job = next
	_paste_mutex.unlock()
	return job


static func _commit_paste(terrain: VoxelTerrain, job: Dictionary) -> void:
	var key: Vector4i = job["key"]
	var epoch := int(job["epoch"])
	if epoch != _epoch_now():
		return
	if shutting_down:
		_release_inflight(key)
		return
	var origin: Vector3i = job["origin"]
	var block_size := int(job["block_size"])
	if not is_instance_valid(terrain):
		_release_inflight(key)
		return
	if not block_in_view_sphere(origin, block_size):
		_restore_skipped(job)
		return
	var raw_bytes: Variant = job["bytes"]
	if not (raw_bytes is PackedByteArray):
		_restore_skipped(job)
		return
	var buffer: Variant = _buffer_from_bytes(block_size, raw_bytes)
	if buffer is VoxelBuffer and _paste_type_channel(terrain, origin, buffer as VoxelBuffer):
		_release_inflight(key)
		return
	if shutting_down or epoch != _epoch_now():
		if epoch == _epoch_now():
			_release_inflight(key)
		return
	# The fill is already done. Try these same bytes on a later frame.
	_paste_mutex.lock()
	_pending_pastes.append(job)
	_paste_mutex.unlock()


static func _buffer_from_bytes(block_size: int, bytes: PackedByteArray) -> Variant:
	var count := block_size * block_size * block_size
	if block_size <= 0 or bytes.is_empty() or bytes.size() % count != 0:
		return null
	var depth := _depth_for_bytes(int(bytes.size() / count))
	if depth < 0:
		return null
	var buffer := VoxelBuffer.new()
	buffer.create(block_size, block_size, block_size)
	if buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE) != depth:
		buffer.set_channel_depth(VoxelBuffer.CHANNEL_TYPE, depth)
	buffer.set_channel_from_byte_array(VoxelBuffer.CHANNEL_TYPE, bytes)
	return buffer


static func _depth_for_bytes(bpp: int) -> int:
	if bpp == 1:
		return VoxelBuffer.DEPTH_8_BIT
	if bpp == 2:
		return VoxelBuffer.DEPTH_16_BIT
	if bpp == 4:
		return VoxelBuffer.DEPTH_32_BIT
	if bpp == 8:
		return VoxelBuffer.DEPTH_64_BIT
	return -1


static func _drop_pending_pastes(release_inflight: bool) -> void:
	_paste_mutex.lock()
	var jobs: Array = _pending_pastes.duplicate()
	_pending_pastes.clear()
	_paste_mutex.unlock()
	if not release_inflight:
		return
	var epoch := _epoch_now()
	for job in jobs:
		if int(job["epoch"]) == epoch:
			_release_inflight(job["key"])


static func _has_skipped() -> bool:
	_view_mutex.lock()
	var any := not _skipped.is_empty()
	_view_mutex.unlock()
	return any


static func _epoch_now() -> int:
	_view_mutex.lock()
	var epoch := _epoch
	_view_mutex.unlock()
	return epoch


func _fill_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	var step := 1 << lod
	var size := out_buffer.get_size()
	var channel := VoxelBuffer.CHANNEL_TYPE
	var bottom := origin_in_voxels.y
	# Above every hill and raised crater rim the column can grow. No crater walk and no ore test.
	if float(bottom) > float(_column_depth) + _hill_amplitude + float(_crater_rim_height_max) + _HILL_SKY_MARGIN:
		out_buffer.fill(AIR, channel)
		return
	# The whole block sits in the flat bedrock floor. No ore test.
	if size.y > 0 and bottom >= 0:
		var top := bottom + (size.y - 1) * step
		if top < _bedrock_thickness:
			out_buffer.fill(BEDROCK, channel)
			return
	var count := size.x * size.z
	var surfaces := PackedInt32Array()
	surfaces.resize(count)
	var ice_at := PackedByteArray()
	ice_at.resize(count)
	var any_solid := false
	var index := 0
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var column := _column_land(wx, wz)
			surfaces[index] = column.x
			ice_at[index] = column.y
			if column.x > bottom:
				any_solid = true
			index += 1
	# Every column's first empty voxel is at or below this block. The block is air. No ore test.
	if not any_solid:
		out_buffer.fill(AIR, channel)
		return
	var bedrock_top := _bedrock_thickness
	index = 0
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var surface := int(surfaces[index])
			var ice_top := ice_at[index] != 0
			index += 1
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


static func _paste_type_channel(terrain: VoxelTerrain, origin: Vector3i, buffer: VoxelBuffer) -> bool:
	if terrain == null or not is_instance_valid(terrain) or not terrain.has_method(&"get_voxel_tool"):
		return false
	var tool := terrain.call(&"get_voxel_tool") as VoxelTool
	if tool == null:
		return false
	var size := buffer.get_size()
	if size.x <= 0 or size.y <= 0 or size.z <= 0:
		return false
	# ceil(position + size) is the exclusive end, so this box is the block and not its neighbor.
	var box := AABB(Vector3(origin), Vector3(size))
	if tool.has_method(&"is_area_editable") and not tool.is_area_editable(box):
		return false
	tool.channel = VoxelBuffer.CHANNEL_TYPE
	if tool.has_method(&"paste"):
		var result: Variant = tool.call(&"paste", origin, buffer, VoxelBuffer.CHANNEL_TYPE_BIT)
		return not (result is bool and not bool(result))
	if not tool.has_method(&"set_voxel"):
		return false
	var channel := VoxelBuffer.CHANNEL_TYPE
	for z in size.z:
		for y in size.y:
			for x in size.x:
				tool.set_voxel(origin + Vector3i(x, y, z), buffer.get_voxel(x, y, z, channel))
	return true


func _restore_cached(out_buffer: VoxelBuffer, origin: Vector3i, lod: int) -> bool:
	if _cache == null or not _cache.try_restore(out_buffer, origin, lod):
		return false
	# Saved bytes win over a later refill, including when the block is outside the play band.
	_forget_skipped(_block_key(origin, lod))
	return true


static func _clear_view_state() -> void:
	_view_mutex.lock()
	_view_center = Vector3.ZERO
	_view_radius = 0.0
	_view_sphere_set = false
	_epoch += 1
	_skipped.clear()
	_inflight.clear()
	_view_mutex.unlock()
	_drop_pending_pastes(false)


static func _block_key(origin: Vector3i, lod: int) -> Vector4i:
	return Vector4i(origin.x, origin.y, origin.z, lod)


static func _block_within(origin: Vector3i, block_size: int, center: Vector3, radius: float) -> bool:
	var half := float(block_size) * 0.5
	var block_center := Vector3(origin) + Vector3(half, half, half)
	var dx := block_center.x - center.x
	var dz := block_center.z - center.z
	if dx * dx + dz * dz > radius * radius:
		return false
	var dy := block_center.y - center.y
	return dy <= _BAND_ABOVE and dy >= -_BAND_BELOW


## Caller holds no lock. SKIP leaves the key in _skipped. FILL owns _inflight for this key.
static func _take_block(origin: Vector3i, lod: int, block_size: int) -> int:
	var key := _block_key(origin, lod)
	_view_mutex.lock()
	if _inflight.has(key):
		_view_mutex.unlock()
		return _TAKE_WAIT
	if _view_sphere_set and not _block_within(origin, block_size, _view_center, _view_radius):
		_skipped[key] = block_size
		_view_mutex.unlock()
		return _TAKE_SKIP
	_skipped.erase(key)
	_inflight[key] = true
	_view_mutex.unlock()
	return _TAKE_FILL


static func _claim_entered(max_count: int) -> Array:
	var claimed: Array = []
	_view_mutex.lock()
	if _view_sphere_set:
		var center := _view_center
		var radius := _view_radius
		for key in _skipped.keys():
			if claimed.size() >= max_count:
				break
			if _inflight.has(key):
				continue
			var packed: Vector4i = key
			var origin := Vector3i(packed.x, packed.y, packed.z)
			var block_size := int(_skipped[key])
			if not _block_within(origin, block_size, center, radius):
				continue
			var lod := int(packed.w)
			_skipped.erase(key)
			_inflight[key] = true
			claimed.append({
				"key": key,
				"origin": origin,
				"lod": lod,
				"block_size": block_size,
			})
	_view_mutex.unlock()
	return claimed


static func _restore_skipped(entry: Dictionary) -> void:
	var key: Vector4i = entry["key"]
	_view_mutex.lock()
	_inflight.erase(key)
	if not _skipped.has(key):
		_skipped[key] = int(entry["block_size"])
	_view_mutex.unlock()


static func _forget_skipped(key: Vector4i) -> void:
	_view_mutex.lock()
	_skipped.erase(key)
	_view_mutex.unlock()


static func _release_inflight(key: Vector4i) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_view_mutex.unlock()


## Y of the first empty voxel above the solid column. Spawn on this Y.
func surface_height(x: int, z: int) -> int:
	return _surface_from_hill(x, z, _hills(x, z))


func _surface_from_hill(x: int, z: int, hill: float) -> int:
	var raw := float(_column_depth) + hill - _crater_drop(x, z)
	# Leave the bedrock buried. Bowls and basin floors cannot lower the surface onto it.
	return maxi(_bedrock_thickness + 1, roundi(raw))


## Surface in x, ice flag in y. Hills run once for this column.
func _column_land(x: int, z: int) -> Vector2i:
	var hill := _hills(x, z)
	var surface := _surface_from_hill(x, z, hill)
	var hill_top := maxi(1, roundi(float(_column_depth) + hill))
	var ice := 0
	if surface <= hill_top - 4 and (_hash2(x, z + 101) % 3 == 0):
		ice = 1
	return Vector2i(surface, ice)


func _copy_balance() -> void:
	_tiers = [
		{"cell": 8, "radius_min": 2, "radius_max": 4, "rarity": 0.75, "salt": 41, "flat": false, "rim": 0},
		{"cell": 14, "radius_min": 3, "radius_max": 7, "rarity": 0.90, "salt": 17, "flat": false, "rim": 0},
		{"cell": 32, "radius_min": 6, "radius_max": 15, "rarity": 0.70, "salt": 91, "flat": false, "rim": 0},
		{"cell": 96, "radius_min": 12, "radius_max": 25, "rarity": 0.40, "salt": 240, "flat": false, "rim": 0},
		{"cell": 120, "radius_min": 22, "radius_max": 40, "rarity": 0.32, "salt": 613, "flat": false, "rim": 0},
		{"cell": 280, "radius_min": 90, "radius_max": 150, "rarity": 0.24, "salt": 809, "flat": true, "rim": 10},
	]
	_hill_amplitude = 1.0
	_crater_rim_min_radius = 8
	_crater_rim_gain = 0.08
	_crater_rim_height_max = 8
	_crater_rim_width_scale = 0.22
	_crater_rim_width_min = 2
	_crater_rim_width_max = 28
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
	_crater_rim_min_radius = _read_int(balance, "crater_rim_min_radius", 8)
	_crater_rim_gain = _read_float(balance, "crater_rim_gain", 0.08)
	_crater_rim_height_max = maxi(_read_int(balance, "crater_rim_height_max", 8), 0)
	_crater_rim_width_scale = _read_float(balance, "crater_rim_width_scale", 0.22)
	_crater_rim_width_min = maxi(_read_int(balance, "crater_rim_width_min", 2), 0)
	_crater_rim_width_max = maxi(_read_int(balance, "crater_rim_width_max", 28), _crater_rim_width_min)
	var seed_value: Variant = balance.get("world_seed")
	if seed_value != null:
		_world_seed = int(seed_value)
	_ore_curves = _default_ore_curves()
	_copy_ore_curves(balance)
	_tiers = [
		_tier(balance, "micro", 8, 2, 4, 0.75, 41),
		_tier(balance, "small", 14, 3, 7, 0.90, 17),
		_tier(balance, "medium", 32, 6, 15, 0.70, 91),
		_tier(balance, "large", 96, 12, 25, 0.40, 240),
		_tier(balance, "huge", 120, 22, 40, 0.32, 613),
		_tier(balance, "basin", 280, 90, 150, 0.24, 809, true, 10),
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


func _hills(x: int, z: int) -> float:
	var fx := float(x)
	var fz := float(z)
	# Long sine hills, plus a little period-24 noise. Scaled by Balance.hill_amplitude.
	# Phase stays inside one turn so a large seed does not erase the spatial frequencies.
	var phase := _seed_phase()
	var n := sin(fx * 0.018 + fz * 0.010 + phase) * 0.50
	n += sin(fx * -0.011 + fz * 0.021 + 1.3 + phase) * 0.30
	n += (_value_noise2(x, z, 24) * 2.0 - 1.0) * 0.05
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
	if radius <= 0:
		return 0.0
	var radius_f := float(radius)
	# Negative drop raises the surface. No raised rim until the crater is past the min radius.
	var rim_h := 0.0
	if radius > _crater_rim_min_radius:
		rim_h = minf((radius_f - float(_crater_rim_min_radius)) * _crater_rim_gain, float(_crater_rim_height_max))
	var rim_w := 0.0
	if rim_h > 0.0:
		rim_w = clampf(radius_f * _crater_rim_width_scale, float(_crater_rim_width_min), float(_crater_rim_width_max))
	if dist >= radius_f + rim_w:
		return 0.0
	if bool(tier.get("flat", false)):
		# Tier rim is the inner slope. The floor stays flat, then blends to the raised crest.
		var inner := float(mini(maxi(int(tier.get("rim", 0)), 0), radius))
		if dist <= radius_f - inner:
			return depth
		if dist <= radius_f:
			var blend := (dist - (radius_f - inner)) / maxf(inner, 0.001)
			return lerpf(depth, -rim_h, blend)
	elif radius <= _crater_rim_min_radius:
		var t := dist / radius_f
		return depth * (1.0 - t * t)
	else:
		var floor_f := clampf((radius_f - float(_crater_rim_min_radius)) / 64.0, 0.0, 0.55)
		var floor_r := floor_f * radius_f
		if dist <= floor_r:
			return depth
		if dist <= radius_f:
			var wall := (dist - floor_r) / maxf(radius_f - floor_r, 0.001)
			var shaped := wall * wall * (3.0 - 2.0 * wall)
			return lerpf(depth, -rim_h, shaped)
	var outward := (dist - radius_f) / maxf(rim_w, 0.001)
	var outer := outward * outward * (3.0 - 2.0 * outward)
	return -rim_h * (1.0 - outer)


func _solid_id(x: int, y: int, z: int, surface: int, ice_top: bool) -> int:
	if y < _bedrock_thickness:
		return BEDROCK
	var depth := surface - y
	if depth <= _regolith_depth:
		if depth == 1 and ice_top:
			return ICE
		return REGOLITH
	# Each ore keeps its own cells. Depth min/max and a positive curve still gate it.
	# The curve percent does not fill a shared blob.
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
		if _ore_pocket(x, y, z, ore_id):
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


func _ore_pocket(x: int, y: int, z: int, ore_id: int) -> bool:
	var salt := _ore_salt(ore_id)
	var cx := _floor_div(x, _ORE_SITE)
	var cy := _floor_div(y, _ORE_SITE)
	var cz := _floor_div(z, _ORE_SITE)
	var host := _hash3(cx + salt, cy - salt, cz + salt * 3)
	if posmod(host, _ore_host_span(ore_id)) != 0:
		return false
	return _noise3(x + salt, y - salt, z + salt, _POCKET_PERIOD) >= _POCKET_THRESHOLD


func _ore_salt(ore_id: int) -> int:
	match ore_id:
		IRON:
			return 1103
		COPPER:
			return 2207
		SILICA:
			return 3313
		BAUXITE:
			return 4421
		NICKEL:
			return 5531
		ILMENITE:
			return 6643
		GOLD:
			return 7757
		URANINITE:
			return 8861
		CRYSTAL:
			return 9973
		_:
			return 10007 + ore_id * 97


# Copper about 1 cell in 4, silica about 1 in 6, iron and the deeper ores about 1 in 7.
func _ore_host_span(ore_id: int) -> int:
	if ore_id == COPPER:
		return 4
	if ore_id == SILICA:
		return 6
	return 7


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
