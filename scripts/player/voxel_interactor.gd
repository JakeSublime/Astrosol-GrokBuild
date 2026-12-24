extends Node

## Block edit along the camera ray. VoxelTool.raycast hit fields used: position, previous_position (Vector3i).
## Mining holds on one cell until base_seconds * converter_multiplier elapse, then spends energy once.
## Placing is instant, costs half of that block's mine energy, and waits place_cooldown.
## Empty hotbar or a selected placeable voxel keeps the converter on ToolSocket.R. Any other carried
## item hides the converter and parents that item's finished glb to HandSocket.R.
## The blue 3D beam starts at the live muzzle tip and ends on the camera center ray (the hit face, or a
## short miss distance). Take pulses travel from the aimed voxel toward the muzzle. Place pulses travel
## from the muzzle toward the place cell. A thin unshaded outline sits on the aimed face only, a few
## pixels proud of that face. Held-prop sync stays on this physics tick. The same physics-tick hit is
## handed to the suit so the converter can aim at that crosshair point. No second aim ray.

const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

const REACH: float = 6.0
const AIR_ID: int = 0
const PLACE_BEAM_SEC := 0.25
const MISS_BEAM_DISTANCE := 2.0
const _BEAM_RINGS := 20
const _BEAM_SIDES := 8
const _BEAM_PULSE_COUNT := 5.0
const _BEAM_PULSE_SPEED := 3.5
const _BEAM_GLOW_RADIUS := 0.028
const _BEAM_CORE_RADIUS := 0.010
const _BEAM_BLUE := Color(0.32, 0.74, 1.0, 1.0)
const _BEAM_CORE := Color(0.78, 0.94, 1.0, 1.0)
const _NO_CELL := Vector3i(2147483647, 2147483647, 2147483647)
const _INSTANT_MINE_GAP := 0.1
const _FACE_PROUD := 0.02
const _FACE_LINE := 0.02
const _FACE_COLOR := Color(0.95, 0.98, 1.0, 1.0)
const _COLOR_METAL := Color(0.7, 0.74, 0.76, 1)
const _COLOR_BODY := Color(0.22, 0.24, 0.27, 1)
const _COLOR_PLASMA := Color(0.4, 0.86, 1.0, 1)
const _CONVERTER_SCENE := "res://assets/art/equipment/matter converter/matter_converter.glb"
const _CONVERTER_LENGTH := 0.12
## Finished item glbs are already meter-scale. A longer export is fitted to this palm span.
const _PALM_SPAN := 0.12
const _HUGE_HELD := 0.50
const _TOOL_SOCKET_NAMES: PackedStringArray = ["ToolSocket.R", "ToolSocket_R"]
const _HAND_SOCKET_NAMES: PackedStringArray = ["HandSocket.R", "HandSocket_R"]

var _place_wait: float = 0.0
var _instant_mine_wait: float = 0.0
var _discovered: Dictionary[int, bool] = {}
var _item_use_latched: bool = false
var _mine_cell: Vector3i = _NO_CELL
var _mine_progress: float = 0.0
var _beam: MeshInstance3D
var _beam_mesh: ImmediateMesh
var _beam_mat: StandardMaterial3D
var _beam_until: float = 0.0
var _beam_setup_warned := false
var _terrain: Node
var _tool: VoxelTool
var _tool_terrain: Node
var _tool_checks_area := false
var _inventory_node: Node
var _stats_node: Node
var _player_node: CharacterBody3D
var _camera: Camera3D
var _player_shape: CollisionShape3D
var _equip_tool := -1
var _face_cell: Vector3i = _NO_CELL
var _face_normal := Vector3.ZERO
var _converter: Node3D
var _muzzle_tip: Marker3D
var _face: MeshInstance3D
var _face_mesh: ImmediateMesh
var _face_mat: StandardMaterial3D
var _converter_loop_on := false
var _converter_model_warned := false
var _events: Node
var _tool_socket: Node3D
var _hand_socket: Node3D
var _held_root: Node3D
var _held_shown: Node3D
var _held_path: String = ""
var _held_models: Dictionary = {}
var _held_failed: Dictionary = {}
var _hold_item_sent := false
var _hold_item_known := false
var _tool_socket_warned := false
var _hand_socket_warned := false
var _suit_driver: Node
var _aim_hit: VoxelRaycastResult = null
var _beam_refresh_live := false
var _beam_refresh_take := false
var _converter_aim_warned := false


