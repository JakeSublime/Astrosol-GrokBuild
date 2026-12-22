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

## Viewer copy and the waiting list. Workers read these. They do not touch the scene tree.
## The frame publishes the viewer and the shelter amount, and later pastes one finished block.
## It does not walk chunks, rank the list, or sample terrain.
## Chebyshev steps from the player's chunk. Past 16 chunks a block is not generated and its air is not saved.
## On the surface the loaded world is also a cylinder of the published horizontal distance. The circle does not extend past 16 chunks.
## On the surface the next block is the closest stored chunk step, then surface, then an opening, a cliff face, or near depth, then sky.
## Once shelter_amount is at least 1, the only blocks are those inside a 112 m sphere around the body.
static var _view_mutex := Mutex.new()
static var _view_center := Vector3.ZERO
static var _view_radius := 0.0
## Viewer's horizontal view_distance in meters. 0 means it has not been published yet.
static var _view_horizontal := 0.0
static var _view_sphere_set := false
## Latest shelter_amount. 1 means exposure has reached underground_c. Workers read this float.
static var _shelter_amount := 0.0
## Key is Vector4i(origin.x, origin.y, origin.z, lod).
## Value stores block size, the block's chunk coordinates, and its band.
## The band is fixed when the block joins. A chunk cross does not clear it.
## _inflight is a key whose noise fill is already running.
## _hole_keys marks a block a worker asked for because an opening continued through a floor or a wall.
static var _skipped := {}
static var _inflight := {}
## Keys a worker or voxel request is filling right now. A missing active mark is a stuck in-flight key.
static var _active_fills := {}
static var _hole_keys := {}
## Bumps when the waiting list or the reach token changes. An idle scan does not queue more tasks.
static var _list_serial := 0
static var _idle_serial := -1
static var _reach_token := ""
## Blocks one worker already chose from stored steps. Fill threads take one. No crater walk.
static var _handoff: Array = []
## Buffers a pool task has finished. The frame pastes one when one is already waiting.
static var _paste_mutex := Mutex.new()
static var _pending_pastes: Array = []
## Set when a ready block is pasted. The frame log consumes it. Not a generation signal.
static var _pasted_ready_block := false
## One session line per rejected blob. Not a second world cache.
static var _reject_log_mutex := Mutex.new()
static var _reject_logged := {}
## One session line per dug-shaft cache surprise. Not a second world cache.
static var _dug_log_mutex := Mutex.new()
static var _dug_logged := {}
## One session line per kept in-circle block left empty, forgotten, or stuck in flight.
static var _kept_log_mutex := Mutex.new()
static var _kept_logged := {}
## One session line per opening that could not be queued.
static var _opening_log_mutex := Mutex.new()
static var _opening_logged := {}
static var _cached_type_bpp := 0
static var _epoch := 0
## WorkerThreadPool fills in flight. Capped so the pool is not flooded.
## The frame may paste one buffer while these are still running.
static var _task_mutex := Mutex.new()
static var _outstanding := 0
## One worker reserves the next few. Static so quit can tear the generator down
## while a fill thread is still leaving this lock. Not held across a column sample.
static var _rank_mutex := Mutex.new()
static var _claim_busy := false
## Column cache. Static for the same reason: a voxel thread must be able to leave lock().
static var _land_mutex := Mutex.new()
## Cave definitions for this run. Cleared with the column cache. Not held across a column sample.
static var _cave_mutex := Mutex.new()
static var _reenter_mutex := Mutex.new()
static var _reenter_depth := {}
static var _main_thread_id := 0
static var _have_main_thread := false

## How many skipped-block fills may run on the pool together.
const _MAX_CONCURRENT_FILLS := 4
## Extra voxels above column depth, hill amplitude, and the tallest raised crater rim. That high is sky, so the fill writes air.
const _HILL_SKY_MARGIN := 2.0
## Chunk edge. Past this many Chebyshev steps the block is not generated.
const _CHUNK_M := 16
## Same 16 m edge as a mesh block. Dug-shaft reads use it as the stored block origin.
const _COLUMN_BLOCK := 16
const _COLUMN_REACH := 16
## Ice is a one-block sheet on the shaded +Z side of a crater of radius 12 m or more.
## The sheet replaces the exposed crater face, including a wall step.
## A non-basin floor band is at least 20 percent of that crater's floor radius, and never less than the measured shade width.
## Basins keep the measured shade width. Radius 12 to 19 use a 60 degree arc. Radius 20 and up use a 90 degree arc.
## Workers only read these.
const _ICE_MIN_RADIUS := 12.0
const _ICE_LIP_RADIUS := 20.0
const _ICE_WALL_CLIMB := 0.25
const _ICE_ARC_DEG := 90.0
const _ICE_LIP_ARC_DEG := 60.0
const _ICE_FLOOR_BAND_FRACTION := 0.20
const _ICE_BAND_RADII: Array[float] = [12.0, 18.0, 20.0, 22.0, 30.0, 40.0, 70.0, 113.0]
const _ICE_BAND_WIDTHS: Array[float] = [1.0, 1.0, 1.0, 1.5, 2.5, 3.5, 6.5, 13.0]
## Center chunk and one chunk each way, corners included.
const _NEAR_STEP := 1
## 3 by 3 depth, and the underground sphere around the body. Seven chunks of 16 m.
const _BODY_REACH_M := 112.0
const _BAND_SURFACE := 0
const _BAND_HOLE := 1
const _BAND_SKY := 2
## Under the surface, inside 112 m, and not the surface block. Filled only in the 3 by 3.
const _BAND_DEPTH := 3
## Exposed drop beside a lower neighbor column. Kept on every ring inside the view cylinder.
const _BAND_CLIFF := 4
## Joined on the gameplay thread. A worker assigns a real band with one column sample.
const _BAND_UNKNOWN := -1
## One sample already showed this block is not surface, hole, depth, or sky.
const _BAND_NONE := -2
## How many stored winners one worker reserves. Each fill thread takes one.
const _CLAIM_FEW := 4
## Column depth + hill amplitude + tallest rim + margin. Published from the balance copy.
static var _sky_cap_y := 161.0
## Cell hashes. Same _hash2(cell + salt, cell - salt) pattern as crater tiers.
const _TUNNEL_SALT := 4001
const _RAVINE_SALT := 5003
const _CAVERN_SALT := 6007
const _CAVE_TUNNEL := 0
const _CAVE_RAVINE := 1
const _CAVE_CAVERN := 2
## Rock left over a buried tunnel and over a closed ravine. A few blocks.
const _CAVE_ROOF := 4

# One site is a 10-block cell. A separate salt keeps each ore's cells from matching.
# Copied from Balance on the main thread. Workers only read these.
var _ore_site := 10
var _pocket_period := 3
var _pocket_threshold := 0.82

