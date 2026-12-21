extends Node
## Airborne world dust, plus motes near the player.
## Environment depth fog stays off. Block faces stay unpainted.
## One eased amount follows sky radiation. A worker fills a snapped world map
## of local surface height, loaded cells, and unscaled lamp exposure. Air
## exposure uses the 24-step height-map shadow test. Mote exposure uses the
## 16-step test and lives on a second map. The first map covers the loaded
## nearby view. Later maps grow with that view out to the 256 m edge. The frame
## pastes at most one finished map, writes live lamp uniforms, and does not
## sample voxels. Shaders read stored exposure and scale it by the live lamp
## fraction.

const REGOLITH_PATH := "res://assets/art/voxels/regolith/regolith.png"
const _GameLog := preload("res://scripts/debug/game_log.gd")
const _AIR_SHADER := preload("res://scripts/world/dust_air.gdshader")
const _MOTE_SHADER := preload("res://scripts/world/dust_motes.gdshader")
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")
## Surface view reach. Dust continues to this edge.
const EDGE_M := 256.0
## Dust is full at the exposed surface and zero this far straight up.
const HEIGHT_FADE_M := 20.0
## Map cell. The map stays locked to world xz.
const MAP_CELL_M := 2.0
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
## Air shadow march stays at 24 steps. Mote shadow march stays at 16 steps.
const AIR_SHADOW_STEPS := 24
const MOTE_SHADOW_STEPS := 16
## Rebuild when a live lamp moves far enough to shift a 2 m shadow sample.
## Air's last 24-step sample sits about 48.6 m along the lamp. One meter there
## is about 1.18 degrees.
const LAMP_REBUILD_DOT := 0.999788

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
## Last air and mote uniforms written. A sky tick writes a uniform only when that value changed.
var _air_look := {}
var _mote_look := {}
var _placed_camera: Camera3D
var _placed_fov := -1.0
var _placed_near := -1.0
var _placed_aspect := -1.0
var _last_overlay_near := -1.0
var _last_overlay_far := -1.0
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
	## Stored block edge learned from cache bytes. 0 until a peek hits.
	var store_block := 0
	var _store_size_logged := false
	var _exposure_bake_logged := false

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
		}
		_pending_bytes = PackedByteArray()
		_pending_mote_bytes = PackedByteArray()
		_pending_ready = false
		_mutex.unlock()
		return job

	static func _publish(
		bytes: PackedByteArray,
		mote_bytes: PackedByteArray,
		map_origin: Vector2,
		map_extent: float,
		map_side: int,
		anchor: Vector2,
		mapped_view: float,
		any_loaded: bool,
		strip_gap: bool,
		mapped_store_block: int,
		baked_sun_dir: Vector3,
		baked_giant_dir: Vector3
	) -> void:
		_mutex.lock()
		if _Moon.shutting_down or stopping:
			_busy = false
			_mutex.unlock()
			return
		_pending_bytes = bytes
		_pending_mote_bytes = mote_bytes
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
		for iz in side:
			if _Moon.shutting_down or stopping:
				release_worker()
				return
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
				var height_byte := clampi(int(round(surface)), 0, 255)
				var wx := origin.x + (float(ix) + 0.5) * cell_m
				var wz := origin.y + (float(iz) + 0.5) * cell_m
				var xz := Vector2(wx, wz)
				# Unscaled top-and-wall exposure. Lamp fraction stays live in the shaders.
				var air_sun := _cell_lamp_exposure(xz, surface, baked_sun, heights, loaded, AIR_SHADOW_STEPS, true)
				var air_giant := _cell_lamp_exposure(xz, surface, baked_giant, heights, loaded, AIR_SHADOW_STEPS, true)
				var mote_sun := _cell_lamp_exposure(xz, surface, baked_sun, heights, loaded, MOTE_SHADOW_STEPS, false)
				var mote_giant := _cell_lamp_exposure(xz, surface, baked_giant, heights, loaded, MOTE_SHADOW_STEPS, false)
				# dust_map: R height 0-255, G loaded mark, B air sun, A air giant.
				bytes[o] = height_byte
				bytes[o + 1] = 255
				bytes[o + 2] = clampi(int(round(air_sun * 255.0)), 0, 255)
				bytes[o + 3] = clampi(int(round(air_giant * 255.0)), 0, 255)
				# mote_map: R mote sun, G mote giant, B unused, A loaded mark.
				mote_bytes[o] = clampi(int(round(mote_sun * 255.0)), 0, 255)
				mote_bytes[o + 1] = clampi(int(round(mote_giant * 255.0)), 0, 255)
				mote_bytes[o + 2] = 0
				mote_bytes[o + 3] = 255
		if bytes.size() != side * side * 4 or mote_bytes.size() != side * side * 4:
			_note_exposure_bake("Dust fog failed: exposure bake produced a short world map, so that map was not published.")
			release_worker()
			return
		_publish(
			bytes,
			mote_bytes,
			origin,
			extent,
			side,
			center,
			view_distance,
			any_loaded,
			strip_gap,
			store_block,
			baked_sun,
			baked_giant
		)

	func _note_exposure_bake(message: String) -> void:
		if _exposure_bake_logged:
			return
		_exposure_bake_logged = true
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

	## Air march returns clear above 255.15. Mote march keeps stepping.
	func _height_shadowed(
		face: Vector3,
		light: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		shadow_steps: int,
		air_clear_above: bool
	) -> bool:
		var p := face + light * 0.6
		for _step in shadow_steps:
			p += light * cell_m
			if air_clear_above and p.y > 255.15:
				return false
			var h := _map_height_at(heights, loaded, p.x, p.z)
			if h > 0.0 and h > p.y + 0.15:
				return true
		return false

	## Unscaled 0-1 face exposure. Smooth horizon and the short height-map
	## shadow test. Lamp fraction is not applied here.
	func _face_unscaled_exposure(
		normal: Vector3,
		face: Vector3,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		shadow_steps: int,
		air_clear_above: bool
	) -> float:
		if lamp_dir.length_squared() < 0.000001:
			return 0.0
		var light := lamp_dir.normalized()
		var horizon := smoothstep(0.0, 0.08, normal.dot(light))
		if horizon <= 0.0:
			return 0.0
		if _height_shadowed(face, light, heights, loaded, shadow_steps, air_clear_above):
			return 0.0
		return horizon

	func _wall_lamp_exposure(
		xz: Vector2,
		surface_y: float,
		step: Vector2,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		shadow_steps: int,
		air_clear_above: bool
	) -> float:
		var neighbor := _map_height_at(heights, loaded, xz.x + step.x * cell_m, xz.y + step.y * cell_m)
		if neighbor <= 0.0:
			return 0.0
		var normal := Vector3.ZERO
		var face := Vector3.ZERO
		var wall := false
		if neighbor <= surface_y - 1.0:
			normal = Vector3(step.x, 0.0, step.y)
			var mid_y := (neighbor + surface_y) * 0.5
			face = Vector3(xz.x + step.x * cell_m * 0.5, mid_y + 0.05, xz.y + step.y * cell_m * 0.5)
			wall = true
		elif neighbor >= surface_y + 1.0:
			normal = Vector3(-step.x, 0.0, -step.y)
			var mid_y := (surface_y + neighbor) * 0.5
			face = Vector3(xz.x + step.x * cell_m * 0.45, mid_y + 0.05, xz.y + step.y * cell_m * 0.45)
			wall = true
		if not wall:
			return 0.0
		return _face_unscaled_exposure(normal, face, lamp_dir, heights, loaded, shadow_steps, air_clear_above)

	## Strongest unscaled top or wall exposure for one lamp.
	func _cell_lamp_exposure(
		xz: Vector2,
		surface_y: float,
		lamp_dir: Vector3,
		heights: PackedFloat32Array,
		loaded: PackedByteArray,
		shadow_steps: int,
		air_clear_above: bool
	) -> float:
		var top_n := Vector3(0.0, 1.0, 0.0)
		var top_face := Vector3(xz.x, surface_y + 0.05, xz.y)
		var exposed := _face_unscaled_exposure(top_n, top_face, lamp_dir, heights, loaded, shadow_steps, air_clear_above)
		exposed = maxf(exposed, _wall_lamp_exposure(xz, surface_y, Vector2(1.0, 0.0), lamp_dir, heights, loaded, shadow_steps, air_clear_above))
		exposed = maxf(exposed, _wall_lamp_exposure(xz, surface_y, Vector2(-1.0, 0.0), lamp_dir, heights, loaded, shadow_steps, air_clear_above))
		exposed = maxf(exposed, _wall_lamp_exposure(xz, surface_y, Vector2(0.0, 1.0), lamp_dir, heights, loaded, shadow_steps, air_clear_above))
		exposed = maxf(exposed, _wall_lamp_exposure(xz, surface_y, Vector2(0.0, -1.0), lamp_dir, heights, loaded, shadow_steps, air_clear_above))
		return exposed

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
	_built = true
	_write_look()


