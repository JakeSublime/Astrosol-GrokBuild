extends CharacterBody3D

## First-person body. Gravity and jump speed come from config/player.cfg.
## Fall damage uses the threshold and scale in config/player.cfg.
## Feet are the bottom of the capsule; the body origin is the capsule center.
## The suit rig rides on the body. SuitDriver poses the lagged helmet and
## places the camera at CameraSocket. Live mouse look stays on the camera
## except during fall_damage, when the view follows the visor and movement locks.
## When that clip ends, body yaw and _pitch adopt the ending camera look.

const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

const MOVE_SPEED: float = 5.0
const FLY_SPEED: float = 8.0
const MOUSE_SENSITIVITY: float = 0.0025
## 85 degrees down and 85 degrees up. Straight down is 0 on the 0-180 scale,
## so the lowest look is 5 and the highest look is 175.
const PITCH_LIMIT_DEG: float = 85.0
const SPAWN_CLEARANCE: float = 2.0
const SPAWN_RETRY_SEC: float = 0.25
const SPAWN_ATTEMPT_LIMIT: int = 40
const HOVER_CLEARANCE: float = 50.0
## VoxelTerrain mesh blocks are 32 m. The gate tests that size and does not generate.
const MESH_BLOCK_SIZE := 32
## Extra visual layer for HelmetRing and HelmetFloor. Layer 1 stays on those
## meshes so sun, giant, and HelmetLight still light them. The interior lamp
## culls to this layer only, so terrain and visor panes stay unlit by it.
const HELMET_INTERIOR_LAYER_BIT := 2
const HELMET_INTERIOR_RANGE := 0.8
const HELMET_INTERIOR_ENERGY := 0.12
const HELMET_INTERIOR_COLOR := Color(0.95, 0.14, 0.10)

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
var _lamp_mounted: bool = false
var _interior_lamp: OmniLight3D
var _interior_lamp_mounted: bool = false
var _suit: Node
var _pitch: float = 0.0
## True from a hard-land lock until the ending camera look is copied onto yaw and _pitch.
var _hard_land_look_pending: bool = false
var _hard_land_ending_logged: bool = false
var _sunshade_action_warned: bool = false
var _lamp_mount_wait_logged: bool = false
var _interior_lamp_fail_logged: bool = false


func _ready() -> void:
	_cache_capsule()
	_build_helmet_light()
	_build_helmet_interior_light()
	_suit = get_node_or_null(^"SuitDriver")
	if _suit == null:
		var message := "Player: SuitDriver node is missing, so the suit rig cannot pose or follow the camera."
		push_warning(message)
		_GameLog.append_line(message)
	_try_mount_helmet_light()
	_try_mount_helmet_interior_light()
	if not InputMap.has_action(&"toggle_sunshade"):
		_sunshade_action_warned = true
		var missing := "Player: Input action toggle_sunshade is missing, so H cannot raise or lower the sunshade."
		push_warning(missing)
		_GameLog.append_line(missing)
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


func _look_sensitivity() -> float:
	var controls := get_node_or_null("/root/Controls")
	if controls != null and "mouse_sensitivity" in controls:
		return float(controls.mouse_sensitivity)
	return MOUSE_SENSITIVITY


func _unhandled_input(event: InputEvent) -> void:
	# Same lock as movement: a closed load gate does not rotate the head.
	if not alive or _input_locked or not _world_ready:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Hard land holds the body facing. The camera follows the visor until
		# fall_damage finishes. Adopt that ending look before mouse look returns.
		_sync_hard_land_look()
		if _hard_land_locked():
			return
		var motion := event as InputEventMouseMotion
		var sensitivity := _look_sensitivity()
		# Body yaw stays immediate so WASD still follows the mouse. The helmet
		# mesh lags that yaw; the camera look is applied on the render frame.
		rotate_y(-motion.relative.x * sensitivity)
		var limit := deg_to_rad(PITCH_LIMIT_DEG)
		_pitch = clampf(_pitch - motion.relative.y * sensitivity, -limit, limit)
		_pass_live_look()
		_drive_look(0.0, false)
		return
	if event.is_action_pressed(&"flashlight"):
		_set_flashlight(not _lamp_on)
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()
		return
	if InputMap.has_action(&"toggle_sunshade") and event.is_action_pressed(&"toggle_sunshade"):
		if _suit != null and _suit.has_method(&"try_toggle_sunshade"):
			_suit.call(&"try_toggle_sunshade")
		var shade_view := get_viewport()
		if shade_view != null:
			shade_view.set_input_as_handled()


