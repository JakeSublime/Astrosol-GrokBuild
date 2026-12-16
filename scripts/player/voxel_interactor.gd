extends Node

## Block edit along the camera ray. VoxelTool.raycast hit fields used: position, previous_position (Vector3i).

const REACH: float = 6.0
const EDITS_PER_SECOND: float = 5.0
const AIR_ID: int = 0

var _cooldown: float = 0.0
var _discovered: Dictionary[int, bool] = {}
var _item_use_latched: bool = false


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)
	if not Input.is_action_pressed(&"mine"):
		_item_use_latched = false

	var player := _player()
	if player == null or _controls_blocked(player):
		return

	var mining := Input.is_action_pressed(&"mine")
	var placing := Input.is_action_pressed(&"place")
	if not mining and not placing:
		return
	if mining and _use_hotbar_item_instead_of_mining():
		return
	if _cooldown > 0.0:
		return

	var camera := _camera_of(player)
	if camera == null:
		return
	var tool := _voxel_tool()
	if tool == null:
		return

	var center := _viewport_center(camera)
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	var hit: VoxelRaycastResult = tool.raycast(origin, direction, REACH)
	if hit == null:
		return

	var edited := false
	if mining:
		edited = _mine(tool, hit, player)
	elif placing:
		edited = _place(tool, hit, player)
	if edited:
		_cooldown = 1.0 / EDITS_PER_SECOND


func _mine(tool: VoxelTool, hit: VoxelRaycastResult, _player_body: CharacterBody3D) -> bool:
	var id := int(tool.get_voxel(hit.position))
	if not _can_remove(id):
		return false
	# A mine always costs twice a place. There is no separate mine price.
	var cost := Balance.place_energy_cost * 2.0
	if not _has_suit_energy(cost):
		return false
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"can_add") or not inventory.has_method(&"add"):
		return false
	if not bool(inventory.call(&"can_add", id, 1)):
		return false
	tool.set_voxel(hit.position, AIR_ID)
	_spend_suit_energy(cost)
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
	var cost := Balance.place_energy_cost
	if not _has_suit_energy(cost):
		return false
	if not bool(inventory.call(&"try_consume", selected, 1)):
		return false
	tool.set_voxel(target, selected)
	_spend_suit_energy(cost)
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
	if inventory == null or not inventory.has_method(&"selected_id") or not inventory.has_method(&"try_consume"):
		return
	var selected := int(inventory.call(&"selected_id"))
	if kind.is_empty() or MaterialDB.hotbar_use(selected) != kind:
		return
	if not bool(inventory.call(&"try_consume", selected, 1)):
		return
	var stats := _survival_stats()
	if stats != null and stats.has_method(&"apply_item_use"):
		stats.call(&"apply_item_use", kind)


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


func _spend_suit_energy(cost: float) -> void:
	var stats := _survival_stats()
	if stats != null and stats.has_method(&"try_spend_energy"):
		stats.call(&"try_spend_energy", cost)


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