func _exit_tree() -> void:
	_MapTask.stopping = true


## Sky update. Ease one amount, paste at most one finished height map, write live uniforms.
## No voxel sample, no world walk, no wait on the worker.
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


func _install_finished_map() -> void:
	var job := _MapTask.take_job()
	if job.is_empty() and _map_task != null and not _MapTask.worker_busy():
		job = _MapTask.take_job()
	if job.is_empty():
		_note_worker_without_map()
		return
	_map_task = null
	var bytes: PackedByteArray = job["bytes"]
	var mote_bytes: PackedByteArray = job.get("mote_bytes", PackedByteArray())
	var side := int(job["side"])
	if side <= 1 or bytes.size() < side * side * 4:
		_append_game_log("Dust fog surprise: finished world map was empty, so the previous map stays.")
		return
	if mote_bytes.size() < side * side * 4:
		_append_game_log("Dust fog surprise: finished mote exposure map was empty, so the previous map stays.")
		return
	# Cache bytes were not readable yet. Keep any previous map and retry.
	if not bool(job.get("loaded", false)):
		if not _have_map and not _first_map_unloaded_logged:
			_first_map_unloaded_logged = true
			_append_game_log(
				"Dust fog surprise: first world map finished with no loaded cells, so it was not installed. Cache peek missed the spawn columns, or the nearby pass ran before those blocks were stored."
			)
		return
	var image := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, bytes)
	if image == null:
		_append_game_log("Dust fog failed: could not build the world dust map image.")
		return
	var mote_image := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, mote_bytes)
	if mote_image == null:
		_append_game_log("Dust fog failed: could not build the mote exposure map image.")
		return
	_map_image = image
	_mote_image = mote_image
	if _map_texture == null:
		_map_texture = ImageTexture.create_from_image(image)
	else:
		_map_texture.set_image(image)
	if _mote_texture == null:
		_mote_texture = ImageTexture.create_from_image(mote_image)
	else:
		_mote_texture.set_image(mote_image)
	_map_origin = job["origin"]
	_map_extent = float(job["extent"])
	_map_anchor = job["anchor"]
	_map_view_distance = float(job["view_distance"])
	_map_sun_dir = job.get("sun_dir", _live_sun_dir)
	_map_giant_dir = job.get("giant_dir", _live_giant_dir)
	var first_map := not _have_map
	_have_map = true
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