# Copied from Balance on the main thread in _init. Workers only read these.
const _SessionCache := preload("res://scripts/world/session_cache.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

var _cache = null
## One column's surface and ice flag. A fill reuses the column a band sample already walked.
var _land_cache := {}
## Tunnel, ravine, and cavern definitions. Key is Vector3i(kind, cell_x, cell_z).
var _cave_defs := {}
## Ore rules copied once from the curves. The voxel loop does not build a fresh lookup.
var _ore_count := 0
var _ore_ids := PackedInt32Array()
var _ore_mins := PackedInt32Array()
var _ore_maxs := PackedInt32Array()
var _ore_salts := PackedInt32Array()
var _ore_spans := PackedInt32Array()
var _ore_points: Array = []
## Curve percent at each integer depth. Index is depth. Built once in _bind_ore_tables.
var _ore_curve_at: Array = []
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
	_land_mutex.lock()
	_land_cache.clear()
	_land_mutex.unlock()
	_cave_mutex.lock()
	_cave_defs.clear()
	_cave_mutex.unlock()
	_world_seed = world_seed
	var cache := _SessionCache.new()
	if cache.open_session(world_seed):
		_cache = cache
	else:
		_cache = null
		_GameLog.append_line("Moon generator failure: session cache did not open, so filled blocks will not be stored.")


# VoxelMesherBlocky builds cubes from CHANNEL_TYPE ids. An SDF channel is for
# smooth meshers and cannot carry these discrete material ids.
func _get_used_channels_mask() -> int:
	return VoxelBuffer.CHANNEL_TYPE_BIT


func _generate_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if shutting_down:
		return
	_enter_fill()
	_generate_block_work(out_buffer, origin_in_voxels, lod)
	_leave_fill()


func _generate_block_work(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> void:
	if shutting_down:
		return
	if _restore_cached(out_buffer, origin_in_voxels, lod):
		_drop_paste_for_key(_block_key(origin_in_voxels, lod))
		_clear_inflight(_block_key(origin_in_voxels, lod))
		return
	var block_size := out_buffer.get_size().x
	if block_size <= 0:
		return
	# Above the cap, and below the world, the engine keeps the air it handed us.
	# That air is not written into the session map.
	if _outside_column(origin_in_voxels, block_size, lod):
		return
	# The runner also calls this on the gameplay thread when its own pool is busy.
	# Put the block back with its chunk coordinates and do not sample.
	# Do not walk the waiting list and do not add_task: a busy pool would fill on this caller.
	if _on_main_thread():
		_defer_unsampled(origin_in_voxels, lod, block_size)
		_note_kept_if_forgotten(origin_in_voxels, lod, block_size, "gameplay request left no waiting or in-flight record")
		return
	if shutting_down:
		return
	# The viewer handed this thread one block. A kept block is written here.
	# A waiting or in-flight key does not skip that write. An unfinished block is remembered.
	# If this call cannot finish the fill, the key stays waiting or in flight for a later paste.
	# Do not add_task: a busy pool would fill on this caller.
	var key := _block_key(origin_in_voxels, lod)
	var paste_job := _take_paste_for_key(key)
	if not paste_job.is_empty():
		if _apply_paste_job_to_buffer(out_buffer, paste_job):
			_forget_skipped(key)
			_clear_inflight(key)
			return
		_restore_skipped(paste_job)
	if not _key_inflight(key) and not _try_claim(key):
		if not _key_inflight(key):
			_defer_unsampled(origin_in_voxels, lod, block_size)
			_note_kept_if_left_empty(origin_in_voxels, lod, block_size, "voxel request could not claim the block")
			return
	_mark_fill_active(key)
	_remember_inflight_record(key, block_size, origin_in_voxels, lod)
	var result := _fill_block(out_buffer, origin_in_voxels, lod)
	if shutting_down:
		_publish_unfinished(key, _make_record(block_size, origin_in_voxels, lod, _BAND_UNKNOWN, _is_hole(key)))
		_mark_fill_done_key(key)
		return
	if str(result.get("status", "")) == "abort":
		_publish_unfinished(key, _make_record(block_size, origin_in_voxels, lod, _BAND_UNKNOWN, _is_hole(key)))
		_mark_fill_done_key(key)
		_note_kept_if_left_empty(origin_in_voxels, lod, block_size, "voxel request aborted before the kept fill finished")
		return
	if str(result.get("status", "")) == "unfinished":
		var unfinished: Variant = result.get("record", {})
		if unfinished is Dictionary:
			_publish_unfinished(key, unfinished)
			var band := int((unfinished as Dictionary).get("band", _BAND_UNKNOWN))
			if band == _BAND_SURFACE or band == _BAND_SKY or band == _BAND_HOLE or band == _BAND_CLIFF:
				_note_kept_if_left_empty(origin_in_voxels, lod, block_size, "kept surface, sky, hole, or cliff fill returned unfinished")
		else:
			_publish_unfinished(key, _make_record(block_size, origin_in_voxels, lod, _BAND_UNKNOWN, _is_hole(key)))
			_note_kept_if_left_empty(origin_in_voxels, lod, block_size, "unfinished fill had no waiting record")
		_mark_fill_done_key(key)
		return
	if str(result.get("status", "")) == "skip":
		_forget_skipped(key)
		_clear_inflight(key)
		_mark_fill_done_key(key)
		return
	var raw_bytes: Variant = result.get("bytes", PackedByteArray())
	if raw_bytes is PackedByteArray and _cache != null:
		_cache.store_type_bytes(origin_in_voxels, lod, raw_bytes)
	_drop_paste_for_key(key)
	_forget_skipped(key)
	_clear_inflight(key)
	_mark_fill_done_key(key)


## Stores the viewer copy workers read. Does not touch the scene tree or sample terrain.
## horizontal is the viewer's view_distance. The same publish wakes a refill when that distance changes.
static func set_view_sphere(center: Vector3, radius: float, horizontal: float = 0.0) -> void:
	_view_mutex.lock()
	_view_center = center
	_view_radius = radius
	_view_horizontal = horizontal
	_view_sphere_set = true
	_touch_reach_locked()
	_view_mutex.unlock()


## Stores the latest shelter amount for workers. Does not sample temperature or touch the tree.
## shelter_amount >= 1 means fully underground.
static func set_shelter_amount(amount: float) -> void:
	_view_mutex.lock()
	_shelter_amount = amount
	_touch_reach_locked()
	_view_mutex.unlock()


## Cheap geometry for one block. No noise and no walk of the chunk square.
## Until set_view_sphere has been called at least once, returns true so setup requests are not left as air.
## On the surface this is the cylinder inside the 16-chunk square. Underground it is the 112 m sphere.
static func block_in_view_sphere(origin: Vector3i, block_size: int) -> bool:
	_view_mutex.lock()
	var ready := _view_sphere_set
	var center := _view_center
	var shelter := _shelter_amount
	var horizontal := _view_horizontal
	_view_mutex.unlock()
	if not ready:
		return true
	var hole := _is_hole(_block_key(origin, 0))
	return _geometry_allows(origin, block_size, 0, center, shelter, hole, horizontal)


## Main thread. Hands the waiting list to the pool. Does not walk keys, rank, sample, or paste.
## add_task is only called from this gameplay thread, with normal priority.
## If this thread is already a pool task, or the pool has no free slot, the blocks stay on the list.
static func schedule_entered_blocks(terrain: VoxelTerrain, max_count: int) -> void:
	if not _on_main_thread():
		return
	# A task id here means add_task would run the fill on this caller and block quit.
	if WorkerThreadPool.get_caller_task_id() != -1:
		return
	if shutting_down or max_count <= 0 or terrain == null or not is_instance_valid(terrain):
		return
	if not _work_pending():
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
	var instance_id := moon.get_instance_id()
	# Static callable. A freed generator is not entered, and a busy pool cannot run this on the caller.
	var task := Callable(moon.get_script(), &"_fill_task")
	for _slot in room:
		if shutting_down or _fill_room() <= 0:
			return
		_note_fill_started()
		WorkerThreadPool.add_task(task.bind(instance_id, epoch), false, "Moon block fill")


## Pool entry. Does not touch the generator when quit has started or the instance is gone.
static func _fill_task(instance_id: int, epoch: int) -> void:
	if shutting_down:
		_note_fill_done()
		return
	var moon = instance_from_id(instance_id)
	if moon == null or not (moon is Object) or not is_instance_valid(moon) or shutting_down:
		_note_fill_done()
		return
	(moon as Object).call(&"_fill_skipped_on_worker", epoch)


## Pool thread. Fills one block a worker already chose from stored chunk steps.
## Does not paste, does not touch the terrain node, and does not wait on the frame.
## If this task is running on the gameplay thread, it puts nothing up for a sample.
func _fill_skipped_on_worker(epoch: int) -> void:
	# Ran on the caller because the pool was busy, or quit already started. The block stays listed.
	if shutting_down or _on_main_thread():
		_note_fill_done()
		return
	var claimed := _take_one()
	if claimed.is_empty():
		_note_fill_done()
		return
	# A new world already dropped this block. Do not put it back and do not sample.
	if epoch != _epoch_now() or shutting_down:
		if shutting_down and epoch == _epoch_now():
			_release_inflight(claimed["key"])
		_note_fill_done()
		return
	if _on_main_thread() or str(claimed.get("token", "")) != _current_token():
		_restore_skipped(claimed)
		_note_fill_done()
		return
	_run_skipped_fill(
		claimed["origin"],
		int(claimed["lod"]),
		int(claimed["block_size"]),
		claimed["key"],
		epoch,
		claimed["record"]
	)
	_note_fill_done()


func _run_skipped_fill(origin: Vector3i, lod: int, block_size: int, key: Vector4i, epoch: int, record: Dictionary) -> void:
	var packed := {"key": key, "block_size": block_size, "record": record}
	if _on_main_thread():
		_restore_skipped(packed)
		return
	if epoch != _epoch_now():
		return
	if shutting_down:
		_release_inflight(key)
		return
	if block_size <= 0:
		_restore_skipped(packed)
		return
	if not block_in_view_sphere(origin, block_size):
		_restore_skipped(packed)
		return
	var saved := PackedByteArray()
	if _cache != null:
		# Peeked bytes are a snapshot. Callers may read them. They must not write them.
		saved = _cache.peek_type_bytes(origin, lod)
	if not saved.is_empty():
		if shutting_down or epoch != _epoch_now():
			if shutting_down and epoch == _epoch_now():
				_release_inflight(key)
			elif epoch == _epoch_now():
				_restore_skipped(packed)
			return
		if not block_in_view_sphere(origin, block_size):
			_restore_skipped(packed)
			return
		# A 16 m session blob is not this block. Leave it and fill the block.
		if not _type_bytes_fit_block(block_size, saved):
			_note_cache_reject(origin, saved.size())
		else:
			_enqueue_paste(origin, block_size, key, saved, epoch, record)
			_mark_fill_done_key(key)
			return
	var buffer := VoxelBuffer.new()
	buffer.create(block_size, block_size, block_size)
	if shutting_down or epoch != _epoch_now() or _on_main_thread():
		if epoch == _epoch_now():
			if shutting_down:
				_release_inflight(key)
			else:
				_restore_skipped(packed)
		return
	_mark_fill_active(key)
	var result := _fill_block(buffer, origin, lod)
	if shutting_down or epoch != _epoch_now():
		if shutting_down and epoch == _epoch_now():
			_release_inflight(key)
		elif epoch == _epoch_now():
			_restore_skipped(packed)
		return
	if _on_main_thread() or str(result.get("status", "")) == "abort":
		_restore_skipped(packed)
		return
	if str(result.get("status", "")) == "unfinished":
		var unfinished: Variant = result.get("record", {})
		if unfinished is Dictionary:
			_publish_unfinished(key, unfinished)
		else:
			_restore_skipped(packed)
		return
	if str(result.get("status", "")) == "skip":
		# Sky bytes belong on the placeholder the engine still holds as empty.
		var skip_bytes: Variant = result.get("bytes", PackedByteArray())
		if skip_bytes is PackedByteArray and not (skip_bytes as PackedByteArray).is_empty():
			_enqueue_paste(origin, block_size, key, skip_bytes, epoch, record, false)
		else:
			_restore_skipped(packed)
			_note_kept_chunk_log(origin, lod, "Moon generator surprise: skip fill at (%d, %d, %d) lod %d had no sky bytes to paste." % [origin.x, origin.y, origin.z, lod])
		_mark_fill_done_key(key)
		return
	if not block_in_view_sphere(origin, block_size):
		_restore_skipped(packed)
		return
	var raw_bytes: Variant = result.get("bytes", PackedByteArray())
	if not (raw_bytes is PackedByteArray):
		_restore_skipped(packed)
		return
	# Bytes stay off the session map until the frame pastes them onto the placeholder.
	_enqueue_paste(origin, block_size, key, raw_bytes, epoch, record, true)
	_mark_fill_done_key(key)


func _enqueue_paste(origin: Vector3i, block_size: int, key: Vector4i, bytes: PackedByteArray, epoch: int, record: Dictionary, store_bytes: bool = true) -> void:
	if epoch != _epoch_now() or shutting_down:
		if shutting_down and epoch == _epoch_now():
			_release_inflight(key)
		elif epoch == _epoch_now():
			_restore_skipped({"key": key, "block_size": block_size, "record": record})
		return
	_paste_mutex.lock()
	_pending_pastes.append({
		"origin": origin,
		"block_size": block_size,
		"key": key,
		"bytes": bytes,
		"epoch": epoch,
		"record": record,
		"store": store_bytes,
	})
	_paste_mutex.unlock()
	_wake_waiting_list()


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


## One-shot. True only if the last hand_off pasted a block. Clears either way.
static func consume_pasted_ready_block() -> bool:
	var pasted := _pasted_ready_block
	_pasted_ready_block = false
	return pasted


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


## Quit only. Workers are already returning. This does not run during play.
## A delay here re-enters the engine while the tree is leaving, so this only spins.
static func wait_for_fills() -> void:
	var spins := 0
	while spins < 2000000:
		_task_mutex.lock()
		var left := _outstanding
		_task_mutex.unlock()
		if left <= 0:
			return
		spins += 1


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
		_restore_skipped(job)
		return
	if not block_in_view_sphere(origin, block_size):
		_restore_skipped(job)
		return
	var raw_bytes: Variant = job["bytes"]
	if not (raw_bytes is PackedByteArray):
		_restore_skipped(job)
		return
	var block_bytes: PackedByteArray = raw_bytes
	# Wrong length is not a world block. Do not retry it on the next frame.
	if block_bytes.is_empty() or not _type_bytes_fit_block(block_size, block_bytes):
		if not block_bytes.is_empty():
			_note_cache_reject(origin, block_bytes.size())
		_restore_skipped(job)
		return
	var buffer: Variant = _buffer_from_bytes(block_size, block_bytes)
	if not (buffer is VoxelBuffer):
		_note_cache_reject(origin, block_bytes.size())
		_restore_skipped(job)
		return
	if _paste_type_channel(terrain, origin, buffer as VoxelBuffer):
		if bool(job.get("store", true)):
			_store_pasted_bytes(terrain, origin, int(key.w), block_bytes)
		_forget_skipped(key)
		_release_inflight(key)
		_pasted_ready_block = true
		return
	if shutting_down or epoch != _epoch_now():
		if shutting_down and epoch == _epoch_now():
			_release_inflight(key)
		elif epoch == _epoch_now():
			_restore_skipped(job)
		return
	# The fill is already done. Try these same bytes on a later frame.
	_paste_mutex.lock()
	_pending_pastes.append(job)
	_paste_mutex.unlock()


static func _block_type_volume(block_size: int) -> int:
	if block_size <= 0:
		return 0
	return block_size * block_size * block_size


## Type-channel width of a fresh block buffer. Cached once. Not a world sample.
static func _fresh_type_bpp() -> int:
	if _cached_type_bpp > 0:
		return _cached_type_bpp
	var probe := VoxelBuffer.new()
	probe.create(1, 1, 1)
	# Stored blocks are 16-bit. A probe that arrives at another width is set before the fill.
	if probe.get_channel_depth(VoxelBuffer.CHANNEL_TYPE) != VoxelBuffer.DEPTH_16_BIT:
		probe.set_channel_depth(VoxelBuffer.CHANNEL_TYPE, VoxelBuffer.DEPTH_16_BIT)
	var bpp := _channel_bpp(probe)
	if bpp > 0:
		_cached_type_bpp = bpp
	return bpp


## True when the blob is this block's volume times the type channel's byte width.
static func _type_bytes_fit_block(block_size: int, bytes: PackedByteArray) -> bool:
	var volume := _block_type_volume(block_size)
	var bpp := _fresh_type_bpp()
	return volume > 0 and bpp > 0 and bytes.size() == volume * bpp


static func _type_bytes_fit_buffer(buffer: VoxelBuffer, bytes: PackedByteArray) -> bool:
	var size := buffer.get_size()
	var volume := size.x * size.y * size.z
	var bpp := _channel_bpp(buffer)
	return volume > 0 and bpp > 0 and bytes.size() == volume * bpp


static func _note_cache_reject(origin: Vector3i, length: int) -> void:
	var id := "%d,%d,%d,%d" % [origin.x, origin.y, origin.z, length]
	_reject_log_mutex.lock()
	var seen: bool = _reject_logged.has(id)
	if not seen:
		_reject_logged[id] = true
	_reject_log_mutex.unlock()
	if seen:
		return
	# The session logger copies warnings. It has no public one-shot write.
	push_warning("Cache reject at block origin (%d, %d, %d), length %d." % [origin.x, origin.y, origin.z, length])


static func _buffer_from_bytes(block_size: int, bytes: PackedByteArray) -> Variant:
	var bpp := _fresh_type_bpp()
	var depth := _depth_for_bytes(bpp)
	# Same width the block is filled with. A shorter blob is not pasted at another depth.
	if depth < 0 or not _type_bytes_fit_block(block_size, bytes):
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
		if not (job is Dictionary):
			continue
		if int(job["epoch"]) != epoch:
			continue
		if shutting_down:
			_release_inflight(job["key"])
		else:
			_restore_skipped(job)


static func _epoch_now() -> int:
	_view_mutex.lock()
	var epoch := _epoch
	_view_mutex.unlock()
	return epoch


## status is "store", "unfinished", "skip", or "abort".
## "store" carries the type-channel bytes already applied to out_buffer.
## "unfinished" carries the remembered record and does not write voxels.
func _fill_block(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> Dictionary:
	if shutting_down or _on_main_thread():
		return {"status": "abort"}
	var step := 1 << lod
	var size := out_buffer.get_size()
	var bottom := origin_in_voxels.y
	if not _ensure_type_16(out_buffer):
		return {"status": "abort"}
	var bpp := _channel_bpp(out_buffer)
	if bpp != 2 or size.x <= 0 or size.y <= 0 or size.z <= 0:
		_note_type_width_log(out_buffer)
		return {"status": "abort"}
	var voxel_count := size.x * size.y * size.z
	# Above every hill and raised crater rim. Permanent air, not a placeholder.
	if float(bottom) > _sky_cap_y:
		var sky_bytes := _bytes_uniform(voxel_count, bpp, AIR)
		if not _apply_type_bytes(out_buffer, sky_bytes):
			return {"status": "abort"}
		return {"status": "skip", "bytes": sky_bytes}
	# The whole block sits in the flat bedrock floor. No ore test.
	if bottom >= 0:
		var top_voxel := bottom + (size.y - 1) * step
		if top_voxel < _bedrock_thickness:
			var rock_bytes := _bytes_uniform(voxel_count, bpp, BEDROCK)
			if not _apply_type_bytes(out_buffer, rock_bytes):
				return {"status": "abort"}
			return {"status": "store", "bytes": rock_bytes}
	var key := _block_key(origin_in_voxels, lod)
	var hole := _is_hole(key)
	var span := _world_span(size.x, lod)
	var snap := _read_view()
	var ready := bool(snap["ready"])
	var center: Vector3 = snap["center"]
	var shelter := float(snap["shelter"])
	# Outside the underground sphere the block is unfinished. Band stays unknown so a later
	# surface visit can classify it from columns. On the surface, columns decide.
	if ready and not hole and shelter >= 1.0:
		if _aabb_dist_sq(origin_in_voxels, span, center) > _BODY_REACH_M * _BODY_REACH_M:
			return _unfinished_result(size.x, origin_in_voxels, lod, _BAND_UNKNOWN, false)
	var columns := _load_block_columns(origin_in_voxels, size, step)
	if not bool(columns.get("ok", false)):
		return {"status": "abort"}
	var surfaces: PackedInt32Array = columns["surfaces"]
	var ice_at: PackedByteArray = columns["ice"]
	var band := _terrain_band(bottom, span, surfaces)
	if hole:
		band = _BAND_HOLE
	elif band != _BAND_SURFACE and band != _BAND_SKY and _block_is_cliff_face(origin_in_voxels, size, step, bottom, span, surfaces):
		band = _BAND_CLIFF
	var kept := hole or not ready or shelter >= 1.0 or _band_is_kept(band, origin_in_voxels, span, center)
	if not kept:
		return _unfinished_result(size.x, origin_in_voxels, lod, band, false)
	var any_solid := false
	for surface in surfaces:
		if int(surface) > bottom:
			any_solid = true
			break
	# Air from the local surface up. No ore test and no cave test.
	if not any_solid:
		var air_bytes := _bytes_uniform(voxel_count, bpp, AIR)
		if not _apply_type_bytes(out_buffer, air_bytes):
			return {"status": "abort"}
		return {"status": "store", "bytes": air_bytes}
	if shutting_down:
		return {"status": "abort"}
	var y_top := bottom + (size.y - 1) * step
	var block_caves := _gather_block_caves(origin_in_voxels, size, step, bottom, y_top)
	if shutting_down:
		return {"status": "abort"}
	var bytes := _bytes_uniform(voxel_count, bpp, AIR)
	var passed := PackedInt32Array()
	passed.resize(maxi(_ore_count, 1))
	var open := false
	var open_nx := false
	var open_px := false
	var open_nz := false
	var open_pz := false
	# A plain 3 by 3 depth fill still carves its own caves. It does not start a side chain.
	var may_queue_sides := hole or band == _BAND_SURFACE or band == _BAND_CLIFF
	var bedrock_top := _bedrock_thickness
	var sx := size.x
	var sy := size.y
	var sz := size.z
	var index := 0
	for z in size.z:
		if shutting_down:
			return {"status": "abort"}
		var wz := origin_in_voxels.z + z * step
		for x in size.x:
			if shutting_down:
				return {"status": "abort"}
			var wx := origin_in_voxels.x + x * step
			var surface := int(surfaces[index])
			var ice_from := surface
			if ice_at[index] != 0:
				ice_from = _ice_sheet_bottom(wx, wz, surface, step)
			index += 1
			var caves := _caves_for_column(block_caves, wx, wz, surface, bottom, y_top)
			if shutting_down:
				return {"status": "abort"}
			var column_base := sy * (x + sx * z)
			for y in size.y:
				var wy := origin_in_voxels.y + y * step
				var id := AIR
				# Bedrock is a flat floor. Craters and caves never write air through it.
				if wy >= 0 and wy < bedrock_top:
					id = BEDROCK
				elif wy >= bedrock_top and wy < surface:
					id = _solid_id(wx, wy, wz, surface, ice_from, passed)
					if id != BEDROCK and _voxel_in_cave(caves, wx, wy, wz):
						id = AIR
				if id != AIR:
					_write_type(bytes, (column_base + y) * bpp, bpp, id)
				if y == 0 and id == AIR and origin_in_voxels.y < surface:
					open = true
				# Air on a side face below the walkable surface is a wall opening.
				# Only a surface, cliff, or already-marked opening may queue that neighbor.
				if may_queue_sides and id == AIR and wy < surface:
					if x == 0:
						open_nx = true
					if x == sx - 1:
						open_px = true
					if z == 0:
						open_nz = true
					if z == sz - 1:
						open_pz = true
	if shutting_down:
		return {"status": "abort"}
	if not _apply_type_bytes(out_buffer, bytes):
		return {"status": "abort"}
	_queue_open_floors(origin_in_voxels, lod, size.x, step, open)
	if may_queue_sides:
		_queue_open_sides(origin_in_voxels, lod, size.x, step, open_nx, open_px, open_nz, open_pz)
	return {"status": "store", "bytes": bytes}


func _unfinished_result(block_size: int, origin: Vector3i, lod: int, band: int, hole: bool) -> Dictionary:
	return {
		"status": "unfinished",
		"record": _make_record(block_size, origin, lod, band, hole),
	}


func _terrain_band(bottom: int, span: int, surfaces: PackedInt32Array) -> int:
	var top := bottom + span
	var any_surface := false
	var all_sky := true
	var within := false
	var reach := int(_BODY_REACH_M)
	for surface_value in surfaces:
		var surface := int(surface_value)
		var ground := surface - 1
		if bottom <= ground and ground < top:
			any_surface = true
		if bottom < surface or float(bottom) > _sky_cap_y:
			all_sky = false
		if bottom < surface and top > surface - reach:
			within = true
	if any_surface:
		return _BAND_SURFACE
	if all_sky:
		return _BAND_SKY
	if within:
		return _BAND_DEPTH
	return _BAND_NONE


func _band_is_kept(band: int, origin: Vector3i, span: int, center: Vector3) -> bool:
	if band == _BAND_SURFACE or band == _BAND_SKY or band == _BAND_HOLE or band == _BAND_CLIFF:
		return true
	if band == _BAND_DEPTH and _chunk_step(origin, span, center) <= _NEAR_STEP:
		return true
	return false


## True when this block sits below its own column and a neighbor surface is at or below the block top.
## Neighbor heights are sampled on the worker. Closed rock under the lower surface is not a cliff.
## Only rim columns are tested, and only the neighbor outside that rim.
func _block_is_cliff_face(origin: Vector3i, size: Vector3i, step: int, bottom: int, span: int, surfaces: PackedInt32Array) -> bool:
	if _on_main_thread() or shutting_down or step <= 0 or size.x <= 0 or size.z <= 0:
		return false
	if surfaces.size() < size.x * size.z:
		return false
	var top := bottom + span
	var last_x := size.x - 1
	var last_z := size.z - 1
	for z in size.z:
		if shutting_down:
			return false
		if _cliff_rim_column_opens(origin, size, step, bottom, top, surfaces, 0, z):
			return true
		if last_x > 0 and _cliff_rim_column_opens(origin, size, step, bottom, top, surfaces, last_x, z):
			return true
	for x in range(1, last_x):
		if shutting_down:
			return false
		if _cliff_rim_column_opens(origin, size, step, bottom, top, surfaces, x, 0):
			return true
		if last_z > 0 and _cliff_rim_column_opens(origin, size, step, bottom, top, surfaces, x, last_z):
			return true
	return false


## One rim column. Checks only the neighbor outside that rim.
func _cliff_rim_column_opens(origin: Vector3i, size: Vector3i, step: int, bottom: int, top: int, surfaces: PackedInt32Array, x: int, z: int) -> bool:
	var surface := int(surfaces[z * size.x + x])
	if bottom >= surface:
		return false
	var wx := origin.x + x * step
	var wz := origin.z + z * step
	if x == 0 and _neighbor_opens_cliff(wx - step, wz, top):
		return true
	if x == size.x - 1 and _neighbor_opens_cliff(wx + step, wz, top):
		return true
	if z == 0 and _neighbor_opens_cliff(wx, wz - step, top):
		return true
	if z == size.z - 1 and _neighbor_opens_cliff(wx, wz + step, top):
		return true
	return false


func _neighbor_opens_cliff(nx: int, nz: int, top: int) -> bool:
	var neighbor := _column_land(nx, nz)
	return neighbor.x <= top


static func _is_hole(key: Vector4i) -> bool:
	_view_mutex.lock()
	var hole := _hole_keys.has(key)
	_view_mutex.unlock()
	return hole


## True when the type channel is 16-bit. A different width is set to 16-bit, or the fill aborts.
static func _ensure_type_16(buffer: VoxelBuffer) -> bool:
	if buffer == null:
		return false
	if buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE) == VoxelBuffer.DEPTH_16_BIT:
		return true
	buffer.set_channel_depth(VoxelBuffer.CHANNEL_TYPE, VoxelBuffer.DEPTH_16_BIT)
	if buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE) == VoxelBuffer.DEPTH_16_BIT:
		return true
	_note_type_width_log(buffer)
	return false


static var _type_width_logged := false
static var _ice_sheet_logged := false


static func _note_type_width_log(buffer: VoxelBuffer) -> void:
	if _type_width_logged:
		return
	_type_width_logged = true
	var depth := -1
	if buffer != null:
		depth = int(buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE))
	var message := "Moon generator failure: type channel depth %d could not be set to 16-bit. The fill stored nothing." % depth
	push_warning(message)
	_GameLog.append_line(message)


