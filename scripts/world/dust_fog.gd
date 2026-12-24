extends Node
## Airborne world dust, plus motes near the player.
## Environment depth fog stays off. Block faces stay unpainted.
## One eased amount follows sky radiation. A worker fills a snapped world map
## of local surface height, loaded cells, and unscaled majority-lit top-face
## lamp exposure. After that discrete bake, the same worker writes a smooth
## air map of blurred height, loaded weight, and target sun and giant gain,
## using the 3 by 3 / about 4 m weights the air shader used to walk. After
## that blur, the same worker writes a second smooth ramp-air map of blurred
## previous sun and giant gain with those same weights. Unloaded neighbors
## add no dust. Fog air reads the smooth air field and the smooth ramp-air
## field. Motes stay on the discrete maps. Each lamp gets one heightfield
## horizon sweep across the 2 m map, walked from the lamp side. A top face
## is shown only when it sits above the incoming horizon. A lit wall does
## not fill a shaded floor. The old mote map now holds ramp-group ids and
## previous sun and giant gains. The first map covers the loaded nearby view.
## Later maps grow with that view out to the 256 m edge. Bake, blur, displayed-gain
## lookup, and ramp grouping stay on the worker. The frame pastes at most one
## finished map, installing the discrete maps, the air map, and the ramp-air
## map together, writes live lamp uniforms, camera XZ, and advances the few
## ramp clocks from world time. Scripts stay off the frame unless the frame
## itself must update them. Air dust mixes previous sun and giant gain toward
## the blurred target by group progress across the whole dust view, then
## scales by the live lamp fraction.

const REGOLITH_PATH := "res://assets/art/voxels/regolith/regolith.png"
const _GameLog := preload("res://scripts/debug/game_log.gd")
const _AIR_SHADER := preload("res://scripts/world/dust_air.gdshader")
const _MOTE_SHADER := preload("res://scripts/world/dust_motes.gdshader")
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
## Surface view reach. Dust continues to this edge.
const EDGE_M := 256.0
## High camera may still see that 256 m dust from this far.
const VIEW_FROM_M := 1024.0
## Dust is full at the exposed surface and zero this far straight up.
const HEIGHT_FADE_M := 20.0
## Map cell. The map stays locked to world xz.
const MAP_CELL_M := 2.0
## Same 3 by 3 / about 4 m neighborhood the air shader used to walk.
const AIR_BLEND_RADIUS_M := 4.0
## Overlay covers the view with this small margin. Full resolution stays.
const OVERLAY_COVER := 1.08
## Draw after visor, crack, and shade panes. Those panes write nearer depth,
## so overlay depth test rejects haze on the glass. Stay below the face
## outline at 2 so that outline still draws on top of world dust.
const OVERLAY_RENDER_PRIORITY := 1
## Default visor, crack, and shade priority. Overlay and motes must stay above this.
const VISOR_PANE_RENDER_PRIORITY := 0
## Draw motes after the visor panes. Default 0 would sort with the glass.
const MOTE_RENDER_PRIORITY := 1
## VisorGlass sits about 0.16-0.25 m ahead of CameraSocket. HelmetRing reaches
## about 0.27 m. The near-helmet dust skip is 0.42 m. Sit the overlay past
## the helmet and visor so the haze is outside the face shield, not on it.
const OVERLAY_PAST_VISOR_M := 0.50
## Far edge of VisorGlass ahead of CameraSocket. Overlay must sit beyond this.
const VISOR_FAR_M := 0.25
## 16 m play chunks. Motes stay in the 3 by 3 around the player.
const MOTE_CHUNK_M := 16.0
## Candidate stored edges. The worker reads the real edge from cache byte size.
const STORE_EDGE_16 := 16
const STORE_EDGE_32 := 32
## GPU mote pool. Live count uses amount_ratio. Counts above this stay at the pool.
const MOTE_POOL := 2400
const MOTE_LIFETIME := 3.2
const MAP_REBUILD_M := 16.0
## Nearby first-map floor. Spawn view is 16 m. The load square is wider.
const NEAR_MAP_M := 16.0
## First height map arriving after the ease has already climbed this far is a surprise.
const FIRST_MAP_LATE_AMOUNT := 1.0
## If the cheap horizon bake still runs past this, log it. The bake stays on the worker.
const SHADOW_BAKE_SLOW_MS := 400
## Same hit bias as the old march. A face is shown when it sits this far into the horizon.
const SHADOW_HIT_BIAS := 0.15
## Incoming horizon before any terrain toward the lamp. Off-map stays clear.
const HORIZON_CLEAR_Y := -1000.0
## Live ramp groups stay 1-16 so both shaders can read one short clock list.
## Group id 0 is settled and uses the dust_map target. ramp_progress[i] is group i+1.
const RAMP_GROUP_MAX := 16
## Coarse world tile for the worker ramp bucket. Nearby same-direction faces share a clock.
const RAMP_TILE_M := 32.0
## A time step this long while a ramp is live is a lag catch-up, not a normal frame.
const RAMP_LAG_LOG_S := 0.25
## Top majority: center plus four inset corners. Three or more shown points pass.
const TOP_MAJORITY_NEED := 3
## Wall majority: three points up the wall. Two or more shown points pass.
const WALL_MAJORITY_NEED := 2
## Rebuild when a live lamp moves far enough to shift a basin-scale shadow by
## about 1 m. Max basin radius is 113 m, so rim to rim is 226 m.
const LAMP_SHADOW_SHIFT_M := 1.0
const LAMP_SHADOW_FAR_M := 226.0
## Nearby mote box sits on the local surface band. Down covers a basin floor.
## Up covers the 20 m dust fade plus the mote rise.
const MOTE_BAND_DOWN_M := 64.0
const MOTE_BAND_UP_M := 24.0

var _world_env: WorldEnvironment
var _particles: GPUParticles3D
var _mote_material: ShaderMaterial
var _mote_process: ParticleProcessMaterial
var _mote_draw: StandardMaterial3D
var _overlay: MeshInstance3D
var _overlay_material: ShaderMaterial
var _overlay_quad: QuadMesh
var _map_texture: ImageTexture
var _map_image: Image
var _mote_texture: ImageTexture
var _mote_image: Image
var _air_texture: ImageTexture
var _air_image: Image
var _ramp_air_texture: ImageTexture
var _ramp_air_image: Image
var _map_origin := Vector2.ZERO
var _map_extent := 512.0
var _have_map := false
var _map_sun_dir := Vector3.UP
var _map_giant_dir := Vector3.UP
var _dust_color := Color(0.55, 0.52, 0.48, 1.0)
## Combined eased sky-radiation amount. Not the player's body rads.
var _strength := 0.0
var _seeded := false
## Target of the current pull. A new target resets the pull from the live _strength.
var _ease_target := 0.0
## Units per second for the current pull. abs(target - strength at reset) / full_time.
var _ease_rate := 0.0
var _ease_has_target := false
var _built := false
var _build_failed_logged := false
var _camera_miss_logged := false
var _mote_pool_logged := false
var _map_anchor := Vector2(INF, INF)
var _map_view_distance := 0.0
var _live_sun_dir := Vector3.UP
var _live_giant_dir := Vector3.UP
var _live_sun_frac := 0.0
var _live_giant_frac := 0.0
var _cache_miss_logged := false
var _map_miss_logged := false
var _strip_gap_logged := false
var _cache_unread_logged := false
var _first_map_late_logged := false
var _first_map_unloaded_logged := false
var _first_map_camera_logged := false
var _overlay_visor_logged := false
## Last air and mote uniforms written. A sky tick writes a uniform only when that value changed.
var _air_look := {}
var _mote_look := {}
var _placed_camera: Camera3D
var _placed_fov := -1.0
var _placed_near := -1.0
var _placed_aspect := -1.0
var _last_overlay_near := -1.0
var _last_overlay_far := -1.0
var _last_camera_xz := Vector2(INF, INF)
var _mote_box_chunk := Vector2(INF, INF)
var _mote_box_y := INF
var _mote_box_map_origin := Vector2(INF, INF)
var _mote_box_map_extent := -1.0
var _mote_box_have_map := false
var _mote_box_written := false
var _last_mote_opacity := -1.0
var _emission_box_written := false
## Live map worker. Held until the finished map is taken, or until the worker returns without one.
var _map_task: _MapTask
var _generator: Object
var _terrain: Node3D
var _viewer: VoxelViewer
## World-locked displayed sun and giant gains for cells that left the live map.
## The worker reads and rebuilds these. The frame only swaps the finished dict.
var _lock_sun := {}
var _lock_giant := {}
## Last pasted map bytes. The next worker reads these with the live clocks.
var _installed_dust := PackedByteArray()
var _installed_ramp := PackedByteArray()
var _installed_side := 0
## Active group progress. Size 16. Index i is group i+1. Group 0 is settled.
var _ramp_progress := PackedFloat32Array()
var _ramp_group_count := 0
## World time used by face ramps. Load gate keeps this at 0 until the first map.
var _dust_world_time := 0.0
## Start time of each live group. Progress is world time minus this start.
var _ramp_start := PackedFloat32Array()
## Stable keys for the 16 shader slots so a lamp rebuild can keep a live clock.
var _ramp_slot_keys := PackedStringArray()
var _ramp_duration := 0.001
var _ramps_running := false
var _ramp_progress_gen := 0
var _ramp_overflow_logged := false
var _ramp_keep_clock_logged := false
var _ramp_lag_logged := false
var _ramp_frame_regroup_logged := false