func _lamp_moved_enough(baked: Vector3, live: Vector3) -> bool:
	if baked.length_squared() < 0.000001 or live.length_squared() < 0.000001:
		return baked.length_squared() >= 0.000001 or live.length_squared() >= 0.000001
	return baked.normalized().dot(live.normalized()) < LAMP_REBUILD_DOT


func _anchor_xz(camera: Camera3D) -> Vector2:
	if camera != null:
		return Vector2(camera.global_position.x, camera.global_position.z)
	return Vector2.ZERO


func _viewer_view_distance(camera: Camera3D) -> float:
	if is_instance_valid(_viewer) and _viewer.view_distance > 0:
		return float(_viewer.view_distance)
	_viewer = null
	if camera == null:
		return 0.0
	_viewer = camera.get_node_or_null(^"VoxelViewer") as VoxelViewer
	if _viewer == null:
		return 0.0
	return float(_viewer.view_distance)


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


func _write_look() -> void:
	if _world_env != null and _world_env.environment != null:
		_keep_environment_fog_off(_world_env.environment)
	if _overlay_material != null:
		_write_shared_uniforms(_overlay_material, _air_look)
		_write_param_if_changed(_overlay_material, _air_look, &"view_edge_m", EDGE_M)
		_write_param_if_changed(_overlay_material, _air_look, &"have_map", 1.0 if _have_map else 0.0)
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
	_overlay_material.shader = _AIR_SHADER
	_overlay_material.render_priority = 85
	_overlay_material.set_shader_parameter(&"dust_amount", 0.0)
	_overlay_material.set_shader_parameter(&"have_map", 0.0)
	_overlay_quad = QuadMesh.new()
	_overlay_quad.size = Vector2(1.0, 1.0)
	_overlay = MeshInstance3D.new()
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
		var dist := maxf(camera.near * 4.0, 0.2)
		var half_h := tan(deg_to_rad(camera.fov) * 0.5) * dist
		var half_w := half_h * maxf(aspect, 0.01)
		_overlay_quad.size = Vector2(half_w * 2.2, half_h * 2.2)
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
	var chunk := Vector2(
		floor(camera.global_position.x / MOTE_CHUNK_M) * MOTE_CHUNK_M,
		floor(camera.global_position.z / MOTE_CHUNK_M) * MOTE_CHUNK_M
	)
	var camera_y := camera.global_position.y
	var mote_box_changed := (
		not _mote_box_written
		or chunk != _mote_box_chunk
		or camera_y != _mote_box_y
		or _map_origin != _mote_box_map_origin
		or _map_extent != _mote_box_map_extent
		or _have_map != _mote_box_have_map
	)
	if mote_box_changed:
		var mote_min := Vector3(chunk.x - MOTE_CHUNK_M, camera_y - 8.0, chunk.y - MOTE_CHUNK_M)
		var mote_size := Vector3(MOTE_CHUNK_M * 3.0, 28.0, MOTE_CHUNK_M * 3.0)
		if _particles != null:
			_particles.global_position = Vector3(chunk.x + MOTE_CHUNK_M * 0.5, camera_y, chunk.y + MOTE_CHUNK_M * 0.5)
		if _mote_material != null:
			_mote_material.set_shader_parameter(&"mote_min", mote_min)
			_mote_material.set_shader_parameter(&"mote_size", mote_size)
		_mote_box_chunk = chunk
		_mote_box_y = camera_y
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
	particles.visibility_aabb = AABB(Vector3(-32.0, -12.0, -32.0), Vector3(64.0, 40.0, 64.0))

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