static func _channel_bpp(buffer: VoxelBuffer) -> int:
	var depth := buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE)
	if depth == VoxelBuffer.DEPTH_8_BIT:
		return 1
	if depth == VoxelBuffer.DEPTH_16_BIT:
		return 2
	if depth == VoxelBuffer.DEPTH_32_BIT:
		return 4
	if depth == VoxelBuffer.DEPTH_64_BIT:
		return 8
	return 0


func _bytes_uniform(count: int, bpp: int, id: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	if count <= 0 or bpp <= 0:
		return bytes
	bytes.resize(count * bpp)
	if id == AIR:
		return bytes
	# 8-bit bedrock is one fill. Wider channels still write each voxel.
	if bpp == 1:
		bytes.fill(id)
		return bytes
	for i in count:
		_write_type(bytes, i * bpp, bpp, id)
	return bytes


func _write_type(bytes: PackedByteArray, offset: int, bpp: int, id: int) -> void:
	if bpp == 1:
		bytes[offset] = id
	elif bpp == 2:
		bytes.encode_u16(offset, id)
	elif bpp == 4:
		bytes.encode_u32(offset, id)
	else:
		bytes.encode_u64(offset, id)


func _apply_type_bytes(buffer: VoxelBuffer, bytes: PackedByteArray) -> bool:
	var size := buffer.get_size()
	var count := size.x * size.y * size.z
	if count <= 0 or bytes.size() != count * _channel_bpp(buffer):
		return false
	buffer.set_channel_from_byte_array(VoxelBuffer.CHANNEL_TYPE, bytes)
	return true


## An opening through the bottom of this block asks for the block directly below.
## A closed floor, and air at or above the walkable surface, do not pull the column down.
func _queue_open_floors(origin: Vector3i, lod: int, block_size: int, step: int, open: bool) -> void:
	if not open:
		return
	var span := block_size * step
	if span <= 0:
		_note_opening_queue_log(origin, lod, origin, "floor opening had no block span")
		return
	var below := Vector3i(origin.x, origin.y - span, origin.z)
	if below.y + span <= 0:
		return
	# Floor holes keep the existing continue path. The block below shares this column.
	_queue_opening_neighbor(origin, below, lod, block_size, "floor", false)


## Air on a side face below the surface asks for the horizontal neighbor.
## Only a surface block, a cliff-face block, or a block already marked as an opening reaches this path.
## A filled opening continues the chain while that neighbor still opens, until the face is solid or the block leaves the view.
## Sky blocks never reach this path. A flat solid face does not pull the next column.
## A plain depth fill in the 3 by 3 does not queue sideways neighbors.
func _queue_open_sides(origin: Vector3i, lod: int, block_size: int, step: int, open_nx: bool, open_px: bool, open_nz: bool, open_pz: bool) -> void:
	if not open_nx and not open_px and not open_nz and not open_pz:
		return
	var span := block_size * step
	if span <= 0:
		_note_opening_queue_log(origin, lod, origin, "wall opening had no block span")
		return
	if open_nx:
		_queue_opening_neighbor(origin, Vector3i(origin.x - span, origin.y, origin.z), lod, block_size, "wall -X", true)
	if open_px:
		_queue_opening_neighbor(origin, Vector3i(origin.x + span, origin.y, origin.z), lod, block_size, "wall +X", true)
	if open_nz:
		_queue_opening_neighbor(origin, Vector3i(origin.x, origin.y, origin.z - span), lod, block_size, "wall -Z", true)
	if open_pz:
		_queue_opening_neighbor(origin, Vector3i(origin.x, origin.y, origin.z + span), lod, block_size, "wall +Z", true)


## Marks the neighbor as an opening and leaves it waiting until its fill lands.
## A neighbor outside the column or the view is the normal stop. Any other miss is logged.
func _queue_opening_neighbor(from_origin: Vector3i, neighbor: Vector3i, lod: int, block_size: int, kind: String, stop_outside_view: bool) -> void:
	if shutting_down:
		return
	if block_size <= 0:
		_note_opening_queue_log(from_origin, lod, neighbor, "%s opening had no block size" % kind)
		return
	if _outside_column(neighbor, block_size, lod):
		return
	# Stay inside the published view. Do not mark the neighbor as a hole before this cut,
	# or a wall opening would skip the surface cylinder.
	if stop_outside_view and not block_in_view_sphere(neighbor, block_size):
		return
	var key := _block_key(neighbor, lod)
	var record := _make_record(block_size, neighbor, lod, _BAND_HOLE, true)
	_view_mutex.lock()
	var was_hole := _hole_keys.has(key)
	_hole_keys[key] = true
	if not _inflight.has(key):
		if _skipped.has(key) and _skipped[key] is Dictionary:
			var existing: Dictionary = _skipped[key]
			var band := int(existing["band"])
			if band != _BAND_SURFACE:
				existing["band"] = _BAND_HOLE
			existing["hole"] = true
			_skipped[key] = existing
		else:
			_skipped[key] = record
		if not was_hole:
			_list_serial += 1
	_view_mutex.unlock()


static func _note_opening_queue_log(from_origin: Vector3i, lod: int, neighbor: Vector3i, reason: String) -> void:
	var message := "Moon generator failure: opening at (%d, %d, %d) lod %d could not queue neighbor (%d, %d, %d) (%s)." % [
		from_origin.x, from_origin.y, from_origin.z, lod, neighbor.x, neighbor.y, neighbor.z, reason
	]
	var id := "%d,%d,%d,%d,%d,%d,%d,%s" % [from_origin.x, from_origin.y, from_origin.z, lod, neighbor.x, neighbor.y, neighbor.z, reason]
	_opening_log_mutex.lock()
	var seen: bool = _opening_logged.has(id)
	if not seen:
		_opening_logged[id] = true
	_opening_log_mutex.unlock()
	if seen:
		return
	push_warning(message)
	if not _GameLog.append_line(message):
		push_warning("Moon generator failure: could not write temp/game.log for an opening queue miss.")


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
	if _cache == null or out_buffer == null:
		return false
	# Peeked bytes are a snapshot. Callers may read them. They must not write them.
	var saved: PackedByteArray = _cache.peek_type_bytes(origin, lod)
	if saved.is_empty():
		return false
	if not _ensure_type_16(out_buffer):
		return false
	# Length has to be this block. A shorter cached blob is not the world.
	if not _type_bytes_fit_buffer(out_buffer, saved):
		_note_cache_reject(origin, saved.size())
		return false
	if not _apply_type_bytes(out_buffer, saved):
		return false
	# Saved bytes win over a later refill, including when the block is outside the play radius.
	var key := _block_key(origin, lod)
	_forget_skipped(key)
	_clear_inflight(key)
	return true


static func _clear_view_state() -> void:
	_view_mutex.lock()
	_view_center = Vector3.ZERO
	_view_radius = 0.0
	_view_horizontal = 0.0
	_view_sphere_set = false
	_shelter_amount = 0.0
	_epoch += 1
	_skipped.clear()
	_inflight.clear()
	_active_fills.clear()
	_hole_keys.clear()
	_handoff.clear()
	_list_serial += 1
	_idle_serial = -1
	_reach_token = ""
	_view_mutex.unlock()
	_drop_pending_pastes(false)
	_reject_log_mutex.lock()
	_reject_logged.clear()
	_reject_log_mutex.unlock()
	_dug_log_mutex.lock()
	_dug_logged.clear()
	_dug_log_mutex.unlock()
	_kept_log_mutex.lock()
	_kept_logged.clear()
	_kept_log_mutex.unlock()
	_opening_log_mutex.lock()
	_opening_logged.clear()
	_opening_log_mutex.unlock()


static func _block_key(origin: Vector3i, lod: int) -> Vector4i:
	return Vector4i(origin.x, origin.y, origin.z, lod)


static func _on_main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


static func _work_pending() -> bool:
	_paste_mutex.lock()
	var paste_waiting := not _pending_pastes.is_empty()
	_paste_mutex.unlock()
	_view_mutex.lock()
	# Ranking stays awake while a kept block is skipped, in flight, or waiting to paste.
	# Far depth and none records alone do not keep this true after the list is marked idle.
	var pending := paste_waiting or not _handoff.is_empty() or not _inflight.is_empty()
	if not pending:
		pending = not _skipped.is_empty() and _idle_serial != _list_serial
	_view_mutex.unlock()
	return pending


## Caller holds _view_mutex. Wakes a scan when the chunk, the horizontal view, or the underground sphere moves.
## Stored bands and chunk coordinates stay. This does not walk columns or the waiting list.
static func _touch_reach_locked() -> void:
	var token := _reach_token_of(_view_center, _shelter_amount, _view_horizontal)
	if token == _reach_token:
		return
	_reach_token = token
	_list_serial += 1


static func _reach_token_of(center: Vector3, shelter: float, horizontal: float) -> String:
	if shelter >= 1.0:
		return "u:%s:%s:%s" % [floori(center.x), floori(center.y), floori(center.z)]
	var cx := _floor_div(floori(center.x), _CHUNK_M)
	var cz := _floor_div(floori(center.z), _CHUNK_M)
	return "s:%s:%s:%s" % [cx, cz, floori(horizontal)]


static func _defer_unsampled(origin: Vector3i, lod: int, block_size: int) -> void:
	var key := _block_key(origin, lod)
	_view_mutex.lock()
	if _inflight.has(key):
		# A fill is already running, or a paste is still owed. Keep that record.
		_view_mutex.unlock()
		_recover_one_stale_inflight(key)
		return
	if not _skipped.has(key):
		var hole := _hole_keys.has(key)
		var band := _BAND_UNKNOWN
		if hole:
			band = _BAND_HOLE
		_skipped[key] = _make_record(block_size, origin, lod, band, hole)
		_list_serial += 1
	_view_mutex.unlock()


static func _try_claim(key: Vector4i) -> bool:
	_view_mutex.lock()
	if _inflight.has(key):
		_view_mutex.unlock()
		return false
	var kept: Variant = true
	if _skipped.has(key):
		kept = _skipped[key]
	_skipped.erase(key)
	_inflight[key] = kept
	_active_fills[key] = true
	_view_mutex.unlock()
	return true


static func _key_inflight(key: Vector4i) -> bool:
	_view_mutex.lock()
	var busy := _inflight.has(key)
	_view_mutex.unlock()
	return busy


static func _restore_skipped(entry: Dictionary) -> void:
	var key: Vector4i = entry["key"]
	_view_mutex.lock()
	_inflight.erase(key)
	_active_fills.erase(key)
	if not _skipped.has(key):
		var record: Variant = entry.get("record", null)
		if record is Dictionary:
			var copy: Dictionary = (record as Dictionary).duplicate()
			if _hole_keys.has(key) or bool(copy.get("hole", false)):
				copy["hole"] = true
				_hole_keys[key] = true
				if int(copy.get("band", _BAND_UNKNOWN)) != _BAND_SURFACE:
					copy["band"] = _BAND_HOLE
			_skipped[key] = copy
		else:
			var origin := Vector3i(key.x, key.y, key.z)
			var hole := _hole_keys.has(key)
			var band := _BAND_UNKNOWN
			if hole:
				band = _BAND_HOLE
			_skipped[key] = _make_record(int(entry["block_size"]), origin, int(key.w), band, hole)
		_list_serial += 1
	_view_mutex.unlock()


static func _forget_skipped(key: Vector4i) -> void:
	_view_mutex.lock()
	_skipped.erase(key)
	_hole_keys.erase(key)
	_view_mutex.unlock()


static func _release_inflight(key: Vector4i) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_active_fills.erase(key)
	_hole_keys.erase(key)
	_view_mutex.unlock()


static func _clear_inflight(key: Vector4i) -> void:
	_view_mutex.lock()
	_inflight.erase(key)
	_active_fills.erase(key)
	_view_mutex.unlock()


static func _mark_fill_active(key: Vector4i) -> void:
	_view_mutex.lock()
	_active_fills[key] = true
	if not _inflight.has(key):
		_inflight[key] = true
	_view_mutex.unlock()


static func _mark_fill_done_key(key: Vector4i) -> void:
	_view_mutex.lock()
	_active_fills.erase(key)
	_view_mutex.unlock()


static func _remember_inflight_record(key: Vector4i, block_size: int, origin: Vector3i, lod: int) -> void:
	_view_mutex.lock()
	if not (_inflight.get(key, null) is Dictionary):
		var hole := _hole_keys.has(key)
		var band := _BAND_UNKNOWN
		if hole:
			band = _BAND_HOLE
		_inflight[key] = _make_record(block_size, origin, lod, band, hole)
	_view_mutex.unlock()


## Puts an unfinished origin back. Clears the in-flight flag in the same lock.
## The record is origin, lod, and block size, plus the terrain band and chunk steps.
static func _publish_unfinished(key: Vector4i, record: Dictionary) -> void:
	if record.is_empty():
		_restore_skipped(_inflight_entry(key))
		return
	var copy := record.duplicate()
	_view_mutex.lock()
	_inflight.erase(key)
	_active_fills.erase(key)
	if _hole_keys.has(key) or bool(copy.get("hole", false)):
		copy["hole"] = true
		_hole_keys[key] = true
		if int(copy.get("band", _BAND_UNKNOWN)) != _BAND_SURFACE:
			copy["band"] = _BAND_HOLE
	_skipped[key] = copy
	_list_serial += 1
	_view_mutex.unlock()


static func _drop_paste_for_key(key: Vector4i) -> bool:
	return not _take_paste_for_key(key).is_empty()


static func _take_paste_for_key(key: Vector4i) -> Dictionary:
	_paste_mutex.lock()
	var found := {}
	var kept: Array = []
	for job in _pending_pastes:
		if found.is_empty() and job is Dictionary and (job as Dictionary).get("key", null) == key:
			found = job
			continue
		kept.append(job)
	if not found.is_empty():
		_pending_pastes = kept
	_paste_mutex.unlock()
	return found


static func _pending_paste_has(key: Vector4i) -> bool:
	_paste_mutex.lock()
	var found := false
	for job in _pending_pastes:
		if job is Dictionary and (job as Dictionary).get("key", null) == key:
			found = true
			break
	_paste_mutex.unlock()
	return found


static func _wake_waiting_list() -> void:
	_view_mutex.lock()
	_list_serial += 1
	_view_mutex.unlock()


static func _hole_keys_has(key: Vector4i) -> bool:
	_view_mutex.lock()
	var hole := _hole_keys.has(key)
	_view_mutex.unlock()
	return hole


static func _handoff_has(key: Vector4i) -> bool:
	_view_mutex.lock()
	var found := false
	for entry in _handoff:
		if entry is Dictionary and (entry as Dictionary).get("key", null) == key:
			found = true
			break
	_view_mutex.unlock()
	return found


static func _key_skipped(key: Vector4i) -> bool:
	_view_mutex.lock()
	var found := _skipped.has(key)
	_view_mutex.unlock()
	return found


static func _inflight_entry(key: Vector4i) -> Dictionary:
	_view_mutex.lock()
	var raw: Variant = _inflight.get(key, true)
	var hole := _hole_keys.has(key)
	_view_mutex.unlock()
	var origin := Vector3i(key.x, key.y, key.z)
	var record: Dictionary
	var block_size := 32
	if raw is Dictionary:
		record = (raw as Dictionary).duplicate()
		block_size = int(record.get("block_size", 32))
	else:
		var band := _BAND_UNKNOWN
		if hole:
			band = _BAND_HOLE
		record = _make_record(block_size, origin, int(key.w), band, hole)
	return {
		"key": key,
		"origin": origin,
		"lod": int(key.w),
		"block_size": block_size,
		"record": record,
	}


static func _kept_stream_busy() -> bool:
	_paste_mutex.lock()
	var paste_waiting := not _pending_pastes.is_empty()
	_paste_mutex.unlock()
	if paste_waiting:
		return true
	_view_mutex.lock()
	var busy := not _handoff.is_empty() or not _inflight.is_empty()
	_view_mutex.unlock()
	return busy


func _kept_record_pending(record: Dictionary, origin: Vector3i, lod: int, block_size: int, snap: Dictionary) -> bool:
	if not bool(snap.get("ready", false)):
		return true
	var hole := bool(record.get("hole", false))
	if not _geometry_allows(origin, block_size, lod, snap["center"], float(snap["shelter"]), hole, float(snap["horizontal"])):
		return false
	if float(snap["shelter"]) >= 1.0:
		return true
	var band := int(record.get("band", _BAND_UNKNOWN))
	if band == _BAND_UNKNOWN or hole or band == _BAND_HOLE or band == _BAND_SURFACE or band == _BAND_SKY or band == _BAND_CLIFF:
		return true
	if band == _BAND_DEPTH and _stored_step(record, snap["center"]) <= _NEAR_STEP:
		return true
	# Far depth and none stay on the list. They do not keep ranking awake by themselves.
	return false


func _recover_stale_inflight() -> void:
	if shutting_down or _on_main_thread():
		return
	_view_mutex.lock()
	var keys: Array = _inflight.keys()
	_view_mutex.unlock()
	for key in keys:
		if shutting_down:
			return
		_recover_one_stale_inflight(key)


static func _recover_one_stale_inflight(key: Vector4i) -> void:
	if shutting_down:
		return
	_view_mutex.lock()
	var inflight := _inflight.has(key)
	var active := _active_fills.has(key)
	_view_mutex.unlock()
	if not inflight or active:
		return
	if _pending_paste_has(key) or _handoff_has(key):
		return
	var entry := _inflight_entry(key)
	_restore_skipped(entry)
	var origin: Vector3i = entry["origin"]
	var block_size := int(entry["block_size"])
	if not block_in_view_sphere(origin, block_size):
		return
	_note_kept_chunk_log(
		origin,
		int(key.w),
		"Moon generator surprise: kept in-circle block at (%d, %d, %d) lod %d was stuck in flight and is waiting again."
		% [origin.x, origin.y, origin.z, int(key.w)]
	)


func _apply_paste_job_to_buffer(out_buffer: VoxelBuffer, job: Dictionary) -> bool:
	var raw_bytes: Variant = job.get("bytes", PackedByteArray())
	if not (raw_bytes is PackedByteArray):
		return false
	var bytes: PackedByteArray = raw_bytes
	if not _ensure_type_16(out_buffer):
		return false
	if not _type_bytes_fit_buffer(out_buffer, bytes):
		return false
	if not _apply_type_bytes(out_buffer, bytes):
		return false
	if bool(job.get("store", true)) and _cache != null:
		var origin: Vector3i = job["origin"]
		_cache.store_type_bytes(origin, int((job["key"] as Vector4i).w), bytes)
	return true


static func _note_kept_if_forgotten(origin: Vector3i, lod: int, block_size: int, reason: String) -> void:
	if not block_in_view_sphere(origin, block_size):
		return
	var key := _block_key(origin, lod)
	if _key_skipped(key) or _key_inflight(key) or _pending_paste_has(key) or _handoff_has(key):
		return
	_note_kept_chunk_log(
		origin,
		lod,
		"Moon generator surprise: kept in-circle block at (%d, %d, %d) lod %d was forgotten (%s)."
		% [origin.x, origin.y, origin.z, lod, reason]
	)


static func _note_kept_if_left_empty(origin: Vector3i, lod: int, block_size: int, reason: String) -> void:
	if not block_in_view_sphere(origin, block_size):
		return
	_note_kept_chunk_log(
		origin,
		lod,
		"Moon generator surprise: kept in-circle block at (%d, %d, %d) lod %d was left empty (%s)."
		% [origin.x, origin.y, origin.z, lod, reason]
	)


static func _note_kept_chunk_log(origin: Vector3i, lod: int, message: String) -> void:
	var id := "%d,%d,%d,%d,%s" % [origin.x, origin.y, origin.z, lod, message]
	_kept_log_mutex.lock()
	var seen: bool = _kept_logged.has(id)
	if not seen:
		_kept_logged[id] = true
	_kept_log_mutex.unlock()
	if seen:
		return
	push_warning(message)
	if not _GameLog.append_line(message):
		push_warning("Moon generator failure: could not write temp/game.log for a kept-chunk surprise.")


static func _store_pasted_bytes(terrain: VoxelTerrain, origin: Vector3i, lod: int, bytes: PackedByteArray) -> void:
	if shutting_down or terrain == null or not is_instance_valid(terrain):
		return
	if not terrain.has_method(&"get_generator"):
		return
	var generator: Variant = terrain.call(&"get_generator")
	if generator is Object and (generator as Object).has_method(&"_store_type_bytes"):
		(generator as Object).call(&"_store_type_bytes", origin, lod, bytes)


func _store_type_bytes(origin: Vector3i, lod: int, bytes: PackedByteArray) -> void:
	if shutting_down or _cache == null:
		return
	_cache.store_type_bytes(origin, lod, bytes)


static func _note_idle(serial: int) -> void:
	_paste_mutex.lock()
	var paste_waiting := not _pending_pastes.is_empty()
	_paste_mutex.unlock()
	_view_mutex.lock()
	# Far depth and none records do not mark the list idle while kept work is still owed.
	if paste_waiting or not _handoff.is_empty() or not _inflight.is_empty():
		_view_mutex.unlock()
		return
	if _list_serial == serial:
		_idle_serial = serial
	_view_mutex.unlock()


static func _outside_column(origin: Vector3i, block_size: int, lod: int) -> bool:
	var span := _world_span(block_size, lod)
	if span <= 0 or origin.y + span <= 0:
		return true
	return float(origin.y) > _sky_cap_y


static func _world_span(block_size: int, lod: int) -> int:
	return block_size << lod


static func _geometry_allows(origin: Vector3i, block_size: int, lod: int, center: Vector3, shelter: float, hole: bool = false, horizontal: float = 0.0) -> bool:
	var span := _world_span(block_size, lod)
	if span <= 0 or origin.y + span <= 0:
		return false
	if float(origin.y) > _sky_cap_y:
		return false
	# The circle is an extra cut. It does not generate past the 16-chunk square.
	if _chunk_step(origin, span, center) > _COLUMN_REACH:
		return false
	if shelter >= 1.0 and _aabb_dist_sq(origin, span, center) > _BODY_REACH_M * _BODY_REACH_M:
		return false
	# Surface cylinder. A block that overlaps the circle is kept. A hole floor continues.
	# Underground shelter stays on the sphere above and skips this cut.
	# A missing horizontal distance uses 16 chunks times 16 m, not an empty world.
	if shelter < 1.0 and not hole:
		var reach := horizontal if horizontal > 0.0 else float(_COLUMN_REACH * 16)
		if _horiz_dist_sq(origin, span, center) > reach * reach:
			return false
	return true


static func _chunk_step(origin: Vector3i, span: int, center: Vector3) -> int:
	var pcx := _floor_div(floori(center.x), _CHUNK_M)
	var pcz := _floor_div(floori(center.z), _CHUNK_M)
	var x0 := _floor_div(origin.x, _CHUNK_M)
	var x1 := _floor_div(origin.x + span - 1, _CHUNK_M)
	var z0 := _floor_div(origin.z, _CHUNK_M)
	var z1 := _floor_div(origin.z + span - 1, _CHUNK_M)
	var best := 1 << 30
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			best = mini(best, maxi(absi(cx - pcx), absi(cz - pcz)))
	return best


static func _horiz_dist_sq(origin: Vector3i, span: int, center: Vector3) -> float:
	var x0 := float(origin.x)
	var z0 := float(origin.z)
	var x1 := x0 + float(span)
	var z1 := z0 + float(span)
	var cx := clampf(center.x, x0, x1)
	var cz := clampf(center.z, z0, z1)
	var dx := cx - center.x
	var dz := cz - center.z
	return dx * dx + dz * dz


static func _aabb_dist_sq(origin: Vector3i, span: int, point: Vector3) -> float:
	var x0 := float(origin.x)
	var y0 := float(origin.y)
	var z0 := float(origin.z)
	var x1 := x0 + float(span)
	var y1 := y0 + float(span)
	var z1 := z0 + float(span)
	var cx := clampf(point.x, x0, x1)
	var cy := clampf(point.y, y0, y1)
	var cz := clampf(point.z, z0, z1)
	var dx := cx - point.x
	var dy := cy - point.y
	var dz := cz - point.z
	return dx * dx + dy * dy + dz * dz


static func _score_before(a: Array, b: Array) -> bool:
	var count := mini(a.size(), b.size())
	for i in count:
		if a[i] < b[i]:
			return true
		if a[i] > b[i]:
			return false
	return false


static func _read_view() -> Dictionary:
	_view_mutex.lock()
	var snap := {
		"ready": _view_sphere_set,
		"center": _view_center,
		"shelter": _shelter_amount,
		"horizontal": _view_horizontal,
		"serial": _list_serial,
	}
	_view_mutex.unlock()
	return snap


static func _current_token() -> String:
	_view_mutex.lock()
	var token := _reach_token
	_view_mutex.unlock()
	return token


static func _make_record(block_size: int, origin: Vector3i, lod: int, band: int, hole: bool) -> Dictionary:
	var span := _world_span(block_size, lod)
	if span < 1:
		span = 1
	return {
		"block_size": block_size,
		"cx0": _floor_div(origin.x, _CHUNK_M),
		"cz0": _floor_div(origin.z, _CHUNK_M),
		"cx1": _floor_div(origin.x + span - 1, _CHUNK_M),
		"cz1": _floor_div(origin.z + span - 1, _CHUNK_M),
		"y": origin.y,
		"band": band,
		"hole": hole,
	}


## Chunk step from coordinates stored on the block. Does not read a column.
static func _stored_step(record: Dictionary, center: Vector3) -> int:
	var pcx := _floor_div(floori(center.x), _CHUNK_M)
	var pcz := _floor_div(floori(center.z), _CHUNK_M)
	var best := 1 << 30
	for cx in range(int(record["cx0"]), int(record["cx1"]) + 1):
		for cz in range(int(record["cz0"]), int(record["cz1"]) + 1):
			best = mini(best, maxi(absi(cx - pcx), absi(cz - pcz)))
	return best


static func _band_priority(band: int, step: int, hole: bool) -> int:
	if band == _BAND_SURFACE:
		return 0
	if hole or band == _BAND_HOLE:
		return 1
	if band == _BAND_CLIFF:
		return 1
	if band == _BAND_DEPTH and step <= _NEAR_STEP:
		return 1
	if band == _BAND_SKY:
		return 2
	return -1


static func _band_y_key(priority: int, y: int) -> int:
	if priority == 1:
		return -y
	if priority == 2:
		return y
	return 0


## Stored band and stored chunk coordinates only. No crater walk.
func _score_stored(record: Dictionary, origin: Vector3i, lod: int, block_size: int, snap: Dictionary) -> Array:
	if _on_main_thread() or not bool(snap["ready"]):
		return []
	var center: Vector3 = snap["center"]
	var shelter := float(snap["shelter"])
	var span := _world_span(block_size, lod)
	if not _geometry_allows(origin, block_size, lod, center, shelter, bool(record.get("hole", false)), float(snap["horizontal"])):
		return []
	if shelter >= 1.0:
		return [_aabb_dist_sq(origin, span, center)]
	var band := int(record["band"])
	if band == _BAND_UNKNOWN:
		return []
	var step := _stored_step(record, center)
	var priority := _band_priority(band, step, bool(record["hole"]))
	if priority < 0:
		return []
	# Closest stored chunk step, then surface, then an opening, a cliff face, or near depth, then sky.
	return [step, priority, _band_y_key(priority, int(record["y"])), _horiz_dist_sq(origin, span, center)]


## One column, once. The result is stored on the waiting block and reused after a chunk cross.
## Terrain band for one waiting block. Uses the block's columns, not a single center sample.
func _band_from_block(origin: Vector3i, lod: int, block_size: int) -> int:
	if _on_main_thread() or shutting_down or block_size <= 0:
		return _BAND_UNKNOWN
	if _is_hole(_block_key(origin, lod)):
		return _BAND_HOLE
	var step := 1 << lod
	var size := Vector3i(block_size, block_size, block_size)
	var columns := _load_block_columns(origin, size, step)
	if shutting_down or not bool(columns.get("ok", false)):
		return _BAND_UNKNOWN
	var surfaces: PackedInt32Array = columns["surfaces"]
	var span := _world_span(block_size, lod)
	var band := _terrain_band(origin.y, span, surfaces)
	if band != _BAND_SURFACE and band != _BAND_SKY and _block_is_cliff_face(origin, size, step, origin.y, span, surfaces):
		return _BAND_CLIFF
	return band


func _take_one() -> Dictionary:
	if shutting_down or _on_main_thread():
		return {}
	# A block already reserved from stored steps. This thread does not score the list.
	var ready := _pop_handoff()
	if not ready.is_empty():
		return ready
	# try_lock: a fill thread must not sit inside lock() while quit tears the runner down.
	if not _rank_mutex.try_lock():
		return {}
	if _claim_busy or shutting_down or _on_main_thread():
		ready = _pop_handoff()
		_rank_mutex.unlock()
		return ready
	ready = _pop_handoff()
	if not ready.is_empty():
		_rank_mutex.unlock()
		return ready
	_claim_busy = true
	# The claim samples and scores outside this lock. Holding it there kept voxel threads
	# out of the view mutex, so they never returned to pick tasks.
	_rank_mutex.unlock()
	var claimed := {}
	if not shutting_down and not _on_main_thread():
		claimed = _claim_next_few()
	_rank_mutex.lock()
	_claim_busy = false
	_rank_mutex.unlock()
	return claimed


static func _pop_handoff() -> Dictionary:
	_view_mutex.lock()
	var item := {}
	if not _handoff.is_empty():
		var next: Variant = _handoff.pop_front()
		if next is Dictionary:
			item = next
	_view_mutex.unlock()
	return item


static func _push_handoff(entry: Dictionary) -> void:
	_view_mutex.lock()
	_handoff.append(entry)
	_view_mutex.unlock()


## One worker. Recomputes chunk steps from stored coordinates and reserves the next few.
## Samples columns only for the closest unknown blocks, a few per claim.
func _claim_next_few() -> Dictionary:
	if shutting_down or _on_main_thread():
		return {}
	_recover_stale_inflight()
	var snap := _read_view()
	var token := _current_token()
	var pending := _snapshot_skipped()
	_prepare_bands(pending, snap)
	if shutting_down or _on_main_thread():
		return {}
	if _current_token() != token:
		return {}
	snap = _read_view()
	var ranked: Array = []
	var band_pending := false
	for entry in pending:
		if shutting_down:
			return {}
		var record: Dictionary = entry["record"]
		var origin: Vector3i = entry["origin"]
		var lod := int(entry["lod"])
		var block_size := int(entry["block_size"])
		var score := _score_stored(record, origin, lod, block_size, snap)
		if score.is_empty():
			# A column still needs its one sample. Do not treat the list as idle.
			# Far depth and none score empty. They do not mark the list idle by themselves
			# while an in-circle kept block is still waiting, in flight, or owed a paste.
			if _kept_record_pending(record, origin, lod, block_size, snap):
				band_pending = true
			continue
		entry["score"] = score
		ranked.append(entry)
	if ranked.is_empty():
		if not band_pending and not _kept_stream_busy():
			_note_idle(int(snap["serial"]))
		return {}
	# One pass. Keep the best few in _score_before order. Equal scores keep the earlier entry.
	var picked: Array = []
	for entry in ranked:
		if shutting_down:
			return {}
		var score: Array = entry["score"]
		var at := picked.size()
		for i in picked.size():
			if _score_before(score, picked[i]["score"]):
				at = i
				break
		if picked.size() >= _CLAIM_FEW and at >= _CLAIM_FEW:
			continue
		picked.insert(at, entry)
		if picked.size() > _CLAIM_FEW:
			picked.remove_at(picked.size() - 1)
	if _current_token() != token:
		return {}
	var claimed_rows: Array = []
	for entry in picked:
		if not _try_claim(entry["key"]):
			continue
		entry["token"] = token
		claimed_rows.append(entry)
	if claimed_rows.is_empty():
		return {}
	if _current_token() != token or shutting_down or _on_main_thread():
		for entry in claimed_rows:
			_restore_skipped(entry)
		return {}
	var first: Dictionary = claimed_rows[0]
	for i in range(1, claimed_rows.size()):
		_push_handoff(claimed_rows[i])
	return first


func _prepare_bands(entries: Array, snap: Dictionary) -> void:
	if _on_main_thread() or shutting_down or float(snap["shelter"]) >= 1.0:
		return
	var center: Vector3 = snap["center"]
	var shelter := float(snap["shelter"])
	var unknown: Array = []
	for entry in entries:
		if shutting_down or _on_main_thread():
			return
		var record: Dictionary = entry["record"]
		if int(record["band"]) != _BAND_UNKNOWN:
			continue
		var origin: Vector3i = entry["origin"]
		var lod := int(entry["lod"])
		var block_size := int(entry["block_size"])
		if not _geometry_allows(origin, block_size, lod, center, shelter, bool(record.get("hole", false)), float(snap["horizontal"])):
			continue
		if bool(record["hole"]):
			record["band"] = _BAND_HOLE
			_write_band(entry["key"], _BAND_HOLE)
			continue
		entry["step"] = _stored_step(record, center)
		entry["dist"] = _horiz_dist_sq(origin, _world_span(block_size, lod), center)
		unknown.append(entry)
	var few := mini(_CLAIM_FEW, unknown.size())
	for _slot in few:
		if shutting_down or _on_main_thread():
			return
		var best_i := 0
		for i in range(1, unknown.size()):
			if _waiting_closer(unknown[i], unknown[best_i]):
				best_i = i
		var chosen: Dictionary = unknown[best_i]
		unknown.remove_at(best_i)
		var band := _band_from_block(chosen["origin"], int(chosen["lod"]), int(chosen["block_size"]))
		if band == _BAND_UNKNOWN:
			continue
		var chosen_record: Dictionary = chosen["record"]
		chosen_record["band"] = band
		_write_band(chosen["key"], band)


func _waiting_closer(a: Dictionary, b: Dictionary) -> bool:
	if int(a["step"]) != int(b["step"]):
		return int(a["step"]) < int(b["step"])
	return float(a["dist"]) < float(b["dist"])


func _write_band(key: Vector4i, band: int) -> void:
	_view_mutex.lock()
	if _skipped.has(key) and _skipped[key] is Dictionary:
		var rec: Dictionary = _skipped[key]
		rec["band"] = band
		_skipped[key] = rec
	_view_mutex.unlock()


func _snapshot_skipped() -> Array:
	var out: Array = []
	if shutting_down or _on_main_thread():
		return out
	# Copy keys, then one record at a time. Holding this mutex across the whole list
	# left a voxel-runner thread inside _generate_block until quit tore that thread down.
	_view_mutex.lock()
	var keys: Array = _skipped.keys()
	_view_mutex.unlock()
	for key in keys:
		if shutting_down or _on_main_thread():
			return out
		_view_mutex.lock()
		if shutting_down or not _skipped.has(key) or _inflight.has(key):
			_view_mutex.unlock()
			if shutting_down:
				return out
			continue
		var packed: Vector4i = key
		var origin := Vector3i(packed.x, packed.y, packed.z)
		var lod := int(packed.w)
		var raw: Variant = _skipped[key]
		var record: Dictionary
		if raw is Dictionary:
			record = (raw as Dictionary).duplicate()
		else:
			var hole := _hole_keys.has(packed)
			var band := _BAND_UNKNOWN
			if hole:
				band = _BAND_HOLE
			record = _make_record(int(raw), origin, lod, band, hole)
		if bool(record.get("hole", false)) or _hole_keys.has(packed):
			record["hole"] = true
		var block_size := int(record["block_size"])
		_view_mutex.unlock()
		out.append({
			"key": packed,
			"origin": origin,
			"lod": lod,
			"block_size": block_size,
			"record": record,
		})
	return out


func _remember_sky_cap() -> void:
	_sky_cap_y = float(_column_depth) + _hill_amplitude + float(_crater_rim_height_max) + _HILL_SKY_MARGIN


## Y of the first empty voxel above the solid column. Spawn on this Y.
func surface_height(x: int, z: int) -> int:
	if shutting_down:
		return _bedrock_thickness + 1
	return _column_land(x, z).x


func _lower_open_surface(x: int, z: int, surface: int, _cave_cache: Dictionary) -> int:
	var top := surface - 1
	if top < _bedrock_thickness:
		return surface
	var features := _caves_near(x, z, surface)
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


## Generated bytes only. A block is filled when the session cache peek returns
## this run's stored type bytes. Misses stay at the seed height. The walk stops
## at the first solid. This read stays off the gameplay frame.
func _lower_dug_shaft(x: int, z: int, surface: int, scratch: Dictionary) -> int:
	if _runs_on_main_thread() or _on_main_thread() or _inside_fill():
		return surface
	if _cache == null:
		_note_dug_shaft_log("Moon generator failure: dug-shaft lower has no session cache.")
		return surface
	var y := surface - 1
	if y < _bedrock_thickness:
		return surface
	var origin := _column_block_origin(x, y, z)
	if not _has_generated_block(origin, scratch):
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
			if not _has_generated_block(below_origin, scratch):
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
		var bytes := _peek_generated_bytes(origin, scratch)
		if bytes.is_empty():
			return -1
		var made: Variant = _buffer_from_bytes(_COLUMN_BLOCK, bytes)
		if not (made is VoxelBuffer):
			_note_dug_shaft_log(
				"Moon generator surprise: dug-shaft peek at (%d, %d, %d) could not rebuild a %d m type block."
				% [origin.x, origin.y, origin.z, _COLUMN_BLOCK]
			)
			return -1
		buffer = made as VoxelBuffer
		scratch[key] = buffer
	return buffer.get_voxel(x - origin.x, y - origin.y, z - origin.z, VoxelBuffer.CHANNEL_TYPE)


## True when this run already stored that 16 m block. Empty peek is a miss.
func _has_generated_block(origin: Vector3i, scratch: Dictionary) -> bool:
	return not _peek_generated_bytes(origin, scratch).is_empty()


## Session-cache peek. Does not generate, does not write, and does not sample the live mesh.
func _peek_generated_bytes(origin: Vector3i, scratch: Dictionary) -> PackedByteArray:
	var key := "p:%d,%d,%d" % [origin.x, origin.y, origin.z]
	if scratch.has(key) and scratch[key] is PackedByteArray:
		return scratch[key]
	if scratch.has(key) and scratch[key] is bool:
		return PackedByteArray()
	if _cache == null:
		_note_dug_shaft_log("Moon generator failure: dug-shaft peek has no session cache.")
		scratch[key] = false
		return PackedByteArray()
	if not _cache.has_method(&"peek_type_bytes"):
		_note_dug_shaft_log("Moon generator failure: session cache has no peek_type_bytes.")
		scratch[key] = false
		return PackedByteArray()
	# Peeked bytes are a snapshot. Callers may read them. They must not write them.
	var bytes: PackedByteArray = _cache.peek_type_bytes(origin, 0)
	if bytes.is_empty():
		scratch[key] = false
		return PackedByteArray()
	if not _type_bytes_fit_block(_COLUMN_BLOCK, bytes):
		_note_dug_shaft_log(
			"Moon generator surprise: dug-shaft peek at (%d, %d, %d) returned %d bytes, which is not a %d m type block."
			% [origin.x, origin.y, origin.z, bytes.size(), _COLUMN_BLOCK]
		)
		scratch[key] = false
		return PackedByteArray()
	scratch[key] = bytes
	return bytes


func _note_dug_shaft_log(message: String) -> void:
	_dug_log_mutex.lock()
	var seen: bool = _dug_logged.has(message)
	if not seen:
		_dug_logged[message] = true
	_dug_log_mutex.unlock()
	if seen:
		return
	push_warning(message)
	if not _GameLog.append_line(message):
		push_warning("Moon generator failure: could not write temp/game.log for a dug-shaft surprise.")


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


func _surface_from_drop(hill: float, drop: float) -> int:
	var raw := float(_column_depth) + hill - drop
	# Leave the bedrock buried. Bowls and basin floors cannot lower the surface onto it.
	return maxi(_bedrock_thickness + 1, roundi(raw))


## Surface in x, ice flag in y. One crater walk supplies the drop and tests the +Z sheet with local values.
## Ice is the exposed crater face on the shaded +Z sheet of any crater of radius 12 m or more that covers the column.
func _column_land(x: int, z: int) -> Vector2i:
	if shutting_down:
		return Vector2i(_bedrock_thickness + 1, 0)
	var key := Vector2i(x, z)
	_land_mutex.lock()
	if _land_cache.has(key):
		var cached: Vector2i = _land_cache[key]
		_land_mutex.unlock()
		return cached
	_land_mutex.unlock()
	var found := _sample_column(x, z)
	if shutting_down:
		return found
	_land_mutex.lock()
	if _land_cache.has(key):
		found = _land_cache[key]
	else:
		_land_cache[key] = found
	_land_mutex.unlock()
	return found


## Hits are copied under one lock. Misses are sampled outside it, then stored under one lock.
func _load_block_columns(origin: Vector3i, size: Vector3i, step: int) -> Dictionary:
	var count := size.x * size.z
	var surfaces := PackedInt32Array()
	var ice_at := PackedByteArray()
	surfaces.resize(count)
	ice_at.resize(count)
	var miss_at := PackedInt32Array()
	var miss_x := PackedInt32Array()
	var miss_z := PackedInt32Array()
	_land_mutex.lock()
	var index := 0
	for z in size.z:
		var wz := origin.z + z * step
		for x in size.x:
			var wx := origin.x + x * step
			var key := Vector2i(wx, wz)
			if _land_cache.has(key):
				var cached: Vector2i = _land_cache[key]
				surfaces[index] = cached.x
				ice_at[index] = cached.y
			else:
				miss_at.append(index)
				miss_x.append(wx)
				miss_z.append(wz)
			index += 1
	_land_mutex.unlock()
	var found_s := PackedInt32Array()
	var found_i := PackedByteArray()
	found_s.resize(miss_at.size())
	found_i.resize(miss_at.size())
	for i in miss_at.size():
		if shutting_down:
			return {"ok": false}
		var column := _sample_column(miss_x[i], miss_z[i])
		found_s[i] = column.x
		found_i[i] = column.y
	if shutting_down:
		return {"ok": false}
	_land_mutex.lock()
	for i in miss_at.size():
		var key := Vector2i(miss_x[i], miss_z[i])
		var column: Vector2i
		if _land_cache.has(key):
			column = _land_cache[key]
		else:
			column = Vector2i(int(found_s[i]), int(found_i[i]))
			_land_cache[key] = column
		var at := int(miss_at[i])
		surfaces[at] = column.x
		ice_at[at] = column.y
	_land_mutex.unlock()
	return {"ok": true, "surfaces": surfaces, "ice": ice_at}


func _sample_column(x: int, z: int) -> Vector2i:
	var hill := _hills(x, z)
	var ice_hit: Array = [false]
	var drop := _crater_sample(x, z, ice_hit)
	var surface := _surface_from_drop(hill, drop)
	var hill_top := maxi(1, roundi(float(_column_depth) + hill))
	var ice := _shade_sheet_ice(surface, hill_top, bool(ice_hit[0]))
	return Vector2i(surface, ice)


func _copy_balance() -> void:
	_hill_amplitude = 1.0
	_crater_rim_min_radius = 8
	_crater_rim_gain = 0.08
	_crater_rim_height_max = 8
	_crater_rim_width_scale = 0.22
	_crater_rim_width_min = 2
	_crater_rim_width_max = 28
	var balance := _balance_node()
	if balance == null:
		_tiers = [
			{"cell": 8, "radius_min": 2, "radius_max": 4, "rarity": 0.75, "salt": 41, "flat": false, "rim": 0},
			{"cell": 14, "radius_min": 3, "radius_max": 7, "rarity": 0.90, "salt": 17, "flat": false, "rim": 0},
			{"cell": 32, "radius_min": 6, "radius_max": 15, "rarity": 0.70, "salt": 91, "flat": false, "rim": 0},
			{"cell": 96, "radius_min": 12, "radius_max": 25, "rarity": 0.40, "salt": 240, "flat": false, "rim": 0},
			{"cell": 120, "radius_min": 22, "radius_max": 40, "rarity": 0.32, "salt": 613, "flat": false, "rim": 0},
			{"cell": 180, "radius_min": 40, "radius_max": 70, "rarity": 0.28, "salt": 503, "flat": false, "rim": 0},
			{"cell": 280, "radius_min": 90, "radius_max": 150, "rarity": 0.24, "salt": 809, "flat": true, "rim": 10},
		]
		_ore_curves = _default_ore_curves()
		_bind_ore_tables()
		_remember_sky_cap()
		return
	_ore_site = maxi(_read_int(balance, "ore_site_size", 10), 1)
	_pocket_period = maxi(_read_int(balance, "ore_pocket_period", 3), 1)
	_pocket_threshold = _read_float(balance, "ore_pocket_threshold", 0.82)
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
		_tier(balance, "wide", 180, 40, 70, 0.28, 503),
		_tier(balance, "basin", 280, 90, 150, 0.24, 809, true, 10),
	]
	_remember_sky_cap()
	_bind_ore_tables()


