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

## Play band and buried rejects. Workers read this copy. They do not touch the scene tree.
## VoxelTerrain only requests a box. There is no API to cancel that request, so a block
## outside this taper is remembered in _rejected and left as air. That air is not saved.
## Live fill is 18 chunks around the body's chunk. Chebyshev steps from that chunk:
## 0 or 1 (3 by 3) are 96 m down, 2 or 3 (5 by 5 ring and 7 by 7 ring) are 48 m down,
## 4 (9 by 9 ring) is 32 m down, 5 through 18 are the top 16 m block only.
## Step 19 and farther is not generated, not saved, and not a live mesh.
## The surface block counts in each band. While the body is on the ground, sky from
## that surface through the cap is generated on every column being built inside the
## 18 chunks, air included. Nothing above the cap. Sky does not rank ahead of the
## ground block of that same column.
## _waiting is the one list: blocks the viewer already asked for that are still inside
## this taper and are not stored yet. A worker ranks that list from the viewer position
## at the moment it takes the next few. The gameplay frame does not rank it, does not
## walk the 18-chunk square, and does not sample. A closer column comes before a
## farther column. In one column the top block comes before the blocks under it.
## Depth still missing under a column whose top is already stored does not hold back
## the top block of the next column.
## Several fills may run at once. The frame pastes one finished buffer when a task has
## left one ready, and does not wait on the others. This generator does not start a
## far-mesh task.
static var _view_mutex := Mutex.new()
static var _view_center := Vector3.ZERO
static var _view_radius := 0.0
static var _view_sphere_set := false
## Key is Vector4i(origin.x, origin.y, origin.z, lod).
## _waiting value is the block size on X. One list. _inflight value is that size too,
## for a key whose noise fill is already running.
static var _waiting := {}
static var _inflight := {}
## Outside the taper, left as air and not saved. Value is {block_size, body} with body
## the 16 m block of the viewer when the reject was recorded. Not the waiting list.
## The gameplay frame does not rank either map.
static var _rejected := {}
## Body block the last buried-retry walk used. The walk itself runs on a worker.
static var _promote_body := Vector3i.ZERO
static var _promote_body_set := false
## Buffers a pool task has finished. The frame pastes one when one is already waiting.
static var _paste_mutex := Mutex.new()
static var _pending_pastes: Array = []
static var _epoch := 0
## WorkerThreadPool fills in flight. Capped so the pool is not flooded.
## The frame may paste one buffer while these are still running.
static var _task_mutex := Mutex.new()
static var _outstanding := 0
## Lod-0 block origins stored this run. The surface sample reads these columns only.
## Workers never touch SQLite. The set is the in-memory map, not the scene tree.
static var _column_mutex := Mutex.new()
static var _generated_columns := {}
## Ids of threads inside a voxel fill. A LOD sample inlined onto one of those
## threads must not take the cache lock or this column lock.
static var _reenter_mutex := Mutex.new()
static var _reenter_depth := {}
static var _main_thread_id := 0
static var _have_main_thread := false
const _COLUMN_BLOCK := 16
## Downward reach from the body's chunk, in meters.
## Steps 0–1: 96. Steps 2–3: 48. Step 4: 32. Steps 5–18: the top block only.
const _DOWN_NEAR := 96.0
const _DOWN_MID := 48.0
const _DOWN_RING_9 := 32.0
## Chebyshev chunk steps. 18 is the outer edge of the live square.
const _LIVE_COLUMN_STEPS := 18
## How many block fills may run on the pool together.
const _MAX_CONCURRENT_FILLS := 4
## Extra voxels above column depth, hill amplitude, and the tallest raised crater rim. That high is sky, so the fill writes air.
const _HILL_SKY_MARGIN := 2.0
## Cell hashes. Same _hash2(cell + salt, cell - salt) pattern as crater tiers.
const _ICE_SALT := 101
const _TUNNEL_SALT := 4001
const _RAVINE_SALT := 5003
const _CAVERN_SALT := 6007
const _CAVE_TUNNEL := 0
const _CAVE_RAVINE := 1
const _CAVE_CAVERN := 2
## Caller-dictionary slot for crater cells and cave features. Not a voxel id.
## Fills and LOD samples keep their own dictionaries, so two threads never write one map.
const _REUSE_KEY := &"moon_column_reuse"
const _CRATER_CELLS := &"crater_cells"
const _CRATER_BLOCKS := &"crater_blocks"
const _CAVE_DEFS := &"cave_defs"
const _CAVE_BLOCKS := &"cave_blocks"
## Rock left over a buried tunnel and over a closed ravine. A few blocks.
const _CAVE_ROOF := 4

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
var _ice_sheet_cell := 8
var _ice_sheet_rarity := 0.45
var _cave_tunnel_cell := 64
var _cave_tunnel_rarity := 0.58
var _cave_tunnel_radius_min := 1
var _cave_tunnel_radius_max := 4
var _cave_tunnel_length_min := 14
var _cave_tunnel_length_max := 96
var _cave_tunnel_mouth_chance := 0.50
var _cave_ravine_cell := 112
var _cave_ravine_rarity := 0.12
var _cave_ravine_width_min := 3
var _cave_ravine_width_max := 9
var _cave_ravine_length_min := 40
var _cave_ravine_length_max := 150
var _cave_ravine_depth_min := 10
var _cave_ravine_depth_max := 85
var _cave_ravine_open_chance := 0.40
var _cave_cavern_cell := 72
var _cave_cavern_rarity := 0.41
var _cave_cavern_radius_min := 4
var _cave_cavern_radius_max := 16
var _cave_cavern_height_min := 3
var _cave_cavern_height_max := 12
var _cave_cavern_open_chance := 0.25


func _init() -> void:
	_remember_main_thread()
	_copy_balance()


## Terrain setup passes the seed after Balance.world_seed is resolved. Workers only read it.
## The cache opens here, on the main thread, before this generator is attached to the terrain.
func set_world_seed(world_seed: int) -> void:
	_remember_main_thread()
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
	# The voxel server runs this on the gameplay thread when its pool is busy.
	# The span test is five surface samples. That work here never reaches --quit-after.
	if _runs_on_main_thread():
		_hand_back_main_thread_block(out_buffer, origin_in_voxels, lod)
		return
	_enter_fill()
	_generate_block_work(out_buffer, origin_in_voxels, lod)
	_leave_fill()


## Gameplay thread. A cached block is copied. Anything else joins the waiting list.
## No surface sample and no fill on this thread.
func _hand_back_main_thread_block(out_buffer: VoxelBuffer, origin: Vector3i, lod: int) -> void:
	if _restore_cached(out_buffer, origin, lod):
		return
	_enqueue_waiting(origin, lod, out_buffer.get_size().x)


