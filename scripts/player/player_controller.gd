extends CharacterBody3D

## First-person body. Gravity and jump speed come from config/player.cfg.
## Fall damage uses the threshold and scale in config/player.cfg.
## Feet are the bottom of the capsule; the body origin is the capsule center.
## A shadows-only torso and legs ride on the body so the sun and gas giant can cast the suit.

const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

const MOVE_SPEED: float = 5.0
const FLY_SPEED: float = 8.0
const MOUSE_SENSITIVITY: float = 0.0025
const PITCH_LIMIT_DEG: float = 89.0
const SPAWN_CLEARANCE: float = 2.0
const SPAWN_RETRY_SEC: float = 0.25
const SPAWN_ATTEMPT_LIMIT: int = 40
const HOVER_CLEARANCE: float = 50.0
const STRIDE_SPEED: float = 0.2
const STRIDE_RETURN: float = 8.0
## VoxelTerrain mesh blocks are 32 m. The gate tests that size and does not generate.
const MESH_BLOCK_SIZE := 32

var alive: bool = true
## First successful surface snap. Respawn returns here. Later items may move this.
var world_spawn: Vector3 = Vector3.ZERO
var world_spawn_ready: bool = false
var _lamp_on: bool = false

var _input_locked: bool = false
## Terrain setup turns this on once the spawn ring of mesh blocks exists.
## Menus still use _input_locked, so look-lock keeps working after the world is ready.
var _world_ready: bool = false
var _spawn_snapped: bool = false
var _spawn_attempts: int = 0
var _spawn_hold: Vector3 = Vector3.ZERO
var _ground_ready: bool = false
var _ground_wait: float = 0.0
var _ground_wait_warned: bool = false
## One miss line after the 32 m block under the feet is meshed and the column-depth ray still hits nothing.
var _spawn_probe_miss_logged: bool = false
var _was_airborne: bool = false
var _downward_speed: float = 0.0
var _touched_ground: bool = false
## Cached VoxelTerrain from group voxel_terrain. Missing until the world exists.
var _mesh_terrain: Node3D
## is_area_meshed results for this physics frame, keyed by 32 m block. Cleared when the frame changes.
var _mesh_block_ready_cache: Dictionary = {}
var _mesh_block_ready_cache_frame: int = -1
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _stats: Node

@onready var _head: Marker3D = $Head
@onready var _camera: Camera3D = $Head/Camera3D
var _lamp: SpotLight3D
var _leg_left: Node3D
var _leg_right: Node3D
var _stride_phase: float = 0.0


func _ready() -> void:
	_cache_capsule()
	_build_helmet_light()
	_build_body_shadow()
	# The load gate starts closed. Capture comes back in set_world_ready.
	_apply_mouse_capture()
	if get_node_or_null("/root/GameEvents") != null and not GameEvents.player_died.is_connected(_on_player_died):
		GameEvents.player_died.connect(_on_player_died)
	# Stay above the column until the generator reports the surface. A start inside
	# the deeper moon would request the wrong chunks.
	var column_top := float(Balance.column_depth)
	if global_position.y < column_top:
		global_position = Vector3(global_position.x, column_top + HOVER_CLEARANCE, global_position.z)
	_spawn_hold = global_position
	_try_snap_to_surface()


func _unhandled_input(event: InputEvent) -> void:
	# Same lock as movement: a closed load gate does not rotate the head.
	if not alive or _input_locked or not _world_ready:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * MOUSE_SENSITIVITY)
		var limit := deg_to_rad(PITCH_LIMIT_DEG)
		_head.rotation.x = clampf(_head.rotation.x - motion.relative.y * MOUSE_SENSITIVITY, -limit, limit)
		return
	if event.is_action_pressed(&"flashlight"):
		_set_flashlight(not _lamp_on)
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


func _physics_process(delta: float) -> void:
	var spike_from := global_position
	var spike_yaw := rotation.y
	var spike_pitch := _head.rotation.x if _head != null else 0.0
	var spike_t0 := Time.get_ticks_usec()
	_physics_body(delta)
	var player_ms := float(Time.get_ticks_usec() - spike_t0) / 1000.0
	var pitch_deg := NAN
	if _head != null:
		pitch_deg = rad_to_deg(angle_difference(spike_pitch, _head.rotation.x))
	_FrameSpikeLog.record_player(
		player_ms,
		spike_from.distance_to(global_position),
		rad_to_deg(angle_difference(spike_yaw, rotation.y)),
		pitch_deg
	)