## Mouse yaw and pitch arrive between physics frames. Camera follow has to run
## here so the view stays locked to the mouse. No voxel work.
func _process(delta: float) -> void:
	_sync_hard_land_look()
	_pass_live_look()
	_drive_look(delta, true)


func _physics_process(delta: float) -> void:
	var spike_from := global_position
	var spike_yaw := rotation.y
	var spike_pitch := _pitch
	var spike_t0 := Time.get_ticks_usec()
	_physics_body(delta)
	var player_ms := float(Time.get_ticks_usec() - spike_t0) / 1000.0
	var pitch_deg := rad_to_deg(angle_difference(spike_pitch, _pitch))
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
		_drive_suit(delta, false)
		_sync_hard_land_look()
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
			_drive_suit(delta, false)
			_sync_hard_land_look()
			return
		_ground_ready = true

	if not _world_ready:
		# The spawn ring is still streaming. Hold the snap point so gravity cannot
		# walk the body off it before input is allowed.
		global_position = _spawn_hold
		velocity = Vector3.ZERO
		_clear_fall_tracking()
		_drive_suit(delta, false)
		_sync_hard_land_look()
		return

	var flying := DevFlagsScript.fly and alive
	# fall_damage locks WASD, jump, and fly vertical. Gravity and the mesh
	# gate still run. The tree is not paused.
	var hard_land := _hard_land_locked()
	var can_control := alive and _world_ready and not _input_locked and not hard_land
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
			if _suit != null and _suit.has_method(&"notify_jump"):
				_suit.call(&"notify_jump")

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
		_drive_suit(delta, true)
		_sync_hard_land_look()
		return

	# Positive downward speed is how fast the body is falling before the slide.
	_downward_speed = -velocity.y if velocity.y < 0.0 else 0.0
	var was_airborne := _was_airborne
	move_and_slide()
	if _touched_ground and was_airborne and is_on_floor():
		var fall_damage := _downward_speed > Balance.fall_speed_threshold and not DevFlagsScript.fly
		_apply_fall_impact(_downward_speed)
		SoundBoard.play_land()
		if _suit != null and _suit.has_method(&"notify_land"):
			_suit.call(&"notify_land", fall_damage)
		if fall_damage:
			_hard_land_look_pending = true
	if is_on_floor():
		_touched_ground = true
		_was_airborne = false
	elif _touched_ground:
		_was_airborne = true
	_drive_suit(delta, false)
	_sync_hard_land_look()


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


## SuitDriver holds this while fall_damage is latched or still playing.
func _hard_land_locked() -> bool:
	if _suit == null:
		return false
	if _suit.has_method(&"is_fall_damage_playing"):
		return bool(_suit.call(&"is_fall_damage_playing"))
	if _suit.has_method(&"hard_land_locked"):
		return bool(_suit.call(&"hard_land_locked"))
	return false


## SuitDriver calls this before camera follow so the look adopt matches this frame.
func sync_hard_land_look() -> void:
	_sync_hard_land_look()


## While fall_damage plays, remember that the ending look still has to be adopted.
## When the clip ends, copy that camera yaw and pitch onto the player look.
func _sync_hard_land_look() -> void:
	if _hard_land_locked():
		_hard_land_look_pending = true
		return
	if not _hard_land_look_pending:
		return
	_hard_land_look_pending = false
	_adopt_hard_land_ending_look()