func _generate_block_work(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if shutting_down:
		return
	if _restore_cached(out_buffer, origin_in_voxels, lod):
		return
	var block_size := out_buffer.get_size().x
	var key := _block_key(origin_in_voxels, lod)
	# Past 18 chunks nothing is generated and the air is not saved.
	if not _enqueue_waiting(origin_in_voxels, lod, block_size):
		# Already filling, or outside the taper. Copy the cache if it landed.
		# Otherwise leave the air. Do not block this voxel thread and do not sample.
		_restore_cached(out_buffer, origin_in_voxels, lod)
		return
	# Fill this buffer only when it is the next block. A worse request stays on the
	# list. Ranking reads that list. It does not scan the 18-chunk square.
	if not _claim_this_if_best(origin_in_voxels, block_size, key):
		return
	if shutting_down:
		_release_inflight(key)
		return
	# Buried rock stays the air the engine handed over. The surface test runs on this
	# request, so a visible crater floor is filled the first time it is asked.
	if not _block_is_visible(origin_in_voxels, block_size, lod):
		if shutting_down:
			_release_inflight(key)
			return
		_reject_block(key, block_size)
		return
	_fill_block(out_buffer, origin_in_voxels, lod)
	if shutting_down:
		_release_inflight(key)
		return
	_keep_block(origin_in_voxels, lod, out_buffer)
	_release_inflight(key)


## Stores the viewer copy workers read. Does not touch the scene tree.
static func set_view_sphere(center: Vector3, radius: float) -> void:
	_view_mutex.lock()
	_view_center = center
	_view_radius = radius
	_view_sphere_set = true
	_view_mutex.unlock()


## True when the block center (origin + half the block size on each axis) is inside the
## horizontal view radius and within that same radius above or below the viewer.
## Until set_view_sphere has been called at least once, returns true so setup requests are not left as air.
static func block_in_view_sphere(origin: Vector3i, block_size: int) -> bool:
	# One play test for the live sphere. The far surface mesh does not use this path.
	_view_mutex.lock()
	var ready := _view_sphere_set
	var center := _view_center
	var radius := _view_radius
	_view_mutex.unlock()
	if not ready:
		return true
	return _block_within(origin, block_size, center, radius)


## Main thread. Publishes nothing itself: the caller already stored the viewer position.
## Starts one pool task that ranks the waiting list and fills the next few. Does not
## walk the 18-chunk square, does not rank, and does not sample.
## A running fill or paste does not refuse the next. This does not run noise and does not paste.
static func schedule_entered_blocks(terrain: VoxelTerrain, max_count: int) -> void:
	if shutting_down or max_count <= 0 or terrain == null or not is_instance_valid(terrain):
		return
	if not _has_schedule_work():
		return
	if not terrain.has_method(&"get_generator"):
		return
	var generator: Variant = terrain.call(&"get_generator")
	if not (generator is Object):
		return
	var moon := generator as Object
	if not moon.has_method(&"_fill_next_on_worker"):
		return
	var room := mini(max_count, _fill_room())
	if room <= 0:
		return
	var epoch := _epoch_now()
	_note_fill_started()
	# Moon blocks only. LOD is not a pool task from this generator.
	WorkerThreadPool.add_task(
		Callable(moon, &"_fill_next_on_worker").bind(room, epoch),
		false,
		"Moon block fill"
	)


## Pool thread. Ranks the waiting list, then fills that batch. Does not paste, does not
## touch the terrain node, and does not wait on the frame. The frame later pastes the bytes.
func _fill_next_on_worker(batch: int, epoch: int) -> void:
	# add_task runs this on the gameplay thread when the pool is busy. Ranking and
	# sampling stay off that thread. The list is unchanged, so a later worker retries.
	if _runs_on_main_thread():
		_note_fill_done()
		return
	_enter_fill()
	_promote_rejected_reach()
	var claimed := _claim_waiting(batch)
	for entry in claimed:
		var origin: Vector3i = entry["origin"]
		var key: Vector4i = entry["key"]
		if shutting_down or epoch != _epoch_now():
			_release_inflight(key)
			continue
		_run_skipped_fill(origin, int(entry["lod"]), int(entry["block_size"]), key, epoch)
	_leave_fill()
	_note_fill_done()


func _run_skipped_fill(origin: Vector3i, lod: int, block_size: int, key: Vector4i, epoch: int) -> void:
	if epoch != _epoch_now():
		_release_inflight(key)
		return
	if shutting_down or block_size <= 0:
		_release_inflight(key)
		return
	if not block_in_view_sphere(origin, block_size):
		_requeue_waiting(key, block_size)
		return
	var buffer := VoxelBuffer.new()
	buffer.create(block_size, block_size, block_size)
	if not _restore_cached(buffer, origin, lod):
		if shutting_down or epoch != _epoch_now():
			if epoch == _epoch_now():
				_release_inflight(key)
			return
		if _past_live_square(origin):
			_reject_block(key, block_size)
			return
		if not _block_is_visible(origin, block_size, lod):
			if shutting_down or epoch != _epoch_now():
				if epoch == _epoch_now():
					_release_inflight(key)
				return
			_reject_block(key, block_size)
			return
		_fill_block(buffer, origin, lod)
		if shutting_down or epoch != _epoch_now():
			if epoch == _epoch_now():
				_release_inflight(key)
			return
		if not block_in_view_sphere(origin, block_size):
			_requeue_waiting(key, block_size)
			return
		_keep_block(origin, lod, buffer)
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
		_requeue_waiting(key, block_size)
		return
	var raw_bytes: Variant = job["bytes"]
	if not (raw_bytes is PackedByteArray):
		_requeue_waiting(key, block_size)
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


static func _has_schedule_work() -> bool:
	_view_mutex.lock()
	var any := not _waiting.is_empty() or _rejected_needs_retry_locked()
	_view_mutex.unlock()
	return any


## Caller holds _view_mutex. True when a new body block should look at buried rejects again.
static func _rejected_needs_retry_locked() -> bool:
	if not _view_sphere_set or _rejected.is_empty():
		return false
	var body := _body_block_origin(_view_center)
	return not _promote_body_set or body != _promote_body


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
	if float(bottom) > _sky_cap():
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
	# This dictionary stays on the stack. Another fill, and a LOD sample, do not see it.
	var cave_cache := {}
	var x0 := origin_in_voxels.x
	var z0 := origin_in_voxels.z
	var x1 := x0
	var z1 := z0
	if size.x > 0 and size.z > 0:
		x1 = x0 + (size.x - 1) * step
		z1 = z0 + (size.z - 1) * step
		_prepare_crater_blocks(cave_cache, x0, z0, x1, z1)
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var column := _column_land(wx, wz, cave_cache)
			surfaces[index] = column.x
			ice_at[index] = column.y
			if column.x > bottom:
				any_solid = true
			index += 1
	# Every column's first empty voxel is at or below this block. The block is air. No ore test.
	if not any_solid:
		out_buffer.fill(AIR, channel)
		return
	if size.x > 0 and size.z > 0:
		_prepare_cave_blocks(cave_cache, x0, z0, x1, z1)
	var bedrock_top := _bedrock_thickness
	index = 0
	for z in size.z:
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			var wx := origin_in_voxels.x + x * step
			var surface := int(surfaces[index])
			var ice_top := ice_at[index] != 0
			index += 1
			var caves := _caves_near(wx, wz, surface, cave_cache)
			for y in size.y:
				var wy := origin_in_voxels.y + y * step
				var id := AIR
				# Bedrock is a flat floor. Craters and caves never write air through it.
				if wy >= 0 and wy < bedrock_top:
					id = BEDROCK
				elif wy >= bedrock_top and wy < surface:
					id = _solid_id(wx, wy, wz, surface, ice_top)
					if id != BEDROCK and _voxel_in_cave(caves, wx, wy, wz):
						id = AIR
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
	# Saved bytes win over a later refill, including when the block is outside the play radius.
	_forget_request(_block_key(origin, lod))
	if lod == 0:
		_remember_generated_block(origin)
	return true


static func _clear_view_state() -> void:
	_view_mutex.lock()
	_view_center = Vector3.ZERO
	_view_radius = 0.0
	_view_sphere_set = false
	_epoch += 1
	_waiting.clear()
	_inflight.clear()
	_rejected.clear()
	_promote_body = Vector3i.ZERO
	_promote_body_set = false
	_view_mutex.unlock()
	_drop_pending_pastes(false)
	_clear_generated_columns()


static func _block_key(origin: Vector3i, lod: int) -> Vector4i:
	return Vector4i(origin.x, origin.y, origin.z, lod)


static func _block_within(origin: Vector3i, block_size: int, center: Vector3, radius: float) -> bool:
	if not _horizontal_within(origin, block_size, center, radius):
		return false
	var half := float(block_size) * 0.5
	var dy := float(origin.y) + half - center.y
	return absf(dy) <= radius


## Cheap horizontal test shared with _block_within. No surface sample.
static func _horizontal_within(origin: Vector3i, block_size: int, center: Vector3, radius: float) -> bool:
	var half := float(block_size) * 0.5
	var dx := float(origin.x) + half - center.x
	var dz := float(origin.z) + half - center.z
	return dx * dx + dz * dz <= radius * radius


## Puts a viewer request on the one waiting list. False when a fill already owns it,
## or when it is outside the live square or above the sky cap. Those are rejected
## and the air is not saved. Does not sample. Does not rank.
func _enqueue_waiting(origin: Vector3i, lod: int, block_size: int) -> bool:
	var key := _block_key(origin, lod)
	_view_mutex.lock()
	if _inflight.has(key):
		_view_mutex.unlock()
		return false
	var outside := false
	if _view_sphere_set:
		outside = _chunk_chebyshev(origin, _view_center) > _LIVE_COLUMN_STEPS
	if not outside and origin.y > sky_top_y():
		outside = true
	if outside:
		_waiting.erase(key)
		_rejected[key] = {
			"block_size": block_size,
			"body": _body_block_origin(_view_center),
		}
		_view_mutex.unlock()
		return false
	_rejected.erase(key)
	_waiting[key] = block_size
	_view_mutex.unlock()
	return true


## Worker. True when this block is the next one on the list right now. Marks it inflight.
## A better waiting or inflight block leaves this one on the list. Does not sample.
## Does not take the column lock.
func _claim_this_if_best(origin: Vector3i, block_size: int, key: Vector4i) -> bool:
	_view_mutex.lock()
	if not _waiting.has(key) or _inflight.has(key):
		_view_mutex.unlock()
		return false
	var center := _view_center
	var radius := _view_radius
	var ready := _view_sphere_set
	if ready and not _block_within(origin, block_size, center, radius):
		_view_mutex.unlock()
		return false
	if _someone_outranks_locked(origin, block_size, key, center, radius, ready):
		_view_mutex.unlock()
		return false
	_waiting.erase(key)
	_inflight[key] = block_size
	_view_mutex.unlock()
	return true


## Worker. Ranks the waiting list from the viewer position held under this lock and
## takes up to max_count blocks. Outside the sphere stays listed. Past 18 chunks is
## rejected. Does not sample. Does not take the column lock.
func _claim_waiting(max_count: int) -> Array:
	var claimed: Array = []
	if max_count <= 0:
		return claimed
	_view_mutex.lock()
	var center := _view_center
	var radius := _view_radius
	var ready := _view_sphere_set
	var ranked: Array = []
	var shelve: Array = []
	for key in _waiting.keys():
		if _inflight.has(key):
			continue
		var packed: Vector4i = key
		var origin := Vector3i(packed.x, packed.y, packed.z)
		var block_size := int(_waiting[key])
		if ready and not _block_within(origin, block_size, center, radius):
			continue
		if ready and _chunk_chebyshev(origin, center) > _LIVE_COLUMN_STEPS:
			shelve.append(key)
			continue
		if origin.y > sky_top_y():
			shelve.append(key)
			continue
		_consider_ranked(ranked, {
			"key": key,
			"origin": origin,
			"lod": int(packed.w),
			"block_size": block_size,
		}, center, max_count)
	for key in shelve:
		var block_size := int(_waiting[key])
		_waiting.erase(key)
		if _inflight.has(key):
			continue
		_rejected[key] = {
			"block_size": block_size,
			"body": _body_block_origin(center),
		}
	for entry in ranked:
		var key: Vector4i = entry["key"]
		_waiting.erase(key)
		if _inflight.has(key):
			continue
		_inflight[key] = int(entry["block_size"])
		claimed.append(entry)
	_view_mutex.unlock()
	return claimed


## Caller holds _view_mutex. True when some other requested block should be filled first.
func _someone_outranks_locked(origin: Vector3i, block_size: int, key: Vector4i, center: Vector3, radius: float, ready: bool) -> bool:
	for other in _waiting.keys():
		if other == key or _inflight.has(other):
			continue
		var packed: Vector4i = other
		var other_origin := Vector3i(packed.x, packed.y, packed.z)
		var other_size := int(_waiting[other])
		if ready and not _block_within(other_origin, other_size, center, radius):
			continue
		if ready and _chunk_chebyshev(other_origin, center) > _LIVE_COLUMN_STEPS:
			continue
		if other_origin.y > sky_top_y():
			continue
		if _outranks(other_origin, other_size, origin, block_size, center):
			return true
	for other in _inflight.keys():
		if other == key:
			continue
		var packed: Vector4i = other
		var other_origin := Vector3i(packed.x, packed.y, packed.z)
		var other_size := int(_inflight[other])
		if other_size <= 0:
			other_size = _COLUMN_BLOCK
		if _outranks(other_origin, other_size, origin, block_size, center):
			return true
	return false


## Lower class first, then the closer column, then the top of that column before
## the blocks under it. Sky is a later class than that column's top, so it does not
## jump the ground block. A top of any column beats depth and sky of every column,
## so missing depth does not hold back the next column's top.
func _outranks(a_origin: Vector3i, a_size: int, b_origin: Vector3i, b_size: int, center: Vector3) -> bool:
	var a_class := _rank_class(a_origin, a_size, center)
	var b_class := _rank_class(b_origin, b_size, center)
	if a_class != b_class:
		return a_class < b_class
	var a_dist := _column_distance_sq(a_origin, a_size, center)
	var b_dist := _column_distance_sq(b_origin, b_size, center)
	if absf(a_dist - b_dist) > 0.01:
		return a_dist < b_dist
	var a_vert := _vertical_rank(a_origin, center)
	var b_vert := _vertical_rank(b_origin, center)
	if a_vert != b_vert:
		return a_vert < b_vert
	if a_origin.x != b_origin.x:
		return a_origin.x < b_origin.x
	if a_origin.z != b_origin.z:
		return a_origin.z < b_origin.z
	return a_origin.y < b_origin.y


## 0 is the viewer's 16 m block, the top of the column. 1 is depth still inside the
## band, then sky above that block. 2 is everything else the viewer asked for.
func _rank_class(origin: Vector3i, block_size: int, center: Vector3) -> int:
	var body_y := _body_block_origin(center).y
	if origin.y == body_y:
		return 0
	if origin.y < body_y:
		var steps := _chunk_chebyshev(origin, center)
		if steps <= _LIVE_COLUMN_STEPS and _center_within_down(origin, block_size, center, _down_reach(steps)):
			return 1
		return 2
	if origin.y <= sky_top_y():
		return 1
	return 2


## Below the viewer block, smaller means closer to that top. Sky sorts after every
## block under the same column, and never ahead of that column's top (the top is class 0).
static func _vertical_rank(origin: Vector3i, center: Vector3) -> int:
	var body_y := _body_block_origin(center).y
	if origin.y <= body_y:
		return body_y - origin.y
	return 1000000 + (origin.y - body_y)


static func _column_distance_sq(origin: Vector3i, block_size: int, center: Vector3) -> float:
	var half := float(block_size) * 0.5
	var dx := float(origin.x) + half - center.x
	var dz := float(origin.z) + half - center.z
	return dx * dx + dz * dz


## Caller holds _view_mutex. Keeps the max_count blocks that outrank the rest.
func _consider_ranked(ranked: Array, entry: Dictionary, center: Vector3, max_count: int) -> void:
	var origin: Vector3i = entry["origin"]
	var block_size := int(entry["block_size"])
	var index := ranked.size()
	while index > 0:
		var prev: Dictionary = ranked[index - 1]
		var prev_origin: Vector3i = prev["origin"]
		if not _outranks(origin, block_size, prev_origin, int(prev["block_size"]), center):
			break
		index -= 1
	if index >= max_count:
		return
	ranked.insert(index, entry.duplicate())
	if ranked.size() > max_count:
		ranked.resize(max_count)


static func _requeue_waiting(key: Vector4i, block_size: int) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_rejected.erase(key)
	if not _waiting.has(key):
		_waiting[key] = block_size
	_view_mutex.unlock()


static func _forget_request(key: Vector4i) -> void:
	_view_mutex.lock()
	_waiting.erase(key)
	_rejected.erase(key)
	_view_mutex.unlock()


static func _release_inflight(key: Vector4i) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_view_mutex.unlock()


## Voxel thread. Drops the inflight key and remembers a miss apart from the waiting list.
## The body block is read under the view lock. No surface sample here. The air is not saved.
static func _reject_block(key: Vector4i, block_size: int) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_waiting.erase(key)
	_rejected[key] = {
		"block_size": block_size,
		"body": _body_block_origin(_view_center),
	}
	_view_mutex.unlock()


## Worker. When the body has entered a new 16 m block, move buried rejects that now sit
## in the sphere back onto the one waiting list. Does not rank and does not sample.
## The gameplay frame does not call this.
static func _promote_rejected_reach() -> void:
	_view_mutex.lock()
	if not _view_sphere_set:
		_view_mutex.unlock()
		return
	var center := _view_center
	var radius := _view_radius
	var body := _body_block_origin(center)
	if _promote_body_set and body == _promote_body:
		_view_mutex.unlock()
		return
	_promote_body = body
	_promote_body_set = true
	if _rejected.is_empty():
		_view_mutex.unlock()
		return
	var move: Array = []
	for key in _rejected.keys():
		if _inflight.has(key):
			continue
		var info: Dictionary = _rejected[key]
		var recorded: Vector3i = info["body"]
		if recorded == body:
			continue
		var packed: Vector4i = key
		var origin := Vector3i(packed.x, packed.y, packed.z)
		var block_size := int(info["block_size"])
		if not _block_within(origin, block_size, center, radius):
			continue
		if _chunk_chebyshev(origin, center) > _LIVE_COLUMN_STEPS:
			continue
		move.append(key)
	for key in move:
		var info: Dictionary = _rejected[key]
		_rejected.erase(key)
		if not _waiting.has(key):
			_waiting[key] = int(info["block_size"])
	_view_mutex.unlock()


static func _body_block_origin(center: Vector3) -> Vector3i:
	var block := _COLUMN_BLOCK
	return Vector3i(
		_floor_div(floori(center.x), block) * block,
		_floor_div(floori(center.y), block) * block,
		_floor_div(floori(center.z), block) * block
	)


static func _block_extent(block_size: int, lod: int) -> int:
	return block_size << maxi(lod, 0)


## Inclusive [low, high] against the block's voxel Y range.
static func _y_overlaps(origin_y: int, extent: int, low: int, high: int) -> bool:
	if extent <= 0 or high < low:
		return false
	return origin_y <= high and origin_y + extent - 1 >= low


## Voxel thread, after the view lock is released. Until the viewer sphere exists, every
## request is filled. Downward depth follows the chunk square inside 18 chunks.
## The surface block counts in each band. Sky from that surface through the cap counts
## while the body is on the ground, on every column being built in that square.
## Step 19 and farther is not visible. Nothing above the cap is generated.
## This does not run while _view_mutex is held.
func _block_is_visible(origin: Vector3i, block_size: int, lod: int) -> bool:
	var extent := _block_extent(block_size, lod)
	_view_mutex.lock()
	var ready := _view_sphere_set
	var center := _view_center
	_view_mutex.unlock()
	if not ready:
		return true
	if extent <= 0 or shutting_down:
		return false
	if origin.y > sky_top_y():
		return false
	var steps := _chunk_chebyshev(origin, center)
	if steps > _LIVE_COLUMN_STEPS:
		return false
	var depth := _down_reach(steps)
	if _center_within_down(origin, extent, center, depth):
		return true
	if shutting_down:
		return false
	var cache := {}
	var span := _square_span(origin, extent, cache)
	if span.is_empty():
		return false
	if _y_overlaps(origin.y, extent, int(span["solid_low"]), int(span["solid_high"])):
		return true
	if not _body_near_surface(center, cache):
		return false
	return _y_overlaps(origin.y, extent, int(span["surface_low"]), sky_top_y())


## Chebyshev chunk steps from the body's chunk. A chunk is 16 m.
static func _chunk_chebyshev(origin: Vector3i, center: Vector3) -> int:
	var body := _body_block_origin(center)
	var steps_x := absi(_floor_div(origin.x, _COLUMN_BLOCK) - _floor_div(body.x, _COLUMN_BLOCK))
	var steps_z := absi(_floor_div(origin.z, _COLUMN_BLOCK) - _floor_div(body.z, _COLUMN_BLOCK))
	return maxi(steps_x, steps_z)


## Steps 0–1 are 96 m, steps 2–3 are 48 m, step 4 is 32 m.
## Steps 5–18 are the top 16 m block only (depth 0). Farther than that is not a live fill.
static func _down_reach(steps: int) -> float:
	if steps <= 1:
		return _DOWN_NEAR
	if steps <= 3:
		return _DOWN_MID
	if steps == 4:
		return _DOWN_RING_9
	return 0.0


## True when the viewer's chunk square is past 18 chunks. No surface sample.
func _past_live_square(origin: Vector3i) -> bool:
	_view_mutex.lock()
	var ready := _view_sphere_set
	var center := _view_center
	_view_mutex.unlock()
	if not ready:
		return false
	return _chunk_chebyshev(origin, center) > _LIVE_COLUMN_STEPS


## True when the block center is at most `depth` meters below the body. A center up to
## half a block above the body is still the block the body is standing in.
static func _center_within_down(origin: Vector3i, extent: int, center: Vector3, depth: float) -> bool:
	var half := float(extent) * 0.5
	var drop := center.y - (float(origin.y) + half)
	return drop <= depth and drop >= -half


## Center and four corners. solid_* is the top solid. surface_low is the first empty.
## One cave cache. A sealed cave does not lower the sample. Empty when shutting down.
func _square_span(origin: Vector3i, extent: int, cache: Dictionary) -> Dictionary:
	if extent <= 0 or shutting_down:
		return {}
	var x0 := origin.x
	var z0 := origin.z
	var x1 := x0 + extent - 1
	var z1 := z0 + extent - 1
	var mid := extent >> 1
	var points := [
		Vector2i(x0 + mid, z0 + mid),
		Vector2i(x0, z0),
		Vector2i(x1, z0),
		Vector2i(x0, z1),
		Vector2i(x1, z1),
	]
	var surface_low := 0
	var solid_low := 0
	var solid_high := 0
	var seeded := false
	for point in points:
		if shutting_down:
			return {}
		var sample: Vector2i = point
		var surface := sample_surface_column(sample.x, sample.y, cache).x
		var solid := surface - 1
		if not seeded:
			surface_low = surface
			solid_low = solid
			solid_high = solid
			seeded = true
		else:
			surface_low = mini(surface_low, surface)
			solid_low = mini(solid_low, solid)
			solid_high = maxi(solid_high, solid)
	if not seeded:
		return {}
	return {"surface_low": surface_low, "solid_low": solid_low, "solid_high": solid_high}


## On the ground: within one chunk under the local top, or between that top and the sky cap.
func _body_near_surface(center: Vector3, cache: Dictionary) -> bool:
	if shutting_down:
		return false
	var top := sample_surface_column(floori(center.x), floori(center.z), cache).x
	return center.y >= float(top - _COLUMN_BLOCK) and center.y <= float(sky_top_y())


## Y of the first empty voxel above the solid column. Spawn on this Y.
func surface_height(x: int, z: int) -> int:
	return _surface_from_hill(x, z, _hills(x, z), {})


## Highest voxel Y the fill still treats as terrain. Above this, nothing is generated.
func sky_top_y() -> int:
	return floori(_sky_cap())


func _sky_cap() -> float:
	return float(_column_depth) + _hill_amplitude + float(_crater_rim_height_max) + _HILL_SKY_MARGIN


## Far-ground column. x is the first empty voxel: hills, craters, and rims, then lower
## where an open mouth, ravine, or cavern breaks the surface. A roofed cave stays at
## the solid surface. A dug shaft counts only when this run already stored that column
## and the air reaches the surface. y is 1 when that top block is the ice sheet, else 0.
## No ore, no voxel fill, no session write, no scene tree, no SQLite.
## cave_cache is the caller's dictionary for one mesh. It keeps crater cells and cave
## features for each 16 m block the samples touch. Null starts a fresh one.
## The records stay in that dictionary. This path takes no lock a voxel fill also takes.
func sample_surface_column(x: int, z: int, cave_cache: Variant = null) -> Vector2i:
	if shutting_down:
		return Vector2i(_column_depth, 0)
	var cache: Dictionary = cave_cache if cave_cache is Dictionary else {}
	var origin_x := _floor_div(x, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var origin_z := _floor_div(z, _COLUMN_BLOCK) * _COLUMN_BLOCK
	_prepare_crater_block(cache, origin_x, origin_z)
	var land := _column_land(x, z, cache)
	var surface := _lower_open_surface(x, z, land.x, cache)
	# A fill on this same thread already owns the cache and column locks.
	# Skipping the dug walk leaves the seed surface and does not wait on that fill.
	if not _inside_fill():
		surface = _lower_dug_shaft(x, z, surface, cache)
	return Vector2i(surface, _top_is_ice(land, surface))


## Highest solid strictly above the walkable surface and at or below the sky cap.
## A normal column is air in that span, so this is -1. A solid that is actually
## there (a roof over a lowered floor, a placed block, a later island) returns its Y.
## No ore, no session write, no scene tree. Same lock rules as sample_surface_column.
func sample_overhead_solid(x: int, z: int, cave_cache: Variant = null) -> int:
	if shutting_down:
		return -1
	var cache: Dictionary = cave_cache if cave_cache is Dictionary else {}
	var surface := sample_surface_column(x, z, cache).x
	var land := _column_land(x, z, cache).x
	var cap := sky_top_y()
	if surface >= cap:
		return -1
	return _highest_solid_above(x, z, surface, land, cap, cache)


## Stored bytes win when this run already filled the block. Otherwise the seed
## column: air at and above the land surface, solid below it unless a cave carved it.
## A fill on this thread already holds the column lock, so stored bytes are skipped.
func _highest_solid_above(x: int, z: int, surface: int, land_surface: int, cap: int, cache: Dictionary) -> int:
	var scratch := {}
	var caves: Array = []
	var have_caves: Array = []
	var y := cap
	var in_fill := _inside_fill()
	while y > surface:
		if shutting_down:
			return -1
		var origin := _column_block_origin(x, y, z)
		var bottom := maxi(origin.y, surface + 1)
		if not in_fill and _has_generated_block(origin):
			var at := y
			while at >= bottom:
				var id := _generated_voxel(x, at, z, origin, scratch)
				if id > AIR:
					return at
				if id != AIR and _seed_overhead_solid(x, at, z, land_surface, cache, caves, have_caves):
					return at
				at -= 1
			y = origin.y - 1
			continue
		if y >= land_surface:
			var below_land := land_surface - 1
			if below_land < origin.y:
				y = origin.y - 1
				continue
			y = below_land
			bottom = maxi(origin.y, surface + 1)
		var open := y
		while open >= bottom:
			if _seed_overhead_solid(x, open, z, land_surface, cache, caves, have_caves):
				return open
			open -= 1
		y = origin.y - 1
	return -1


## Fills `caves` on the first seed-rock voxel. `have_caves` is a one-slot array so the
## flag survives this call. Bool arguments do not.
func _seed_overhead_solid(x: int, y: int, z: int, land_surface: int, cache: Dictionary, caves: Array, have_caves: Array) -> bool:
	if y >= land_surface or y < _bedrock_thickness:
		return false
	if have_caves.is_empty():
		have_caves.append(true)
		var bound := _caves_near(x, z, land_surface, cache)
		for feature in bound:
			caves.append(feature)
	return not _voxel_in_cave(caves, x, y, z)


## Live ice is one block on the crater floor, at land.x - 1. It stays the top only while
## the column still stands on that block. An open mouth or a dug shaft that lowers the
## surface leaves the deeper rock, which the fill does not paint as ice.
func _top_is_ice(land: Vector2i, final_surface: int) -> int:
	if land.y == 0 or final_surface != land.x:
		return 0
	if 1 > _regolith_depth:
		return 0
	return 1


func _lower_open_surface(x: int, z: int, surface: int, cache: Dictionary) -> int:
	var top := surface - 1
	if top < _bedrock_thickness:
		return surface
	var features := _caves_near(x, z, surface, cache)
	if features.is_empty():
		return surface
	var floor_y := surface
	for raw in features:
		if raw is not Dictionary:
			continue
		var feature := raw as Dictionary
		var kind := int(feature.get("kind", -1))
		var next := surface
		if kind == _CAVE_RAVINE:
			next = _ravine_open_floor(feature, top, surface)
		elif kind == _CAVE_CAVERN:
			next = _cavern_open_floor(feature, x, z, top, surface)
		elif kind == _CAVE_TUNNEL:
			next = _tunnel_open_floor(feature, x, z, surface)
		if next < floor_y:
			floor_y = next
	if floor_y < _bedrock_thickness:
		return _bedrock_thickness
	return floor_y


func _ravine_open_floor(feature: Dictionary, top: int, surface: int) -> int:
	var y1 := int(feature["y1"])
	var y0 := int(feature["y0"])
	# A closed ravine stops under the roof, so its top is below the surface voxel.
	if y1 < top or y0 > top:
		return surface
	return y0


func _cavern_open_floor(feature: Dictionary, x: int, z: int, top: int, surface: int) -> int:
	var y1 := int(feature["y1"])
	var y0 := int(feature["y0"])
	if y1 < top or y0 > top:
		return surface
	if not _cavern_hits(feature, x, top, z):
		return surface
	return y0


## Mouth tubes are not a solid vertical span. Walk only the air that touches this surface.
func _tunnel_open_floor(feature: Dictionary, x: int, z: int, surface: int) -> int:
	if int(feature.get("mouth_segment", -1)) < 0:
		return surface
	var top := surface - 1
	if top < int(feature["y0"]) or top > int(feature["y1"]):
		return surface
	if not _tunnel_hits(feature, x, top, z):
		return surface
	var y := top
	var limit := maxi(int(feature["y0"]), _bedrock_thickness)
	var guard := _column_depth
	while y > limit and guard > 0 and _tunnel_hits(feature, x, y - 1, z):
		y -= 1
		guard -= 1
	return y


## Generated bytes only. Misses stay at the seed height. The walk stops at the first solid.
func _lower_dug_shaft(x: int, z: int, surface: int, scratch: Dictionary) -> int:
	if _cache == null:
		return surface
	var y := surface - 1
	if y < _bedrock_thickness:
		return surface
	var origin := _column_block_origin(x, y, z)
	if not _has_generated_block(origin):
		return surface
	if _generated_voxel(x, y, z, origin, scratch) != AIR:
		return surface
	var floor_y := y
	var guard := _column_depth
	while y > _bedrock_thickness and guard > 0:
		guard -= 1
		var below := y - 1
		var below_origin := origin
		if below < origin.y:
			below_origin = _column_block_origin(x, below, z)
			if not _has_generated_block(below_origin):
				break
		var id := _generated_voxel(x, below, z, below_origin, scratch)
		if id != AIR:
			break
		y = below
		floor_y = y
		origin = below_origin
	return floor_y


func _column_block_origin(x: int, y: int, z: int) -> Vector3i:
	return Vector3i(
		_floor_div(x, _COLUMN_BLOCK) * _COLUMN_BLOCK,
		_floor_div(y, _COLUMN_BLOCK) * _COLUMN_BLOCK,
		_floor_div(z, _COLUMN_BLOCK) * _COLUMN_BLOCK
	)


func _generated_voxel(x: int, y: int, z: int, origin: Vector3i, scratch: Dictionary) -> int:
	var key := "b:%d,%d,%d" % [origin.x, origin.y, origin.z]
	var buffer: VoxelBuffer = scratch.get(key) as VoxelBuffer
	if buffer == null:
		buffer = VoxelBuffer.new()
		buffer.create(_COLUMN_BLOCK, _COLUMN_BLOCK, _COLUMN_BLOCK)
		# Non-blocking. The voxel fill uses the blocking restore on this same cache.
		if _cache == null or not _cache.has_method(&"try_restore_nowait") or not _cache.try_restore_nowait(buffer, origin, 0):
			return -1
		scratch[key] = buffer
	return buffer.get_voxel(x - origin.x, y - origin.y, z - origin.z, VoxelBuffer.CHANNEL_TYPE)


func _keep_block(origin: Vector3i, lod: int, buffer: VoxelBuffer) -> void:
	_forget_request(_block_key(origin, lod))
	if lod == 0:
		_remember_generated_block(origin)
	if _cache == null:
		return
	_cache.store_type_channel(origin, lod, buffer)


## True when this run filled the block at origin. A skipped or rejected block is not in that set.
static func block_was_generated(origin: Vector3i) -> bool:
	return _has_generated_block(origin)


static func _remember_generated_block(origin: Vector3i) -> void:
	_column_mutex.lock()
	_generated_columns[origin] = true
	_column_mutex.unlock()


static func _has_generated_block(origin: Vector3i) -> bool:
	# The fill takes this same lock when it remembers a column. Do not wait on it.
	if not _column_mutex.try_lock():
		return false
	var found: bool = _generated_columns.has(origin)
	_column_mutex.unlock()
	return found


static func _remember_main_thread() -> void:
	_main_thread_id = int(OS.get_thread_caller_id())
	_have_main_thread = true


static func _runs_on_main_thread() -> bool:
	var here := int(OS.get_thread_caller_id())
	if _have_main_thread:
		return here == _main_thread_id
	return here == int(OS.get_main_thread_id())


static func _enter_fill() -> void:
	var id := int(OS.get_thread_caller_id())
	_reenter_mutex.lock()
	_reenter_depth[id] = int(_reenter_depth.get(id, 0)) + 1
	_reenter_mutex.unlock()


static func _leave_fill() -> void:
	var id := int(OS.get_thread_caller_id())
	_reenter_mutex.lock()
	var depth := int(_reenter_depth.get(id, 1)) - 1
	if depth <= 0:
		_reenter_depth.erase(id)
	else:
		_reenter_depth[id] = depth
	_reenter_mutex.unlock()


static func _inside_fill() -> bool:
	var id := int(OS.get_thread_caller_id())
	_reenter_mutex.lock()
	var depth := int(_reenter_depth.get(id, 0))
	_reenter_mutex.unlock()
	return depth > 0


## True when building a LOD cell on this thread would sit inside the gameplay
## frame, or inside a voxel fill that holds the generator locks.
static func sample_blocks_this_thread() -> bool:
	return _runs_on_main_thread() or _inside_fill()


static func _clear_generated_columns() -> void:
	_column_mutex.lock()
	_generated_columns.clear()
	_column_mutex.unlock()


func _surface_from_hill(x: int, z: int, hill: float, cache: Dictionary) -> int:
	return _surface_from_drop(hill, _crater_sample(x, z, cache).x)


func _surface_from_drop(hill: float, drop: float) -> int:
	var raw := float(_column_depth) + hill - drop
	# Leave the bedrock buried. Bowls and basin floors cannot lower the surface onto it.
	return maxi(_bedrock_thickness + 1, roundi(raw))


## Surface in x, ice flag in y. One crater walk supplies the drop and the floor flag.
## Ice is the surface voxel of a deep crater floor inside a winning sheet cell.
func _column_land(x: int, z: int, cache: Dictionary) -> Vector2i:
	var hill := _hills(x, z)
	var sample := _crater_sample(x, z, cache)
	var surface := _surface_from_drop(hill, sample.x)
	var hill_top := maxi(1, roundi(float(_column_depth) + hill))
	var ice := 0
	if sample.y > 0.0 and surface <= hill_top - 4 and _ice_sheet_wins(x, z):
		ice = 1
	return Vector2i(surface, ice)


func _ice_sheet_wins(x: int, z: int) -> bool:
	var cell := maxi(_ice_sheet_cell, 1)
	var cell_x := _floor_div(x, cell)
	var cell_z := _floor_div(z, cell)
	var h := _hash2(cell_x + _ICE_SALT, cell_z - _ICE_SALT)
	return float(posmod(h, 1000)) / 1000.0 < _ice_sheet_rarity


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
	_copy_cave_balance(balance)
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


func _copy_cave_balance(balance: Node) -> void:
	_ice_sheet_cell = maxi(_read_int(balance, "ice_sheet_cell", 8), 1)
	_ice_sheet_rarity = clampf(_read_float(balance, "ice_sheet_rarity", 0.45), 0.0, 1.0)
	_cave_tunnel_cell = maxi(_read_int(balance, "cave_tunnel_cell", 64), 1)
	_cave_tunnel_rarity = clampf(_read_float(balance, "cave_tunnel_rarity", 0.58), 0.0, 1.0)
	_cave_tunnel_radius_min = maxi(_read_int(balance, "cave_tunnel_radius_min", 1), 0)
	_cave_tunnel_radius_max = maxi(_read_int(balance, "cave_tunnel_radius_max", 4), _cave_tunnel_radius_min)
	_cave_tunnel_length_min = maxi(_read_int(balance, "cave_tunnel_length_min", 14), 0)
	_cave_tunnel_length_max = maxi(_read_int(balance, "cave_tunnel_length_max", 96), _cave_tunnel_length_min)
	_cave_tunnel_mouth_chance = clampf(_read_float(balance, "cave_tunnel_mouth_chance", 0.50), 0.0, 1.0)
	_cave_ravine_cell = maxi(_read_int(balance, "cave_ravine_cell", 112), 1)
	_cave_ravine_rarity = clampf(_read_float(balance, "cave_ravine_rarity", 0.12), 0.0, 1.0)
	_cave_ravine_width_min = maxi(_read_int(balance, "cave_ravine_width_min", 3), 0)
	_cave_ravine_width_max = maxi(_read_int(balance, "cave_ravine_width_max", 9), _cave_ravine_width_min)
	_cave_ravine_length_min = maxi(_read_int(balance, "cave_ravine_length_min", 40), 0)
	_cave_ravine_length_max = maxi(_read_int(balance, "cave_ravine_length_max", 150), _cave_ravine_length_min)
	_cave_ravine_depth_min = maxi(_read_int(balance, "cave_ravine_depth_min", 10), 0)
	_cave_ravine_depth_max = maxi(_read_int(balance, "cave_ravine_depth_max", 85), _cave_ravine_depth_min)
	_cave_ravine_open_chance = clampf(_read_float(balance, "cave_ravine_open_chance", 0.40), 0.0, 1.0)
	_cave_cavern_cell = maxi(_read_int(balance, "cave_cavern_cell", 72), 1)
	_cave_cavern_rarity = clampf(_read_float(balance, "cave_cavern_rarity", 0.41), 0.0, 1.0)
	_cave_cavern_radius_min = maxi(_read_int(balance, "cave_cavern_radius_min", 4), 0)
	_cave_cavern_radius_max = maxi(_read_int(balance, "cave_cavern_radius_max", 16), _cave_cavern_radius_min)
	_cave_cavern_height_min = maxi(_read_int(balance, "cave_cavern_height_min", 3), 0)
	_cave_cavern_height_max = maxi(_read_int(balance, "cave_cavern_height_max", 12), _cave_cavern_height_min)
	_cave_cavern_open_chance = clampf(_read_float(balance, "cave_cavern_open_chance", 0.25), 0.0, 1.0)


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


## Drop in x. Y is 1 when any crater in this walk puts the column on a floor.
## Each tier cell's center, radius, depth, and rim are resolved once into cache.
func _crater_sample(x: int, z: int, cache: Dictionary) -> Vector2:
	var cells := _reuse_map(cache, _CRATER_CELLS)
	var drop := 0.0
	var on_floor := 0.0
	for tier in _tiers:
		var cell := int(tier["cell"])
		if cell <= 0:
			continue
		var cell_x := _floor_div(x, cell)
		var cell_z := _floor_div(z, cell)
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var part := _apply_crater(x, z, _crater_record(cells, tier, cell_x + dx, cell_z + dz))
				drop += part.x
				if part.y > 0.0:
					on_floor = 1.0
	return Vector2(drop, on_floor)


## One 16 m block, plus the one-cell halo every column in it can touch.
func _prepare_crater_blocks(cache: Dictionary, x0: int, z0: int, x1: int, z1: int) -> void:
	var bx0 := _floor_div(x0, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bz0 := _floor_div(z0, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bx1 := _floor_div(x1, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bz1 := _floor_div(z1, _COLUMN_BLOCK) * _COLUMN_BLOCK
	for bx in range(bx0, bx1 + 1, _COLUMN_BLOCK):
		for bz in range(bz0, bz1 + 1, _COLUMN_BLOCK):
			_prepare_crater_block(cache, bx, bz)


func _prepare_crater_block(cache: Dictionary, origin_x: int, origin_z: int) -> void:
	var blocks := _reuse_map(cache, _CRATER_BLOCKS)
	var mark := Vector2i(origin_x, origin_z)
	if blocks.has(mark):
		return
	var cells := _reuse_map(cache, _CRATER_CELLS)
	var x1 := origin_x + _COLUMN_BLOCK - 1
	var z1 := origin_z + _COLUMN_BLOCK - 1
	for tier in _tiers:
		var cell := int(tier["cell"])
		if cell <= 0:
			continue
		var cx0 := _floor_div(origin_x, cell) - 1
		var cx1 := _floor_div(x1, cell) + 1
		var cz0 := _floor_div(origin_z, cell) - 1
		var cz1 := _floor_div(z1, cell) + 1
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				_crater_record(cells, tier, cx, cz)
	blocks[mark] = true


func _crater_record(cells: Dictionary, tier: Dictionary, cell_x: int, cell_z: int) -> Dictionary:
	var key := Vector3i(int(tier["salt"]), cell_x, cell_z)
	if cells.has(key):
		return cells[key] as Dictionary
	var rec := _crater_cell(tier, cell_x, cell_z)
	cells[key] = rec
	return rec


## Center, radius, depth, and rim for one tier cell. The column only measures distance.
func _crater_cell(tier: Dictionary, cell_x: int, cell_z: int) -> Dictionary:
	var cell := int(tier["cell"])
	var salt := int(tier["salt"])
	var h := _hash2(cell_x + salt, cell_z - salt)
	var rarity := float(tier["rarity"])
	if cell <= 0 or float(posmod(h, 1000)) / 1000.0 >= rarity:
		return {"on": false}
	var radius_min := int(tier["radius_min"])
	var radius_max := maxi(radius_min, int(tier["radius_max"]))
	var span := radius_max - radius_min + 1
	var radius := radius_min + posmod(h >> 3, span)
	if radius <= 0:
		return {"on": false}
	var cx := cell_x * cell + posmod(h >> 9, cell)
	var cz := cell_z * cell + posmod(h >> 17, cell)
	var depth := maxf(float(radius) * _crater_depth_scale, _crater_min_depth)
	var radius_f := float(radius)
	# Negative drop raises the surface. No raised rim until the crater is past the min radius.
	var rim_h := 0.0
	if radius > _crater_rim_min_radius:
		rim_h = minf((radius_f - float(_crater_rim_min_radius)) * _crater_rim_gain, float(_crater_rim_height_max))
	var rim_w := 0.0
	if rim_h > 0.0:
		rim_w = clampf(radius_f * _crater_rim_width_scale, float(_crater_rim_width_min), float(_crater_rim_width_max))
	var flat := bool(tier.get("flat", false))
	var inner := 0.0
	var floor_r := 0.0
	if flat:
		inner = float(mini(maxi(int(tier.get("rim", 0)), 0), radius))
	elif radius > _crater_rim_min_radius:
		var floor_f := clampf((radius_f - float(_crater_rim_min_radius)) / 64.0, 0.0, 0.55)
		floor_r = floor_f * radius_f
	return {
		"on": true,
		"cx": cx,
		"cz": cz,
		"radius": radius_f,
		"depth": depth,
		"rim_h": rim_h,
		"rim_w": rim_w,
		"flat": flat,
		"small": radius <= _crater_rim_min_radius,
		"inner": inner,
		"floor_r": floor_r,
	}


func _apply_crater(x: int, z: int, rec: Dictionary) -> Vector2:
	if not bool(rec.get("on", false)):
		return Vector2.ZERO
	var dx := float(x - int(rec["cx"]))
	var dz := float(z - int(rec["cz"]))
	var dist := sqrt(dx * dx + dz * dz)
	var radius_f := float(rec["radius"])
	var rim_w := float(rec["rim_w"])
	if dist >= radius_f + rim_w:
		return Vector2.ZERO
	var depth := float(rec["depth"])
	var rim_h := float(rec["rim_h"])
	var drop := 0.0
	var on_floor := 0.0
	if bool(rec["flat"]):
		# Tier rim is the inner slope. The floor stays flat, then blends to the raised crest.
		var inner := float(rec["inner"])
		if dist <= radius_f - inner:
			drop = depth
			on_floor = 1.0
		elif dist <= radius_f:
			var blend := (dist - (radius_f - inner)) / maxf(inner, 0.001)
			drop = lerpf(depth, -rim_h, blend)
		else:
			drop = _crater_outer_rim(dist, radius_f, rim_w, rim_h)
	elif bool(rec["small"]):
		var t := dist / radius_f
		drop = depth * (1.0 - t * t)
		# Parabola bowls have no flat floor. The center, within 1 m of full depth, counts.
		if depth - drop <= 1.0:
			on_floor = 1.0
	else:
		var floor_r := float(rec["floor_r"])
		if dist <= floor_r:
			drop = depth
			on_floor = 1.0
		elif dist <= radius_f:
			var wall := (dist - floor_r) / maxf(radius_f - floor_r, 0.001)
			var shaped := wall * wall * (3.0 - 2.0 * wall)
			drop = lerpf(depth, -rim_h, shaped)
		else:
			drop = _crater_outer_rim(dist, radius_f, rim_w, rim_h)
	return Vector2(drop, on_floor)


func _crater_outer_rim(dist: float, radius_f: float, rim_w: float, rim_h: float) -> float:
	var outward := (dist - radius_f) / maxf(rim_w, 0.001)
	var outer := outward * outward * (3.0 - 2.0 * outward)
	return -rim_h * (1.0 - outer)


## Tunnels, ravines, and caverns that can reach this column.
## The 16 m block resolves each feature once. The column still binds to its own surface,
## and only to the cells the old per-column walk would have visited.
## Records live in the caller's dictionary. This does not lock, and it does not touch the session cache.
func _caves_near(x: int, z: int, surface: int, cache: Dictionary) -> Array:
	var ready := _block_caves(cache, x, z)
	var found: Array = []
	for raw in ready:
		if raw is not Dictionary:
			continue
		var entry := raw as Dictionary
		if not _cave_reaches(entry, x, z):
			continue
		var defn: Dictionary = entry["def"]
		var kind := int(entry["kind"])
		if kind == _CAVE_TUNNEL:
			_bind_tunnel(found, defn, x, z, surface)
		elif kind == _CAVE_RAVINE:
			_bind_ravine(found, defn, x, z, surface)
		else:
			_bind_cavern(found, defn, x, z, surface)
	return found


func _prepare_cave_blocks(cache: Dictionary, x0: int, z0: int, x1: int, z1: int) -> void:
	var bx0 := _floor_div(x0, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bz0 := _floor_div(z0, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bx1 := _floor_div(x1, _COLUMN_BLOCK) * _COLUMN_BLOCK
	var bz1 := _floor_div(z1, _COLUMN_BLOCK) * _COLUMN_BLOCK
	for bx in range(bx0, bx1 + 1, _COLUMN_BLOCK):
		for bz in range(bz0, bz1 + 1, _COLUMN_BLOCK):
			_block_caves(cache, bx, bz)


func _block_caves(cache: Dictionary, x: int, z: int) -> Array:
	var blocks := _reuse_map(cache, _CAVE_BLOCKS)
	var origin := Vector2i(
		_floor_div(x, _COLUMN_BLOCK) * _COLUMN_BLOCK,
		_floor_div(z, _COLUMN_BLOCK) * _COLUMN_BLOCK
	)
	if blocks.has(origin):
		return blocks[origin] as Array
	var list := _resolve_block_caves(cache, origin.x, origin.y)
	blocks[origin] = list
	return list


func _resolve_block_caves(cache: Dictionary, origin_x: int, origin_z: int) -> Array:
	var x1 := origin_x + _COLUMN_BLOCK - 1
	var z1 := origin_z + _COLUMN_BLOCK - 1
	var list: Array = []
	var tunnel_reach := _cave_tunnel_length_max + _cave_tunnel_radius_max
	var ravine_reach := _cave_ravine_length_max + int(ceili(float(_cave_ravine_width_max) * 0.5))
	_gather_caves(list, cache, origin_x, origin_z, x1, z1, _CAVE_TUNNEL, _cave_tunnel_cell, tunnel_reach)
	_gather_caves(list, cache, origin_x, origin_z, x1, z1, _CAVE_RAVINE, _cave_ravine_cell, ravine_reach)
	_gather_caves(list, cache, origin_x, origin_z, x1, z1, _CAVE_CAVERN, _cave_cavern_cell, _cave_cavern_radius_max)
	return list


func _gather_caves(list: Array, cache: Dictionary, x0: int, z0: int, x1: int, z1: int, kind: int, cell: int, reach: int) -> void:
	var used := maxi(cell, 1)
	# Same span the per-column walk used. The square is every origin cell whose reach
	# can enter some column of this 16 m block.
	var span := _cell_span(used, reach)
	var cx0 := _floor_div(x0, used) - span
	var cx1 := _floor_div(x1, used) + span
	var cz0 := _floor_div(z0, used) - span
	var cz1 := _floor_div(z1, used) + span
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			var defn := _cave_def(cache, kind, cx, cz)
			if not bool(defn.get("on", false)):
				continue
			list.append({
				"kind": kind,
				"cx": cx,
				"cz": cz,
				"span": span,
				"cell": used,
				"def": defn,
			})


## True when this column's own cell neighborhood would have visited the feature.
func _cave_reaches(entry: Dictionary, x: int, z: int) -> bool:
	var cell := int(entry["cell"])
	if cell <= 0:
		return false
	var span := int(entry["span"])
	var cx0 := _floor_div(x, cell)
	var cz0 := _floor_div(z, cell)
	return absi(int(entry["cx"]) - cx0) <= span and absi(int(entry["cz"]) - cz0) <= span


func _cell_span(cell: int, reach: int) -> int:
	if cell <= 0 or reach <= 0:
		return 0
	return 1 + int((reach - 1) / cell)


func _cave_def(cache: Dictionary, kind: int, cell_x: int, cell_z: int) -> Dictionary:
	var defs := _reuse_map(cache, _CAVE_DEFS)
	var key := Vector3i(kind, cell_x, cell_z)
	if defs.has(key):
		return defs[key] as Dictionary
	var made := {"on": false}
	if kind == _CAVE_TUNNEL:
		made = _make_tunnel(cell_x, cell_z, cache)
	elif kind == _CAVE_RAVINE:
		made = _make_ravine(cell_x, cell_z)
	else:
		made = _make_cavern(cell_x, cell_z, cache)
	defs[key] = made
	return made


func _make_tunnel(cell_x: int, cell_z: int, cache: Dictionary) -> Dictionary:
	if _hash_unit(_cell_hash(cell_x, cell_z, _TUNNEL_SALT)) >= _cave_tunnel_rarity:
		return {"on": false}
	var radius := _hash_span(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 3), _cave_tunnel_radius_min, _cave_tunnel_radius_max)
	var length := _hash_span(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 5), _cave_tunnel_length_min, _cave_tunnel_length_max)
	if length < 3:
		if _cave_tunnel_length_max < 3:
			return {"on": false}
		length = 3
	var cell := maxi(_cave_tunnel_cell, 1)
	var yaw := _hash_unit(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 7)) * TAU
	var bend_a := _bend_from(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 9))
	var bend_b := _bend_from(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 11))
	var sx := cell_x * cell + posmod(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 13), cell)
	var sz := cell_z * cell + posmod(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 15), cell)
	var mouth := _hash_unit(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 17)) < _cave_tunnel_mouth_chance
	var mouth_at_end := mouth and posmod(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 19), 2) == 1
	var parts := _tunnel_lengths(length, radius, _cell_hash(cell_x, cell_z, _TUNNEL_SALT + 21), mouth)
	if mouth_at_end:
		parts = Vector3i(parts.z, parts.y, parts.x)
	var points := PackedVector3Array()
	var pos := Vector2(float(sx), float(sz))
	var heading := yaw
	var lens := [parts.x, parts.y, parts.z]
	points.append(_tunnel_control(cell_x, cell_z, 0, pos, radius, mouth and not mouth_at_end, cache))
	for i in 3:
		if i == 1:
			heading += bend_a
		elif i == 2:
			heading += bend_b
		pos += Vector2(cos(heading), sin(heading)) * float(lens[i])
		var at_mouth := mouth and mouth_at_end and i == 2
		points.append(_tunnel_control(cell_x, cell_z, i + 1, pos, radius, at_mouth, cache))
	var mouth_segment := -1
	if mouth:
		mouth_segment = 2 if mouth_at_end else 0
	return {
		"on": true,
		"points": points,
		"radius": float(radius),
		"span": _tube_span(points, float(radius)),
		"mouth_segment": mouth_segment,
	}