func _physics_process(delta: float) -> void:
	if _place_wait > 0.0:
		_place_wait = maxf(0.0, _place_wait - delta)
	if _instant_mine_wait > 0.0:
		_instant_mine_wait = maxf(0.0, _instant_mine_wait - delta)
	var now := float(Time.get_ticks_msec()) / 1000.0
	var mining := Input.is_action_pressed(&"mine")
	if not mining:
		_item_use_latched = false
		_clear_mine_progress()

	var player := _player()
	var camera := _camera_of(player) if player != null else null
	_sync_hold(player, camera)
	if player == null or camera == null or _controls_blocked(player):
		_clear_mine_progress()
		_beam_until = 0.0
		_hide_beam()
		_hide_face_outline()
		_set_converter_loop(false)
		_publish_converter_aim(player, camera, null, false)
		return

	var tool := _voxel_tool()
	var hit: VoxelRaycastResult = null
	var area_loaded := true
	if tool != null:
		var center := _viewport_center(camera)
		var origin := camera.project_ray_origin(center)
		var direction := camera.project_ray_normal(center)
		area_loaded = _area_loaded(tool, origin, direction)
		# An unloaded span would make raycast/get_voxel build chunks on this thread. Skip the ray.
		if area_loaded:
			hit = tool.raycast(origin, direction, REACH)
	if not area_loaded:
		_hide_face_outline()
		_hide_beam()
		var mining_held := Input.is_action_pressed(&"mine")
		var using_item_early := mining_held and _use_hotbar_item_instead_of_mining()
		_set_converter_loop(mining_held and _converter_in_hand() and not using_item_early)
		_publish_converter_aim(player, camera, null, false)
		return
	_aim_hit = hit
	# Same crosshair point the beam uses. The suit aims after the hold pose, later this physics tick.
	_publish_converter_aim(player, camera, hit, _converter_in_hand())
	if hit == null:
		_hide_face_outline()
	else:
		_show_face_outline(hit)

	var using_item := mining and _use_hotbar_item_instead_of_mining()
	# Loop while the equipped converter is held and the mine button is down.
	_set_converter_loop(mining and _converter_in_hand() and not using_item)
	if using_item:
		_clear_mine_progress()
		_hide_beam()
		return

	var placing := Input.is_action_pressed(&"place")
	if not mining and not placing:
		_finish_beam(now, hit, true)
		return

	# A carried item in the hand is not the converter. Hydrogen, sand, and ingots must not mine.
	if not _converter_in_hand():
		_clear_mine_progress()
		_hide_beam()
		return

	var multiplier := _tool_multiplier()
	if multiplier <= 0.0 or tool == null:
		_clear_mine_progress()
		_finish_beam(now, hit, true)
		return

	if hit == null:
		if mining:
			_clear_mine_progress()
		_draw_beam(camera, hit, mining)
		return

	if mining:
		_advance_mine(tool, hit, delta, multiplier)
	elif placing and _place_wait <= 0.0 and _place(tool, hit, player):
		_place_wait = Balance.place_cooldown
		_beam_until = now + PLACE_BEAM_SEC

	_draw_beam(camera, hit, mining)


## Consumes one carried stack and applies the same survival effect as mining with that hotbar item selected.
func use_item(id: int) -> bool:
	var kind := MaterialDB.hotbar_use(id)
	if kind.is_empty() or id == AIR_ID:
		return false
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"try_consume"):
		return false
	if MaterialDB.hotbar_use(id) != kind:
		return false
	if not bool(inventory.call(&"try_consume", id, 1)):
		return false
	var stats := _survival_stats()
	if stats != null and stats.has_method(&"apply_item_use"):
		stats.call(&"apply_item_use", kind, id)
	return true


func _advance_mine(tool: VoxelTool, hit: VoxelRaycastResult, delta: float, multiplier: float) -> bool:
	var id := int(tool.get_voxel(hit.position))
	var seconds := Balance.block_mine_seconds(id)
	if seconds <= 0.0 or not _can_remove(id):
		_clear_mine_progress()
		return false
	if hit.position != _mine_cell:
		_mine_cell = hit.position
		_mine_progress = 0.0
	var need := seconds * multiplier
	if need <= 0.0:
		_clear_mine_progress()
		return false
	# Instant mine still spends energy and still refuses a full backpack.
	# After a successful break, the next break waits a short gap.
	if DevFlagsScript.instant_mine:
		if _instant_mine_wait > 0.0:
			return false
		_mine_progress = need
	else:
		_mine_progress += delta
	if _mine_progress >= need:
		_mine_progress = need
		if _finish_mine(tool, hit, id):
			_clear_mine_progress()
			if DevFlagsScript.instant_mine:
				_instant_mine_wait = _INSTANT_MINE_GAP
			return false
	return true


func _finish_mine(tool: VoxelTool, hit: VoxelRaycastResult, id: int) -> bool:
	var cost := Balance.block_mine_energy(id)
	if not _has_suit_energy(cost):
		return false
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"can_add") or not inventory.has_method(&"add"):
		return false
	if not bool(inventory.call(&"can_add", id, 1)):
		return false
	tool.set_voxel(hit.position, AIR_ID)
	if not _spend_suit_energy(cost):
		tool.set_voxel(hit.position, id)
		return false
	SoundBoard.play_mine()
	inventory.call(&"add", id, 1)
	_emit_mined(id)
	return true


func _place(tool: VoxelTool, hit: VoxelRaycastResult, player: CharacterBody3D) -> bool:
	var target: Vector3i = hit.previous_position
	if int(tool.get_voxel(target)) != AIR_ID:
		return false
	if _cell_overlaps_player(target, player):
		return false
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"try_consume") or not inventory.has_method(&"selected_id"):
		return false
	var selected := int(inventory.call(&"selected_id"))
	if selected == AIR_ID or not MaterialDB.is_placeable(selected):
		return false
	if Balance.block_mine_seconds(selected) <= 0.0:
		return false
	var cost := Balance.block_mine_energy(selected) * 0.5
	if not _has_suit_energy(cost):
		return false
	if not bool(inventory.call(&"try_consume", selected, 1)):
		return false
	tool.set_voxel(target, selected)
	if not _spend_suit_energy(cost):
		tool.set_voxel(target, AIR_ID)
		inventory.call(&"add", selected, 1)
		return false
	SoundBoard.play_place()
	SoundBoard.play_converter_blip()
	var events := _game_events()
	if events != null and events.has_signal(&"block_placed"):
		events.emit_signal(&"block_placed", selected)
	return true


func _can_remove(id: int) -> bool:
	if id == AIR_ID:
		return false
	# Bedrock is a floor, not a resource. Mining it changes nothing and adds nothing.
	return id != MaterialDB.ID_BEDROCK


func _emit_mined(id: int) -> void:
	if _game_events() == null:
		return
	if not _discovered.has(id):
		_discovered[id] = true
		GameEvents.material_discovered.emit(id)
	GameEvents.mined.emit(id)