func _physics_body(delta: float) -> void:
	if not _spawn_snapped:
		velocity = Vector3.ZERO
		_clear_fall_tracking()
		_update_leg_stride(delta)
		return
	if not _ground_ready:
		# Collisions stream in after the viewer asks for chunks. Hold the spawn
		# point until a ray hits solid ground so the body cannot fall through.
		global_position = _spawn_hold
		velocity = Vector3.ZERO
		_clear_fall_tracking()
		if not _surface_collision_ready():
			_ground_wait += delta
			if not _ground_wait_warned and _ground_wait > 8.0:
				_ground_wait_warned = true
				push_warning("Player is still waiting for terrain collision under the spawn point.")
			_update_leg_stride(delta)
			return
		_ground_ready = true

	if not _world_ready:
		# The spawn ring is still streaming. Hold the snap point so gravity cannot
		# walk the body off it before input is allowed.
		global_position = _spawn_hold
		velocity = Vector3.ZERO
		_clear_fall_tracking()
		_update_leg_stride(delta)
		return

	var flying := DevFlagsScript.fly and alive
	var can_control := alive and _world_ready and not _input_locked
	var wish := Vector3.ZERO
	if can_control:
		var input_dir := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		wish = transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
		if wish.length_squared() > 1.0:
			wish = wish.normalized()

	var speed := FLY_SPEED if flying else MOVE_SPEED
	# No terrain, or no is_area_meshed: move exactly as before. The query does not generate.
	var terrain := _terrain_for_mesh_gate()
	if terrain != null and not _under_body_meshed(terrain, flying, delta):
		# The block under the body has no collision mesh. Stay here and do not fall.
		velocity = Vector3.ZERO
		wish = Vector3.ZERO
	else:
		if not flying and not is_on_floor():
			velocity += Vector3(0.0, -Balance.gravity, 0.0) * delta

		if can_control and not flying and Input.is_action_just_pressed(&"jump") and is_on_floor():
			velocity.y = Balance.jump_speed
			SoundBoard.play_jump()

		if terrain != null and not _horizontal_step_meshed(terrain, wish, speed, delta):
			wish.x = 0.0
			wish.z = 0.0
		velocity.x = wish.x * speed
		velocity.z = wish.z * speed
		if flying:
			# Shift is reserved for a later sprint. Down is Left Ctrl (KEY_CTRL) only.
			var vertical := 0.0
			if can_control:
				if Input.is_key_pressed(KEY_SPACE):
					vertical += FLY_SPEED
				if _fly_down_held():
					vertical -= FLY_SPEED
			velocity.y = vertical
			if terrain != null and vertical != 0.0 and not _fly_vertical_meshed(terrain, vertical, delta):
				velocity.y = 0.0

	if flying:
		_downward_speed = 0.0
		move_and_slide()
		if is_on_floor():
			_was_airborne = false
			_touched_ground = true
		elif _touched_ground:
			_was_airborne = true
		_update_leg_stride(delta)
		return

	# Positive downward speed is how fast the body is falling before the slide.
	_downward_speed = -velocity.y if velocity.y < 0.0 else 0.0
	var was_airborne := _was_airborne
	move_and_slide()
	if _touched_ground and was_airborne and is_on_floor():
		_apply_fall_impact(_downward_speed)
		SoundBoard.play_land()
	if is_on_floor():
		_touched_ground = true
		_was_airborne = false
	elif _touched_ground:
		_was_airborne = true
	_update_leg_stride(delta)


func set_world_ready(ready: bool) -> void:
	_world_ready = ready
	_apply_mouse_capture()


func is_world_ready() -> bool:
	return _world_ready


func set_input_locked(locked: bool) -> void:
	if not alive:
		_input_locked = true
		_apply_mouse_capture()
		return
	_input_locked = locked
	_apply_mouse_capture()


func _apply_mouse_capture() -> void:
	# Visible for the whole load. Capture returns only once the gate is open.
	var capture := alive and _world_ready and not _input_locked
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE


func is_input_locked() -> bool:
	return _input_locked or not _world_ready


func get_camera() -> Camera3D:
	return _camera