func _tunnel_lengths(length: int, radius: int, h: int, mouth: bool) -> Vector3i:
	if mouth:
		var dive := mini(maxi(radius * 2, 4), length - 2)
		var rest := length - dive
		var b := 1 + posmod(h, rest - 1)
		var c := rest - b
		return Vector3i(dive, b, c)
	var a := 1 + posmod(h, length - 2)
	var rest2 := length - a
	var b2 := 1 + posmod(h >> 8, rest2 - 1)
	var c2 := rest2 - b2
	return Vector3i(a, b2, c2)


func _tunnel_control(cell_x: int, cell_z: int, index: int, pos: Vector2, radius: int, at_mouth: bool, cache: Dictionary) -> Vector3:
	var surf := _surface_at(roundi(pos.x), roundi(pos.y), cache)
	var py := float(surf - 1)
	if not at_mouth:
		var u := _hash_unit(_cell_hash(cell_x, cell_z, _TUNNEL_SALT + 23 + index * 2))
		py = _buried_center_y(surf, radius, u)
	return Vector3(pos.x, py, pos.y)


func _buried_center_y(surface: int, radius: int, u: float) -> float:
	var hi := (surface - 1) - (_CAVE_ROOF + maxi(radius, 0))
	var lo := _bedrock_thickness
	if hi <= lo:
		return float(lo)
	return lerpf(float(hi), float(lo), clampf(u, 0.0, 1.0))