## Worker fills one snapped height and loaded-cell map. The frame never waits.
class _MapTask extends RefCounted:
	const _Moon := preload("res://scripts/world/moon_generator.gd")
	const _GameLog := preload("res://scripts/debug/game_log.gd")
	static var _mutex := Mutex.new()
	static var stopping := false
	static var _busy := false
	static var _pending_ready := false
	static var _pending_bytes := PackedByteArray()
	static var _pending_mote_bytes := PackedByteArray()
	static var _pending_air_bytes := PackedByteArray()
	static var _pending_ramp_air_bytes := PackedByteArray()
	static var _pending_origin := Vector2.ZERO
	static var _pending_extent := 512.0
	static var _pending_side := 0
	static var _pending_anchor := Vector2.ZERO
	static var _pending_view_distance := 0.0
	static var _pending_loaded := false
	static var _pending_strip_gap := false
	static var _pending_store_block := 0
	static var _pending_sun_dir := Vector3.UP
	static var _pending_giant_dir := Vector3.UP
	static var _pending_group_count := 0
	static var _pending_slot_keys := PackedStringArray()
	static var _pending_lock_sun := {}
	static var _pending_lock_giant := {}
	static var _pending_overflow := false
	static var _shadow_slow_logged := false

	var generator: Object
	var cache: Object
	var center := Vector2.ZERO
	var origin := Vector2.ZERO
	var extent := 512.0
	var side := 0
	var cell_m := 2.0
	var reach := 256.0
	var view_distance := 0.0
	var sun_dir := Vector3.UP
	var giant_dir := Vector3.UP
	## Previous displayed gains for this map window, 0-255. Empty means first map.
	var prev_sun := PackedByteArray()
	var prev_giant := PackedByteArray()
	var first_map := false
	## Last pasted map and clocks. The worker reads these. It does not write them.
	var installed_dust := PackedByteArray()
	var installed_ramp := PackedByteArray()
	var installed_origin := Vector2.ZERO
	var installed_side := 0
	var installed_progress := PackedFloat32Array()
	var installed_group_count := 0
	var installed_slot_keys := PackedStringArray()
	var lock_sun := {}
	var lock_giant := {}
	var dust_world_time := 0.0
	var ramp_duration := 0.001
	## Filled by the bake. Frame paste reads these and does not scan the map.
	var finished_group_count := 0
	var finished_slot_keys := PackedStringArray()
	var finished_lock_sun := {}
	var finished_lock_giant := {}
	var grouping_overflow := false
	## Stored block edge learned from cache bytes. 0 until a peek hits.
	var store_block := 0
	var _store_size_logged := false
	var _exposure_bake_logged := false
	var _air_bake_logged := false
	var _ramp_air_bake_logged := false
	var _ramp_overflow_logged := false
	var _ramp_keep_join_logged := false

	static func try_begin() -> bool:
		_mutex.lock()
		if _busy:
			_mutex.unlock()
			return false
		_busy = true
		_mutex.unlock()
		return true

	static func release_worker() -> void:
		_mutex.lock()
		_busy = false
		_mutex.unlock()

	static func worker_busy() -> bool:
		_mutex.lock()
		var busy := _busy
		_mutex.unlock()
		return busy

	static func take_job() -> Dictionary:
		_mutex.lock()
		if not _pending_ready:
			_mutex.unlock()
			return {}
		var job := {
			"bytes": _pending_bytes,
			"mote_bytes": _pending_mote_bytes,
			"air_bytes": _pending_air_bytes,
			"ramp_air_bytes": _pending_ramp_air_bytes,
			"origin": _pending_origin,
			"extent": _pending_extent,
			"side": _pending_side,
			"anchor": _pending_anchor,
			"view_distance": _pending_view_distance,
			"loaded": _pending_loaded,
			"strip_gap": _pending_strip_gap,
			"store_block": _pending_store_block,
			"sun_dir": _pending_sun_dir,
			"giant_dir": _pending_giant_dir,
			"group_count": _pending_group_count,
			"slot_keys": _pending_slot_keys,
			"lock_sun": _pending_lock_sun,
			"lock_giant": _pending_lock_giant,
			"overflow": _pending_overflow,
		}
		_pending_bytes = PackedByteArray()
		_pending_mote_bytes = PackedByteArray()
		_pending_air_bytes = PackedByteArray()
		_pending_ramp_air_bytes = PackedByteArray()
		_pending_slot_keys = PackedStringArray()
		_pending_lock_sun = {}
		_pending_lock_giant = {}
		_pending_group_count = 0
		_pending_overflow = false
		_pending_ready = false
		_mutex.unlock()
		return job

	static func _publish(
		bytes: PackedByteArray,
		mote_bytes: PackedByteArray,
		air_bytes: PackedByteArray,
		ramp_air_bytes: PackedByteArray,
		map_origin: Vector2,
		map_extent: float,
		map_side: int,
		anchor: Vector2,
		mapped_view: float,
		any_loaded: bool,
		strip_gap: bool,
		mapped_store_block: int,
		baked_sun_dir: Vector3,
		baked_giant_dir: Vector3,
		group_count: int,
		slot_keys: PackedStringArray,
		next_lock_sun: Dictionary,
		next_lock_giant: Dictionary,
		overflow: bool
	) -> void:
		_mutex.lock()
		if _Moon.shutting_down or stopping:
			_busy = false
			_mutex.unlock()
			return
		_pending_bytes = bytes
		_pending_mote_bytes = mote_bytes
		_pending_air_bytes = air_bytes
		_pending_ramp_air_bytes = ramp_air_bytes
		_pending_origin = map_origin
		_pending_extent = map_extent
		_pending_side = map_side
		_pending_anchor = anchor
		_pending_view_distance = mapped_view
		_pending_loaded = any_loaded
		_pending_strip_gap = strip_gap
		_pending_store_block = mapped_store_block
		_pending_sun_dir = baked_sun_dir
		_pending_giant_dir = baked_giant_dir
		_pending_group_count = group_count
		_pending_slot_keys = slot_keys
		_pending_lock_sun = next_lock_sun
		_pending_lock_giant = next_lock_giant
		_pending_overflow = overflow
		_pending_ready = true
		_busy = false
		_mutex.unlock()

	func run() -> void:
		if _Moon.shutting_down or stopping or _on_main_thread():
			release_worker()
			return
		if generator == null or not is_instance_valid(generator):
			release_worker()
			return
		if cache == null or not is_instance_valid(cache):
			release_worker()
			return
		if side <= 1 or cell_m <= 0.0:
			release_worker()
			return
		var heights := PackedFloat32Array()
		var loaded := PackedByteArray()
		heights.resize(side * side)
		loaded.resize(side * side)
		var scratch := {}
		var cave_cache := {}
		for iz in side:
			if _Moon.shutting_down or stopping:
				release_worker()
				return
			for ix in side:
				var i := iz * side + ix
				var wx := origin.x + (float(ix) + 0.5) * cell_m
				var wz := origin.y + (float(iz) + 0.5) * cell_m
				var dx := wx - center.x
				var dz := wz - center.y
				if dx * dx + dz * dz > reach * reach:
					heights[i] = 0.0
					loaded[i] = 0
					continue
				var vx := floori(wx)
				var vz := floori(wz)
				var land := _land_y(vx, vz)
				if land < 1:
					heights[i] = 0.0
					loaded[i] = 0
					continue
				# Solid top under the land surface. Air at that voxel still counts as loaded.
				if not _column_loaded(vx, land - 1, vz, scratch):
					heights[i] = 0.0
					loaded[i] = 0
					continue
				var surface := _exposed_height(vx, vz, land, cave_cache, scratch)
				if surface < 1:
					heights[i] = 0.0
					loaded[i] = 0
					continue
				if surface != land and not _column_loaded(vx, surface - 1, vz, scratch):
					heights[i] = 0.0
					loaded[i] = 0
					continue
				heights[i] = float(surface)
				loaded[i] = 1
		var any_loaded := false
		var loaded_count := side * side
		for i in loaded_count:
			if loaded[i] != 0:
				any_loaded = true
				break
		var strip_gap := _loaded_strip_beside_unloaded(loaded)
		var bytes := PackedByteArray()
		var mote_bytes := PackedByteArray()
		bytes.resize(side * side * 4)
		mote_bytes.resize(side * side * 4)
		var baked_sun := sun_dir
		var baked_giant := giant_dir
		if baked_sun.length_squared() >= 0.000001:
			baked_sun = baked_sun.normalized()
		if baked_giant.length_squared() >= 0.000001:
			baked_giant = baked_giant.normalized()
		var bake_started := Time.get_ticks_msec()
		if not _bake_exposure_maps(heights, loaded, baked_sun, baked_giant, bytes, mote_bytes):
			_note_slow_shadow_bake(Time.get_ticks_msec() - bake_started)
			if grouping_overflow:
				_publish(
					PackedByteArray(),
					PackedByteArray(),
					PackedByteArray(),
					PackedByteArray(),
					origin,
					extent,
					side,
					center,
					view_distance,
					false,
					strip_gap,
					store_block,
					baked_sun,
					baked_giant,
					0,
					PackedStringArray(),
					lock_sun,
					lock_giant,
					true
				)
				return
			if not _Moon.shutting_down and not stopping:
				_note_exposure_bake("Dust fog failed: exposure bake stopped before the world map was finished.")
			release_worker()
			return
		if bytes.size() != side * side * 4 or mote_bytes.size() != side * side * 4:
			_note_slow_shadow_bake(Time.get_ticks_msec() - bake_started)
			_note_exposure_bake("Dust fog failed: exposure bake produced a short world map, so that map was not published.")
			release_worker()
			return
		var air_bytes := _bake_air_map(bytes)
		if air_bytes.size() != side * side * 16:
			_note_slow_shadow_bake(Time.get_ticks_msec() - bake_started)
			if not _Moon.shutting_down and not stopping:
				_note_air_bake("Dust fog failed: air map blur could not be built, so the last good maps stay.")
			release_worker()
			return
		var ramp_air_bytes := _bake_ramp_air_map(bytes, mote_bytes)
		if ramp_air_bytes.size() != side * side * 16:
			_note_slow_shadow_bake(Time.get_ticks_msec() - bake_started)
			if not _Moon.shutting_down and not stopping:
				_note_ramp_air_bake("Dust fog failed: ramp-air map blur could not be built, so the last good maps stay.")
			release_worker()
			return
		_note_slow_shadow_bake(Time.get_ticks_msec() - bake_started)
		_publish(
			bytes,
			mote_bytes,
			air_bytes,
			ramp_air_bytes,
			origin,
			extent,
			side,
			center,
			view_distance,
			any_loaded,
			strip_gap,
			store_block,
			baked_sun,
			baked_giant,
			finished_group_count,
			finished_slot_keys,
			finished_lock_sun,
			finished_lock_giant,
			false
		)

	func _note_exposure_bake(message: String) -> void:
		if _exposure_bake_logged:
			return
		_exposure_bake_logged = true
		push_warning(message)
		_GameLog.append_line(message)

	func _note_air_bake(message: String) -> void:
		if _air_bake_logged:
			return
		_air_bake_logged = true
		push_warning(message)
		_GameLog.append_line(message)

	func _note_ramp_air_bake(message: String) -> void:
		if _ramp_air_bake_logged:
			return
		_ramp_air_bake_logged = true
		push_warning(message)
		_GameLog.append_line(message)

	## Same 3 by 3 / about 4 m weights the air shader used to walk. Height
	## averages only loaded neighbors. Unloaded neighbors add no dust.
	func _air_blend_weight(world_xz: Vector2, ix: int, iz: int) -> float:
		var cell_center := origin + Vector2(float(ix) + 0.5, float(iz) + 0.5) * cell_m
		var dist_m := world_xz.distance_to(cell_center)
		var radius := maxf(AIR_BLEND_RADIUS_M, 0.001)
		var t := clampf(1.0 - dist_m / radius, 0.0, 1.0)
		return t * t * (3.0 - 2.0 * t)

	func _read_discrete_air_cell(bytes: PackedByteArray, ix: int, iz: int) -> Dictionary:
		var cell := {"loaded": 0.0, "height": 0.0, "sun": 0.0, "giant": 0.0}
		if ix < 0 or iz < 0 or ix >= side or iz >= side:
			return cell
		var o := (iz * side + ix) * 4
		if o + 3 >= bytes.size():
			return cell
		var height := float(bytes[o])
		if height > 0.0 and bytes[o + 1] >= 128:
			cell["loaded"] = 1.0
			cell["height"] = height
			cell["sun"] = float(bytes[o + 2]) / 255.0
			cell["giant"] = float(bytes[o + 3]) / 255.0
		return cell

	## After the discrete bake, write one air texel per 2 m cell. R height in
	## meters, G loaded weight, B target sun gain, A target giant gain.
	func _bake_air_map(bytes: PackedByteArray) -> PackedByteArray:
		var count := side * side
		if side <= 1 or cell_m <= 0.0 or bytes.size() < count * 4:
			return PackedByteArray()
		var floats := PackedFloat32Array()
		floats.resize(count * 4)
		for iz in side:
			if _Moon.shutting_down or stopping:
				return PackedByteArray()
			for ix in side:
				var world_xz := Vector2(
					origin.x + (float(ix) + 0.5) * cell_m,
					origin.y + (float(iz) + 0.5) * cell_m
				)
				var weight_sum := 0.0
				var loaded_sum := 0.0
				var height_w := 0.0
				var height_sum := 0.0
				var sun_sum := 0.0
				var giant_sum := 0.0
				for nz in range(iz - 1, iz + 2):
					for nx in range(ix - 1, ix + 2):
						var sample_cell := _read_discrete_air_cell(bytes, nx, nz)
						var w := _air_blend_weight(world_xz, nx, nz)
						weight_sum += w
						loaded_sum += w * float(sample_cell["loaded"])
						height_w += w * float(sample_cell["loaded"])
						height_sum += w * float(sample_cell["height"]) * float(sample_cell["loaded"])
						sun_sum += w * float(sample_cell["sun"])
						giant_sum += w * float(sample_cell["giant"])
				var height := 0.0
				var loaded_w := 0.0
				var sun := 0.0
				var giant := 0.0
				if weight_sum > 0.0001:
					loaded_w = loaded_sum / weight_sum
					sun = sun_sum / weight_sum
					giant = giant_sum / weight_sum
				if height_w > 0.0001:
					height = height_sum / height_w
				var o := (iz * side + ix) * 4
				floats[o] = height
				floats[o + 1] = loaded_w
				floats[o + 2] = sun
				floats[o + 3] = giant
		return floats.to_byte_array()

	func _read_discrete_ramp_air_cell(bytes: PackedByteArray, mote_bytes: PackedByteArray, ix: int, iz: int) -> Dictionary:
		var cell := {"loaded": 0.0, "sun": 0.0, "giant": 0.0}
		if ix < 0 or iz < 0 or ix >= side or iz >= side:
			return cell
		var o := (iz * side + ix) * 4
		if o + 3 >= bytes.size() or o + 3 >= mote_bytes.size():
			return cell
		var height := float(bytes[o])
		if height > 0.0 and bytes[o + 1] >= 128:
			cell["loaded"] = 1.0
			cell["sun"] = float(mote_bytes[o + 1]) / 255.0
			cell["giant"] = float(mote_bytes[o + 2]) / 255.0
		return cell

	## After the discrete bake and the air-map blur, write one ramp-air texel
	## per 2 m cell. R previous sun gain, G previous giant gain. Same 3 by 3 /
	## about 4 m weights as the air map. Unloaded neighbors add no dust.
	func _bake_ramp_air_map(bytes: PackedByteArray, mote_bytes: PackedByteArray) -> PackedByteArray:
		var count := side * side
		if side <= 1 or cell_m <= 0.0 or bytes.size() < count * 4 or mote_bytes.size() < count * 4:
			return PackedByteArray()
		var floats := PackedFloat32Array()
		floats.resize(count * 4)
		for iz in side:
			if _Moon.shutting_down or stopping:
				return PackedByteArray()
			for ix in side:
				var world_xz := Vector2(
					origin.x + (float(ix) + 0.5) * cell_m,
					origin.y + (float(iz) + 0.5) * cell_m
				)
				var weight_sum := 0.0
				var sun_sum := 0.0
				var giant_sum := 0.0
				for nz in range(iz - 1, iz + 2):
					for nx in range(ix - 1, ix + 2):
						var sample_cell := _read_discrete_ramp_air_cell(bytes, mote_bytes, nx, nz)
						var w := _air_blend_weight(world_xz, nx, nz)
						weight_sum += w
						sun_sum += w * float(sample_cell["sun"])
						giant_sum += w * float(sample_cell["giant"])
				var sun := 0.0
				var giant := 0.0
				if weight_sum > 0.0001:
					sun = sun_sum / weight_sum
					giant = giant_sum / weight_sum
				var o := (iz * side + ix) * 4
				floats[o] = sun
				floats[o + 1] = giant
				floats[o + 2] = 0.0
				floats[o + 3] = 0.0
		return floats.to_byte_array()

	## The cheap horizon bake stayed on the worker. Log once if it still ran long.
	func _note_slow_shadow_bake(elapsed_ms: int) -> void:
		if elapsed_ms < SHADOW_BAKE_SLOW_MS:
			return
		_mutex.lock()
		var already := _shadow_slow_logged
		_shadow_slow_logged = true
		_mutex.unlock()
		if already:
			return
		var message := (
			"Dust fog surprise: cheap height-map horizon bake took %d ms, past the 400 ms budget. The bake stayed on the worker."
			% elapsed_ms
		)
		push_warning(message)
		_GameLog.append_line(message)

	func _map_height_at(heights: PackedFloat32Array, loaded: PackedByteArray, wx: float, wz: float) -> float:
		if cell_m <= 0.0 or side <= 1:
			return 0.0
		var ix := floori((wx - origin.x) / cell_m)
		var iz := floori((wz - origin.y) / cell_m)
		if ix < 0 or iz < 0 or ix >= side or iz >= side:
			return 0.0
		var i := iz * side + ix
		if loaded[i] == 0:
			return 0.0
		return heights[i]

	func _horizon_at(horizon: PackedFloat32Array, wx: float, wz: float) -> float:
		if cell_m <= 0.0 or side <= 1 or horizon.size() < side * side:
			return HORIZON_CLEAR_Y
		var ix := floori((wx - origin.x) / cell_m)
		var iz := floori((wz - origin.y) / cell_m)
		if ix < 0 or iz < 0 or ix >= side or iz >= side:
			return HORIZON_CLEAR_Y
		return horizon[iz * side + ix]

	func _face_above_horizon(sample_y: float, horizon_y: float) -> bool:
		return sample_y + SHADOW_HIT_BIAS >= horizon_y

	## One horizon sweep per lamp. Walk the 2 m map from the lamp side and keep
	## the incoming horizon height along the lamp direction. A later cell reads
	## that stored height. No per-face march across the map. The walk is long
	## enough to reach a basin rim at a low sun.
	func _sweep_lamp_horizon(
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		lamp_dir: Vector3
	) -> PackedFloat32Array:
		var incoming := PackedFloat32Array()
		incoming.resize(side * side)
		incoming.fill(HORIZON_CLEAR_Y)
		if lamp_dir.length_squared() < 0.000001 or side <= 1 or cell_m <= 0.0:
			return incoming
		var light := lamp_dir.normalized()
		var horiz := sqrt(light.x * light.x + light.z * light.z)
		if horiz < 0.0001:
			return incoming
		if absf(light.x) >= absf(light.z):
			_sweep_horizon_x(heights, loaded, light, horiz, incoming)
		else:
			_sweep_horizon_z(heights, loaded, light, horiz, incoming)
		return incoming

	func _sweep_horizon_x(
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		light: Vector3,
		horiz: float,
		incoming: PackedFloat32Array
	) -> void:
		var ix_step := -1 if light.x > 0.0 else 1
		var ix := side - 1 if light.x > 0.0 else 0
		var dist_m := cell_m * horiz / maxf(absf(light.x), 0.0001)
		var horizon_drop := dist_m * (light.y / horiz)
		var iz_toward := -float(ix_step) * (light.z / light.x)
		var prev_out := PackedFloat32Array()
		prev_out.resize(side)
		prev_out.fill(HORIZON_CLEAR_Y)
		var first := true
		var cur_out := PackedFloat32Array()
		cur_out.resize(side)
		while ix >= 0 and ix < side:
			if _Moon.shutting_down or stopping:
				return
			for iz in side:
				var i := iz * side + ix
				var horizon_y := HORIZON_CLEAR_Y
				if not first:
					horizon_y = _sample_prev_horizon(prev_out, float(iz) + iz_toward) - horizon_drop
				incoming[i] = horizon_y
				if loaded[i] != 0:
					cur_out[iz] = maxf(horizon_y, heights[i])
				else:
					cur_out[iz] = horizon_y
			var swap := prev_out
			prev_out = cur_out
			cur_out = swap
			first = false
			ix += ix_step

	func _sweep_horizon_z(
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		light: Vector3,
		horiz: float,
		incoming: PackedFloat32Array
	) -> void:
		var iz_step := -1 if light.z > 0.0 else 1
		var iz := side - 1 if light.z > 0.0 else 0
		var dist_m := cell_m * horiz / maxf(absf(light.z), 0.0001)
		var horizon_drop := dist_m * (light.y / horiz)
		var ix_toward := -float(iz_step) * (light.x / light.z)
		var prev_out := PackedFloat32Array()
		prev_out.resize(side)
		prev_out.fill(HORIZON_CLEAR_Y)
		var first := true
		var cur_out := PackedFloat32Array()
		cur_out.resize(side)
		while iz >= 0 and iz < side:
			if _Moon.shutting_down or stopping:
				return
			for ix in side:
				var i := iz * side + ix
				var horizon_y := HORIZON_CLEAR_Y
				if not first:
					horizon_y = _sample_prev_horizon(prev_out, float(ix) + ix_toward) - horizon_drop
				incoming[i] = horizon_y
				if loaded[i] != 0:
					cur_out[ix] = maxf(horizon_y, heights[i])
				else:
					cur_out[ix] = horizon_y
			var swap := prev_out
			prev_out = cur_out
			cur_out = swap
			first = false
			iz += iz_step

	func _sample_prev_horizon(prev_out: PackedFloat32Array, sample: float) -> float:
		if prev_out.is_empty():
			return HORIZON_CLEAR_Y
		var last := prev_out.size() - 1
		if sample <= 0.0:
			return prev_out[0]
		if sample >= float(last):
			return prev_out[last]
		var i0 := floori(sample)
		var i1 := mini(i0 + 1, last)
		return lerpf(prev_out[i0], prev_out[i1], sample - float(i0))

	## Unscaled 0-1 point gain. Shown only when the face looks toward the lamp
	## and the sample sits above the sweep horizon. Lamp fraction stays live.
	func _point_unscaled_gain(
		normal: Vector3,
		face: Vector3,
		lamp_dir: Vector3,
		horizon: PackedFloat32Array
	) -> float:
		if lamp_dir.length_squared() < 0.000001:
			return 0.0
		var light := lamp_dir.normalized()
		var look := smoothstep(0.0, 0.08, normal.dot(light))
		if look <= 0.0:
			return 0.0
		if not _face_above_horizon(face.y, _horizon_at(horizon, face.x, face.z)):
			return 0.0
		return look

	func _face_looks_toward(normal: Vector3, lamp_dir: Vector3) -> bool:
		if lamp_dir.length_squared() < 0.000001:
			return false
		return normal.dot(lamp_dir.normalized()) > 0.0

	func _wall_geom(xz: Vector2, surface_y: float, step: Vector2, heights: PackedFloat32Array, loaded: PackedByteArray) -> Dictionary:
		var neighbor := _map_height_at(heights, loaded, xz.x + step.x * cell_m, xz.y + step.y * cell_m)
		if neighbor <= 0.0:
			return {}
		if neighbor <= surface_y - 1.0:
			return {
				"normal": Vector3(step.x, 0.0, step.y),
				"x": xz.x + step.x * cell_m * 0.5,
				"z": xz.y + step.y * cell_m * 0.5,
				"lo": neighbor,
				"hi": surface_y,
			}
		if neighbor >= surface_y + 1.0:
			return {
				"normal": Vector3(-step.x, 0.0, -step.y),
				"x": xz.x + step.x * cell_m * 0.45,
				"z": xz.y + step.y * cell_m * 0.45,
				"lo": surface_y,
				"hi": neighbor,
			}
		return {}

	## Cheap first pass: one top read from the cell center. Wall reads still
	## run for the wall faces themselves. The stored air-column gain is the top.
	func _cheap_cell_lamp_exposure(
		xz: Vector2,
		surface_y: float,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		horizon: PackedFloat32Array
	) -> float:
		var exposed := 0.0
		var top_n := Vector3(0.0, 1.0, 0.0)
		if _face_looks_toward(top_n, lamp_dir):
			var top_face := Vector3(xz.x, surface_y + 0.05, xz.y)
			exposed = _point_unscaled_gain(top_n, top_face, lamp_dir, horizon)
		_cheap_wall_gain(xz, surface_y, Vector2(1.0, 0.0), lamp_dir, heights, loaded, horizon)
		_cheap_wall_gain(xz, surface_y, Vector2(-1.0, 0.0), lamp_dir, heights, loaded, horizon)
		_cheap_wall_gain(xz, surface_y, Vector2(0.0, 1.0), lamp_dir, heights, loaded, horizon)
		_cheap_wall_gain(xz, surface_y, Vector2(0.0, -1.0), lamp_dir, heights, loaded, horizon)
		return exposed

	func _cheap_wall_gain(
		xz: Vector2,
		surface_y: float,
		step: Vector2,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		horizon: PackedFloat32Array
	) -> float:
		var wall := _wall_geom(xz, surface_y, step, heights, loaded)
		if wall.is_empty():
			return 0.0
		var normal: Vector3 = wall["normal"]
		if not _face_looks_toward(normal, lamp_dir):
			return 0.0
		var mid_y := (float(wall["lo"]) + float(wall["hi"])) * 0.5
		var face := Vector3(float(wall["x"]), mid_y + 0.05, float(wall["z"]))
		return _point_unscaled_gain(normal, face, lamp_dir, horizon)

	## True when this cell and its four neighbors are all cheap-lit, or all cheap-dark.
	## An unloaded or off-map neighbor is a shadow edge.
	func _majority_known(cheap_lit: PackedByteArray, loaded: PackedByteArray, ix: int, iz: int) -> bool:
		var i := iz * side + ix
		var self_lit := cheap_lit[i] != 0
		var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		for step in dirs:
			var nx := ix + step.x
			var nz := iz + step.y
			if nx < 0 or nz < 0 or nx >= side or nz >= side:
				return false
			var ni := nz * side + nx
			if loaded[ni] == 0:
				return false
			if (cheap_lit[ni] != 0) != self_lit:
				return false
		return true

	func _majority_top_gain(
		xz: Vector2,
		surface_y: float,
		lamp_dir: Vector3,
		horizon: PackedFloat32Array
	) -> float:
		var top_n := Vector3(0.0, 1.0, 0.0)
		if not _face_looks_toward(top_n, lamp_dir):
			return 0.0
		var inset := cell_m * 0.25
		var points: Array[Vector2] = [
			Vector2(xz.x, xz.y),
			Vector2(xz.x - inset, xz.y - inset),
			Vector2(xz.x + inset, xz.y - inset),
			Vector2(xz.x - inset, xz.y + inset),
			Vector2(xz.x + inset, xz.y + inset),
		]
		var shown := 0
		var gain_sum := 0.0
		for point in points:
			var face := Vector3(point.x, surface_y + 0.05, point.y)
			var gain := _point_unscaled_gain(top_n, face, lamp_dir, horizon)
			if gain > 0.0:
				shown += 1
				gain_sum += gain
		if shown < TOP_MAJORITY_NEED:
			return 0.0
		return gain_sum / float(shown)

	func _majority_wall_gain(
		xz: Vector2,
		surface_y: float,
		step: Vector2,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		horizon: PackedFloat32Array
	) -> float:
		var wall := _wall_geom(xz, surface_y, step, heights, loaded)
		if wall.is_empty():
			return 0.0
		var normal: Vector3 = wall["normal"]
		if not _face_looks_toward(normal, lamp_dir):
			return 0.0
		var lo := float(wall["lo"])
		var hi := float(wall["hi"])
		var span := maxf(hi - lo, 0.001)
		var shown := 0
		var gain_sum := 0.0
		for frac in [0.25, 0.5, 0.75]:
			var face := Vector3(float(wall["x"]), lo + span * float(frac) + 0.05, float(wall["z"]))
			var gain := _point_unscaled_gain(normal, face, lamp_dir, horizon)
			if gain > 0.0:
				shown += 1
				gain_sum += gain
		if shown < WALL_MAJORITY_NEED:
			return 0.0
		return gain_sum / float(shown)

	## Majority-lit top face for the air column. A lit wall does not fill a
	## shaded floor. Wall majority still runs for the wall faces themselves.
	## Edge points read the same horizon sweep. They do not march the map.
	func _majority_cell_lamp_exposure(
		xz: Vector2,
		surface_y: float,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		horizon: PackedFloat32Array
	) -> float:
		var exposed := _majority_top_gain(xz, surface_y, lamp_dir, horizon)
		_majority_wall_gain(xz, surface_y, Vector2(1.0, 0.0), lamp_dir, heights, loaded, horizon)
		_majority_wall_gain(xz, surface_y, Vector2(-1.0, 0.0), lamp_dir, heights, loaded, horizon)
		_majority_wall_gain(xz, surface_y, Vector2(0.0, 1.0), lamp_dir, heights, loaded, horizon)
		_majority_wall_gain(xz, surface_y, Vector2(0.0, -1.0), lamp_dir, heights, loaded, horizon)
		return exposed

	func _world_cell_key(wx: float, wz: float) -> Vector2i:
		return Vector2i(floori(wx / cell_m), floori(wz / cell_m))

	func _progress_for_installed_group(group_id: int) -> float:
		if group_id <= 0:
			return 1.0
		var slot := group_id - 1
		if slot >= installed_progress.size():
			return 1.0
		return clampf(installed_progress[slot], 0.0, 1.0)

	## Displayed sun and giant now on screen for this world cell. Last map plus
	## live clocks first, then the lock for a cell that left the window.
	func _shown_gains_at(wx: float, wz: float) -> Vector2i:
		if first_map:
			return Vector2i(0, 0)
		if installed_side > 1 and installed_dust.size() >= installed_side * installed_side * 4 and installed_ramp.size() >= installed_side * installed_side * 4:
			var ix := floori((wx - installed_origin.x) / cell_m)
			var iz := floori((wz - installed_origin.y) / cell_m)
			if ix >= 0 and iz >= 0 and ix < installed_side and iz < installed_side:
				var o := (iz * installed_side + ix) * 4
				if installed_dust[o + 1] >= 128:
					var target_sun := int(installed_dust[o + 2])
					var target_giant := int(installed_dust[o + 3])
					var group_id := int(installed_ramp[o])
					var prev_sun_b := int(installed_ramp[o + 1])
					var prev_giant_b := int(installed_ramp[o + 2])
					if group_id <= 0:
						return Vector2i(target_sun, target_giant)
					var progress := _progress_for_installed_group(group_id)
					var shown_sun := clampi(int(round(lerpf(float(prev_sun_b), float(target_sun), progress))), 0, 255)
					var shown_giant := clampi(int(round(lerpf(float(prev_giant_b), float(target_giant), progress))), 0, 255)
					return Vector2i(shown_sun, shown_giant)
		var key := _world_cell_key(wx, wz)
		return Vector2i(int(lock_sun.get(key, 0)), int(lock_giant.get(key, 0)))

	## Last installed ramp state for this world cell. Empty when the cell was not on that map.
	func _installed_ramp_at(wx: float, wz: float) -> Dictionary:
		if first_map or installed_side <= 1:
			return {}
		if installed_dust.size() < installed_side * installed_side * 4 or installed_ramp.size() < installed_side * installed_side * 4:
			return {}
		var ix := floori((wx - installed_origin.x) / cell_m)
		var iz := floori((wz - installed_origin.y) / cell_m)
		if ix < 0 or iz < 0 or ix >= installed_side or iz >= installed_side:
			return {}
		var o := (iz * installed_side + ix) * 4
		if installed_dust[o + 1] < 128:
			return {}
		return {
			"group": int(installed_ramp[o]),
			"prev_sun": int(installed_ramp[o + 1]),
			"prev_giant": int(installed_ramp[o + 2]),
			"target_sun": int(installed_dust[o + 2]),
			"target_giant": int(installed_dust[o + 3]),
		}

	func _sign_delta(now_b: int, then_b: int) -> int:
		if now_b > then_b:
			return 1
		if now_b < then_b:
			return -1
		return 0

	## A channel keeps its ramp when it is still moving the same way, or it has arrived.
	func _channel_continues(old_prev: int, old_target: int, shown: int, new_target: int) -> bool:
		var old_dir := _sign_delta(old_target, old_prev)
		if old_dir == 0:
			return new_target == shown
		var new_dir := _sign_delta(new_target, shown)
		if new_dir == 0:
			return true
		return new_dir == old_dir

	## 0 settled, 1 rise, 2 fall, 3 mixed rise and fall on the two lamps.
	func _ramp_kind(prev_sun_b: int, prev_giant_b: int, sun_b: int, giant_b: int) -> int:
		var sun_up := sun_b > prev_sun_b
		var sun_down := sun_b < prev_sun_b
		var giant_up := giant_b > prev_giant_b
		var giant_down := giant_b < prev_giant_b
		if not sun_up and not sun_down and not giant_up and not giant_down:
			return 0
		if (sun_up or giant_up) and not sun_down and not giant_down:
			return 1
		if (sun_down or giant_down) and not sun_up and not giant_up:
			return 2
		return 3

	func _bucket_dir(kind: int) -> int:
		if kind == 2:
			return 2
		if kind == 1 or kind == 3:
			return 1
		return 0

	func _clock_id(key: String) -> String:
		var clock_id := key
		while clock_id.begins_with("keep:"):
			clock_id = clock_id.substr(5)
		return clock_id

	func _keep_clock_key(key: String) -> String:
		var clock_id := _clock_id(key)
		if clock_id.is_empty():
			return ""
		return "keep:" + clock_id

	func _tile_key(wx: float, wz: float, direction: int, tile_m: float) -> String:
		var tile := maxf(tile_m, cell_m)
		var tx := floori(wx / tile)
		var tz := floori(wz / tile)
		return "new:%d:%d:%d:%d" % [tx, tz, direction, int(round(tile))]

	func _join_key_cells(buckets: Dictionary, keep: String, drop: String) -> void:
		if keep == drop or not buckets.has(drop):
			return
		var kept: PackedInt32Array = buckets.get(keep, PackedInt32Array())
		var dropped: PackedInt32Array = buckets[drop]
		for cell in dropped:
			kept.append(cell)
		buckets[keep] = kept
		buckets.erase(drop)

	## One rise group and one fall group per coarse world tile, then join tiles
	## until 16 groups remain. Linear in cell count times a few tile doublings.
	func _assign_ramp_groups(
		loaded: PackedByteArray,
		kind: PackedByteArray,
		group_ids: PackedByteArray,
		cell_keys: PackedStringArray
	) -> bool:
		grouping_overflow = false
		finished_group_count = 0
		finished_slot_keys = PackedStringArray()
		var buckets := {}
		for iz in side:
			for ix in side:
				var i := iz * side + ix
				group_ids[i] = 0
				if loaded[i] == 0 or kind[i] == 0:
					continue
				var key := cell_keys[i]
				if key.is_empty():
					var wx := origin.x + (float(ix) + 0.5) * cell_m
					var wz := origin.y + (float(iz) + 0.5) * cell_m
					key = _tile_key(wx, wz, _bucket_dir(kind[i]), RAMP_TILE_M)
					cell_keys[i] = key
				var cells: PackedInt32Array = buckets.get(key, PackedInt32Array())
				cells.append(i)
				buckets[key] = cells
		var tile_m := RAMP_TILE_M
		while buckets.size() > RAMP_GROUP_MAX and tile_m < maxf(extent, EDGE_M) * 2.0:
			tile_m *= 2.0
			var next_buckets := {}
			for key in buckets.keys():
				var key_text := str(key)
				var cells: PackedInt32Array = buckets[key]
				if cells.is_empty():
					continue
				if key_text.begins_with("keep:"):
					next_buckets[key_text] = cells
					continue
				var sample := int(cells[0])
				var ix := sample % side
				var iz := int(sample / side)
				var wx := origin.x + (float(ix) + 0.5) * cell_m
				var wz := origin.y + (float(iz) + 0.5) * cell_m
				var direction := _bucket_dir(kind[sample])
				var joined := _tile_key(wx, wz, direction, tile_m)
				var joined_cells: PackedInt32Array = next_buckets.get(joined, PackedInt32Array())
				for cell in cells:
					joined_cells.append(cell)
					cell_keys[cell] = joined
				next_buckets[joined] = joined_cells
			if next_buckets.size() == buckets.size():
				break
			buckets = next_buckets
		if buckets.size() > RAMP_GROUP_MAX:
			# Keep live keep: clocks. Join only the new rise and fall buckets.
			var rise_new := ""
			var fall_new := ""
			var new_keys: Array = buckets.keys()
			for key in new_keys:
				var key_text := str(key)
				if key_text.begins_with("keep:"):
					continue
				var cells: PackedInt32Array = buckets[key]
				if cells.is_empty():
					continue
				var direction := _bucket_dir(kind[int(cells[0])])
				if direction == 2:
					if fall_new.is_empty():
						fall_new = key_text
					elif key_text != fall_new:
						_join_key_cells(buckets, fall_new, key_text)
						for cell in buckets[fall_new]:
							cell_keys[cell] = fall_new
				else:
					if rise_new.is_empty():
						rise_new = key_text
					elif key_text != rise_new:
						_join_key_cells(buckets, rise_new, key_text)
						for cell in buckets[rise_new]:
							cell_keys[cell] = rise_new
		if buckets.size() > RAMP_GROUP_MAX:
			# Still over 16: join keep clocks of the same direction. A keep: key stays.
			var rise_keep := ""
			var fall_keep := ""
			var keep_keys: Array = buckets.keys()
			var joined_keep := false
			for key in keep_keys:
				var key_text := str(key)
				if not key_text.begins_with("keep:"):
					continue
				var cells: PackedInt32Array = buckets[key]
				if cells.is_empty():
					continue
				var direction := _bucket_dir(kind[int(cells[0])])
				if direction == 2:
					if fall_keep.is_empty():
						fall_keep = key_text
					elif key_text != fall_keep:
						_join_key_cells(buckets, fall_keep, key_text)
						for cell in buckets[fall_keep]:
							cell_keys[cell] = fall_keep
						joined_keep = true
				else:
					if rise_keep.is_empty():
						rise_keep = key_text
					elif key_text != rise_keep:
						_join_key_cells(buckets, rise_keep, key_text)
						for cell in buckets[rise_keep]:
							cell_keys[cell] = rise_keep
						joined_keep = true
			if joined_keep and not _ramp_keep_join_logged:
				_ramp_keep_join_logged = true
				var keep_message := "Dust fog surprise: ramp grouping joined live keep clocks of the same direction so 16 groups could hold."
				push_warning(keep_message)
				_GameLog.append_line(keep_message)
		if buckets.size() > RAMP_GROUP_MAX:
			grouping_overflow = true
			if not _ramp_overflow_logged:
				_ramp_overflow_logged = true
				var message := "Dust fog surprise: ramp grouping still overflowed 16 groups after the tile join, so the last good map stays."
				push_warning(message)
				_GameLog.append_line(message)
			return false
		var slot := 1
		var slot_keys := PackedStringArray()
		var ordered: Array = buckets.keys()
		ordered.sort()
		for key in ordered:
			var key_text := str(key)
			var cells: PackedInt32Array = buckets[key]
			for cell in cells:
				group_ids[cell] = slot
			slot_keys.append(key_text)
			slot += 1
		finished_group_count = slot_keys.size()
		finished_slot_keys = slot_keys
		return true

	func _rebuild_lock_from_installed() -> void:
		finished_lock_sun = lock_sun.duplicate()
		finished_lock_giant = lock_giant.duplicate()
		if first_map or installed_side <= 1:
			return
		if installed_dust.size() < installed_side * installed_side * 4:
			return
		for iz in installed_side:
			for ix in installed_side:
				var wx := installed_origin.x + (float(ix) + 0.5) * cell_m
				var wz := installed_origin.y + (float(iz) + 0.5) * cell_m
				var shown := _shown_gains_at(wx, wz)
				var key := _world_cell_key(wx, wz)
				finished_lock_sun[key] = shown.x
				finished_lock_giant[key] = shown.y

	## One horizon sweep per lamp, cheap lit pass, majority only on shadow edges,
	## then ramp groups. dust_map B/A are the top-face sun and giant gains.
	## dust_map: R height, G loaded, B target sun gain, A target giant gain.
	## ramp map in the old mote slot: R group id, G previous sun, B previous giant, A loaded.
	func _bake_exposure_maps(
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		baked_sun: Vector3,
		baked_giant: Vector3,
		bytes: PackedByteArray,
		mote_bytes: PackedByteArray
	) -> bool:
		var count := side * side
		var cheap_sun := PackedFloat32Array()
		var cheap_giant := PackedFloat32Array()
		var cheap_sun_lit := PackedByteArray()
		var cheap_giant_lit := PackedByteArray()
		var sun_gain := PackedByteArray()
		var giant_gain := PackedByteArray()
		var kind := PackedByteArray()
		var group_ids := PackedByteArray()
		var cell_keys := PackedStringArray()
		cheap_sun.resize(count)
		cheap_giant.resize(count)
		cheap_sun_lit.resize(count)
		cheap_giant_lit.resize(count)
		sun_gain.resize(count)
		giant_gain.resize(count)
		kind.resize(count)
		group_ids.resize(count)
		cell_keys.resize(count)
		_rebuild_lock_from_installed()
		var sun_horizon := _sweep_lamp_horizon(heights, loaded, baked_sun)
		var giant_horizon := _sweep_lamp_horizon(heights, loaded, baked_giant)
		if sun_horizon.size() != count or giant_horizon.size() != count:
			_note_exposure_bake("Dust fog failed: horizon sweep produced a short lamp map, so that map was not published.")
			return false
		for iz in side:
			if _Moon.shutting_down or stopping:
				return false
			for ix in side:
				var i := iz * side + ix
				if loaded[i] == 0:
					continue
				var wx := origin.x + (float(ix) + 0.5) * cell_m
				var wz := origin.y + (float(iz) + 0.5) * cell_m
				var xz := Vector2(wx, wz)
				var surface := heights[i]
				cheap_sun[i] = _cheap_cell_lamp_exposure(xz, surface, baked_sun, heights, loaded, sun_horizon)
				cheap_giant[i] = _cheap_cell_lamp_exposure(xz, surface, baked_giant, heights, loaded, giant_horizon)
				cheap_sun_lit[i] = 1 if cheap_sun[i] > 0.0 else 0
				cheap_giant_lit[i] = 1 if cheap_giant[i] > 0.0 else 0
		for iz in side:
			if _Moon.shutting_down or stopping:
				return false
			for ix in side:
				var i := iz * side + ix
				var o := i * 4
				if loaded[i] == 0:
					bytes[o] = 0
					bytes[o + 1] = 0
					bytes[o + 2] = 0
					bytes[o + 3] = 0
					mote_bytes[o] = 0
					mote_bytes[o + 1] = 0
					mote_bytes[o + 2] = 0
					mote_bytes[o + 3] = 0
					continue
				var surface := heights[i]
				var wx := origin.x + (float(ix) + 0.5) * cell_m
				var wz := origin.y + (float(iz) + 0.5) * cell_m
				var xz := Vector2(wx, wz)
				var sun_exp := 0.0
				var giant_exp := 0.0
				if _majority_known(cheap_sun_lit, loaded, ix, iz):
					sun_exp = cheap_sun[i] if cheap_sun_lit[i] != 0 else 0.0
				else:
					sun_exp = _majority_cell_lamp_exposure(xz, surface, baked_sun, heights, loaded, sun_horizon)
				if _majority_known(cheap_giant_lit, loaded, ix, iz):
					giant_exp = cheap_giant[i] if cheap_giant_lit[i] != 0 else 0.0
				else:
					giant_exp = _majority_cell_lamp_exposure(xz, surface, baked_giant, heights, loaded, giant_horizon)
				sun_gain[i] = clampi(int(round(sun_exp * 255.0)), 0, 255)
				giant_gain[i] = clampi(int(round(giant_exp * 255.0)), 0, 255)
				var shown := _shown_gains_at(wx, wz)
				var prev_s := shown.x
				var prev_g := shown.y
				var continue_key := ""
				var old := _installed_ramp_at(wx, wz)
				if not old.is_empty() and int(old["group"]) > 0:
					var old_group := int(old["group"])
					var old_prev_s := int(old["prev_sun"])
					var old_prev_g := int(old["prev_giant"])
					var old_tgt_s := int(old["target_sun"])
					var old_tgt_g := int(old["target_giant"])
					var sun_keeps := _channel_continues(old_prev_s, old_tgt_s, shown.x, sun_gain[i])
					var giant_keeps := _channel_continues(old_prev_g, old_tgt_g, shown.y, giant_gain[i])
					if sun_keeps and giant_keeps:
						# Keep the original previous so the live clock still matches the mix.
						# A channel that has arrived holds the gain now on screen.
						if _sign_delta(sun_gain[i], shown.x) == 0:
							prev_s = shown.x
						else:
							prev_s = old_prev_s
						if _sign_delta(giant_gain[i], shown.y) == 0:
							prev_g = shown.y
						else:
							prev_g = old_prev_g
						if old_group - 1 < installed_slot_keys.size():
							continue_key = _keep_clock_key(installed_slot_keys[old_group - 1])
				kind[i] = _ramp_kind(prev_s, prev_g, sun_gain[i], giant_gain[i])
				if kind[i] == 0:
					prev_s = sun_gain[i]
					prev_g = giant_gain[i]
					cell_keys[i] = ""
				elif not continue_key.is_empty():
					cell_keys[i] = continue_key
				else:
					cell_keys[i] = _tile_key(wx, wz, _bucket_dir(kind[i]), RAMP_TILE_M)
				bytes[o] = clampi(int(round(surface)), 0, 255)
				bytes[o + 1] = 255
				bytes[o + 2] = sun_gain[i]
				bytes[o + 3] = giant_gain[i]
				mote_bytes[o + 1] = prev_s
				mote_bytes[o + 2] = prev_g
				mote_bytes[o + 3] = 255
				var lock_key := _world_cell_key(wx, wz)
				finished_lock_sun[lock_key] = shown.x
				finished_lock_giant[lock_key] = shown.y
		if not _assign_ramp_groups(loaded, kind, group_ids, cell_keys):
			return false
		for i in count:
			mote_bytes[i * 4] = group_ids[i]
		return true

	func _land_y(x: int, z: int) -> int:
		if not generator.has_method(&"surface_height"):
			return 0
		return int(generator.call(&"surface_height", x, z))

	## Exposed top sky radiation hits. A sunlit land top stays at the column land
	## height. Only a cell whose center has no solid top at that land surface may
	## drop to an open-hole floor.
	func _exposed_height(x: int, z: int, land: int, cave_cache: Dictionary, scratch: Dictionary) -> int:
		var top_id := _stored_voxel(x, land - 1, z, scratch)
		if top_id != 0:
			return land
		var surface := land
		if generator.has_method(&"_lower_open_surface"):
			surface = int(generator.call(&"_lower_open_surface", x, z, surface, cave_cache))
		return _lower_stored_air(x, z, surface, scratch)

	func _lower_stored_air(x: int, z: int, surface: int, scratch: Dictionary) -> int:
		var y := surface - 1
		if y < 1:
			return surface
		if _stored_voxel(x, y, z, scratch) != 0:
			return surface
		var floor_y := y
		var guard := 160
		while y > 1 and guard > 0:
			guard -= 1
			var below := y - 1
			var id := _stored_voxel(x, below, z, scratch)
			if id != 0:
				break
			y = below
			floor_y = y
		return floor_y

	func _column_loaded(x: int, y: int, z: int, scratch: Dictionary) -> bool:
		return _stored_voxel(x, y, z, scratch) >= 0

	## True when a loaded run of one stored-block width sits beside an unloaded run
	## of that same width, and both runs lie inside the view circle.
	func _loaded_strip_beside_unloaded(loaded: PackedByteArray) -> bool:
		if store_block != STORE_EDGE_16 and store_block != STORE_EDGE_32:
			return false
		if cell_m <= 0.0 or side <= 1:
			return false
		var strip := int(round(float(store_block) / cell_m))
		if strip < 1 or strip * 2 > side:
			return false
		for iz in side:
			if _axis_has_strip_gap(loaded, iz, strip, true):
				return true
		for ix in side:
			if _axis_has_strip_gap(loaded, ix, strip, false):
				return true
		return false

	func _axis_has_strip_gap(loaded: PackedByteArray, fixed: int, strip: int, along_x: bool) -> bool:
		var last := side - strip * 2
		var start := 0
		while start <= last:
			if (
				_strip_inside_reach(start, fixed, strip, along_x)
				and _strip_inside_reach(start + strip, fixed, strip, along_x)
			):
				var first_loaded := _strip_all_loaded(loaded, start, fixed, strip, along_x, true)
				var first_unloaded := _strip_all_loaded(loaded, start, fixed, strip, along_x, false)
				var next_loaded := _strip_all_loaded(loaded, start + strip, fixed, strip, along_x, true)
				var next_unloaded := _strip_all_loaded(loaded, start + strip, fixed, strip, along_x, false)
				if (first_loaded and next_unloaded) or (first_unloaded and next_loaded):
					return true
			start += 1
		return false

	func _strip_inside_reach(start: int, fixed: int, strip: int, along_x: bool) -> bool:
		for step in strip:
			var ix := start + step if along_x else fixed
			var iz := fixed if along_x else start + step
			if ix < 0 or iz < 0 or ix >= side or iz >= side:
				return false
			var wx := origin.x + (float(ix) + 0.5) * cell_m
			var wz := origin.y + (float(iz) + 0.5) * cell_m
			var dx := wx - center.x
			var dz := wz - center.y
			if dx * dx + dz * dz > reach * reach:
				return false
		return true

	func _strip_all_loaded(
		loaded: PackedByteArray,
		start: int,
		fixed: int,
		strip: int,
		along_x: bool,
		want_loaded: bool
	) -> bool:
		for step in strip:
			var ix := start + step if along_x else fixed
			var iz := fixed if along_x else start + step
			var i := iz * side + ix
			var is_loaded := loaded[i] != 0
			if want_loaded and not is_loaded:
				return false
			if not want_loaded and is_loaded:
				return false
		return true

	func _stored_voxel(x: int, y: int, z: int, scratch: Dictionary) -> int:
		if cache == null or not is_instance_valid(cache):
			return -1
		# peek_type_bytes returns a snapshot. This caller may read it and must not write it.
		# The only write path stays store_type_bytes.
		if not cache.has_method(&"peek_type_bytes"):
			return -1
		if store_block != STORE_EDGE_16 and store_block != STORE_EDGE_32:
			_learn_store_block(x, y, z, scratch)
		if store_block != STORE_EDGE_16 and store_block != STORE_EDGE_32:
			return -1
		var origin_block := Vector3i(
			_floor_div(x, store_block) * store_block,
			_floor_div(y, store_block) * store_block,
			_floor_div(z, store_block) * store_block
		)
		var bytes := _peek_block_bytes(origin_block, scratch)
		if bytes.is_empty():
			return -1
		var edge := _store_edge_from_bytes(bytes)
		if edge != store_block:
			_note_store_size(origin_block, bytes.size(), store_block)
			return -1
		var lx := x - origin_block.x
		var ly := y - origin_block.y
		var lz := z - origin_block.z
		if lx < 0 or ly < 0 or lz < 0 or lx >= store_block or ly >= store_block or lz >= store_block:
			return -1
		var volume := store_block * store_block * store_block
		var bpp := 1 if bytes.size() == volume else 2
		if bytes.size() != volume and bytes.size() != volume * 2:
			return -1
		# Generator stores type bytes with Y fastest: y + sy * (x + sx * z).
		var index := ly + store_block * (lx + store_block * lz)
		var offset := index * bpp
		if offset < 0 or offset + bpp > bytes.size():
			return -1
		var id := int(bytes[offset])
		if bpp >= 2:
			id |= int(bytes[offset + 1]) << 8
		return id

	## Peek 32 m and 16 m candidate origins. Exact byte size names the stored edge.
	## peek_type_bytes returns a snapshot. This caller may read it and must not write it.
	## The only write path stays store_type_bytes.
	func _learn_store_block(x: int, y: int, z: int, scratch: Dictionary) -> void:
		var origin_32 := Vector3i(
			_floor_div(x, STORE_EDGE_32) * STORE_EDGE_32,
			_floor_div(y, STORE_EDGE_32) * STORE_EDGE_32,
			_floor_div(z, STORE_EDGE_32) * STORE_EDGE_32
		)
		var bytes_32 := _peek_block_bytes(origin_32, scratch)
		var edge_32 := _store_edge_from_bytes(bytes_32)
		if edge_32 == STORE_EDGE_16 or edge_32 == STORE_EDGE_32:
			store_block = edge_32
			return
		if not bytes_32.is_empty():
			_note_store_size(origin_32, bytes_32.size(), 0)
		var origin_16 := Vector3i(
			_floor_div(x, STORE_EDGE_16) * STORE_EDGE_16,
			_floor_div(y, STORE_EDGE_16) * STORE_EDGE_16,
			_floor_div(z, STORE_EDGE_16) * STORE_EDGE_16
		)
		if origin_16 == origin_32:
			return
		var bytes_16 := _peek_block_bytes(origin_16, scratch)
		var edge_16 := _store_edge_from_bytes(bytes_16)
		if edge_16 == STORE_EDGE_16:
			store_block = STORE_EDGE_16
			return
		if edge_16 == STORE_EDGE_32:
			_note_store_size(origin_16, bytes_16.size(), STORE_EDGE_16)
			return
		if not bytes_16.is_empty():
			_note_store_size(origin_16, bytes_16.size(), 0)

	## peek_type_bytes returns a snapshot. Callers may read those bytes. They must not write them.
	## The only write path stays store_type_bytes. Scratch keeps the same snapshot for later reads.
	func _peek_block_bytes(origin_block: Vector3i, scratch: Dictionary) -> PackedByteArray:
		var key := "%d,%d,%d" % [origin_block.x, origin_block.y, origin_block.z]
		if scratch.has(key) and scratch[key] is bool:
			return PackedByteArray()
		if scratch.has(key) and scratch[key] is PackedByteArray:
			return scratch[key]
		# Snapshot of stored type bytes. Read only. Do not write this array.
		var bytes: PackedByteArray = cache.call(&"peek_type_bytes", origin_block, 0)
		if bytes.is_empty():
			scratch[key] = false
			return PackedByteArray()
		scratch[key] = bytes
		return bytes

	## 16^3 * bpp or 32^3 * bpp, bpp 1 or 2. Other lengths are not a stored block.
	static func _store_edge_from_bytes(bytes: PackedByteArray) -> int:
		var n := bytes.size()
		var vol16 := STORE_EDGE_16 * STORE_EDGE_16 * STORE_EDGE_16
		var vol32 := STORE_EDGE_32 * STORE_EDGE_32 * STORE_EDGE_32
		if n == vol16 or n == vol16 * 2:
			return STORE_EDGE_16
		if n == vol32 or n == vol32 * 2:
			return STORE_EDGE_32
		return 0

	func _note_store_size(origin_block: Vector3i, length: int, expected_edge: int) -> void:
		if _store_size_logged:
			return
		_store_size_logged = true
		if expected_edge > 0:
			push_warning(
				"Dust fog surprise: cache bytes at (%d, %d, %d) are %d long, which is not an exact %d m type block."
				% [origin_block.x, origin_block.y, origin_block.z, length, expected_edge]
			)
		else:
			push_warning(
				"Dust fog surprise: cache bytes at (%d, %d, %d) are %d long, which is not a 16 m or 32 m type block."
				% [origin_block.x, origin_block.y, origin_block.z, length]
			)

	static func _floor_div(value: int, size: int) -> int:
		if size == 0:
			return 0
		if value >= 0:
			return int(value / size)
		return int((value - size + 1) / size)

	static func _on_main_thread() -> bool:
		return _Moon._runs_on_main_thread()