func _build_helmet_light() -> void:
	_lamp = SpotLight3D.new()
	_lamp.name = "HelmetLight"
	_lamp.visible = false
	# Shadows stay off. A projector with shadows off can blank the spot, and a
	# cookie does not shape the beam unless shadows are on, so none is assigned.
	# The lamp is the spot cone from helmet_spot_angle.
	_lamp.shadow_enabled = false
	_lamp.light_color = Balance.helmet_color
	_lamp.light_energy = Balance.helmet_energy
	_lamp.light_specular = 0.25
	# spot_range is the hard cutoff. The engine fades the beam before that, so the
	# useful reach (helmet_range) sits inside a dim tail instead of a hard wall of light.
	_lamp.spot_range = maxf(Balance.helmet_cutoff, 1.0)
	_lamp.spot_angle = Balance.helmet_spot_angle
	_lamp.spot_attenuation = 1.5
	_camera.add_child(_lamp)
	_lamp_on = false


func _set_flashlight(enabled: bool) -> void:
	if enabled and not _suit_has_energy():
		return
	_lamp_on = enabled
	if _lamp != null:
		_lamp.visible = enabled
	SoundBoard.play_flashlight()


func is_flashlight_on() -> bool:
	return _lamp_on


func force_flashlight_off() -> void:
	if not _lamp_on:
		return
	_lamp_on = false
	if _lamp != null:
		_lamp.visible = false


func _suit_has_energy() -> bool:
	var stats := _survival_stats()
	if stats == null or not ("suit_energy" in stats):
		return false
	return float(stats.get(&"suit_energy")) > 0.0


func _cache_capsule() -> void:
	_shape = $CollisionShape3D as CollisionShape3D
	_capsule = null
	if _shape != null:
		_capsule = _shape.shape as CapsuleShape3D


func _build_body_shadow() -> void:
	_cache_capsule()
	var capsule := _capsule
	if capsule == null:
		return
	var height := capsule.height
	var radius := capsule.radius
	var feet_y := _shape.position.y - height * 0.5
	var hip_y := feet_y + height * 0.48
	var shoulder_y := feet_y + height * 0.78
	var torso_h := maxf(shoulder_y - hip_y, 0.1)
	var root := Node3D.new()
	root.name = "BodyShadow"
	add_child(root)
	var torso := _shadow_box(Vector3(radius * 1.55, torso_h, radius * 1.05))
	torso.name = "Torso"
	torso.position = Vector3(0.0, hip_y + torso_h * 0.5, 0.0)
	root.add_child(torso)
	var leg_len := maxf(hip_y - feet_y, 0.1)
	var leg_size := Vector3(radius * 0.46, leg_len, radius * 0.5)
	var spread := radius * 0.38
	_leg_left = _shadow_leg(leg_size)
	_leg_left.name = "LegLeft"
	_leg_left.position = Vector3(-spread, hip_y, 0.0)
	root.add_child(_leg_left)
	_leg_right = _shadow_leg(leg_size)
	_leg_right.name = "LegRight"
	_leg_right.position = Vector3(spread, hip_y, 0.0)
	root.add_child(_leg_right)


func _shadow_box(size: Vector3) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mesh_instance


func _shadow_leg(size: Vector3) -> Node3D:
	var pivot := Node3D.new()
	var mesh_instance := _shadow_box(size)
	mesh_instance.name = "Mesh"
	# Hip pivot hangs the leg by half its length.
	mesh_instance.position.y = -size.y * 0.5
	pivot.add_child(mesh_instance)
	return pivot


func _update_leg_stride(delta: float) -> void:
	if _leg_left == null or _leg_right == null:
		return
	var horizontal := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horizontal > STRIDE_SPEED:
		# step_rate is footsteps per second. Both feet plant once per cycle, so the swing is half that.
		_stride_phase += delta * Balance.step_rate * PI
		var swing := sin(_stride_phase) * deg_to_rad(Balance.stride_deg)
		_leg_left.rotation.x = swing
		_leg_right.rotation.x = -swing
		return
	# Standing holds neutral. In the air the legs settle back instead of freezing mid-step.
	_stride_phase = 0.0
	if is_zero_approx(_leg_left.rotation.x) and is_zero_approx(_leg_right.rotation.x):
		return
	var blend := clampf(delta * STRIDE_RETURN, 0.0, 1.0)
	_leg_left.rotation.x = lerpf(_leg_left.rotation.x, 0.0, blend)
	_leg_right.rotation.x = lerpf(_leg_right.rotation.x, 0.0, blend)