func _tube_span(points: PackedVector3Array, radius: float) -> Vector2i:
	var lo := points[0].y
	var hi := lo
	for i in points.size():
		lo = minf(lo, points[i].y)
		hi = maxf(hi, points[i].y)
	return Vector2i(maxi(_bedrock_thickness, floori(lo - radius)), ceili(hi + radius))


func _bind_tunnel(found: Array, defn: Dictionary, x: int, z: int, surface: int) -> void:
	var points := defn["points"] as PackedVector3Array
	var radius := float(defn["radius"])
	if points.size() < 2 or not _polyline_hits_xz(points, x, z, radius):
		return
	var span: Vector2i = defn["span"]
	var mouth_segment := int(defn["mouth_segment"])
	var roof_y := surface - 1 - _CAVE_ROOF
	var y_cap := roof_y
	if mouth_segment >= 0:
		y_cap = surface - 1
	var y0 := maxi(span.x, _bedrock_thickness)
	var y1 := mini(span.y, y_cap)
	if y0 > y1:
		return
	found.append({
		"kind": _CAVE_TUNNEL,
		"y0": y0,
		"y1": y1,
		"roof_y": roof_y,
		"mouth_segment": mouth_segment,
		"radius": radius,
		"points": points,
	})


func _make_ravine(cell_x: int, cell_z: int) -> Dictionary:
	if _hash_unit(_cell_hash(cell_x, cell_z, _RAVINE_SALT)) >= _cave_ravine_rarity:
		return {"on": false}
	var cell := maxi(_cave_ravine_cell, 1)
	var width := _hash_span(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 3), _cave_ravine_width_min, _cave_ravine_width_max)
	var length := _hash_span(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 5), _cave_ravine_length_min, _cave_ravine_length_max)
	var depth := _hash_span(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 7), _cave_ravine_depth_min, _cave_ravine_depth_max)
	var yaw := _hash_unit(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 9)) * TAU
	var ax := cell_x * cell + posmod(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 11), cell)
	var az := cell_z * cell + posmod(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 13), cell)
	return {
		"on": true,
		"ax": float(ax),
		"az": float(az),
		"bx": float(ax) + cos(yaw) * float(maxi(length, 0)),
		"bz": float(az) + sin(yaw) * float(maxi(length, 0)),
		"half_w": float(width) * 0.5,
		"depth": depth,
		"open": _hash_unit(_cell_hash(cell_x, cell_z, _RAVINE_SALT + 15)) < _cave_ravine_open_chance,
	}