func _voxel_tool() -> VoxelTool:
	var terrain := _terrain_node()
	if terrain == null:
		_drop_tool()
		return null
	if _tool != null and is_instance_valid(_tool) and _tool_terrain == terrain:
		return _tool
	_drop_tool()
	if not terrain.has_method(&"get_voxel_tool"):
		return null
	var tool: VoxelTool = terrain.call(&"get_voxel_tool")
	if tool == null:
		return null
	tool.channel = VoxelBuffer.CHANNEL_TYPE
	_tool = tool
	_tool_terrain = terrain
	_tool_checks_area = tool.has_method(&"is_area_editable")
	return tool


func _terrain_node() -> Node:
	if is_instance_valid(_terrain) and _terrain.is_in_group(&"voxel_terrain"):
		return _terrain
	var previous := _terrain
	_terrain = null
	var tree := get_tree()
	if tree == null:
		_drop_tool()
		return null
	_terrain = tree.get_first_node_in_group(&"voxel_terrain")
	if _terrain != previous:
		_drop_tool()
	return _terrain


func _drop_tool() -> void:
	_tool = null
	_tool_terrain = null
	_tool_checks_area = false


func _area_loaded(tool: VoxelTool, origin: Vector3, direction: Vector3) -> bool:
	if not _tool_checks_area or tool == null:
		return true
	var box := AABB(origin, Vector3.ZERO)
	box = box.expand(origin + direction * REACH)
	box = box.grow(1.0)
	return bool(tool.call(&"is_area_editable", box))


func _use_hotbar_item_instead_of_mining() -> bool:
	var kind := _selected_hotbar_use()
	if kind.is_empty():
		return false
	# just_pressed stays true for every physics step in the press frame.
	if Input.is_action_just_pressed(&"mine") and not _item_use_latched:
		_item_use_latched = true
		_consume_hotbar_use(kind)
	return true


func _selected_hotbar_use() -> String:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"selected_id"):
		return ""
	return MaterialDB.hotbar_use(int(inventory.call(&"selected_id")))


func _selected_hotbar_id() -> int:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"selected_id"):
		return AIR_ID
	return int(inventory.call(&"selected_id"))


## Empty hotbar or a placeable voxel keeps the converter. Any other carried item is hold_item.
func _hold_tool_mode() -> bool:
	var selected := _selected_hotbar_id()
	if selected == AIR_ID:
		return true
	return MaterialDB.is_placeable(selected)


func _consume_hotbar_use(kind: String) -> void:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"selected_id"):
		return
	var selected := int(inventory.call(&"selected_id"))
	if kind.is_empty() or MaterialDB.hotbar_use(selected) != kind:
		return
	use_item(selected)


func _tool_multiplier() -> float:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"equipped_tool_multiplier"):
		return 0.0
	return float(inventory.call(&"equipped_tool_multiplier"))


func _inventory() -> Node:
	if is_instance_valid(_inventory_node) and _inventory_node.is_in_group(&"inventory"):
		return _inventory_node
	_inventory_node = null
	var tree := get_tree()
	if tree == null:
		return null
	_inventory_node = tree.get_first_node_in_group(&"inventory")
	return _inventory_node


func _survival_stats() -> Node:
	if is_instance_valid(_stats_node) and _stats_node.is_in_group(&"survival_stats"):
		return _stats_node
	_stats_node = null
	var tree := get_tree()
	if tree == null:
		return null
	_stats_node = tree.get_first_node_in_group(&"survival_stats")
	return _stats_node


func _has_suit_energy(cost: float) -> bool:
	if cost <= 0.0:
		return true
	var stats := _survival_stats()
	if stats == null or not stats.has_method(&"try_spend_energy") or not ("suit_energy" in stats):
		return false
	return float(stats.get(&"suit_energy")) >= cost


func _spend_suit_energy(cost: float) -> bool:
	if cost <= 0.0:
		return true
	var stats := _survival_stats()
	if stats != null and stats.has_method(&"try_spend_energy"):
		return bool(stats.call(&"try_spend_energy", cost))
	return false


func _clear_mine_progress() -> void:
	_mine_cell = _NO_CELL
	_mine_progress = 0.0


func _finish_beam(now: float, known_hit: VoxelRaycastResult = null, _ray_done: bool = false) -> void:
	if now < _beam_until:
		var player := _player()
		if player != null:
			var camera := _camera_of(player)
			if camera != null:
				# Leftover after a place stays the place beam: pulses run muzzle to cell.
				_draw_beam(camera, known_hit, false)
				return
	_hide_beam()


func _finish_ribbon(now: float, known_hit: VoxelRaycastResult = null, ray_done: bool = false) -> void:
	_finish_beam(now, known_hit, ray_done)


## Point on the camera center ray where it enters the hit cell. Negative when the face cannot be solved.
func _entry_distance(origin: Vector3, direction: Vector3, hit: VoxelRaycastResult) -> float:
	var step := hit.position - hit.previous_position
	var axis := -1
	var sign := 0
	if step.x != 0:
		axis = 0
		sign = step.x
	elif step.y != 0:
		axis = 1
		sign = step.y
	elif step.z != 0:
		axis = 2
		sign = step.z
	if axis < 0:
		return -1.0
	var origin_axis := origin.x
	var dir_axis := direction.x
	var face := float(hit.position.x)
	if axis == 1:
		origin_axis = origin.y
		dir_axis = direction.y
		face = float(hit.position.y)
	elif axis == 2:
		origin_axis = origin.z
		dir_axis = direction.z
		face = float(hit.position.z)
	# Stepping in +axis crosses the cell's min face. Stepping in -axis crosses max.
	if sign < 0:
		face += 1.0
	if absf(dir_axis) < 0.000001:
		return -1.0
	var t := (face - origin_axis) / dir_axis
	if t < 0.0:
		return -1.0
	return t


