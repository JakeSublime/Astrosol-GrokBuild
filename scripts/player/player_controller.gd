extends CharacterBody3D

## First-person body. Gravity and jump speed come from balance.cfg.
## Fall damage uses the threshold and scale in balance.cfg.
## Feet are the bottom of the capsule; the body origin is the capsule center.

const MOVE_SPEED: float = 5.0
const MOUSE_SENSITIVITY: float = 0.0025
const PITCH_LIMIT_DEG: float = 89.0
const SPAWN_CLEARANCE: float = 2.0
const SPAWN_RETRY_SEC: float = 0.25
const SPAWN_ATTEMPT_LIMIT: int = 40
const HOVER_CLEARANCE: float = 50.0

var alive: bool = true
var _lamp_on: bool = false

var _input_locked: bool = false
var _spawn_snapped: bool = false
var _spawn_attempts: int = 0
var _spawn_hold: Vector3 = Vector3.ZERO
var _ground_ready: bool = false
var _ground_wait: float = 0.0
var _ground_wait_warned: bool = false
var _was_airborne: bool = false
var _downward_speed: float = 0.0
var _touched_ground: bool = false

@onready var _head: Marker3D = $Head
@onready var _camera: Camera3D = $Head/Camera3D
var _lamp: SpotLight3D


func _ready() -> void:
	_build_helmet_light()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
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
	if not alive or _input_locked:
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
	if not _spawn_snapped:
		velocity = Vector3.ZERO
		_clear_fall_tracking()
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
			return
		_ground_ready = true

	if not is_on_floor():
		velocity += Vector3(0.0, -Balance.gravity, 0.0) * delta

	var can_control := alive and not _input_locked
	if can_control and Input.is_action_just_pressed(&"jump") and is_on_floor():
		velocity.y = Balance.jump_speed
		SoundBoard.play_jump()

	var wish := Vector3.ZERO
	if can_control:
		var input_dir := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		wish = transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
		if wish.length_squared() > 1.0:
			wish = wish.normalized()

	velocity.x = wish.x * MOVE_SPEED
	velocity.z = wish.z * MOVE_SPEED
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


func set_input_locked(locked: bool) -> void:
	if not alive:
		_input_locked = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	_input_locked = locked
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if locked else Input.MOUSE_MODE_CAPTURED


func is_input_locked() -> bool:
	return _input_locked


func get_camera() -> Camera3D:
	return _camera


func _build_helmet_light() -> void:
	_lamp = SpotLight3D.new()
	_lamp.name = "HelmetLight"
	_lamp.visible = false
	_lamp.shadow_enabled = false
	_lamp.light_color = Balance.helmet_color
	_lamp.light_energy = Balance.helmet_energy
	_lamp.light_specular = 0.25
	# spot_range is the hard cutoff. The engine fades the beam before that, so the
	# useful reach (helmet_range) sits inside a dim tail instead of a hard wall of light.
	_lamp.spot_range = maxf(Balance.helmet_cutoff, 1.0)
	_lamp.spot_angle = 28.0
	_lamp.spot_attenuation = 1.5
	_camera.add_child(_lamp)
	_lamp_on = false


func _set_flashlight(enabled: bool) -> void:
	_lamp_on = enabled
	if _lamp != null:
		_lamp.visible = enabled
	SoundBoard.play_flashlight()


func _clear_fall_tracking() -> void:
	_was_airborne = false
	_downward_speed = 0.0
	_touched_ground = false


func _apply_fall_impact(speed: float) -> void:
	if speed <= Balance.fall_speed_threshold:
		return
	var stats: Node = get_tree().get_first_node_in_group(&"survival_stats")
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
	_spawn_snapped = true
	_ground_ready = false
	_clear_fall_tracking()


func _read_surface_height(generator: Object) -> Variant:
	# Static or instance. Godot 4 resolves static funcs through has_method/call on the scripted generator.
	if generator.has_method(&"surface_height"):
		return generator.call(&"surface_height", 0, 0)
	var script: Script = generator.get_script() as Script
	if script == null or not _script_declares(script, &"surface_height"):
		return null
	# Declared static func that has_method did not bind: invoke it on the script resource.
	if script.has_method(&"surface_height"):
		return script.call(&"surface_height", 0, 0)
	return null


func _script_declares(script: Script, method_name: StringName) -> bool:
	for info in script.get_script_method_list():
		if StringName(info[&"name"]) == method_name:
			return true
	return false


func _origin_y_for_feet(feet_y: float) -> float:
	var shape_node := $CollisionShape3D as CollisionShape3D
	var capsule := shape_node.shape as CapsuleShape3D
	var local_feet := shape_node.position.y - capsule.height * 0.5
	return feet_y - local_feet


func _surface_collision_ready() -> bool:
	var world := get_world_3d()
	if world == null:
		return false
	var space := world.direct_space_state
	if space == null:
		return false
	var shape_node := $CollisionShape3D as CollisionShape3D
	var capsule := shape_node.shape as CapsuleShape3D
	if capsule == null:
		return false
	var feet_y := shape_node.global_position.y - capsule.height * 0.5
	var from := Vector3(global_position.x, feet_y - 0.2, global_position.z)
	var to := from + Vector3(0.0, -8.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	return not space.intersect_ray(query).is_empty()


func _schedule_spawn_retry() -> void:
	_spawn_attempts += 1
	if _spawn_attempts >= SPAWN_ATTEMPT_LIMIT:
		return
	get_tree().create_timer(SPAWN_RETRY_SEC).timeout.connect(_try_snap_to_surface, CONNECT_ONE_SHOT)