func _bind_ravine(found: Array, defn: Dictionary, x: int, z: int, surface: int) -> void:
	var half := float(defn["half_w"])
	if half <= 0.0:
		return
	if _xz_dist_sq(float(x), float(z), float(defn["ax"]), float(defn["az"]), float(defn["bx"]), float(defn["bz"])) > half * half:
		return
	var depth := int(defn["depth"])
	var y0 := _bedrock_thickness
	var y1 := surface - 1
	if bool(defn["open"]):
		y0 = maxi(_bedrock_thickness, surface - depth)
	else:
		y1 = surface - 1 - _CAVE_ROOF
		y0 = maxi(_bedrock_thickness, y1 - depth + 1)
	if y0 > y1:
		return
	found.append({
		"kind": _CAVE_RAVINE,
		"y0": y0,
		"y1": y1,
		"ax": float(defn["ax"]),
		"az": float(defn["az"]),
		"bx": float(defn["bx"]),
		"bz": float(defn["bz"]),
		"half_w": half,
	})


func _make_cavern(cell_x: int, cell_z: int, cache: Dictionary) -> Dictionary:
	if _hash_unit(_cell_hash(cell_x, cell_z, _CAVERN_SALT)) >= _cave_cavern_rarity:
		return {"on": false}
	var rh := _hash_span(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 3), _cave_cavern_radius_min, _cave_cavern_radius_max)
	var rv := _hash_span(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 5), _cave_cavern_height_min, _cave_cavern_height_max)
	if rh <= 0 or rv <= 0:
		return {"on": false}
	var cell := maxi(_cave_cavern_cell, 1)
	var cx := cell_x * cell + posmod(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 7), cell)
	var cz := cell_z * cell + posmod(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 9), cell)
	var open := _hash_unit(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 11)) < _cave_cavern_open_chance
	var u := _hash_unit(_cell_hash(cell_x, cell_z, _CAVERN_SALT + 13))
	var surf := _surface_at(cx, cz, cache)
	return {
		"on": true,
		"cx": float(cx),
		"cy": _cavern_center_y(surf, rv, open, u),
		"cz": float(cz),
		"rh": float(rh),
		"rv": float(rv),
		"open": open,
	}