func _ensure_beam() -> bool:
	if (
		_beam != null
		and is_instance_valid(_beam)
		and _beam_mesh != null
		and _beam_mat != null
	):
		var parent := _beam_parent()
		if parent == null:
			_warn_beam_setup("the beam parent is missing")
			return false
		if _beam.get_parent() != parent:
			var current := _beam.get_parent()
			if current != null:
				current.remove_child(_beam)
			parent.add_child(_beam)
		_beam.top_level = true
		_beam.global_transform = Transform3D.IDENTITY
		return true
	_beam_mesh = ImmediateMesh.new()
	_beam_mat = StandardMaterial3D.new()
	if _beam_mesh == null or _beam_mat == null:
		_warn_beam_setup("the beam mesh or material could not be created")
		return false
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.vertex_color_use_as_albedo = true
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_beam = MeshInstance3D.new()
	if _beam == null:
		_warn_beam_setup("the beam mesh instance could not be created")
		return false
	_beam.name = "MatterBeam"
	_beam.mesh = _beam_mesh
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_beam.extra_cull_margin = 8.0
	_beam.top_level = true
	var parent := _beam_parent()
	if parent == null:
		_warn_beam_setup("the beam parent is missing")
		_beam.free()
		_beam = null
		return false
	parent.add_child(_beam)
	_beam.global_transform = Transform3D.IDENTITY
	return true


func _beam_parent() -> Node:
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		return tree.current_scene
	return self


func _ensure_ribbon(_camera: Camera3D) -> void:
	_ensure_beam()


func _draw_beam(camera: Camera3D, known_hit: VoxelRaycastResult = null, take: bool = false) -> void:
	if not _ensure_beam():
		_hide_beam()
		return
	_ensure_converter()
	if _converter == null or not is_instance_valid(_converter) or not _converter.visible or _muzzle_tip == null:
		_hide_beam()
		return
	# Muzzle tip, not the camera origin. The end stays on the crosshair ray.
	var world_from := _muzzle_tip.global_position
	var local_from := camera.global_transform.affine_inverse() * world_from
	var center := _viewport_center(camera)
	var direction := camera.project_ray_normal(center)
	if direction.length_squared() < 0.000001:
		_hide_beam()
		return
	# The physics tick already cast the aim ray. Reuse that hit. Do not cast again.
	var end := _crosshair_point(camera, known_hit)
	var local_to := camera.global_transform.affine_inverse() * end
	var beam := local_to - local_from
	var length := beam.length()
	# The face has to sit past the muzzle. A closer hit would draw the beam backward.
	if length < 0.02 or local_to.z > local_from.z - 0.01:
		_hide_beam()
		return
	var time := float(Time.get_ticks_msec()) / 1000.0
	_beam_mesh.clear_surfaces()
	_add_beam_tube(world_from, end, _BEAM_GLOW_RADIUS, time, take, 0.28)
	_add_beam_tube(world_from, end, _BEAM_CORE_RADIUS, time, take, 0.72)
	_beam.visible = true
	_beam_refresh_live = true
	_beam_refresh_take = take
	_aim_hit = known_hit


func _draw_ribbon(camera: Camera3D, known_hit: VoxelRaycastResult = null, _ray_done: bool = false) -> void:
	_draw_beam(camera, known_hit, Input.is_action_pressed(&"mine"))


func _add_beam_tube(from: Vector3, to: Vector3, radius: float, time: float, toward_muzzle: bool, alpha_scale: float) -> void:
	var axis := to - from
	var length := axis.length()
	if length < 0.0001 or _beam_mesh == null or _beam_mat == null:
		return
	axis /= length
	var side := axis.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var lift := axis.cross(side).normalized()
	var centers: Array[Vector3] = []
	var colors: Array[Color] = []
	for ring in _BEAM_RINGS + 1:
		var t := float(ring) / float(_BEAM_RINGS)
		centers.append(from.lerp(to, t))
		# t = 0 at the muzzle, t = 1 at the aimed cell.
		# Take adds time so the bright band walks toward t = 0. Place subtracts time so it walks toward t = 1.
		var phase := t * _BEAM_PULSE_COUNT
		if toward_muzzle:
			phase += time * _BEAM_PULSE_SPEED
		else:
			phase -= time * _BEAM_PULSE_SPEED
		var band := fposmod(phase, 1.0)
		var pulse := 1.0 - clampf(band / 0.55, 0.0, 1.0)
		var alpha := (0.20 + 0.80 * pulse) * alpha_scale
		var color := _BEAM_BLUE.lerp(_BEAM_CORE, pulse)
		color.a = alpha
		colors.append(color)
	for ring in _BEAM_RINGS:
		_beam_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _beam_mat)
		for s in _BEAM_SIDES + 1:
			var ang := TAU * float(s % _BEAM_SIDES) / float(_BEAM_SIDES)
			var offset := (side * cos(ang) + lift * sin(ang)) * radius
			_beam_mesh.surface_set_color(colors[ring])
			_beam_mesh.surface_add_vertex(centers[ring] + offset)
			_beam_mesh.surface_set_color(colors[ring + 1])
			_beam_mesh.surface_add_vertex(centers[ring + 1] + offset)
		_beam_mesh.surface_end()
	_add_beam_cap(centers[0], -axis, side, lift, radius, colors[0])
	_add_beam_cap(centers[_BEAM_RINGS], axis, side, lift, radius, colors[_BEAM_RINGS])


func _add_beam_cap(center: Vector3, outward: Vector3, side: Vector3, lift: Vector3, radius: float, color: Color) -> void:
	var tip := center + outward * radius * 0.15
	_beam_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _beam_mat)
	for s in _BEAM_SIDES:
		var ang0 := TAU * float(s) / float(_BEAM_SIDES)
		var ang1 := TAU * float(s + 1) / float(_BEAM_SIDES)
		var p0 := center + (side * cos(ang0) + lift * sin(ang0)) * radius
		var p1 := center + (side * cos(ang1) + lift * sin(ang1)) * radius
		_beam_mesh.surface_set_color(color)
		_beam_mesh.surface_add_vertex(tip)
		_beam_mesh.surface_set_color(color)
		_beam_mesh.surface_add_vertex(p0)
		_beam_mesh.surface_set_color(color)
		_beam_mesh.surface_add_vertex(p1)
	_beam_mesh.surface_end()