func _bind_ore_tables() -> void:
	var ids := PackedInt32Array()
	var mins := PackedInt32Array()
	var maxs := PackedInt32Array()
	var salts := PackedInt32Array()
	var spans := PackedInt32Array()
	var points: Array = []
	var curve_at: Array = []
	var table_len := maxi(_column_depth, 1) + int(ceili(_hill_amplitude)) + _crater_rim_height_max + 2
	for curve in _ore_curves:
		if not (curve is Dictionary):
			continue
		var entry: Dictionary = curve
		var ore_id := int(entry.get("id", 0))
		if ore_id <= AIR:
			continue
		ids.append(ore_id)
		mins.append(int(entry.get("min_depth", 0)))
		var max_depth := int(entry.get("max_depth", -1))
		maxs.append(max_depth)
		var salt := int(entry.get("salt", 0))
		var span := int(entry.get("site_span", 0))
		if salt == 0:
			salt = _ore_salt(ore_id)
		if span <= 0:
			span = _ore_host_span(ore_id)
		salts.append(salt)
		spans.append(span)
		var raw_points: Variant = entry.get("points", PackedVector2Array())
		var ore_points := PackedVector2Array()
		if raw_points is PackedVector2Array:
			ore_points = raw_points
		points.append(ore_points)
		table_len = maxi(table_len, max_depth + 1)
	for i in points.size():
		var table := PackedFloat64Array()
		table.resize(table_len)
		for depth in table_len:
			table[depth] = _curve_percent(points[i], depth)
		curve_at.append(table)
	_ore_ids = ids
	_ore_mins = mins
	_ore_maxs = maxs
	_ore_salts = salts
	_ore_spans = spans
	_ore_points = points
	_ore_curve_at = curve_at
	_ore_count = ids.size()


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