func build(world_env: WorldEnvironment) -> void:
	_world_env = world_env
	if _world_env == null or _world_env.environment == null:
		_log_once_build("Dust fog build failed: Stars WorldEnvironment or its Environment is missing.")
		return
	_dust_color = _average_regolith_color()
	_keep_environment_fog_off(_world_env.environment)
	# Headless dummy renderer can fault on GPUParticles3D and on depth overlays.
	if _can_sample_scene_depth():
		_build_particles()
		_build_overlay()
	_MapTask.stopping = false
	_MapTask._shadow_slow_logged = false
	_ramp_progress.resize(RAMP_GROUP_MAX)
	_ramp_start.resize(RAMP_GROUP_MAX)
	_ramp_slot_keys.resize(RAMP_GROUP_MAX)
	for i in _ramp_progress.size():
		_ramp_progress[i] = 1.0
		_ramp_start[i] = 0.0
		_ramp_slot_keys[i] = ""
	_ramp_duration = _ramp_live_seconds()
	_built = true
	_write_look()


func _exit_tree() -> void:
	_MapTask.stopping = true


## Sky update. Frame work stays the paste, live uniforms, and clock advance.
## Bake and grouping stay on the worker. A late ramp catches up and does not
## restart. No voxel sample, no world walk, no wait on the worker. Scripts stay
## off the frame unless the frame itself must update them.
func update_fog(
	sun_frac: float,
	giant_frac: float,
	sun_dir: Vector3,
	giant_dir: Vector3,
	clock_delta: float,
	camera: Camera3D
) -> void:
	if not _built:
		return
	if _world_env == null or _world_env.environment == null:
		_log_once_build("Dust fog update failed: Stars WorldEnvironment or its Environment went missing.")
		return
	_live_sun_frac = clampf(sun_frac, 0.0, 1.0)
	_live_giant_frac = clampf(giant_frac, 0.0, 1.0)
	_live_sun_dir = sun_dir
	_live_giant_dir = giant_dir
	var target := _sky_target(sun_frac, giant_frac)
	_ease_amount(target, maxf(clock_delta, 0.0))
	_advance_ramps(maxf(clock_delta, 0.0))
	_install_finished_map()
	_maybe_start_map(camera)
	_write_look()
	_follow_motes(camera)