func _hide_beam() -> void:
	_beam_refresh_live = false
	if _beam != null and is_instance_valid(_beam):
		_beam.visible = false


## Point on the camera center ray where it enters the hit cell, or a short miss.
## Uses the physics-tick hit. Does not cast a ray.
func _crosshair_point(camera: Camera3D, hit: VoxelRaycastResult) -> Vector3:
	var center := _viewport_center(camera)
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	if direction.length_squared() < 0.000001:
		return origin
	direction = direction.normalized()
	var end := origin + direction * MISS_BEAM_DISTANCE
	if hit != null:
		var t := _entry_distance(origin, direction, hit)
		if t >= 0.0:
			# A hair short of the face so the tip does not fight the block depth.
			end = origin + direction * maxf(t - 0.02, 0.05)
	return end


## After the suit turns the arm, redraw the beam from the live muzzle. No second ray.
func refresh_beam_after_aim() -> void:
	if not _beam_refresh_live:
		return
	var player := _player()
	var camera := _camera_of(player) if player != null else null
	if camera == null:
		_hide_beam()
		return
	_draw_beam(camera, _aim_hit, _beam_refresh_take)


func _publish_converter_aim(player: CharacterBody3D, camera: Camera3D, hit: VoxelRaycastResult, valid: bool) -> void:
	var suit := _suit_driver_of(player)
	if suit == null:
		return
	if not suit.has_method(&"set_converter_aim"):
		if not _converter_aim_warned:
			_converter_aim_warned = true
			var missing := "VoxelInteractor: SuitDriver.set_converter_aim is missing, so the converter cannot aim at the crosshair."
			push_warning(missing)
			_GameLog.append_line(missing)
		return
	if not valid or camera == null:
		suit.call(&"set_converter_aim", Vector3.ZERO, false)
		return
	suit.call(&"set_converter_aim", _crosshair_point(camera, hit), true)


func _suit_driver_of(player: CharacterBody3D) -> Node:
	if is_instance_valid(_suit_driver) and _suit_driver.is_inside_tree():
		return _suit_driver
	_suit_driver = null
	if player == null:
		return null
	_suit_driver = player.get_node_or_null(^"SuitDriver")
	return _suit_driver


func _hide_ribbon() -> void:
	_hide_beam()


func _warn_beam_setup(reason: String) -> void:
	if _beam_setup_warned:
		return
	_beam_setup_warned = true
	var message := "MatterConverter beam setup: failed because %s. Hiding the beam." % reason
	push_warning(message)
	_GameLog.append_line(message)


func _set_converter_loop(active: bool) -> void:
	if active == _converter_loop_on:
		return
	_converter_loop_on = active
	SoundBoard.set_converter_loop(active)


func _hide_face_outline() -> void:
	_face_cell = _NO_CELL
	_face_normal = Vector3.ZERO
	if _face != null and is_instance_valid(_face):
		_face.visible = false


func _show_face_outline(hit: VoxelRaycastResult) -> void:
	var step := hit.position - hit.previous_position
	var normal := Vector3.ZERO
	if step.x != 0 and step.y == 0 and step.z == 0:
		normal.x = -signf(float(step.x))
	elif step.y != 0 and step.x == 0 and step.z == 0:
		normal.y = -signf(float(step.y))
	elif step.z != 0 and step.x == 0 and step.y == 0:
		normal.z = -signf(float(step.z))
	else:
		_hide_face_outline()
		return
	if (
		_face != null
		and is_instance_valid(_face)
		and _face.visible
		and hit.position == _face_cell
		and normal == _face_normal
	):
		return
	_ensure_face_outline()
	# Cell origin, axis-aligned, so the frame stays on the voxel face as the hit moves.
	_face.global_transform = Transform3D(Basis.IDENTITY, Vector3(hit.position))
	_draw_face_frame(normal)
	_face.visible = true
	_face_cell = hit.position
	_face_normal = normal


func _ensure_face_outline() -> void:
	if _face != null and is_instance_valid(_face):
		return
	_face_mesh = ImmediateMesh.new()
	_face_mat = StandardMaterial3D.new()
	_face_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_face_mat.albedo_color = _FACE_COLOR
	_face_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_face_mat.render_priority = 2
	_face = MeshInstance3D.new()
	_face.name = "AimedFace"
	_face.mesh = _face_mesh
	_face.material_override = _face_mat
	_face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_face.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_face.extra_cull_margin = 2.0
	var parent := get_tree().current_scene
	if parent == null:
		parent = self
	parent.add_child(_face)


func _draw_face_frame(normal: Vector3) -> void:
	var center := Vector3(0.5, 0.5, 0.5) + normal * (0.5 + _FACE_PROUD)
	var tangent := Vector3.UP.cross(normal)
	if tangent.length_squared() < 0.0001:
		tangent = Vector3.RIGHT.cross(normal)
	tangent = tangent.normalized()
	var bitangent := normal.cross(tangent).normalized()
	var outer: Array[Vector3] = [
		center - tangent * 0.5 - bitangent * 0.5,
		center + tangent * 0.5 - bitangent * 0.5,
		center + tangent * 0.5 + bitangent * 0.5,
		center - tangent * 0.5 + bitangent * 0.5,
	]
	var inset: Array[Vector3] = []
	for corner in outer:
		var toward := center - corner
		toward -= normal * toward.dot(normal)
		if toward.length_squared() < 0.000001:
			inset.append(corner)
		else:
			inset.append(corner + toward.normalized() * _FACE_LINE)
	_face_mesh.clear_surfaces()
	_face_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _face_mat)
	for i in 4:
		var j := (i + 1) % 4
		_face_mesh.surface_add_vertex(outer[i])
		_face_mesh.surface_add_vertex(outer[j])
		_face_mesh.surface_add_vertex(inset[j])
		_face_mesh.surface_add_vertex(outer[i])
		_face_mesh.surface_add_vertex(inset[j])
		_face_mesh.surface_add_vertex(inset[i])
	_face_mesh.surface_end()