func _clear_fall_tracking() -> void:
	_was_airborne = false
	_downward_speed = 0.0
	_touched_ground = false


## Group voxel_terrain, and only when is_area_meshed exists. Otherwise the caller leaves movement alone.
func _terrain_for_mesh_gate() -> Node3D:
	if is_instance_valid(_mesh_terrain) and _mesh_terrain.has_method(&"is_area_meshed"):
		return _mesh_terrain
	_mesh_terrain = null
	var found := get_tree().get_first_node_in_group(&"voxel_terrain")
	if found == null or not found.has_method(&"is_area_meshed"):
		return null
	_mesh_terrain = found as Node3D
	return _mesh_terrain


## The block that contains the feet. In the air, also the block this frame's fall would enter.
## Flying does not fall, so it only tests the feet. The vertical fly step is separate.
func _under_body_meshed(terrain: Node3D, flying: bool, delta: float) -> bool:
	var feet := _body_feet_global()
	if not _is_mesh_block_ready(terrain, feet):
		return false
	if flying or is_on_floor():
		return true
	var fall_distance := maxf(0.0, -velocity.y) * delta + Balance.gravity * delta
	if fall_distance <= 0.0:
		return true
	return _is_mesh_block_ready(terrain, feet + Vector3(0.0, -fall_distance, 0.0))


## One horizontal step of the wish, plus the capsule radius, at the feet and the top of the body.
func _horizontal_step_meshed(terrain: Node3D, wish: Vector3, speed: float, delta: float) -> bool:
	var flat := Vector3(wish.x, 0.0, wish.z)
	if flat.length_squared() <= 0.0000001:
		return true
	var leading := flat * speed * delta + flat.normalized() * _capsule_radius()
	if not _is_mesh_block_ready(terrain, _body_feet_global() + leading):
		return false
	return _is_mesh_block_ready(terrain, _body_top_global() + leading)


## Fly up tests the block above the capsule. Fly down tests the block below the feet.
func _fly_vertical_meshed(terrain: Node3D, vertical: float, delta: float) -> bool:
	var probe := _body_top_global() if vertical > 0.0 else _body_feet_global()
	probe.y += vertical * delta
	return _is_mesh_block_ready(terrain, probe)


func _is_mesh_block_ready(terrain: Node3D, global_point: Vector3) -> bool:
	var frame := Engine.get_physics_frames()
	if frame != _mesh_block_ready_cache_frame:
		_mesh_block_ready_cache.clear()
		_mesh_block_ready_cache_frame = frame
	var local := terrain.to_local(global_point)
	var block := Vector3i(
		floori(local.x / float(MESH_BLOCK_SIZE)),
		floori(local.y / float(MESH_BLOCK_SIZE)),
		floori(local.z / float(MESH_BLOCK_SIZE))
	)
	# Feet, fall, and leading-step probes often share one 32 m block. Ask once.
	# A cached miss is still a miss, so an unmeshed block still stops the move.
	if _mesh_block_ready_cache.has(block):
		return bool(_mesh_block_ready_cache[block])
	# One voxel short of the next block, matching TerrainSetup's is_area_meshed box.
	var origin := Vector3i(block.x, block.y, block.z) * MESH_BLOCK_SIZE
	var extent := Vector3(MESH_BLOCK_SIZE, MESH_BLOCK_SIZE, MESH_BLOCK_SIZE) - Vector3.ONE
	var ready := bool(terrain.call(&"is_area_meshed", AABB(Vector3(origin), extent)))
	_mesh_block_ready_cache[block] = ready
	return ready


func _body_feet_global() -> Vector3:
	if _shape == null or _capsule == null:
		_cache_capsule()
	return Vector3(global_position.x, _shape.global_position.y - _capsule.height * 0.5, global_position.z)


func _body_top_global() -> Vector3:
	if _shape == null or _capsule == null:
		_cache_capsule()
	return Vector3(global_position.x, _shape.global_position.y + _capsule.height * 0.5, global_position.z)


func _capsule_radius() -> float:
	if _capsule == null:
		_cache_capsule()
	return _capsule.radius