func dust_color() -> Color:
	return _dust_color


func dust_strength() -> float:
	return _strength


## True after a finished map with at least one loaded cell is installed.
func has_height_map() -> bool:
	return _have_map


## Headless dummy renderer skips the overlay and motes. The height map still installs.
func overlay_can_draw() -> bool:
	return _can_sample_scene_depth()


func _sky_target(sun_frac: float, giant_frac: float) -> float:
	var sun := maxf(Balance.sun_rads, 0.0) * clampf(sun_frac, 0.0, 1.0)
	var giant := maxf(Balance.giant_rads, 0.0) * clampf(giant_frac, 0.0, 1.0)
	return maxf(sun + giant, 0.0)


func _ease_amount(target: float, step: float) -> void:
	if not _seeded:
		_strength = 0.0
		_seeded = true
	# Clock delta 0 does not advance the ease. The load gate keeps the clock at 0
	# until the height map is ready.
	if step <= 0.0:
		return
	target = maxf(target, 0.0)
	# Any target change, including a tiny one, starts a new pull from the current
	# amount. A held target keeps the rate from that reset until _strength arrives.
	if not _ease_has_target or target != _ease_target:
		_ease_target = target
		_ease_has_target = true
		var full_time := maxf(Balance.dust_adjust_seconds * Balance.day_length_minutes / 60.0, 0.001)
		_ease_rate = absf(_ease_target - _strength) / full_time
	_strength = move_toward(_strength, _ease_target, _ease_rate * step)
	_strength = maxf(_strength, 0.0)