## Summed crater drop. ice_hit[0] becomes true when a covering crater of radius 12 m or more holds the +Z sheet.
func _crater_sample(x: int, z: int, ice_hit: Array) -> float:
	var drop := 0.0
	ice_hit[0] = false
	for tier in _tiers:
		drop += _tier_drop(x, z, tier, ice_hit)
	return drop


func _tier_drop(x: int, z: int, tier: Dictionary, ice_hit: Array) -> float:
	var cell := int(tier["cell"])
	if cell <= 0:
		return 0.0
	var cell_x := _floor_div(x, cell)
	var cell_z := _floor_div(z, cell)
	var drop := 0.0
	for dz in range(-1, 2):
		if shutting_down:
			return drop
		for dx in range(-1, 2):
			drop += _tier_bowl(x, z, cell_x + dx, cell_z + dz, tier, ice_hit)
	return drop


func _tier_bowl(x: int, z: int, cell_x: int, cell_z: int, tier: Dictionary, ice_hit: Array) -> float:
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
	var dist_sq := dx * dx + dz * dz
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
	var limit := radius_f + rim_w
	if dist_sq >= limit * limit:
		return 0.0
	var dist := sqrt(dist_sq)
	var drop := 0.0
	var floor_r := 0.0
	var on_floor := false
	var on_wall := false
	var measure_r := radius_f
	if bool(tier.get("flat", false)):
		# Tier rim is the inner slope. The floor stays flat, then blends to the raised crest.
		var inner := float(mini(maxi(int(tier.get("rim", 0)), 0), radius))
		var basin_floor := radius_f - inner
		floor_r = basin_floor
		measure_r = basin_floor
		if dist <= basin_floor:
			drop = depth
			on_floor = true
		elif dist <= radius_f:
			var blend := (dist - (radius_f - inner)) / maxf(inner, 0.001)
			drop = lerpf(depth, -rim_h, blend)
			on_wall = true
		else:
			drop = _crater_outer_rim(dist, radius_f, rim_w, rim_h)
	else:
		# Small craters use a steep half-radius wall. At radius 22 and up, the wall is 10/90 of the radius.
		var fraction := lerpf(0.50, 10.0 / 90.0, clampf((radius_f - 4.0) / (22.0 - 4.0), 0.0, 1.0))
		var wall_run := clampf(radius_f * fraction, 0.0, maxf(radius_f - 0.001, 0.0))
		floor_r = radius_f - wall_run
		if dist <= floor_r:
			drop = depth
			on_floor = true
		elif dist <= radius_f:
			drop = lerpf(depth, -rim_h, (dist - floor_r) / maxf(wall_run, 0.001))
			on_wall = true
		else:
			drop = _crater_outer_rim(dist, radius_f, rim_w, rim_h)
	# Any crater of radius 12 m or more that covers this column can place the ice sheet.
	# Large, huge, wide, and basin bowls keep that sheet. The test uses these local values only.
	if not bool(ice_hit[0]) and radius_f >= _ICE_MIN_RADIUS and (on_floor or on_wall):
		if _crater_sheet_ice(x, z, radius_f, floor_r, measure_r, depth, depth + rim_h, dist, dx, dz, drop, on_floor, on_wall, bool(tier.get("flat", false))):
			ice_hit[0] = true
	return drop