func _sync_hold(player: CharacterBody3D, camera: Camera3D) -> void:
	if player == null or camera == null or _controls_blocked(player):
		_hide_held_props()
		return
	var hold_item := not _hold_tool_mode()
	_apply_hold_pose(player, hold_item)
	if hold_item:
		if _converter != null and is_instance_valid(_converter):
			_converter.visible = false
		_show_held_item(player)
		return
	_hide_held_item()
	_ensure_converter()
	if _converter == null or not is_instance_valid(_converter):
		return
	var in_hand := _converter_in_hand()
	if _converter.visible != in_hand:
		_converter.visible = in_hand


func _hide_held_props() -> void:
	if _converter != null and is_instance_valid(_converter):
		_converter.visible = false
	_hide_held_item()


func _hide_held_item() -> void:
	if _held_root != null and is_instance_valid(_held_root):
		_held_root.visible = false
	_held_path = ""
	if _held_shown != null and is_instance_valid(_held_shown):
		_held_shown.visible = false
	_held_shown = null


func _apply_hold_pose(player: CharacterBody3D, hold_item: bool) -> void:
	if _hold_item_known and _hold_item_sent == hold_item:
		return
	_hold_item_known = true
	_hold_item_sent = hold_item
	if player.has_method(&"set_hold_item"):
		player.call(&"set_hold_item", hold_item)


func _show_held_item(player: CharacterBody3D) -> void:
	var socket := _hand_socket_of(player)
	if socket == null:
		_hide_held_item()
		_warn_hand_socket()
		return
	_ensure_held_root(socket)
	var selected := _selected_hotbar_id()
	var path := _item_model_path(selected)
	if path.is_empty():
		_hide_held_item()
		var missing_key := "id:%d" % selected
		if not _held_failed.has(missing_key):
			_held_failed[missing_key] = true
			_warn_held_model(selected, path, "the model path is missing")
		return
	if _held_failed.has(path):
		_hide_held_item()
		return
	var model := _held_model(path, selected)
	if model == null:
		_hide_held_item()
		return
	if _held_shown != model:
		if _held_shown != null and is_instance_valid(_held_shown):
			_held_shown.visible = false
		if model.get_parent() != _held_root:
			var parent := model.get_parent()
			if parent != null:
				parent.remove_child(model)
			_held_root.add_child(model)
		_held_shown = model
	model.visible = true
	_held_root.visible = true
	_held_path = path


func _ensure_held_root(socket: Node3D) -> void:
	if _held_root != null and is_instance_valid(_held_root):
		if _held_root.get_parent() != socket:
			var parent := _held_root.get_parent()
			if parent != null:
				parent.remove_child(_held_root)
			socket.add_child(_held_root)
		_held_root.transform = Transform3D.IDENTITY
		return
	_held_root = Node3D.new()
	_held_root.name = "HeldItem"
	_held_root.visible = false
	socket.add_child(_held_root)


func _item_model_path(id: int) -> String:
	if id == AIR_ID:
		return ""
	if MaterialDB.has_method(&"model_path"):
		var from_db := str(MaterialDB.call(&"model_path", id))
		if not from_db.is_empty():
			return from_db
	var def := MaterialDB.get_def(id)
	return str(def.get("model", ""))


func _held_model(path: String, id: int) -> Node3D:
	if _held_models.has(path):
		var cached: Variant = _held_models[path]
		if cached is Node3D and is_instance_valid(cached):
			return cached as Node3D
		_held_models.erase(path)
	var loaded := _load_held_glb(path, id)
	if loaded == null:
		_held_failed[path] = true
		return null
	_held_models[path] = loaded
	return loaded


func _load_held_glb(path: String, id: int) -> Node3D:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_file(path, state)
	if err != OK:
		_warn_held_model(id, path, "append_from_file returned %s" % error_string(err))
		return null
	var generated := gltf.generate_scene(state)
	var model := generated as Node3D
	if model == null:
		if generated is Node:
			(generated as Node).free()
		_warn_held_model(id, path, "the scene root is not a Node3D")
		return null
	model.name = "HeldModel"
	var local := _collect_mesh_bounds(model, true)
	if not bool(local.get("found", false)):
		_warn_held_bounds(id, path, "the mesh has no bounds")
	else:
		var bounds: AABB = local["box"]
		var longest := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
		if longest <= 0.000001:
			_warn_held_bounds(id, path, "the mesh bounds are empty")
		elif longest > _HUGE_HELD:
			var fitted := _PALM_SPAN / longest
			model.scale = Vector3(fitted, fitted, fitted)
	_enable_prop_shadows(model)
	return model


func _converter_in_hand() -> bool:
	if not _hold_tool_mode():
		return false
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"equipment_slot"):
		return false
	var stack: Variant = inventory.call(&"equipment_slot", _equip_tool_index(inventory))
	if stack is not Dictionary:
		return false
	var slot: Dictionary = stack
	if int(slot.get("count", 0)) <= 0:
		return false
	return int(slot.get("id", AIR_ID)) == MaterialDB.ID_SURVIVAL_MATTER_CONVERTER


func _equip_tool_index(inventory: Node) -> int:
	if _equip_tool >= 0:
		return _equip_tool
	var script := inventory.get_script() as Script
	if script != null:
		var constants: Dictionary = script.get_script_constant_map()
		if constants.has("EQUIP_TOOL"):
			_equip_tool = int(constants["EQUIP_TOOL"])
			return _equip_tool
	_equip_tool = 1
	return _equip_tool


