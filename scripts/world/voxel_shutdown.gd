extends RefCounted
class_name VoxelShutdown
## Stops new voxel loads and waits until in-flight meshing can finish.
## VoxelTerrain applies finished meshes on the main thread. Freeing it, or
## quitting, while that work is queued deadlocks. Leave the terrain processing.
## Callers that paused the tree must unpause first: process_frame does not tick
## while the tree is paused, so this wait would never return.

const _WAIT_MSEC := 2000
const _SessionCache := preload("res://scripts/world/session_cache.gd")
const _VOXEL_CLASSES: Array[StringName] = [&"VoxelEngine", &"VoxelServer"]
const _STATS_METHODS: Array[StringName] = [
	&"get_stats",
	&"get_task_count",
	&"get_pending_task_count",
	&"get_threaded_task_count",
]


static func prepare_and_wait(tree: SceneTree, discard_session: bool = true) -> void:
	await _wait_until_idle(tree)
	# Quit and quit-to-menu reach this after the drain above.
	# Death respawn does not call this, so the session database stays.
	if discard_session:
		_SessionCache.discard_session()


static func _wait_until_idle(tree: SceneTree) -> void:
	var terrain := _find_terrain(tree)
	if terrain != null and &"automatic_loading_enabled" in terrain:
		terrain.set(&"automatic_loading_enabled", false)
	var stopped := _stop_viewers(tree)
	var draining := terrain != null or stopped > 0
	var engine := _voxel_engine()
	var started := Time.get_ticks_msec()
	# This signal fires before _process. The first resume lets the terrain
	# notice the stopped viewers. Samples start on the resume after that.
	await tree.process_frame
	if not is_instance_valid(tree):
		return
	var frames := 0
	var idle_streak := 0
	while true:
		await tree.process_frame
		if not is_instance_valid(tree):
			return
		frames += 1
		var elapsed := Time.get_ticks_msec() - started
		if elapsed >= _WAIT_MSEC:
			return
		if engine != null and is_instance_valid(engine):
			var count := _task_count(engine)
			if count < 0:
				engine = null
			elif count == 0:
				idle_streak += 1
				# Two finished frames with nothing queued. One empty sample can
				# land between a schedule and the next process.
				if idle_streak >= 2:
					return
			else:
				idle_streak = 0
			continue
		# No task counter. With a terrain still in the tree, give in-flight
		# meshes the rest of the budget. The old three-frame wait was not enough.
		# The main menu has nothing to drain, so a few frames is the whole wait.
		if not draining and frames >= 4:
			return


static func _find_terrain(tree: SceneTree) -> Node:
	var terrain := tree.get_first_node_in_group(&"voxel_terrain")
	if terrain != null:
		return terrain
	if tree.current_scene != null:
		var found := tree.current_scene.find_child("VoxelTerrain", true, false)
		if found != null:
			return found
	if tree.root == null:
		return null
	return tree.root.find_child("VoxelTerrain", true, false)


static func _stop_viewers(tree: SceneTree) -> int:
	if tree.root == null:
		return 0
	var stopped := 0
	var pending: Array[Node] = [tree.root]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node is VoxelViewer:
			var viewer := node as VoxelViewer
			viewer.view_distance = 0
			viewer.requires_visuals = false
			viewer.requires_collisions = false
			stopped += 1
		for child in node.get_children():
			pending.append(child)
	return stopped


static func _voxel_engine() -> Object:
	var engine_class := _voxel_class()
	if engine_class == &"":
		return null
	var listed := Engine.get_singleton_list()
	for entry in listed:
		var label := String(entry)
		if not label.to_lower().contains("voxel"):
			continue
		var singleton := Engine.get_singleton(StringName(label))
		if singleton != null and _stats_method(singleton) != &"":
			return singleton
	if not ClassDB.class_has_method(&"ClassDB", &"class_call_static"):
		return null
	if not _is_static_method(engine_class, &"get_singleton"):
		return null
	var fetched: Variant = ClassDB.call(&"class_call_static", engine_class, &"get_singleton")
	if fetched is Object and _stats_method(fetched) != &"":
		return fetched
	return null


static func _voxel_class() -> StringName:
	for engine_class in _VOXEL_CLASSES:
		if not ClassDB.class_exists(engine_class):
			continue
		for method_name in _STATS_METHODS:
			if ClassDB.class_has_method(engine_class, method_name):
				return engine_class
	return &""


static func _stats_method(engine: Object) -> StringName:
	for method_name in _STATS_METHODS:
		if engine.has_method(method_name):
			return method_name
	return &""


static func _task_count(engine: Object) -> int:
	var method := _stats_method(engine)
	if method == &"":
		return -1
	var stats: Variant = engine.call(method)
	if stats is int:
		return maxi(stats, 0)
	if stats is float:
		return maxi(int(stats), 0)
	if stats is Dictionary:
		var walked := _sum_task_numbers(stats)
		if walked.y == 0:
			return -1
		return walked.x
	return -1


# x is the task total. y is 1 when a task field was actually present.
static func _sum_task_numbers(value: Variant) -> Vector2i:
	var total := 0
	var found := 0
	if value is Dictionary:
		for key in value:
			var child: Variant = value[key]
			var name := str(key)
			if child is Dictionary:
				if name == "tasks":
					total += _sum_plain_numbers(child as Dictionary)
					found = 1
				else:
					var nested := _sum_task_numbers(child)
					total += nested.x
					found = maxi(found, nested.y)
			elif _is_task_count(name, child):
				total += maxi(int(child), 0)
				found = 1
	return Vector2i(total, found)


static func _sum_plain_numbers(value: Dictionary) -> int:
	var total := 0
	for key in value:
		var child: Variant = value[key]
		var name := str(key)
		if child is int or child is float:
			if "thread" in name:
				continue
			total += maxi(int(child), 0)
		elif child is Dictionary:
			total += _sum_plain_numbers(child as Dictionary)
	return total


static func _is_static_method(target: StringName, method: StringName) -> bool:
	# 32 is METHOD_FLAG_STATIC. Calling an instance method as static errors.
	for info in ClassDB.class_get_method_list(target, true):
		if str(info.get("name", "")) != str(method):
			continue
		return (int(info.get("flags", 0)) & 32) != 0
	return false


static func _is_task_count(name: String, child: Variant) -> bool:
	if not (child is int or child is float):
		return false
	if "thread" in name or "name" in name:
		return false
	return "task" in name