## Cheap +Z shade cut. No sun march. A rim top stays regolith.
func _shade_sheet_ice(surface: int, hill_top: int, ice_hit: bool) -> int:
	# The old floor ice used the same 4-block drop from the hill.
	if surface > hill_top - 4:
		return 0
	if ice_hit:
		return 1
	return 0


## True when this covering crater's +Z floor band or lower wall holds the sheet.
func _crater_sheet_ice(x: int, z: int, radius_f: float, floor_r: float, measure_r: float, depth: float, wall_h: float, dist: float, dx: float, dz: float, drop: float, on_floor: bool, on_wall: bool, basin: bool) -> bool:
	if radius_f < _ICE_MIN_RADIUS:
		return false
	if floor_r <= 0.0 or wall_h <= 0.0 or depth <= 0.0 or dist < 0.0 or measure_r <= 0.0:
		_note_ice_sheet_log(x, z, "covering crater geometry was incomplete")
		return false
	if not _on_shade_arc(dx, dz, radius_f):
		return false
	var measured := _measured_shade_band(measure_r)
	if measured < 0.0:
		_note_ice_sheet_log(x, z, "measured shade band was missing")
		return false
	var band := measured
	if not basin:
		# Non-basin floors keep a sheet: at least 20 percent of the floor radius, never less than the measured band.
		band = maxf(measured, floor_r * _ICE_FLOOR_BAND_FRACTION)
	band = minf(band, floor_r)
	band = maxf(band, 0.0)
	if on_floor:
		return dist >= floor_r - band
	if on_wall:
		# Height above the floor is depth - drop. Ice climbs at most 25 percent of wall_h.
		var height := depth - drop
		return height <= wall_h * _ICE_WALL_CLIMB
	return false


