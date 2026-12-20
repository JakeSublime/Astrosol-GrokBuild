extends Node

## Block edit along the camera ray. VoxelTool.raycast hit fields used: position, previous_position (Vector3i).
## Mining holds on one cell until base_seconds * converter_multiplier elapse, then spends energy once.
## Placing is instant, costs half of that block's mine energy, and waits place_cooldown.
## The converter is the equipment model on the camera, lower right. The ribbon starts at the muzzle tip
## and ends on the camera center ray (the hit face, or a short miss distance).
## A thin unshaded outline sits on the aimed face only, a few pixels proud of that face.

const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")

const REACH: float = 6.0
const AIR_ID: int = 0
const PLACE_RIBBON_SEC := 0.18
const MISS_RIBBON_DISTANCE := 2.0
const _NO_CELL := Vector3i(2147483647, 2147483647, 2147483647)
# Icon colors from item_icon._draw_converter. +X right, -Y down, -Z forward (muzzle).
# Far enough down and right that the body only clips the bottom-right of a 75° view.
const _HAND_POS := Vector3(0.16, -0.07, -0.13)
const _INSTANT_MINE_GAP := 0.1
const _FACE_PROUD := 0.02
const _FACE_LINE := 0.02
const _FACE_COLOR := Color(0.95, 0.98, 1.0, 1.0)
const _COLOR_METAL := Color(0.7, 0.74, 0.76, 1)
const _COLOR_BODY := Color(0.22, 0.24, 0.27, 1)
const _COLOR_PLASMA := Color(0.4, 0.86, 1.0, 1)
const _CONVERTER_SCENE := "res://assets/art/equipment/matter converter/matter_converter.glb"
const _CONVERTER_LENGTH := 0.12
const _LOG_PATH := "res://temp/game.log"

var _place_wait: float = 0.0
var _instant_mine_wait: float = 0.0
var _discovered: Dictionary[int, bool] = {}
var _item_use_latched: bool = false
var _mine_cell: Vector3i = _NO_CELL
var _mine_progress: float = 0.0
var _ribbon: MeshInstance3D
var _ribbon_mesh: ImmediateMesh
var _ribbon_mat: StandardMaterial3D
var _ribbon_until: float = 0.0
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
	_sync_converter(camera)
	if player == null or camera == null or _controls_blocked(player):
		_clear_mine_progress()
		_ribbon_until = 0.0
		_hide_ribbon()
		_hide_face_outline()
		_set_converter_loop(false)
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
		_hide_ribbon()
		var mining_held := Input.is_action_pressed(&"mine")
		var using_item_early := mining_held and _use_hotbar_item_instead_of_mining()
		_set_converter_loop(mining_held and _converter_in_hand() and not using_item_early)
		return
	if hit == null:
		_hide_face_outline()
	else:
		_show_face_outline(hit)

	var using_item := mining and _use_hotbar_item_instead_of_mining()
	# Loop while the equipped converter is held and the mine button is down.
	_set_converter_loop(mining and _converter_in_hand() and not using_item)
	if using_item:
		_clear_mine_progress()
		_hide_ribbon()
		return

	var placing := Input.is_action_pressed(&"place")
	if not mining and not placing:
		_finish_ribbon(now, hit, true)
		return

	var multiplier := _tool_multiplier()
	if multiplier <= 0.0 or tool == null:
		_clear_mine_progress()
		_finish_ribbon(now, hit, true)
		return

	if hit == null:
		if mining:
			_clear_mine_progress()
		_draw_ribbon(camera, hit, true)
		return

	if mining:
		_advance_mine(tool, hit, delta, multiplier)
	elif placing and _place_wait <= 0.0 and _place(tool, hit, player):
		_place_wait = Balance.place_cooldown
		_ribbon_until = now + PLACE_RIBBON_SEC

	_draw_ribbon(camera, hit, true)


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