## Frame paste uploads the finished discrete maps, the air map, and the
## ramp-air map together and binds the published group clocks. Bake, blur,
## and grouping stay on the worker. This paste does not flood-fill, compact,
## merge, sample voxels, or scan the map.
func _install_finished_map() -> void:
	var job := _MapTask.take_job()
	if job.is_empty() and _map_task != null and not _MapTask.worker_busy():
		job = _MapTask.take_job()
	if job.is_empty():
		_note_worker_without_map()
		return
	_map_task = null
	if bool(job.get("overflow", false)):
		if not _ramp_overflow_logged:
			_ramp_overflow_logged = true
			_append_game_log("Dust fog surprise: ramp grouping overflowed on the worker, so the last good map stays.")
		return
	var bytes: PackedByteArray = job["bytes"]
	var mote_bytes: PackedByteArray = job.get("mote_bytes", PackedByteArray())
	var air_bytes: PackedByteArray = job.get("air_bytes", PackedByteArray())
	var ramp_air_bytes: PackedByteArray = job.get("ramp_air_bytes", PackedByteArray())
	var side := int(job["side"])
	if side <= 1 or bytes.size() < side * side * 4:
		_append_game_log("Dust fog surprise: finished world map was empty, so the previous map stays.")
		return
	if mote_bytes.size() < side * side * 4:
		_append_game_log("Dust fog surprise: finished ramp map was empty, so the previous map stays.")
		return
	if air_bytes.size() < side * side * 16:
		_append_game_log("Dust fog failed: finished air map was empty, so the last good maps stay.")
		return
	if ramp_air_bytes.size() < side * side * 16:
		_append_game_log("Dust fog failed: finished ramp-air map was empty, so the last good maps stay.")
		return
	# Cache bytes were not readable yet. Keep any previous map and retry.
	if not bool(job.get("loaded", false)):
		if not _have_map and not _first_map_unloaded_logged:
			_first_map_unloaded_logged = true
			_append_game_log(
				"Dust fog surprise: first world map finished with no loaded cells, so it was not installed. Cache peek missed the spawn columns, or the nearby pass ran before those blocks were stored."
			)
		return
	var group_count := int(job.get("group_count", 0))
	if group_count < 0 or group_count > RAMP_GROUP_MAX:
		if not _ramp_frame_regroup_logged:
			_ramp_frame_regroup_logged = true
			_append_game_log("Dust fog surprise: a paste would have regrouped ramp groups on the frame, so the last good map stays.")
		return
	var image := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, bytes)
	if image == null:
		_append_game_log("Dust fog failed: could not build the world dust map image.")
		return
	var mote_image := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, mote_bytes)
	if mote_image == null:
		_append_game_log("Dust fog failed: could not build the ramp map image.")
		return
	var air_image := Image.create_from_data(side, side, false, Image.FORMAT_RGBAF, air_bytes)
	if air_image == null:
		_append_game_log("Dust fog failed: could not build the air map image, so the last good maps stay.")
		return
	var ramp_air_image := Image.create_from_data(side, side, false, Image.FORMAT_RGBAF, ramp_air_bytes)
	if ramp_air_image == null:
		_append_game_log("Dust fog failed: could not build the ramp-air map image, so the last good maps stay.")
		return
	_map_image = image
	_mote_image = mote_image
	_air_image = air_image
	_ramp_air_image = ramp_air_image
	_installed_dust = bytes
	_installed_ramp = mote_bytes
	_installed_side = side
	if _map_texture == null:
		_map_texture = ImageTexture.create_from_image(image)
	else:
		_map_texture.set_image(image)
	if _mote_texture == null:
		_mote_texture = ImageTexture.create_from_image(mote_image)
	else:
		_mote_texture.set_image(mote_image)
	if _air_texture == null:
		_air_texture = ImageTexture.create_from_image(air_image)
	else:
		_air_texture.set_image(air_image)
	if _ramp_air_texture == null:
		_ramp_air_texture = ImageTexture.create_from_image(ramp_air_image)
	else:
		_ramp_air_texture.set_image(ramp_air_image)
	_map_origin = job["origin"]
	_map_extent = float(job["extent"])
	_map_anchor = job["anchor"]
	_map_view_distance = float(job["view_distance"])
	_map_sun_dir = job.get("sun_dir", _live_sun_dir)
	_map_giant_dir = job.get("giant_dir", _live_giant_dir)
	var next_lock_sun: Variant = job.get("lock_sun", {})
	var next_lock_giant: Variant = job.get("lock_giant", {})
	if next_lock_sun is Dictionary:
		_lock_sun = next_lock_sun
	if next_lock_giant is Dictionary:
		_lock_giant = next_lock_giant
	var first_map := not _have_map
	_have_map = true
	_bind_ramps_from_job(job)
	# Keep the eased _strength. A late map appears at the amount already eased.
	if first_map and _strength > FIRST_MAP_LATE_AMOUNT and not _first_map_late_logged:
		_first_map_late_logged = true
		_append_game_log(
			"Dust fog surprise: first height map installed while eased dust amount was already %.3f, well above 0."
			% _strength
		)
	if bool(job.get("strip_gap", false)) and not _strip_gap_logged:
		_strip_gap_logged = true
		var store_m := int(job.get("store_block", 0))
		_append_game_log(
			"Dust fog surprise: finished world map still has a loaded strip beside an unloaded strip of %d m stored-block width."
			% store_m
		)