## Lowest solid y that is ice on this column. Floor columns ice only the top voxel.
## A wall step ices the exposed side down to the lower neighbor surface. Worker neighbor reads, same as cliff faces.
func _ice_sheet_bottom(wx: int, wz: int, surface: int, step: int) -> int:
	var ice_from := surface - 1
	if step <= 0:
		return ice_from
	var neighbors: Array[Vector2i] = [
		Vector2i(wx - step, wz),
		Vector2i(wx + step, wz),
		Vector2i(wx, wz - step),
		Vector2i(wx, wz + step),
	]
	for neighbor in neighbors:
		var neighbor_surface := _column_land(neighbor.x, neighbor.y).x
		if neighbor_surface < surface:
			ice_from = mini(ice_from, neighbor_surface)
	return ice_from


## +Z is the shade side. dz is the column offset from the crater center.
## Radius 20 and up use a 90 degree arc. Radius 12 to 19 use a 60 degree arc.
func _on_shade_arc(dx: float, dz: float, radius_f: float) -> bool:
	if dz <= 0.0:
		return false
	var half_deg := _ICE_ARC_DEG * 0.5
	if radius_f < _ICE_LIP_RADIUS:
		half_deg = _ICE_LIP_ARC_DEG * 0.5
	var angle := absf(atan2(dx, dz))
	return angle <= deg_to_rad(half_deg)


