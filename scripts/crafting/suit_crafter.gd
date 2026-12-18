extends Node
## One suit-craft queue. Ingredients are taken when a job starts, not when it is queued.
## changed fires on queue, start, finish, pause, and resume. It does not fire every frame.

signal changed

const _Recipes := preload("res://scripts/crafting/recipes.gd")
const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

var _queue: Array[int] = []
var _active: bool = false
var _holding: bool = false
var _seconds_left: float = 0.0
var _inventory_node: Node
var _stats_node: Node


func _ready() -> void:
	add_to_group(&"suit_crafter")


func _process(delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_process_body(delta)
	_FrameSpikeLog.record_craft(float(Time.get_ticks_usec() - started_usec) / 1000.0)


func _process_body(delta: float) -> void:
	if _holding:
		_release_hold_if_fit()
		return
	if _queue.is_empty():
		return
	var started_now := false
	if not _active:
		var before := _queue.size()
		var started := _kick()
		started_now = started
		if started or _queue.size() != before:
			changed.emit()
		if not _active:
			return
	# Duration 0: the job that just started finishes on the following tick.
	# A job already running finishes on this tick. The backpack hold above still waits.
	if DevFlagsScript.instant_craft:
		_seconds_left = 0.0
		if started_now:
			return
	var spent := delta
	if _seconds_left < spent:
		spent = maxf(_seconds_left, 0.0)
	if spent > 0.0:
		_drain_craft_energy(spent)
	_seconds_left -= delta
	if _seconds_left > 0.0:
		return
	_seconds_left = 0.0
	_on_timer_done()


func queue_jobs(recipe_index: int, count: int) -> void:
	if count <= 0:
		return
	var recipes := _suit_recipes()
	if recipe_index < 0 or recipe_index >= recipes.size():
		return
	var room := queue_slots() - _queue.size()
	if room <= 0:
		return
	var added := mini(count, room)
	for _i in added:
		_queue.append(recipe_index)
	var started := false
	if not _active and not _holding:
		started = _kick()
	changed.emit()
	if started:
		changed.emit()


func queue_slots() -> int:
	return maxi(Balance.craft_queue_slots, 0)


## One entry per distinct recipe, in the order that recipe first appears.
## count is how many of that recipe are queued, including a job waiting on backpack space.
func queue_icons() -> Array:
	var order: Array[int] = []
	var totals: Dictionary = {}
	for recipe_index in _queue:
		var index := int(recipe_index)
		if not totals.has(index):
			order.append(index)
			totals[index] = 0
		totals[index] = int(totals[index]) + 1
	var icons: Array = []
	for index in order:
		icons.append({"recipe_index": index, "count": int(totals[index])})
	return icons


func holding_output() -> bool:
	return _holding


func max_queueable(recipe_index: int) -> int:
	var free := queue_slots() - _queue.size()
	if free <= 0:
		return 0
	var recipe := _recipe(recipe_index)
	if recipe.is_empty():
		return 0
	var inputs: Dictionary = recipe.get("inputs", {})
	var committed := _committed_inputs()
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"count"):
		return 0
	var payable := free
	for key in inputs:
		var need := int(inputs[key])
		if need <= 0:
			continue
		var have := int(inventory.call(&"count", int(key))) - int(committed.get(int(key), 0))
		if have < 0:
			have = 0
		payable = mini(payable, int(float(have) / float(need)))
	return maxi(payable, 0)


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
	if _queue.is_empty() or (not _active and not _holding):
		return "Idle"
	var title := _recipe_title(_queue[0])
	if title.is_empty():
		return "Idle"
	return "%s  %.1f s" % [title, seconds_left()]


func _kick() -> bool:
	if _active or _holding or _queue.is_empty():
		return false
	if not _can_pay(_queue[0]):
		var kept: Array[int] = []
		for index in _queue:
			if _can_pay(index):
				kept.append(index)
		_queue.clear()
		_queue.append_array(kept)
	if _queue.is_empty() or not _can_pay(_queue[0]):
		return false
	return _start_front()


func _start_front() -> bool:
	if _active or _holding or _queue.is_empty():
		return false
	var recipe := _recipe(_queue[0])
	if recipe.is_empty():
		_queue.pop_front()
		return _kick()
	if not _consume_inputs(recipe.get("inputs", {})):
		return false
	_active = true
	_holding = false
	_seconds_left = 0.0 if DevFlagsScript.instant_craft else float(recipe.get("seconds", 0.0))
	return true