func _world_cell_key(wx: float, wz: float) -> Vector2i:
	return Vector2i(floori(wx / MAP_CELL_M), floori(wz / MAP_CELL_M))


func _ramp_live_seconds() -> float:
	return maxf(Balance.dust_adjust_seconds * Balance.day_length_minutes / 60.0, 0.001)


func _clock_id(key: String) -> String:
	var clock_id := key
	while clock_id.begins_with("keep:"):
		clock_id = clock_id.substr(5)
	return clock_id


func _progress_for_group(group_id: int) -> float:
	if group_id <= 0:
		return 1.0
	var slot := group_id - 1
	if slot >= _ramp_progress.size():
		return 1.0
	return clampf(_ramp_progress[slot], 0.0, 1.0)


## Bind published group keys to live clocks. A face already ramping the same
## way keeps its start time. Only a new key starts from the current world time.
func _bind_ramps_from_job(job: Dictionary) -> void:
	_ramp_duration = _ramp_live_seconds()
	_ramp_progress.resize(RAMP_GROUP_MAX)
	_ramp_start.resize(RAMP_GROUP_MAX)
	_ramp_slot_keys.resize(RAMP_GROUP_MAX)
	var old_start := {}
	for i in _ramp_slot_keys.size():
		var old_key := str(_ramp_slot_keys[i])
		if old_key.is_empty():
			continue
		old_start[_clock_id(old_key)] = _ramp_start[i] if i < _ramp_start.size() else _dust_world_time
	var keys: PackedStringArray = job.get("slot_keys", PackedStringArray())
	var group_count := clampi(int(job.get("group_count", 0)), 0, RAMP_GROUP_MAX)
	_ramp_group_count = group_count
	var kept_live := false
	var would_reset := false
	for i in RAMP_GROUP_MAX:
		_ramp_slot_keys[i] = ""
		_ramp_start[i] = _dust_world_time
		_ramp_progress[i] = 1.0
	for i in group_count:
		var key := ""
		if i < keys.size():
			key = str(keys[i])
		_ramp_slot_keys[i] = key
		if not key.is_empty() and old_start.has(_clock_id(key)):
			_ramp_start[i] = float(old_start[_clock_id(key)])
			var kept_progress := clampf((_dust_world_time - _ramp_start[i]) / maxf(_ramp_duration, 0.001), 0.0, 1.0)
			_ramp_progress[i] = kept_progress
			if kept_progress < 1.0:
				kept_live = true
				would_reset = true
		else:
			_ramp_start[i] = _dust_world_time
			_ramp_progress[i] = 0.0
	_ramps_running = false
	for i in group_count:
		if _ramp_progress[i] < 1.0:
			_ramps_running = true
			break
	_ramp_progress_gen += 1
	if would_reset and kept_live and not _ramp_keep_clock_logged:
		_ramp_keep_clock_logged = true
		_append_game_log("Dust fog surprise: lamp rebuild kept a live ramp clock instead of resetting it to 0.")


## Advance ramp progress from world time. A late ramp catches up and does not
## restart. Frame work stays the few live group clocks. Bake and grouping stay
## on the worker. Scripts stay off the frame unless the frame itself must update them.
func _advance_ramps(step: float) -> void:
	# Clock delta 0 does not advance a face ramp. The load gate keeps the clock
	# at 0 until the height map is ready.
	if step <= 0.0:
		return
	_dust_world_time += step
	if not _ramps_running:
		_ramp_lag_logged = false
		return
	if step >= RAMP_LAG_LOG_S and not _ramp_lag_logged:
		_ramp_lag_logged = true
		_append_game_log("Dust fog surprise: a time step caught a ramp up after a lag of %.3f s, so the ramp kept its clock." % step)
	elif step < RAMP_LAG_LOG_S:
		_ramp_lag_logged = false
	var changed := false
	var any_live := false
	for group_id in range(1, _ramp_group_count + 1):
		var slot := group_id - 1
		if slot >= _ramp_progress.size() or slot >= _ramp_start.size():
			break
		var progress := clampf((_dust_world_time - _ramp_start[slot]) / maxf(_ramp_duration, 0.001), 0.0, 1.0)
		if _ramp_progress[slot] != progress:
			_ramp_progress[slot] = progress
			changed = true
		if progress < 1.0:
			any_live = true
	if changed:
		_ramp_progress_gen += 1
	_ramps_running = any_live