func _finish_ribbon(now: float, known_hit: VoxelRaycastResult = null, ray_done: bool = false) -> void:
	if now < _ribbon_until:
		var player := _player()
		if player != null:
			var camera := _camera_of(player)
			if camera != null:
				_draw_ribbon(camera, known_hit, ray_done)
				return
	_hide_ribbon()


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


func _draw_ribbon(camera: Camera3D, known_hit: VoxelRaycastResult = null, ray_done: bool = false) -> void:
	_ensure_ribbon(camera)
	_ensure_converter(camera)
	if _converter == null or not _converter.visible or _muzzle_tip == null:
		_hide_ribbon()
		return
	# Muzzle tip, not the camera origin. The end stays on the crosshair ray.
	var local_from := camera.global_transform.affine_inverse() * _muzzle_tip.global_position
	var center := _viewport_center(camera)
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	if direction.length_squared() < 0.000001:
		_hide_ribbon()
		return
	direction = direction.normalized()
	var end := origin + direction * MISS_RIBBON_DISTANCE
	var hit := known_hit
	if not ray_done:
		var tool := _voxel_tool()
		if tool != null:
			if not _area_loaded(tool, origin, direction):
				_hide_ribbon()
				return
			hit = tool.raycast(origin, direction, REACH)
	if hit != null:
		var t := _entry_distance(origin, direction, hit)
		if t >= 0.0:
			# A hair short of the face so the tip does not fight the block depth.
			end = origin + direction * maxf(t - 0.02, 0.05)
	var local_to := camera.global_transform.affine_inverse() * end
	var beam := local_to - local_from
	var length := beam.length()
	# The face has to sit past the muzzle. A closer hit would draw the beam backward.
	if length < 0.02 or local_to.z > local_from.z - 0.01:
		_hide_ribbon()
		return
	var dir := beam / length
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
	if _ribbon != null and is_instance_valid(_ribbon):
		_ribbon.visible = false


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


func _sync_converter(camera: Camera3D) -> void:
	if camera == null:
		if _converter != null and is_instance_valid(_converter):
			_converter.visible = false
		return
	_ensure_converter(camera)
	if _converter.position != _HAND_POS:
		_converter.position = _HAND_POS
	var in_hand := _converter_in_hand()
	if _converter.visible != in_hand:
		_converter.visible = in_hand


func _converter_in_hand() -> bool:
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


func _ensure_converter(camera: Camera3D) -> void:
	if _converter != null and is_instance_valid(_converter):
		if _converter.get_parent() != camera:
			var parent := _converter.get_parent()
			if parent != null:
				parent.remove_child(_converter)
			camera.add_child(_converter)
		return
	_converter = Node3D.new()
	_converter.name = "MatterConverter"
	_converter.position = _HAND_POS
	_converter.visible = false
	if not _attach_converter_model():
		_attach_converter_boxes()
	camera.add_child(_converter)


## glTF nozzle is +X and up is +Y. Yaw +90 points the nozzle down the camera -Z.
## The export origin is the pommel, so the fitted mesh is recentered on X and Y and the grip hangs -Y.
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
	var fitted := _CONVERTER_LENGTH / longest
	model.rotation = Vector3(0.0, PI * 0.5, 0.0)
	model.scale = Vector3(fitted, fitted, fitted)
	var placed := _collect_mesh_bounds(model, true)
	if bool(placed.get("found", false)):
		var box: AABB = placed["box"]
		var center := box.get_center()
		model.position.x -= center.x
		model.position.y -= center.y
	_silence_shadows(model)
	_muzzle_tip = Marker3D.new()
	_muzzle_tip.name = "MuzzleTip"
	_muzzle_tip.position = _bore_in_parent(model)
	_converter.add_child(_muzzle_tip)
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
	var file := FileAccess.open(_LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(_LOG_PATH, FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()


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


func _silence_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		var geom := node as GeometryInstance3D
		geom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		geom.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	for child in node.get_children():
		_silence_shadows(child)


func _tool_box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mesh_instance.material_override = mat
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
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