func _fly_down_held() -> bool:
	# Left Ctrl. Godot 4 reports that key as KEY_CTRL. Shift must not move the body down.
	return Input.is_physical_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_CTRL)


func respawn_at_world_spawn() -> void:
	alive = true
	if world_spawn_ready:
		global_position = world_spawn
		_spawn_hold = world_spawn
	velocity = Vector3.ZERO
	_clear_fall_tracking()
	set_input_locked(false)


func _apply_fall_impact(speed: float) -> void:
	if DevFlagsScript.fly:
		return
	if speed <= Balance.fall_speed_threshold:
		return
	var stats := _survival_stats()
	if stats != null and stats.has_method(&"apply_impact"):
		stats.call(&"apply_impact", speed)


func _on_player_died() -> void:
	alive = false
	set_input_locked(true)


func _try_snap_to_surface() -> void:
	if _spawn_snapped or not is_inside_tree():
		return
	var terrain := get_tree().get_first_node_in_group(&"voxel_terrain")
	if terrain == null or not terrain.has_method(&"get_generator"):
		_schedule_spawn_retry()
		return
	var generator: Object = terrain.call(&"get_generator")
	if generator == null:
		_schedule_spawn_retry()
		return
	var surface: Variant = _read_surface_height(generator)
	if not (surface is int or surface is float):
		_schedule_spawn_retry()
		return
	var feet_y := float(surface) + SPAWN_CLEARANCE
	global_position = Vector3(global_position.x, _origin_y_for_feet(feet_y), global_position.z)
	velocity = Vector3.ZERO
	_spawn_hold = global_position
	if not world_spawn_ready:
		world_spawn = global_position
		world_spawn_ready = true
	_spawn_snapped = true
	_ground_ready = false
	_clear_fall_tracking()


func _read_surface_height(generator: Object) -> Variant:
	# Godot 4 resolves this func through has_method/call on the scripted generator.
	if generator.has_method(&"surface_height"):
		return generator.call(&"surface_height", 0, 0)
	return null


func _origin_y_for_feet(feet_y: float) -> float:
	if _shape == null or _capsule == null:
		_cache_capsule()
	var local_feet := _shape.position.y - _capsule.height * 0.5
	return feet_y - local_feet


func _surface_collision_ready() -> bool:
	var world := get_world_3d()
	if world == null:
		return false
	var space := world.direct_space_state
	if space == null:
		return false
	if _shape == null or _capsule == null:
		_cache_capsule()
	if _capsule == null:
		return false
	var feet_y := _shape.global_position.y - _capsule.height * 0.5
	var from := Vector3(global_position.x, feet_y - 0.2, global_position.z)
	# Seed surface and the solid under the feet can sit farther apart than 8 m
	# (crater floor, or a hole left in the saved session). Probe the column.
	var to := from + Vector3(0.0, -float(Balance.column_depth), 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	if not space.intersect_ray(query).is_empty():
		return true
	_log_spawn_probe_miss_if_meshed()
	return false


## The long ray missed. If the 32 m block under the feet is already meshed, log once and keep holding.
## is_area_meshed does not generate. This runs only while the spawn hold is active.
func _log_spawn_probe_miss_if_meshed() -> void:
	if _spawn_probe_miss_logged:
		return
	var terrain := _terrain_for_mesh_gate()
	if terrain == null:
		return
	if not _is_mesh_block_ready(terrain, _body_feet_global()):
		return
	_spawn_probe_miss_logged = true
	var message := "Spawn hold: column-depth ray missed collision under the spawn point after the 32 m mesh block under the feet was ready."
	push_warning(message)
	_GameLog.append_line(message)


func _survival_stats() -> Node:
	if is_instance_valid(_stats) and _stats.is_in_group(&"survival_stats"):
		return _stats
	_stats = null
	var tree := get_tree()
	if tree == null:
		return null
	_stats = tree.get_first_node_in_group(&"survival_stats")
	return _stats


func _schedule_spawn_retry() -> void:
	_spawn_attempts += 1
	if _spawn_attempts >= SPAWN_ATTEMPT_LIMIT:
		return
	get_tree().create_timer(SPAWN_RETRY_SEC).timeout.connect(_try_snap_to_surface, CONNECT_ONE_SHOT)