## Hand the worker the last pasted map, live clocks, and lock dicts. No map walk.
func _bind_worker_snapshot(task: _MapTask) -> void:
	if task == null:
		return
	task.installed_dust = _installed_dust
	task.installed_ramp = _installed_ramp
	task.installed_origin = _map_origin
	task.installed_side = _installed_side
	task.installed_progress = _ramp_progress.duplicate()
	task.installed_group_count = _ramp_group_count
	task.installed_slot_keys = _ramp_slot_keys.duplicate()
	task.lock_sun = _lock_sun
	task.lock_giant = _lock_giant
	task.dust_world_time = _dust_world_time
	task.ramp_duration = _ramp_duration
	task.first_map = not _have_map


func _maybe_start_map(camera: Camera3D) -> void:
	if _MoonGenerator.shutting_down or _MapTask.stopping:
		return
	if WorkerThreadPool.get_caller_task_id() != -1:
		return
	if not _MoonGenerator._runs_on_main_thread():
		return
	var generator := _moon_generator()
	if generator == null:
		return
	if camera == null:
		if not _have_map and not _first_map_camera_logged:
			_first_map_camera_logged = true
			_append_game_log("Dust fog surprise: no Camera3D during load, so the first height map cannot start.")
		return
	_first_map_camera_logged = false
	var anchor := _anchor_xz(camera)
	var view_distance := _viewer_view_distance(camera)
	if not _map_needs_rebuild(anchor, view_distance):
		return
	var cache: Variant = generator.get(&"_cache")
	var cache_obj := cache as Object
	if cache_obj == null or not is_instance_valid(cache_obj):
		if not _cache_miss_logged:
			_cache_miss_logged = true
			_append_game_log("Dust fog surprise: session cache is missing, so the world map cannot read loaded columns.")
		return
	# First map starts as soon as the cache can be read. Lamp fractions are not a start gate.
	# peek_type_bytes returns a snapshot. The map worker may read those bytes and must not write them.
	# The only write path stays store_type_bytes.
	if not cache_obj.has_method(&"peek_type_bytes"):
		if not _cache_unread_logged:
			_cache_unread_logged = true
			_append_game_log("Dust fog surprise: session cache cannot be read, so the world map cannot start.")
		return
	if not _MapTask.try_begin():
		return
	var task := _MapTask.new()
	task.generator = generator
	task.cache = cache_obj
	task.center = anchor
	task.cell_m = MAP_CELL_M
	# First map covers the loaded nearby view. A full 256 m pass is what made
	# the first install arrive after the world clock had already eased.
	var reach := _map_reach_m(view_distance)
	task.reach = reach
	task.extent = reach * 2.0
	task.side = int(round(task.extent / MAP_CELL_M))
	var snap := MAP_CELL_M
	task.origin = Vector2(
		floor((anchor.x - reach) / snap) * snap,
		floor((anchor.y - reach) / snap) * snap
	)
	task.view_distance = view_distance
	task.sun_dir = _live_sun_dir
	task.giant_dir = _live_giant_dir
	task.first_map = not _have_map
	_bind_worker_snapshot(task)
	_map_task = task
	var task_id := WorkerThreadPool.add_task(Callable(task, &"run"), false, "Dust world map")
	if task_id == -1:
		_map_task = null
		_MapTask.release_worker()
		_append_game_log("Dust fog failed: WorkerThreadPool rejected the dust world map task.")


func _note_worker_without_map() -> void:
	if _map_task == null:
		return
	if _MapTask.worker_busy():
		return
	if _MoonGenerator.shutting_down or _MapTask.stopping:
		_map_task = null
		return
	if not _map_miss_logged:
		_map_miss_logged = true
		_append_game_log("Dust fog surprise: the world-map worker returned without a map.")
	_map_task = null


func _map_reach_m(view_distance: float) -> float:
	if view_distance > 0.0:
		return clampf(view_distance, NEAR_MAP_M, EDGE_M)
	if not _have_map:
		return NEAR_MAP_M
	return EDGE_M


func _map_needs_rebuild(anchor: Vector2, view_distance: float) -> bool:
	if not _have_map:
		return true
	if anchor.distance_to(_map_anchor) >= MAP_REBUILD_M:
		return true
	if view_distance >= _map_view_distance + MAP_REBUILD_M:
		return true
	if _lamp_moved_enough(_map_sun_dir, _live_sun_dir):
		return true
	if _lamp_moved_enough(_map_giant_dir, _live_giant_dir):
		return true
	return false


## Basin-scale far end. A max basin is 226 m rim to rim.
func _lamp_shadow_far_m() -> float:
	return LAMP_SHADOW_FAR_M


## One meter of shadow shift at that basin-scale far end.
func _lamp_rebuild_dot() -> float:
	var far_m := maxf(_lamp_shadow_far_m(), MAP_CELL_M)
	return cos(atan(LAMP_SHADOW_SHIFT_M / far_m))


func _lamp_moved_enough(baked: Vector3, live: Vector3) -> bool:
	if baked.length_squared() < 0.000001 or live.length_squared() < 0.000001:
		return baked.length_squared() >= 0.000001 or live.length_squared() >= 0.000001
	return baked.normalized().dot(live.normalized()) < _lamp_rebuild_dot()


func _anchor_xz(camera: Camera3D) -> Vector2:
	if camera != null:
		return Vector2(camera.global_position.x, camera.global_position.z)
	return Vector2.ZERO


## Pass camera XZ to the air shader. Write it when it changed.
func _write_camera_xz(camera: Camera3D) -> void:
	if _overlay_material == null or camera == null:
		return
	var camera_xz := Vector2(camera.global_position.x, camera.global_position.z)
	if camera_xz == _last_camera_xz:
		return
	_overlay_material.set_shader_parameter(&"camera_xz", camera_xz)
	_air_look[&"camera_xz"] = camera_xz
	_last_camera_xz = camera_xz


## Local surface for the nearby mote box. One pasted-map texel at camera XZ.
## The frame does not walk the dust map or sample voxels.
func _local_surface_y(camera: Camera3D) -> float:
	if camera == null:
		return 0.0
	if _have_map and _map_image != null and MAP_CELL_M > 0.0:
		var ix := floori((camera.global_position.x - _map_origin.x) / MAP_CELL_M)
		var iz := floori((camera.global_position.z - _map_origin.y) / MAP_CELL_M)
		if ix >= 0 and iz >= 0 and ix < _map_image.get_width() and iz < _map_image.get_height():
			var height := _map_image.get_pixel(ix, iz).r * 255.0
			if height >= 1.0:
				return height
	if _mote_box_written and _mote_box_y < INF:
		return _mote_box_y
	return camera.global_position.y


func _viewer_view_distance(camera: Camera3D) -> float:
	if is_instance_valid(_viewer) and _viewer.view_distance > 0:
		return float(_viewer.view_distance)
	_viewer = null
	if camera == null:
		return 0.0
	_viewer = _viewer_from_camera(camera)
	if _viewer == null:
		return 0.0
	return float(_viewer.view_distance)


func _viewer_from_camera(camera: Camera3D) -> VoxelViewer:
	if camera == null:
		return null
	var host := camera.get_parent()
	if host != null:
		var on_head := host.get_node_or_null(^"VoxelViewer") as VoxelViewer
		if on_head != null:
			return on_head
	return camera.get_node_or_null(^"VoxelViewer") as VoxelViewer


func _keep_environment_fog_off(environment: Environment) -> void:
	if environment.fog_enabled:
		environment.fog_enabled = false
	if environment.fog_density != 0.0:
		environment.fog_density = 0.0
	if environment.fog_height_density != 0.0:
		environment.fog_height_density = 0.0
	if environment.fog_sky_affect != 0.0:
		environment.fog_sky_affect = 0.0
	if environment.fog_aerial_perspective != 0.0:
		environment.fog_aerial_perspective = 0.0
	if environment.fog_sun_scatter != 0.0:
		environment.fog_sun_scatter = 0.0


func _write_param_if_changed(material: ShaderMaterial, cache: Dictionary, param: StringName, value: Variant) -> void:
	if cache.has(param) and cache[param] == value:
		return
	material.set_shader_parameter(param, value)
	cache[param] = value


func _write_shared_uniforms(material: ShaderMaterial, cache: Dictionary) -> void:
	if material == null:
		return
	_write_param_if_changed(material, cache, &"dust_color", Vector3(_dust_color.r, _dust_color.g, _dust_color.b))
	_write_param_if_changed(material, cache, &"dust_amount", _strength)
	_write_param_if_changed(material, cache, &"map_origin", _map_origin)
	_write_param_if_changed(material, cache, &"map_extent", _map_extent)
	_write_param_if_changed(material, cache, &"height_fade_m", HEIGHT_FADE_M)
	_write_param_if_changed(material, cache, &"sun_dir", _live_sun_dir)
	_write_param_if_changed(material, cache, &"giant_dir", _live_giant_dir)
	# Live lamp fraction stays on the shaders. Write it when the fraction changed.
	_write_param_if_changed(material, cache, &"sun_frac", _live_sun_frac)
	_write_param_if_changed(material, cache, &"giant_frac", _live_giant_frac)
	if _map_texture != null:
		_write_param_if_changed(material, cache, &"dust_map", _map_texture)
	if _mote_texture != null:
		_write_param_if_changed(material, cache, &"mote_map", _mote_texture)
	_write_ramp_uniforms(material, cache)


func _write_ramp_uniforms(material: ShaderMaterial, cache: Dictionary) -> void:
	if material == null:
		return
	_write_param_if_changed(material, cache, &"ramp_group_count", _ramp_group_count)
	if cache.get(&"ramp_progress_gen", -1) == _ramp_progress_gen:
		return
	material.set_shader_parameter(&"ramp_progress", _ramp_progress)
	cache[&"ramp_progress_gen"] = _ramp_progress_gen


func _write_look() -> void:
	if _world_env != null and _world_env.environment != null:
		_keep_environment_fog_off(_world_env.environment)
	if _overlay_material != null:
		_write_shared_uniforms(_overlay_material, _air_look)
		_write_param_if_changed(_overlay_material, _air_look, &"view_edge_m", EDGE_M)
		_write_param_if_changed(_overlay_material, _air_look, &"view_from_m", VIEW_FROM_M)
		_write_param_if_changed(_overlay_material, _air_look, &"have_map", 1.0 if _have_map else 0.0)
		if _air_texture != null:
			_write_param_if_changed(_overlay_material, _air_look, &"air_map", _air_texture)
		if _ramp_air_texture != null:
			_write_param_if_changed(_overlay_material, _air_look, &"ramp_air_map", _ramp_air_texture)
	if _mote_material != null:
		_write_shared_uniforms(_mote_material, _mote_look)
	_set_particles(_strength)


func _build_overlay() -> void:
	if _overlay != null:
		return
	if _AIR_SHADER == null:
		_append_game_log("Dust fog failed: dust_air.gdshader is missing, so airborne dust cannot draw.")
		return
	_overlay_material = ShaderMaterial.new()
	if _overlay_material == null:
		_append_game_log("Dust fog failed: air overlay material could not be built, so airborne dust cannot draw.")
		return
	_overlay_material.shader = _AIR_SHADER
	# VisorGlass, crack panes, and VisorShade stay at VISOR_PANE_RENDER_PRIORITY
	# and write depth during the transparent pass. Draw this overlay after those
	# panes so visor pixels that already wrote nearer depth reject the haze.
	# Depth test stays on in the air shader so opaque HelmetRing and HelmetFloor
	# still occlude dust. Overlay placement sits past the helmet and visor.
	_overlay_material.render_priority = OVERLAY_RENDER_PRIORITY
	if _overlay_material.render_priority <= VISOR_PANE_RENDER_PRIORITY:
		_append_game_log(
			"Dust fog failed: air overlay render_priority %d is not above visor pane priority %d, so haze can still paint the glass."
			% [_overlay_material.render_priority, VISOR_PANE_RENDER_PRIORITY]
		)
	_overlay_material.set_shader_parameter(&"dust_amount", 0.0)
	_overlay_material.set_shader_parameter(&"have_map", 0.0)
	_overlay_quad = QuadMesh.new()
	if _overlay_quad == null:
		_append_game_log("Dust fog failed: air overlay quad could not be built, so airborne dust cannot draw.")
		_overlay_material = null
		return
	_overlay_quad.size = Vector2(1.0, 1.0)
	_overlay = MeshInstance3D.new()
	if _overlay == null:
		_append_game_log("Dust fog failed: air overlay mesh could not be built, so airborne dust cannot draw.")
		_overlay_material = null
		_overlay_quad = null
		return
	_overlay.name = "DustAirQuad"
	_overlay.mesh = _overlay_quad
	_overlay.material_override = _overlay_material
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_overlay.extra_cull_margin = 16.0
	_overlay.visible = false
	var host := get_parent()
	if host == null:
		_append_game_log("Dust fog failed: sky rig parent is missing, so the air dust overlay was not built.")
		_overlay = null
		_overlay_material = null
		return
	host.add_child(_overlay)