## Copy the ending camera yaw and pitch onto body yaw and _pitch. Clamp pitch
## to the current 85 degree limit. Snap helmet lag to that look. Do not restore
## the pitch from before the fall.
func _adopt_hard_land_ending_look() -> void:
	var ending_var: Variant = _hard_land_ending_basis()
	if not (ending_var is Basis):
		_log_hard_land_ending_basis(
			"Player: hard-land ending camera basis is missing, so the look cannot stay where fall_damage ended."
		)
		return
	var ending := ending_var as Basis
	if ending.z.length_squared() < 0.000001:
		_log_hard_land_ending_basis(
			"Player: hard-land ending camera basis is missing, so the look cannot stay where fall_damage ended."
		)
		return
	var look := -ending.z
	if look.length_squared() < 0.000001:
		_log_hard_land_ending_basis(
			"Player: hard-land ending camera look is missing, so the look cannot stay where fall_damage ended."
		)
		return
	look = look.normalized()
	var limit := deg_to_rad(PITCH_LIMIT_DEG)
	var pitch := clampf(asin(clampf(look.y, -1.0, 1.0)), -limit, limit)
	var yaw := global_rotation.y
	var flat_len_sq := look.x * look.x + look.z * look.z
	if flat_len_sq >= 0.000001:
		yaw = atan2(-look.x, -look.z)
	rotate_y(angle_difference(global_rotation.y, yaw))
	_pitch = pitch
	_pass_live_look()
	if _suit == null:
		_suit = get_node_or_null(^"SuitDriver")
	if _suit != null and _suit.has_method(&"snap_helmet_lag"):
		_suit.call(&"snap_helmet_lag")
		return
	_log_hard_land_ending_basis(
		"Player: SuitDriver cannot snap helmet lag after fall_damage, so the helmet may keep the pre-fall look."
	)


## Ending look is the camera basis left by the visor follow. CameraSocket is the fallback.
## Returns null when neither basis can be read.
func _hard_land_ending_basis() -> Variant:
	if _camera == null or not is_instance_valid(_camera):
		_camera = get_node_or_null(^"Head/Camera3D") as Camera3D
	if _camera != null and is_instance_valid(_camera):
		var camera_basis := _camera.global_transform.basis
		if camera_basis.z.length_squared() >= 0.000001:
			return camera_basis.orthonormalized()
		_log_hard_land_ending_basis(
			"Player: hard-land ending camera basis is degenerate, so the look adopt tries CameraSocket."
		)
	else:
		_log_hard_land_ending_basis(
			"Player: hard-land ending camera basis is missing, so the look adopt tries CameraSocket."
		)
	if _suit == null:
		_suit = get_node_or_null(^"SuitDriver")
	if _suit != null and _suit.has_method(&"camera_socket"):
		var socket := _suit.call(&"camera_socket") as Node3D
		if socket != null and is_instance_valid(socket):
			var socket_basis := socket.global_transform.basis
			if socket_basis.z.length_squared() >= 0.000001:
				return socket_basis.orthonormalized()
	return null


func _log_hard_land_ending_basis(message: String) -> void:
	if _hard_land_ending_logged:
		return
	_hard_land_ending_logged = true
	push_warning(message)
	_GameLog.append_line(message)


func get_camera() -> Camera3D:
	return _camera


func tool_socket() -> Node3D:
	if _suit != null and _suit.has_method(&"tool_socket"):
		return _suit.call(&"tool_socket") as Node3D
	return null


func hand_socket() -> Node3D:
	if _suit != null and _suit.has_method(&"hand_socket"):
		return _suit.call(&"hand_socket") as Node3D
	return null


func set_hold_item(holding_item: bool) -> void:
	if _suit != null and _suit.has_method(&"set_hold_item"):
		_suit.call(&"set_hold_item", holding_item)


func is_sunshade_down() -> bool:
	if _suit != null and _suit.has_method(&"is_sunshade_down"):
		return bool(_suit.call(&"is_sunshade_down"))
	return false


## 0 while the shade is parked up, 1 while it is fully down. Slides follow clip progress.
func sunshade_amount() -> float:
	if _suit != null and _suit.has_method(&"sunshade_amount"):
		return clampf(float(_suit.call(&"sunshade_amount")), 0.0, 1.0)
	return 1.0 if is_sunshade_down() else 0.0


func _pass_live_look() -> void:
	if _suit == null:
		return
	if _suit.has_method(&"set_look"):
		_suit.call(&"set_look", global_rotation.y, _pitch)
		return
	if _suit.has_method(&"set_pitch"):
		_suit.call(&"set_pitch", _pitch)


func _drive_look(delta: float, advance_lag: bool) -> void:
	if _suit != null and _suit.has_method(&"drive_look"):
		_suit.call(&"drive_look", delta, advance_lag)


