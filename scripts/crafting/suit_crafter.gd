extends Node
## One suit-craft queue. Ingredients are taken when a job starts, not when it is queued.

signal changed

const _Recipes := preload("res://scripts/crafting/recipes.gd")

var _queue: Array[int] = []
var _active: bool = false
var _seconds_left: float = 0.0


func _ready() -> void:
	add_to_group(&"suit_crafter")


func _process(delta: float) -> void:
	if _queue.is_empty():
		return
	if not _active:
		if _try_start_front():
			changed.emit()
		else:
			return
	_drain_craft_energy(delta)
	_seconds_left -= delta
	if _seconds_left > 0.0:
		return
	_finish_front()


func queue_jobs(recipe_index: int, count: int) -> void:
	if count <= 0:
		return
	var recipes := _suit_recipes()
	if recipe_index < 0 or recipe_index >= recipes.size():
		return
	for _i in count:
		_queue.append(recipe_index)
	var started := false
	if not _active:
		started = _try_start_front()
	changed.emit()
	if started:
		changed.emit()


func seconds_left() -> float:
	if not _active:
		return 0.0
	return maxf(_seconds_left, 0.0)


func pending_of(recipe_index: int) -> int:
	var pending := 0
	for index in _queue:
		if index == recipe_index:
			pending += 1
	return pending


func status_text() -> String:
	if _queue.is_empty():
		return "Idle"
	if not _active:
		return "Waiting on materials"
	var recipes := _suit_recipes()
	var index := _queue[0]
	if index >= recipes.size():
		return "Waiting on materials"
	var title := str((recipes[index] as Dictionary).get("title", ""))
	return "%s  %.1f s" % [title, seconds_left()]


func _try_start_front() -> bool:
	if _active or _queue.is_empty():
		return false
	var recipes := _suit_recipes()
	var index := _queue[0]
	if index < 0 or index >= recipes.size():
		return false
	var recipe: Dictionary = recipes[index]
	var inputs: Dictionary = recipe.get("inputs", {})
	if not _consume_inputs(inputs):
		return false
	_active = true
	_seconds_left = float(recipe.get("seconds", 0.0))
	return true


func _finish_front() -> void:
	if _queue.is_empty():
		_active = false
		_seconds_left = 0.0
		return
	var index := _queue[0]
	_queue.pop_front()
	_active = false
	_seconds_left = 0.0
	_grant_outputs(index)
	var started := _try_start_front()
	changed.emit()
	if started:
		changed.emit()


func _grant_outputs(recipe_index: int) -> void:
	var recipes := _suit_recipes()
	if recipe_index < 0 or recipe_index >= recipes.size():
		return
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"add"):
		return
	var outputs: Dictionary = (recipes[recipe_index] as Dictionary).get("outputs", {})
	for key in outputs:
		var amount := int(outputs[key])
		if amount > 0:
			inventory.call(&"add", int(key), amount)


func _consume_inputs(inputs: Dictionary) -> bool:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"count") or not inventory.has_method(&"try_consume"):
		return false
	for key in inputs:
		var need := int(inputs[key])
		if need > 0 and int(inventory.call(&"count", int(key))) < need:
			return false
	var taken: Array[Vector2i] = []
	for key in inputs:
		var id := int(key)
		var need := int(inputs[key])
		if need <= 0:
			continue
		if not bool(inventory.call(&"try_consume", id, need)):
			for item in taken:
				inventory.call(&"add", item.x, item.y)
			return false
		taken.append(Vector2i(id, need))
	return true


func _drain_craft_energy(delta: float) -> void:
	var stats := _stats()
	if stats == null or not stats.has_method(&"drain_suit_energy"):
		return
	stats.call(&"drain_suit_energy", Balance.craft_energy_per_sec * delta)


func _suit_recipes() -> Array:
	return _Recipes.for_station("suit")


func _inventory() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(&"inventory")


func _stats() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(&"survival_stats")
