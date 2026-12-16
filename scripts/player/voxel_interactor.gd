extends Node

## Block edit along the camera ray. VoxelTool.raycast hit fields used: position, previous_position (Vector3i).
## Mining holds on one cell until base_seconds * converter_multiplier elapse, then spends energy once.
## Placing is instant, costs half of that block's mine energy, and waits place_cooldown.

const REACH: float = 6.0
const AIR_ID: int = 0
const PLACE_RIBBON_SEC := 0.18
const _NO_CELL := Vector3i(2147483647, 2147483647, 2147483647)

var _place_wait: float = 0.0
var _discovered: Dictionary[int, bool] = {}
var _item_use_latched: bool = false
var _mine_cell: Vector3i = _NO_CELL
var _mine_progress: float = 0.0
var _ribbon: MeshInstance3D
var _ribbon_mesh: ImmediateMesh
var _ribbon_mat: StandardMaterial3D
var _ribbon_hit: Vector3 = Vector3.ZERO
var _ribbon_mining: bool = false
var _ribbon_until: float = 0.0


func _physics_process(delta: float) -> void:
	if _place_wait > 0.0:
		_place_wait = maxf(0.0, _place_wait - delta)
	var now := float(Time.get_ticks_msec()) / 1000.0
	var mining := Input.is_action_pressed(&"mine")
	if not mining:
		_item_use_latched = false
		_clear_mine_progress()
	_ribbon_mining = false

	var player := _player()
	if player == null or _controls_blocked(player):
		_clear_mine_progress()
		_ribbon_until = 0.0
		_hide_ribbon()
		return

	var placing := Input.is_action_pressed(&"place")
	if mining and _use_hotbar_item_instead_of_mining():
		_clear_mine_progress()
		_hide_ribbon()
		return
	if not mining and not placing:
		_finish_ribbon(now)
		return

	var multiplier := _tool_multiplier()
	if multiplier <= 0.0:
		_clear_mine_progress()
		_finish_ribbon(now)
		return

	var camera := _camera_of(player)
	var tool := _voxel_tool()
	if camera == null or tool == null:
		_clear_mine_progress()
		_finish_ribbon(now)
		return

	var center := _viewport_center(camera)
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	var hit: VoxelRaycastResult = tool.raycast(origin, direction, REACH)
	if hit == null:
		if mining:
			_clear_mine_progress()
		_finish_ribbon(now)
		return

	if mining:
		if _advance_mine(tool, hit, delta, multiplier):
			_ribbon_hit = _face_point(hit)
			_ribbon_mining = true
	elif placing and _place_wait <= 0.0 and _place(tool, hit, player):
		_place_wait = Balance.place_cooldown
		_ribbon_hit = _face_point(hit)
		_ribbon_until = now + PLACE_RIBBON_SEC

	if _ribbon_mining or now < _ribbon_until:
		_draw_ribbon(camera)
	else:
		_hide_ribbon()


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
		stats.call(&"apply_item_use", kind)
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
	_mine_progress += delta
	if _mine_progress >= need:
		_mine_progress = need
		if _finish_mine(tool, hit, id):
			_clear_mine_progress()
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
	var events := get_node_or_null(^"/root/GameEvents")
	if events != null and events.has_signal(&"block_placed"):
		events.emit_signal(&"block_placed", selected)
	return true


func _can_remove(id: int) -> bool:
	if id == AIR_ID:
		return false
	# Bedrock is a floor, not a resource. Mining it changes nothing and adds nothing.
	return id != MaterialDB.ID_BEDROCK


func _emit_mined(id: int) -> void:
	if get_node_or_null("/root/GameEvents") == null:
		return
	if not _discovered.has(id):
		_discovered[id] = true
		GameEvents.material_discovered.emit(id)
	GameEvents.mined.emit(id)


func _voxel_tool() -> VoxelTool:
	var terrain := get_tree().get_first_node_in_group(&"voxel_terrain")
	if terrain == null or not terrain.has_method(&"get_voxel_tool"):
		return null
	var tool: VoxelTool = terrain.call(&"get_voxel_tool")
	if tool == null:
		return null
	tool.channel = VoxelBuffer.CHANNEL_TYPE
	return tool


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
	return get_tree().get_first_node_in_group(&"inventory")