func _place_overlay(camera: Camera3D) -> void:
	if _overlay == null or _overlay_quad == null or camera == null:
		return
	var viewport := get_viewport()
	var aspect := 1.777
	if viewport != null:
		var view_size := viewport.get_visible_rect().size
		if view_size.y >= 1.0:
			aspect = view_size.x / view_size.y
	if (
		_placed_camera != camera
		or _overlay.get_parent() != camera
		or not is_equal_approx(_placed_fov, camera.fov)
		or not is_equal_approx(_placed_near, camera.near)
		or not is_equal_approx(_placed_aspect, aspect)
	):
		if _overlay.get_parent() != camera:
			var old_parent := _overlay.get_parent()
			if old_parent != null:
				old_parent.remove_child(_overlay)
			camera.add_child(_overlay)
		# Past the helmet and visor. The old 0.2 m seat sat on the visor plane.
		var dist := maxf(camera.near * 4.0, OVERLAY_PAST_VISOR_M)
		if dist <= VISOR_FAR_M and not _overlay_visor_logged:
			_overlay_visor_logged = true
			_append_game_log(
				"Dust fog surprise: air overlay sat at %.3f m, not past VisorGlass at about 0.25 m, so dust can meet the face shield."
				% dist
			)
		var half_h := tan(deg_to_rad(camera.fov) * 0.5) * dist
		var half_w := half_h * maxf(aspect, 0.01)
		_overlay_quad.size = Vector2(half_w * 2.0 * OVERLAY_COVER, half_h * 2.0 * OVERLAY_COVER)
		_overlay.position = Vector3(0.0, 0.0, -dist)
		_overlay.rotation = Vector3.ZERO
		_placed_camera = camera
		_placed_fov = camera.fov
		_placed_near = camera.near
		_placed_aspect = aspect
	if _overlay_material != null:
		if not is_equal_approx(_last_overlay_near, camera.near):
			_overlay_material.set_shader_parameter(&"camera_near", camera.near)
			_last_overlay_near = camera.near
		if not is_equal_approx(_last_overlay_far, camera.far):
			_overlay_material.set_shader_parameter(&"camera_far", camera.far)
			_last_overlay_far = camera.far


func _follow_motes(camera: Camera3D) -> void:
	if camera == null:
		if _strength > 0.0 and not _camera_miss_logged:
			_camera_miss_logged = true
			_append_game_log("Dust fog surprise: no Camera3D, so airborne dust and motes stayed unplaced.")
		if _overlay != null:
			_overlay.visible = false
		return
	_camera_miss_logged = false
	if _overlay != null and _overlay_material != null:
		_place_overlay(camera)
		_overlay.visible = _strength > 0.0 and _have_map
		_write_camera_xz(camera)
	var chunk := Vector2(
		floor(camera.global_position.x / MOTE_CHUNK_M) * MOTE_CHUNK_M,
		floor(camera.global_position.z / MOTE_CHUNK_M) * MOTE_CHUNK_M
	)
	var surface_y := _local_surface_y(camera)
	var mote_box_changed := (
		not _mote_box_written
		or chunk != _mote_box_chunk
		or surface_y != _mote_box_y
		or _map_origin != _mote_box_map_origin
		or _map_extent != _mote_box_map_extent
		or _have_map != _mote_box_have_map
	)
	if mote_box_changed:
		var mote_min := Vector3(chunk.x - MOTE_CHUNK_M, surface_y - MOTE_BAND_DOWN_M, chunk.y - MOTE_CHUNK_M)
		var mote_size := Vector3(MOTE_CHUNK_M * 3.0, MOTE_BAND_DOWN_M + MOTE_BAND_UP_M, MOTE_CHUNK_M * 3.0)
		if _particles != null:
			_particles.global_position = Vector3(chunk.x + MOTE_CHUNK_M * 0.5, surface_y, chunk.y + MOTE_CHUNK_M * 0.5)
			_particles.visibility_aabb = AABB(
				Vector3(-32.0, -MOTE_BAND_DOWN_M, -32.0),
				Vector3(64.0, MOTE_BAND_DOWN_M + MOTE_BAND_UP_M, 64.0)
			)
		if _mote_material != null:
			_mote_material.set_shader_parameter(&"mote_min", mote_min)
			_mote_material.set_shader_parameter(&"mote_size", mote_size)
		_mote_box_chunk = chunk
		_mote_box_y = surface_y
		_mote_box_map_origin = _map_origin
		_mote_box_map_extent = _map_extent
		_mote_box_have_map = _have_map
		_mote_box_written = true
	if _mote_material != null:
		var opacity := _mote_opacity(_strength)
		if opacity != _last_mote_opacity:
			_mote_material.set_shader_parameter(&"mote_opacity", opacity)
			_last_mote_opacity = opacity
	if _mote_process != null and not _emission_box_written:
		_mote_process.emission_box_extents = Vector3(MOTE_CHUNK_M * 1.5, 10.0, MOTE_CHUNK_M * 1.5)
		_emission_box_written = true
	if _mote_draw != null:
		_mote_draw.albedo_color = Color(_dust_color.r, _dust_color.g, _dust_color.b, 0.88)


func _set_particles(strength: float) -> void:
	if _particles == null:
		return
	if strength <= 0.0 or not _have_map:
		if _particles.emitting:
			_particles.emitting = false
		if _particles.amount_ratio != 0.0:
			_particles.amount_ratio = 0.0
		if _particles.visible:
			_particles.visible = false
		return
	if not _particles.visible:
		_particles.visible = true
	var count := _mote_count(strength)
	var pool := maxi(_particles.amount, 1)
	if count > pool and not _mote_pool_logged:
		_mote_pool_logged = true
		_append_game_log("Dust fog surprise: mote count %d is above the pool of %d, so the pool stays filled at its size." % [count, pool])
	var ratio := clampf(float(count) / float(pool), 0.0, 1.0)
	if _particles.amount_ratio != ratio:
		_particles.amount_ratio = ratio
	var want_emitting := count > 0
	if _particles.emitting != want_emitting:
		_particles.emitting = want_emitting


func _mote_count(amount: float) -> int:
	var giant_r := maxf(Balance.giant_rads, 0.001)
	var sun_r := maxf(Balance.sun_rads, giant_r + 0.001)
	var both_r := maxf(Balance.sun_rads + Balance.giant_rads, sun_r + 0.001)
	var giant_n := maxi(Balance.dust_motes_giant, 0)
	var sun_n := maxi(Balance.dust_motes_sun, 0)
	var both_n := maxi(Balance.dust_motes_both, 0)
	if amount <= 0.0:
		return 0
	if amount <= giant_r:
		return int(round(lerpf(0.0, float(giant_n), amount / giant_r)))
	if amount <= sun_r:
		return int(round(lerpf(float(giant_n), float(sun_n), (amount - giant_r) / (sun_r - giant_r))))
	if amount <= both_r:
		return int(round(lerpf(float(sun_n), float(both_n), (amount - sun_r) / (both_r - sun_r))))
	var slope := 0.0
	if both_r > sun_r:
		slope = float(both_n - sun_n) / (both_r - sun_r)
	return int(round(float(both_n) + (amount - both_r) * slope))


## Full mote opacity is the both-lamps sky amount. Giant-only and sun-only stay below that.
func _mote_opacity(amount: float) -> float:
	var full := maxf(Balance.sun_rads + Balance.giant_rads, 0.001)
	return clampf(amount / full, 0.0, 1.0)


func _build_particles() -> void:
	var particles := GPUParticles3D.new()
	particles.name = "DustMotes"
	particles.amount = MOTE_POOL
	particles.amount_ratio = 0.0
	particles.lifetime = MOTE_LIFETIME
	particles.explosiveness = 0.0
	particles.randomness = 0.35
	particles.fixed_fps = 30
	particles.interpolate = true
	particles.fract_delta = true
	particles.local_coords = false
	particles.emitting = false
	particles.visible = false
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	particles.visibility_aabb = AABB(
		Vector3(-32.0, -MOTE_BAND_DOWN_M, -32.0),
		Vector3(64.0, MOTE_BAND_DOWN_M + MOTE_BAND_UP_M, 64.0)
	)

	if _MOTE_SHADER != null:
		_mote_material = ShaderMaterial.new()
		_mote_material.shader = _MOTE_SHADER
		_mote_material.set_shader_parameter(&"dust_amount", 0.0)
		_mote_material.set_shader_parameter(&"mote_opacity", 0.0)
		_mote_material.set_shader_parameter(&"height_fade_m", HEIGHT_FADE_M)
		particles.process_material = _mote_material
	else:
		_append_game_log("Dust fog failed: dust_motes.gdshader is missing, so motes cannot rise off exposed faces.")
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(MOTE_CHUNK_M * 1.5, 10.0, MOTE_CHUNK_M * 1.5)
		_emission_box_written = true
		process.direction = Vector3(0.0, 1.0, 0.0)
		process.spread = 18.0
		process.initial_velocity_min = 0.10
		process.initial_velocity_max = 0.28
		process.gravity = Vector3(0.0, 0.02, 0.0)
		process.scale_min = 0.85
		process.scale_max = 1.25
		particles.process_material = process
		_mote_process = process

	var quad := QuadMesh.new()
	quad.size = Vector2(0.026, 0.026)
	var draw := StandardMaterial3D.new()
	draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	draw.vertex_color_use_as_albedo = true
	draw.albedo_color = Color(_dust_color.r, _dust_color.g, _dust_color.b, 0.88)
	draw.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	draw.disable_fog = true
	draw.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Draw after visor panes so nearer visor depth rejects motes on the glass.
	# Depth test stays on. Do not drop this back to the default visor priority.
	draw.render_priority = MOTE_RENDER_PRIORITY
	if draw.render_priority <= VISOR_PANE_RENDER_PRIORITY:
		_append_game_log(
			"Dust fog failed: mote render_priority %d is not above visor pane priority %d, so motes can still paint the glass."
			% [draw.render_priority, VISOR_PANE_RENDER_PRIORITY]
		)
	quad.material = draw
	particles.draw_pass_1 = quad
	_mote_draw = draw

	add_child(particles)
	_particles = particles


func _can_sample_scene_depth() -> bool:
	if OS.has_feature("headless"):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return RenderingServer.get_rendering_device() != null


func _moon_generator() -> Object:
	if _generator != null and is_instance_valid(_generator):
		return _generator
	_generator = null
	var terrain := _terrain_node()
	if terrain == null or not terrain.has_method(&"get_generator"):
		return null
	var found: Variant = terrain.call(&"get_generator")
	if found is Object:
		_generator = found
		return _generator
	return null


func _terrain_node() -> Node3D:
	if is_instance_valid(_terrain) and _terrain.is_in_group(&"voxel_terrain"):
		return _terrain
	_terrain = null
	var tree := get_tree()
	if tree == null:
		return null
	_terrain = tree.get_first_node_in_group(&"voxel_terrain") as Node3D
	return _terrain


func _average_regolith_color() -> Color:
	var fallback := Color(0.55, 0.52, 0.48, 1.0)
	if not FileAccess.file_exists(REGOLITH_PATH):
		_append_game_log("Dust fog failed: regolith face is missing at %s. Using the fallback regolith color." % REGOLITH_PATH)
		return fallback
	var image := Image.new()
	var err := image.load(REGOLITH_PATH)
	if err != OK or image.get_width() < 1 or image.get_height() < 1:
		var reason := error_string(err) if err != OK else "the image is empty"
		_append_game_log("Dust fog failed: Image.load of %s failed because %s. Using the fallback regolith color." % [REGOLITH_PATH, reason])
		return fallback
	if image.is_compressed():
		var decompress_err := image.decompress()
		if decompress_err != OK:
			_append_game_log("Dust fog failed: could not decompress %s, error %d. Using the fallback regolith color." % [REGOLITH_PATH, decompress_err])
			return fallback
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	var width := image.get_width()
	var height := image.get_height()
	var data := image.get_data()
	var needed := width * height * 4
	if data.size() < needed:
		_append_game_log("Dust fog failed: %s pixel bytes %d are short of %d. Using the fallback regolith color." % [REGOLITH_PATH, data.size(), needed])
		return fallback
	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var weight := 0.0
	var i := 0
	while i < needed:
		var alpha := float(data[i + 3])
		if alpha > 0.0:
			var w := alpha / 255.0
			r_sum += float(data[i]) * w
			g_sum += float(data[i + 1]) * w
			b_sum += float(data[i + 2]) * w
			weight += w
		i += 4
	if weight <= 0.0:
		_append_game_log("Dust fog failed: %s has no opaque pixels to average. Using the fallback regolith color." % REGOLITH_PATH)
		return fallback
	return Color(r_sum / (weight * 255.0), g_sum / (weight * 255.0), b_sum / (weight * 255.0), 1.0)


func _log_once_build(message: String) -> void:
	if _build_failed_logged:
		return
	_build_failed_logged = true
	_append_game_log(message)


func _append_game_log(message: String) -> void:
	push_warning(message)
	_GameLog.append_line(message)