func _cavern_center_y(surface: int, rv: int, open: bool, u: float) -> float:
	if open:
		# Top sits on the surface line, so the top solid voxels near the center are inside.
		return float(surface) - float(rv)
	var cy_max := float(surface - 2 - rv)
	var cy_min := float(_bedrock_thickness)
	if cy_max < cy_min:
		cy_min = cy_max
	return lerpf(cy_min, maxf(cy_max, cy_min), clampf(u, 0.0, 1.0))


func _bind_cavern(found: Array, defn: Dictionary, x: int, z: int, surface: int) -> void:
	var rh := float(defn["rh"])
	var rv := float(defn["rv"])
	if rh <= 0.0 or rv <= 0.0:
		return
	var cx := float(defn["cx"])
	var cz := float(defn["cz"])
	var dx := float(x) - cx
	var dz := float(z) - cz
	var nx := (dx * dx + dz * dz) / (rh * rh)
	if nx > 1.0:
		return
	var cy := float(defn["cy"])
	var y_half := rv * sqrt(maxf(0.0, 1.0 - nx))
	var cap := surface - 1 if bool(defn["open"]) else surface - 2
	var y0 := maxi(_bedrock_thickness, floori(cy - y_half))
	var y1 := mini(cap, ceili(cy + y_half))
	if y0 > y1:
		return
	found.append({
		"kind": _CAVE_CAVERN,
		"y0": y0,
		"y1": y1,
		"cx": cx,
		"cy": cy,
		"cz": cz,
		"rh": rh,
		"rv": rv,
	})