func _on_timer_done() -> void:
	_active = false
	_seconds_left = 0.0
	if _queue.is_empty():
		_holding = false
		return
	if not _outputs_fit(_queue[0]):
		if not _holding:
			_holding = true
			changed.emit()
		return
	_deliver_front()


func _release_hold_if_fit() -> void:
	if not _holding or _queue.is_empty():
		_holding = false
		return
	if not _outputs_fit(_queue[0]):
		return
	_deliver_front()


func _deliver_front() -> void:
	if _queue.is_empty():
		_holding = false
		_active = false
		_seconds_left = 0.0
		return
	var index := _queue[0]
	_grant_outputs(index)
	_queue.pop_front()
	_holding = false
	_active = false
	_seconds_left = 0.0
	var started := _kick()
	changed.emit()
	if started:
		changed.emit()


func _outputs_fit(recipe_index: int) -> bool:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"can_add") or not inventory.has_method(&"count") or not inventory.has_method(&"free_slots"):
		return false
	var slots_left := int(inventory.call(&"free_slots"))
	var reserved: Dictionary = {}
	var outputs := _outputs_of(recipe_index)
	for key in outputs:
		var amount := int(outputs[key])
		if amount <= 0:
			continue
		var id := int(key)
		if int(inventory.call(&"count", id)) > 0 or reserved.has(id):
			continue
		# can_add is true for a new id whenever any slot is free. Count slots across this delivery too.
		if slots_left <= 0 or not bool(inventory.call(&"can_add", id, amount)):
			return false
		reserved[id] = true
		slots_left -= 1
	return true


func _grant_outputs(recipe_index: int) -> void:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"add"):
		return
	var outputs := _outputs_of(recipe_index)
	for key in outputs:
		var amount := int(outputs[key])
		if amount > 0:
			inventory.call(&"add", int(key), amount)


func _outputs_of(recipe_index: int) -> Dictionary:
	var recipe := _recipe(recipe_index)
	var outputs: Variant = recipe.get("outputs", {})
	if outputs is Dictionary:
		return outputs
	return {}


func _recipe(recipe_index: int) -> Dictionary:
	var recipes := _suit_recipes()
	if recipe_index < 0 or recipe_index >= recipes.size():
		return {}
	return recipes[recipe_index]


func _recipe_title(recipe_index: int) -> String:
	return str(_recipe(recipe_index).get("title", ""))


func _can_pay(recipe_index: int) -> bool:
	var recipe := _recipe(recipe_index)
	if recipe.is_empty():
		return false
	return _has_inputs(recipe.get("inputs", {}))


func _has_inputs(inputs: Dictionary) -> bool:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"count"):
		return false
	for key in inputs:
		var need := int(inputs[key])
		if need > 0 and int(inventory.call(&"count", int(key))) < need:
			return false
	return true


func _committed_inputs() -> Dictionary:
	var totals: Dictionary = {}
	var start_i := 0
	if _active or _holding:
		start_i = 1
	for i in range(start_i, _queue.size()):
		var inputs: Dictionary = _recipe(_queue[i]).get("inputs", {})
		for key in inputs:
			var need := int(inputs[key])
			if need <= 0:
				continue
			var id := int(key)
			totals[id] = int(totals.get(id, 0)) + need
	return totals


func _consume_inputs(inputs: Dictionary) -> bool:
	var inventory := _inventory()
	if inventory == null or not inventory.has_method(&"count") or not inventory.has_method(&"try_consume"):
		return false
	if not _has_inputs(inputs):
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
	if is_instance_valid(_inventory_node) and _inventory_node.is_in_group(&"inventory"):
		return _inventory_node
	_inventory_node = null
	var tree := get_tree()
	if tree == null:
		return null
	_inventory_node = tree.get_first_node_in_group(&"inventory")
	return _inventory_node


func _stats() -> Node:
	if is_instance_valid(_stats_node) and _stats_node.is_in_group(&"survival_stats"):
		return _stats_node
	_stats_node = null
	var tree := get_tree()
	if tree == null:
		return null
	_stats_node = tree.get_first_node_in_group(&"survival_stats")
	return _stats_node