func _drive_suit(delta: float, flying: bool) -> void:
	_pass_live_look()
	if _suit != null and _suit.has_method(&"drive_physics"):
		_suit.call(&"drive_physics", delta, flying)
	if not _lamp_mounted:
		_try_mount_helmet_light()
	if not _interior_lamp_mounted:
		_try_mount_helmet_interior_light()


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
	# Hold the lamp on the player until SuitDriver mounts it on the helmet.
	# Do not parent it to the camera: the live look and the lagged helmet diverge.
	add_child(_lamp)
	_lamp_on = false
	_lamp_mounted = false


func helmet_light() -> SpotLight3D:
	return _lamp


func helmet_interior_light() -> OmniLight3D:
	return _interior_lamp


## SuitDriver owns the helmet pose. Retry on the physics tick until the rig can take the lamp.
func _try_mount_helmet_light() -> void:
	if _lamp_mounted or _lamp == null:
		return
	if _suit == null:
		_suit = get_node_or_null(^"SuitDriver")
	if _suit == null or not _suit.has_method(&"mount_helmet_light"):
		if not _lamp_mount_wait_logged:
			_lamp_mount_wait_logged = true
			var missing := "Player: SuitDriver cannot mount HelmetLight, so the lamp stays off the camera until the suit rig is ready."
			push_warning(missing)
			_GameLog.append_line(missing)
		return
	_lamp_mounted = bool(_suit.call(&"mount_helmet_light", _lamp))


## Always-on fill at the eye. Stays independent of the F lamp and of suit energy.
func _build_helmet_interior_light() -> void:
	_interior_lamp = OmniLight3D.new()
	if _interior_lamp == null:
		_log_interior_lamp_fail("Player: HelmetInteriorLight cannot be built, so the faint red interior lamp is missing.")
		return
	_interior_lamp.name = "HelmetInteriorLight"
	_interior_lamp.visible = true
	_interior_lamp.shadow_enabled = false
	_interior_lamp.light_color = HELMET_INTERIOR_COLOR
	_interior_lamp.light_energy = HELMET_INTERIOR_ENERGY
	_interior_lamp.light_specular = 0.0
	_interior_lamp.light_volumetric_fog_energy = 0.0
	_interior_lamp.omni_range = HELMET_INTERIOR_RANGE
	_interior_lamp.omni_attenuation = 1.0
	# Layer 2 only. Terrain, visor panes, and the world stay on layer 1.
	_interior_lamp.light_cull_mask = HELMET_INTERIOR_LAYER_BIT
	add_child(_interior_lamp)
	_interior_lamp_mounted = false


## Parent to the camera so the fill stays at the eye. Camera follow already
## copies CameraSocket position; look stays the live mouse. No extra frame work.
func _try_mount_helmet_interior_light() -> void:
	if _interior_lamp_mounted:
		return
	if _interior_lamp == null or not is_instance_valid(_interior_lamp):
		_log_interior_lamp_fail("Player: HelmetInteriorLight cannot be built, so the faint red interior lamp is missing.")
		return
	if _camera == null:
		_camera = get_node_or_null(^"Head/Camera3D") as Camera3D
	if _camera == null:
		_log_interior_lamp_fail("Player: Head/Camera3D is missing, so HelmetInteriorLight cannot sit at the helmet eye.")
		return
	if _interior_lamp.get_parent() != _camera:
		if _interior_lamp.get_parent() != null:
			_interior_lamp.reparent(_camera, false)
		else:
			_camera.add_child(_interior_lamp)
	if _interior_lamp.get_parent() != _camera:
		_log_interior_lamp_fail("Player: HelmetInteriorLight cannot mount on Head/Camera3D, so the interior lamp is not at the helmet eye.")
		return
	_interior_lamp.transform = Transform3D.IDENTITY
	_interior_lamp.visible = true
	_interior_lamp.light_cull_mask = HELMET_INTERIOR_LAYER_BIT
	_interior_lamp_mounted = true
	if _suit == null:
		_suit = get_node_or_null(^"SuitDriver")
	if _suit != null and _suit.has_method(&"mount_helmet_interior_light"):
		_suit.call(&"mount_helmet_interior_light", _interior_lamp)


func _log_interior_lamp_fail(message: String) -> void:
	if _interior_lamp_fail_logged:
		return
	_interior_lamp_fail_logged = true
	push_warning(message)
	_GameLog.append_line(message)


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
	_hard_land_look_pending = false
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