## Span is checked by the caller. Above the roof, only the mouth segment may carve.
func _voxel_in_cave(features: Array, x: int, y: int, z: int) -> bool:
	if y < _bedrock_thickness or features.is_empty():
		return false
	for feature in features:
		if y < int(feature["y0"]) or y > int(feature["y1"]):
			continue
		var kind := int(feature["kind"])
		if kind == _CAVE_TUNNEL and _tunnel_hits(feature, x, y, z):
			return true
		if kind == _CAVE_RAVINE and _ravine_hits(feature, x, z):
			return true
		if kind == _CAVE_CAVERN and _cavern_hits(feature, x, y, z):
			return true
	return false


func _tunnel_hits(feature: Dictionary, x: int, y: int, z: int) -> bool:
	var points := feature["points"] as PackedVector3Array
	var radius := float(feature["radius"])
	var limit := radius * radius
	var mouth_segment := int(feature["mouth_segment"])
	var opening := y > int(feature["roof_y"])
	var p := Vector3(float(x), float(y), float(z))
	for i in points.size() - 1:
		if opening and i != mouth_segment:
			continue
		if _segment_dist_sq(p, points[i], points[i + 1]) <= limit:
			return true
	return false


func _ravine_hits(feature: Dictionary, x: int, z: int) -> bool:
	var half := float(feature["half_w"])
	return _xz_dist_sq(float(x), float(z), float(feature["ax"]), float(feature["az"]), float(feature["bx"]), float(feature["bz"])) <= half * half


