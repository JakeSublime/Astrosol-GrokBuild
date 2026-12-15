extends Node
## Voxel backpack. One stored unit equals one mined voxel. Air is never stored.

signal changed

const AIR := 0
const REGOLITH := 1
const BASALT := 2
const ICE := 3
const IRON := 4
const COPPER := 5
const BAUXITE := 6
const SILICA := 10
const NICKEL := 11
const ILMENITE := 9

const HOTBAR_SIZE := 9

var _counts: Dictionary[int, int] = {}
var _hotbar: Array[int] = [
	REGOLITH, BASALT, ICE, IRON, COPPER, BAUXITE, SILICA, NICKEL, ILMENITE
]
var _selected_slot: int = 0


func _ready() -> void:
	add_to_group("inventory")
	add(REGOLITH, 8)
	add(ICE, 2)


func _unhandled_input(event: InputEvent) -> void:
	for slot in HOTBAR_SIZE:
		var action_name := "slot_%d" % (slot + 1)
		if not InputMap.has_action(action_name):
			continue
		if event.is_action_pressed(action_name):
			select_hotbar(slot)
			get_viewport().set_input_as_handled()
			return
	if InputMap.has_action("process_ice") and event.is_action_pressed("process_ice"):
		_process_ice()
		get_viewport().set_input_as_handled()


func add(id: int, amount: int) -> void:
	if id == AIR or amount <= 0:
		return
	_counts[id] = count(id) + amount
	changed.emit()


func try_consume(id: int, amount: int) -> bool:
	if id == AIR or amount <= 0:
		return false
	var have := count(id)
	if have < amount:
		return false
	var left := have - amount
	if left == 0:
		_counts.erase(id)
	else:
		_counts[id] = left
	changed.emit()
	return true


func count(id: int) -> int:
	return int(_counts.get(id, 0))


func selected_id() -> int:
	if _selected_slot < 0 or _selected_slot >= _hotbar.size():
		return AIR
	return _hotbar[_selected_slot]


func select_hotbar(index: int) -> void:
	if index < 0 or index >= _hotbar.size():
		return
	if _selected_slot == index:
		return
	_selected_slot = index
	changed.emit()


func hotbar_ids() -> Array:
	return _hotbar.duplicate()


func amounts_dict() -> Dictionary:
	return _counts.duplicate()


func _process_ice() -> void:
	if count(ICE) < 1 or not try_consume(ICE, 1):
		return
	var stats := get_tree().get_first_node_in_group("survival_stats")
	if stats != null and stats.has_method("restore_from_ice"):
		stats.call("restore_from_ice")
	changed.emit()