func _survival_stats() -> Node:
	return get_tree().get_first_node_in_group(&"survival_stats")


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


func _finish_ribbon(now: float) -> void:
	if _ribbon_mining or now < _ribbon_until:
		var player := _player()
		if player != null:
			var camera := _camera_of(player)
			if camera != null:
				_draw_ribbon(camera)
				return
	_hide_ribbon()


func _face_point(hit: VoxelRaycastResult) -> Vector3:
	var delta := Vector3(hit.position - hit.previous_position)
	var center := Vector3(hit.position) + Vector3(0.5, 0.5, 0.5)
	if delta.length_squared() < 0.01:
		return center
	return center - delta.normalized() * 0.5


func _ensure_ribbon(camera: Camera3D) -> void:
	if _ribbon != null and is_instance_valid(_ribbon):
		if _ribbon.get_parent() != camera:
			var parent := _ribbon.get_parent()
			if parent != null:
				parent.remove_child(_ribbon)
			camera.add_child(_ribbon)
		return
	_ribbon_mesh = ImmediateMesh.new()
	_ribbon_mat = StandardMaterial3D.new()
	_ribbon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ribbon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ribbon_mat.vertex_color_use_as_albedo = true
	_ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ribbon_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_ribbon = MeshInstance3D.new()
	_ribbon.name = "PlasmaRibbon"
	_ribbon.mesh = _ribbon_mesh
	_ribbon.material_override = _ribbon_mat
	_ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ribbon.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_ribbon.extra_cull_margin = 8.0
	camera.add_child(_ribbon)


func _draw_ribbon(camera: Camera3D) -> void:
	_ensure_ribbon(camera)
	var local_from := Vector3(0.0, 0.0, -0.28)
	var local_to := camera.global_transform.affine_inverse() * _ribbon_hit
	var beam := local_to - local_from
	var length := beam.length()
	if length < 0.08 or local_to.z > -0.05:
		_hide_ribbon()
		return
	var dir := beam / length
	# Stop just short of the face so the tip does not fight the block depth.
	local_to = local_from + dir * maxf(length - 0.04, 0.05)
	var view := Vector3(0.0, 0.0, -1.0)
	var side := dir.cross(view)
	if side.length_squared() < 0.0001:
		side = Vector3.UP.cross(view)
	side = side.normalized()
	var time := float(Time.get_ticks_msec()) / 1000.0
	_ribbon_mesh.clear_surfaces()
	_add_ribbon_strip(local_from, local_to, side, 0.02, time, 0.22)
	_add_ribbon_strip(local_from, local_to, side, 0.007, time, 0.55)
	_ribbon.visible = true


func _add_ribbon_strip(from: Vector3, to: Vector3, side: Vector3, width: float, time: float, alpha_scale: float) -> void:
	var segments := 28
	_ribbon_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _ribbon_mat)
	for i in segments + 1:
		var t := float(i) / float(segments)
		var point := from.lerp(to, t)
		var band := fposmod(t * 5.0 - time * 3.5, 1.0)
		var pulse := 1.0 - clampf(band / 0.55, 0.0, 1.0)
		var alpha := (0.18 + 0.82 * pulse) * alpha_scale
		var color := Color(0.45, 0.86, 1.0, alpha).lerp(Color(0.9, 0.97, 1.0, alpha), pulse)
		_ribbon_mesh.surface_set_color(color)
		_ribbon_mesh.surface_add_vertex(point + side * width)
		_ribbon_mesh.surface_set_color(color)
		_ribbon_mesh.surface_add_vertex(point - side * width)
	_ribbon_mesh.surface_end()


func _hide_ribbon() -> void:
	_ribbon_mining = false
	if _ribbon != null and is_instance_valid(_ribbon):
		_ribbon.visible = false


func _player() -> CharacterBody3D:
	var node: Node = self
	while node != null:
		if node.is_in_group(&"player") and node is CharacterBody3D:
			return node as CharacterBody3D
		node = node.get_parent()
	var grouped := get_tree().get_first_node_in_group(&"player")
	return grouped as CharacterBody3D


func _camera_of(player: CharacterBody3D) -> Camera3D:
	if player.has_method(&"get_camera"):
		return player.call(&"get_camera") as Camera3D
	return player.get_node_or_null(^"Head/Camera3D") as Camera3D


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
	var shape_node := player.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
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