func _ensure_converter() -> void:
	var player := _player()
	if player == null:
		return
	var socket := _tool_socket_of(player)
	if socket == null:
		if _converter != null and is_instance_valid(_converter):
			_converter.visible = false
		_warn_tool_socket()
		return
	if _converter != null and is_instance_valid(_converter):
		if _converter.get_parent() != socket:
			var parent := _converter.get_parent()
			if parent != null:
				parent.remove_child(_converter)
			socket.add_child(_converter)
			_refresh_muzzle_from_model()
		_converter.transform = Transform3D.IDENTITY
		return
	_converter = Node3D.new()
	_converter.name = "MatterConverter"
	_converter.transform = Transform3D.IDENTITY
	_converter.visible = false
	if not _attach_converter_model():
		_attach_converter_boxes()
	socket.add_child(_converter)
	_refresh_muzzle_from_model()


## Socket pose holds the tool. The export origin is the pommel, nozzle +X after glTF Y-up.
func _attach_converter_model() -> bool:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_file(_CONVERTER_SCENE, state)
	if err != OK:
		_warn_converter_model("append_from_file returned %s" % error_string(err))
		return false
	var generated := gltf.generate_scene(state)
	var model := generated as Node3D
	if model == null:
		if generated is Node:
			(generated as Node).free()
		_warn_converter_model("the scene root is not a Node3D")
		return false
	model.name = "ConverterModel"
	_converter.add_child(model)
	var local := _collect_mesh_bounds(model, false)
	if not bool(local.get("found", false)):
		_drop_model(model)
		_warn_converter_model("the mesh has no bounds")
		return false
	var bounds: AABB = local["box"]
	var longest := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if longest <= 0.000001:
		_drop_model(model)
		_warn_converter_model("the mesh bounds are empty")
		return false
	_enable_prop_shadows(model)
	_muzzle_tip = Marker3D.new()
	_muzzle_tip.name = "MuzzleTip"
	_converter.add_child(_muzzle_tip)
	_refresh_muzzle_from_model()
	return true


func _attach_converter_boxes() -> void:
	var body := _tool_box(Vector3(0.03, 0.03, 0.06), _COLOR_METAL)
	body.name = "Body"
	body.position = Vector3(0.0, 0.0, -0.03)
	_converter.add_child(body)
	var grip := _tool_box(Vector3(0.022, 0.04, 0.022), _COLOR_BODY)
	grip.name = "Grip"
	grip.position = Vector3(0.0, -0.031, -0.008)
	_converter.add_child(grip)
	var muzzle := _tool_box(Vector3(0.023, 0.023, 0.04), _COLOR_PLASMA)
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0.0, 0.0, -0.08)
	_converter.add_child(muzzle)
	_muzzle_tip = Marker3D.new()
	_muzzle_tip.name = "MuzzleTip"
	_muzzle_tip.position = Vector3(0.0, 0.0, -0.102)
	_converter.add_child(_muzzle_tip)


func _refresh_muzzle_from_model() -> void:
	if _converter == null or not is_instance_valid(_converter) or _muzzle_tip == null:
		return
	var model := _converter.get_node_or_null(^"ConverterModel") as Node3D
	if model == null:
		return
	_muzzle_tip.position = _bore_in_parent(model)


func _drop_model(model: Node) -> void:
	if model.get_parent() != null:
		model.get_parent().remove_child(model)
	model.free()


func _warn_converter_model(reason: String) -> void:
	if _converter_model_warned:
		return
	_converter_model_warned = true
	var message := "MatterConverter model load: failed to load %s because %s. Keeping the box prop." % [_CONVERTER_SCENE, reason]
	push_warning(message)
	_GameLog.append_line(message)


func _warn_held_model(id: int, path: String, reason: String) -> void:
	var shown := path if not path.is_empty() else "(none)"
	var message := "HeldItem model load: failed to load %s for id %d because %s. Leaving the hand empty." % [shown, id, reason]
	push_warning(message)
	_GameLog.append_line(message)


func _warn_held_bounds(id: int, path: String, reason: String) -> void:
	var message := "HeldItem bounds: %s for id %d path %s. Keeping the loaded mesh." % [reason, id, path]
	push_warning(message)
	_GameLog.append_line(message)


func _warn_tool_socket() -> void:
	if _tool_socket_warned:
		return
	_tool_socket_warned = true
	var message := "HeldProp socket: ToolSocket.R is missing under the player. Hiding the converter."
	push_warning(message)
	_GameLog.append_line(message)


func _warn_hand_socket() -> void:
	if _hand_socket_warned:
		return
	_hand_socket_warned = true
	var message := "HeldProp socket: HandSocket.R is missing under the player. Leaving the hand empty."
	push_warning(message)
	_GameLog.append_line(message)


func _tool_socket_of(player: CharacterBody3D) -> Node3D:
	if is_instance_valid(_tool_socket) and _tool_socket.is_inside_tree():
		return _tool_socket
	_tool_socket = _socket_of(player, &"tool_socket", _TOOL_SOCKET_NAMES)
	return _tool_socket


func _hand_socket_of(player: CharacterBody3D) -> Node3D:
	if is_instance_valid(_hand_socket) and _hand_socket.is_inside_tree():
		return _hand_socket
	_hand_socket = _socket_of(player, &"hand_socket", _HAND_SOCKET_NAMES)
	return _hand_socket


func _socket_of(player: CharacterBody3D, method: StringName, names: PackedStringArray) -> Node3D:
	if player.has_method(method):
		var from_player: Variant = player.call(method)
		if from_player is Node3D and is_instance_valid(from_player):
			return from_player as Node3D
	for socket_name in names:
		var found := player.find_child(socket_name, true, false)
		if found is Node3D:
			return found as Node3D
	return null