func _cavern_hits(feature: Dictionary, x: int, y: int, z: int) -> bool:
	var rh := float(feature["rh"])
	var rv := float(feature["rv"])
	if rh <= 0.0 or rv <= 0.0:
		return false
	var dx := float(x) - float(feature["cx"])
	var dy := float(y) - float(feature["cy"])
	var dz := float(z) - float(feature["cz"])
	return (dx * dx + dz * dz) / (rh * rh) + (dy * dy) / (rv * rv) <= 1.0


func _polyline_hits_xz(points: PackedVector3Array, x: int, z: int, radius: float) -> bool:
	var limit := radius * radius
	var fx := float(x)
	var fz := float(z)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		if _xz_dist_sq(fx, fz, a.x, a.z, b.x, b.z) <= limit:
			return true
	return false


func _segment_dist_sq(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 <= 0.000001:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


func _xz_dist_sq(x: float, z: float, ax: float, az: float, bx: float, bz: float) -> float:
	var abx := bx - ax
	var abz := bz - az
	var len2 := abx * abx + abz * abz
	var dx := x - ax
	var dz := z - az
	if len2 <= 0.000001:
		return dx * dx + dz * dz
	var t := clampf((dx * abx + dz * abz) / len2, 0.0, 1.0)
	var px := x - (ax + abx * t)
	var pz := z - (az + abz * t)
	return px * px + pz * pz


func _surface_at(x: int, z: int, cache: Dictionary) -> int:
	return _surface_from_hill(x, z, _hills(x, z), cache)


## One nested dictionary per caller cache. Fills do not share it, so no lock is taken.
func _reuse(cache: Dictionary) -> Dictionary:
	var found: Variant = cache.get(_REUSE_KEY)
	if found is Dictionary:
		return found
	var made := {}
	cache[_REUSE_KEY] = made
	return made


func _reuse_map(cache: Dictionary, name: StringName) -> Dictionary:
	var box := _reuse(cache)
	var found: Variant = box.get(name)
	if found is Dictionary:
		return found
	var made := {}
	box[name] = made
	return made


func _cell_hash(cell_x: int, cell_z: int, salt: int) -> int:
	return _hash2(cell_x + salt, cell_z - salt)


func _hash_unit(h: int) -> float:
	return float(posmod(h, 1000)) / 1000.0


func _hash_span(h: int, lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + posmod(h, hi - lo + 1)


func _bend_from(h: int) -> float:
	var sign := 1.0
	if posmod(h >> 9, 2) == 0:
		sign = -1.0
	return sign * lerpf(0.4, 1.15, _hash_unit(h))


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