func _measured_shade_band(measure_r: float) -> float:
	var count := _ICE_BAND_RADII.size()
	if count < 2 or _ICE_BAND_WIDTHS.size() != count:
		return -1.0
	if measure_r <= _ICE_BAND_RADII[0]:
		return _ICE_BAND_WIDTHS[0]
	for i in range(1, count):
		var r1 := _ICE_BAND_RADII[i]
		if measure_r <= r1:
			var r0 := _ICE_BAND_RADII[i - 1]
			var w0 := _ICE_BAND_WIDTHS[i - 1]
			var w1 := _ICE_BAND_WIDTHS[i]
			var span := r1 - r0
			if span <= 0.0:
				return w1
			return lerpf(w0, w1, (measure_r - r0) / span)
	var last := count - 1
	var prev := last - 1
	var r_prev := _ICE_BAND_RADII[prev]
	var r_last := _ICE_BAND_RADII[last]
	var span_last := r_last - r_prev
	if span_last <= 0.0:
		return _ICE_BAND_WIDTHS[last]
	return lerpf(_ICE_BAND_WIDTHS[prev], _ICE_BAND_WIDTHS[last], (measure_r - r_prev) / span_last)


func _note_ice_sheet_log(x: int, z: int, why: String) -> void:
	if _ice_sheet_logged:
		return
	_ice_sheet_logged = true
	var message := "Moon generator ice sheet: the shade cut could not run at column %d, %d because %s. That column stored no ice." % [x, z, why]
	push_warning(message)
	_GameLog.append_line(message)


func _crater_outer_rim(dist: float, radius_f: float, rim_w: float, rim_h: float) -> float:
	var outward := (dist - radius_f) / maxf(rim_w, 0.001)
	var outer := outward * outward * (3.0 - 2.0 * outward)
	return -rim_h * (1.0 - outer)


## Definitions that can touch this block. Built once per block from the run cache.
func _gather_block_caves(origin: Vector3i, size: Vector3i, step: int, y_bottom: int, y_top: int) -> Array:
	var defs: Array = []
	if size.x <= 0 or size.z <= 0:
		return defs
	var x0 := origin.x
	var x1 := origin.x + (size.x - 1) * step
	var z0 := origin.z
	var z1 := origin.z + (size.z - 1) * step
	var tunnel_reach := _cave_tunnel_length_max + _cave_tunnel_radius_max
	var ravine_reach := _cave_ravine_length_max + int(ceili(float(_cave_ravine_width_max) * 0.5))
	_gather_cave_kind(defs, x0, x1, z0, z1, y_bottom, y_top, _CAVE_TUNNEL, _cave_tunnel_cell, tunnel_reach)
	_gather_cave_kind(defs, x0, x1, z0, z1, y_bottom, y_top, _CAVE_RAVINE, _cave_ravine_cell, ravine_reach)
	_gather_cave_kind(defs, x0, x1, z0, z1, y_bottom, y_top, _CAVE_CAVERN, _cave_cavern_cell, _cave_cavern_radius_max)
	return defs


func _gather_cave_kind(defs: Array, x0: int, x1: int, z0: int, z1: int, y_bottom: int, y_top: int, kind: int, cell: int, reach: int) -> void:
	var used := maxi(cell, 1)
	var span := _cell_span(used, reach)
	var cx0 := _floor_div(x0, used) - span
	var cx1 := _floor_div(x1, used) + span
	var cz0 := _floor_div(z0, used) - span
	var cz1 := _floor_div(z1, used) + span
	for cz in range(cz0, cz1 + 1):
		if shutting_down:
			return
		for cx in range(cx0, cx1 + 1):
			if shutting_down:
				return
			var defn := _cave_def(kind, cx, cz)
			if not bool(defn.get("on", false)):
				continue
			if not _cave_height_may_hit(defn, y_bottom, y_top):
				continue
			defs.append(defn)


func _cave_height_may_hit(defn: Dictionary, y_bottom: int, y_top: int) -> bool:
	var kind := int(defn.get("kind", -1))
	if kind == _CAVE_TUNNEL:
		var span: Vector2i = defn["span"]
		return span.y >= y_bottom and span.x <= y_top
	if kind == _CAVE_CAVERN:
		var cy := float(defn["cy"])
		var rv := float(defn["rv"])
		return ceili(cy + rv) >= y_bottom and floori(cy - rv) <= y_top
	return true


## One column, for a surface sample outside a block fill. Same defs and the same bind.
func _caves_near(x: int, z: int, surface: int) -> Array:
	var defs := _gather_block_caves(Vector3i(x, _bedrock_thickness, z), Vector3i.ONE, 1, _bedrock_thickness, surface)
	return _caves_for_column(defs, x, z, surface, _bedrock_thickness, surface)


func _caves_for_column(block_defs: Array, x: int, z: int, surface: int, y_bottom: int, y_top: int) -> Array:
	var found: Array = []
	for defn in block_defs:
		if shutting_down:
			return found
		var kind := int(defn.get("kind", -1))
		if kind == _CAVE_TUNNEL:
			_bind_tunnel(found, defn, x, z, surface)
		elif kind == _CAVE_RAVINE:
			_bind_ravine(found, defn, x, z, surface)
		elif kind == _CAVE_CAVERN:
			_bind_cavern(found, defn, x, z, surface)
	if found.is_empty():
		return found
	var kept: Array = []
	for feature in found:
		if int(feature["y1"]) < y_bottom or int(feature["y0"]) > y_top:
			continue
		kept.append(feature)
	return kept


func _cell_span(cell: int, reach: int) -> int:
	if cell <= 0 or reach <= 0:
		return 0
	return 1 + int((reach - 1) / cell)


func _cave_def(kind: int, cell_x: int, cell_z: int) -> Dictionary:
	var key := Vector3i(kind, cell_x, cell_z)
	_cave_mutex.lock()
	if _cave_defs.has(key):
		var cached := _copy_cave_def(_cave_defs[key])
		_cave_mutex.unlock()
		return cached
	_cave_mutex.unlock()
	if shutting_down:
		return {"on": false}
	var made := {"on": false}
	if kind == _CAVE_TUNNEL:
		made = _make_tunnel(cell_x, cell_z)
	elif kind == _CAVE_RAVINE:
		made = _make_ravine(cell_x, cell_z)
	else:
		made = _make_cavern(cell_x, cell_z)
	made["kind"] = kind
	if shutting_down:
		return _copy_cave_def(made)
	_cave_mutex.lock()
	if _cave_defs.has(key):
		made = _copy_cave_def(_cave_defs[key])
	else:
		_cave_defs[key] = _copy_cave_def(made)
		made = _copy_cave_def(_cave_defs[key])
	_cave_mutex.unlock()
	return made


## Own copy of the packed arrays so two fill threads do not share one buffer.
func _copy_cave_def(src: Dictionary) -> Dictionary:
	var copy := {"on": bool(src.get("on", false)), "kind": int(src.get("kind", -1))}
	if not bool(copy["on"]):
		return copy
	var kind := int(copy["kind"])
	if kind == _CAVE_TUNNEL:
		var points: PackedVector3Array = src.get("points", PackedVector3Array())
		copy["points"] = points.duplicate()
		copy["radius"] = float(src.get("radius", 0.0))
		copy["span"] = src.get("span", Vector2i.ZERO)
		copy["mouth_segment"] = int(src.get("mouth_segment", -1))
	elif kind == _CAVE_RAVINE:
		copy["ax"] = float(src.get("ax", 0.0))
		copy["az"] = float(src.get("az", 0.0))
		copy["bx"] = float(src.get("bx", 0.0))
		copy["bz"] = float(src.get("bz", 0.0))
		copy["half_w"] = float(src.get("half_w", 0.0))
		copy["depth"] = int(src.get("depth", 0))
		copy["open"] = bool(src.get("open", false))
	else:
		copy["cx"] = float(src.get("cx", 0.0))
		copy["cy"] = float(src.get("cy", 0.0))
		copy["cz"] = float(src.get("cz", 0.0))
		copy["rh"] = float(src.get("rh", 0.0))
		copy["rv"] = float(src.get("rv", 0.0))
		copy["open"] = bool(src.get("open", false))
	return copy


func _make_tunnel(cell_x: int, cell_z: int) -> Dictionary:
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
	points.append(_tunnel_control(cell_x, cell_z, 0, pos, radius, mouth and not mouth_at_end))
	for i in 3:
		if i == 1:
			heading += bend_a
		elif i == 2:
			heading += bend_b
		pos += Vector2(cos(heading), sin(heading)) * float(lens[i])
		var at_mouth := mouth and mouth_at_end and i == 2
		points.append(_tunnel_control(cell_x, cell_z, i + 1, pos, radius, at_mouth))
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


func _tunnel_control(cell_x: int, cell_z: int, index: int, pos: Vector2, radius: int, at_mouth: bool) -> Vector3:
	var surf := _surface_at(roundi(pos.x), roundi(pos.y))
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


func _make_cavern(cell_x: int, cell_z: int) -> Dictionary:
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
	var surf := _surface_at(cx, cz)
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


func _surface_at(x: int, z: int) -> int:
	return _column_land(x, z).x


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


func _solid_id(x: int, y: int, z: int, surface: int, ice_from: int, passed: PackedInt32Array) -> int:
	if y < _bedrock_thickness:
		return BEDROCK
	var depth := surface - y
	# Ice replaces the exposed face. Floor columns ice y == surface - 1. A wall step ices down to ice_from.
	if ice_from < surface and y >= ice_from:
		return ICE
	if depth <= _regolith_depth:
		return REGOLITH
	# Each ore keeps its own cells. Depth min/max and a positive curve still gate it.
	# The curve percent does not fill a shared blob. A failed site hash does not sample noise.
	var n := 0
	for i in _ore_count:
		if depth < _ore_mins[i] or depth > _ore_maxs[i]:
			continue
		var curve_at: PackedFloat64Array = _ore_curve_at[i]
		if depth < 0 or depth >= curve_at.size() or curve_at[depth] <= 0.0:
			continue
		var salt := _ore_salts[i]
		if not _ore_site_hit(x, y, z, salt, _ore_spans[i]):
			continue
		if _noise3(x + salt, y - salt, z + salt, _pocket_period) < _pocket_threshold:
			continue
		passed[n] = _ore_ids[i]
		n += 1
	if n == 0:
		return _host_id(depth)
	if n == 1:
		return int(passed[0])
	# Stable world hash so a chunk border repeats the same ore.
	return int(passed[posmod(_hash3(x + 503, y + 911, z + 127), n)])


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
			"salt": int(src.get("salt", 0)),
			"site_span": int(src.get("site_span", 0)),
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


func _ore_site_hit(x: int, y: int, z: int, salt: int, span: int) -> bool:
	if span <= 0:
		return false
	var cx := _floor_div(x, _ore_site)
	var cy := _floor_div(y, _ore_site)
	var cz := _floor_div(z, _ore_site)
	var host := _hash3(cx + salt, cy - salt, cz + salt * 3)
	return posmod(host, span) == 0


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