func _collect_mesh_bounds(model: Node3D, include_root: bool) -> Dictionary:
	var into := {"found": false, "box": AABB()}
	_walk_bounds(model, Transform3D.IDENTITY, include_root, into)
	return into


func _walk_bounds(node: Node, parent: Transform3D, include_self: bool, into: Dictionary) -> void:
	var xform := parent
	if include_self and node is Node3D:
		xform = parent * (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			var part := _aabb_of_mesh(mesh.get_aabb(), xform)
			if not bool(into["found"]):
				into["box"] = part
				into["found"] = true
			else:
				into["box"] = (into["box"] as AABB).merge(part)
	for child in node.get_children():
		_walk_bounds(child, xform, true, into)


func _aabb_of_mesh(mesh_aabb: AABB, xform: Transform3D) -> AABB:
	var origin := mesh_aabb.position
	var size := mesh_aabb.size
	var box := AABB()
	var started := false
	for ix in 2:
		for iy in 2:
			for iz in 2:
				var point := xform * (origin + Vector3(size.x * float(ix), size.y * float(iy), size.z * float(iz)))
				if not started:
					box = AABB(point, Vector3.ZERO)
					started = true
				else:
					box = box.expand(point)
	return box


## Front of the nozzle: vertices at the greatest model-local X, then the fitted transform.
func _bore_in_parent(model: Node3D) -> Vector3:
	var scan := {"found": false, "max_x": -1.0e20}
	_walk_max_x(model, Transform3D.IDENTITY, false, scan)
	if not bool(scan["found"]):
		var placed := _collect_mesh_bounds(model, true)
		if bool(placed.get("found", false)):
			var box: AABB = placed["box"]
			var center := box.get_center()
			return Vector3(center.x, center.y, box.position.z)
		return Vector3(0.0, 0.0, -_CONVERTER_LENGTH * 0.5)
	var max_x: float = scan["max_x"]
	var front := {"sum": Vector3.ZERO, "count": 0}
	_walk_front(model, Transform3D.IDENTITY, false, max_x - 0.001, front)
	var count := int(front["count"])
	if count <= 0:
		return model.transform * Vector3(max_x, 0.0, 0.0)
	var sum: Vector3 = front["sum"]
	return model.transform * (sum / float(count))


func _walk_max_x(node: Node, parent: Transform3D, include_self: bool, scan: Dictionary) -> void:
	var xform := parent
	if include_self and node is Node3D:
		xform = parent * (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			for vertex in mesh.get_faces():
				var point: Vector3 = xform * vertex
				if not bool(scan["found"]) or point.x > float(scan["max_x"]):
					scan["max_x"] = point.x
					scan["found"] = true
	for child in node.get_children():
		_walk_max_x(child, xform, true, scan)


func _walk_front(node: Node, parent: Transform3D, include_self: bool, floor_x: float, front: Dictionary) -> void:
	var xform := parent
	if include_self and node is Node3D:
		xform = parent * (node as Node3D).transform
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		if mesh != null:
			for vertex in mesh.get_faces():
				var point: Vector3 = xform * vertex
				if point.x >= floor_x:
					var sum: Vector3 = front["sum"]
					front["sum"] = sum + point
					front["count"] = int(front["count"]) + 1
	for child in node.get_children():
		_walk_front(child, xform, true, floor_x, front)


func _enable_prop_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		var geom := node as GeometryInstance3D
		geom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for child in node.get_children():
		_enable_prop_shadows(child)


func _tool_box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mesh_instance.material_override = mat
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mesh_instance


func _game_events() -> Node:
	if is_instance_valid(_events):
		return _events
	_events = get_node_or_null(^"/root/GameEvents")
	return _events


func _player() -> CharacterBody3D:
	if is_instance_valid(_player_node) and _player_node.is_in_group(&"player"):
		return _player_node
	_player_node = null
	var node: Node = self
	while node != null:
		if node.is_in_group(&"player") and node is CharacterBody3D:
			_player_node = node as CharacterBody3D
			return _player_node
		node = node.get_parent()
	var tree := get_tree()
	if tree == null:
		return null
	_player_node = tree.get_first_node_in_group(&"player") as CharacterBody3D
	return _player_node


func _camera_of(player: CharacterBody3D) -> Camera3D:
	if is_instance_valid(_camera) and _camera.is_inside_tree():
		return _camera
	_camera = null
	if player.has_method(&"get_camera"):
		_camera = player.call(&"get_camera") as Camera3D
	else:
		_camera = player.get_node_or_null(^"Head/Camera3D") as Camera3D
	return _camera


func _controls_blocked(player: CharacterBody3D) -> bool:
	if "alive" in player and not bool(player.get(&"alive")):
		return true
	if player.has_method(&"is_input_locked"):
		return bool(player.call(&"is_input_locked"))
	return false


func _viewport_center(camera: Camera3D) -> Vector2:
	return camera.get_viewport().get_visible_rect().size * 0.5


func _cell_overlaps_player(cell: Vector3i, player: CharacterBody3D) -> bool:
	# Blocky voxel (x, y, z) occupies the unit cube [x, x+1] x [y, y+1] x [z, z+1].
	var cell_box := AABB(Vector3(cell), Vector3.ONE)
	return _player_aabb(player).intersects(cell_box)


func _player_aabb(player: CharacterBody3D) -> AABB:
	if not is_instance_valid(_player_shape) or _player_shape.get_parent() != player:
		_player_shape = player.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	var shape_node := _player_shape
	var radius := 0.35
	var height := 1.7
	var center := player.global_position
	if shape_node != null and shape_node.shape is CapsuleShape3D:
		var capsule := shape_node.shape as CapsuleShape3D
		radius = capsule.radius
		height = capsule.height
		center = shape_node.global_position
	var size := Vector3(radius * 2.0, height, radius * 2.0)
	return AABB(center - size * 0.5, size)
