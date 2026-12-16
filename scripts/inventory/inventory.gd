extends Node
## Voxel backpack. One stored unit equals one mined voxel. Air is never stored.
## One stack per material id, capped by Balance.backpack_slots.
## Hotbar slots are shortcuts into this backpack, not a second stack.

signal changed

const AIR := 0
const HOTBAR_SIZE := 9

var _counts: Dictionary[int, int] = {}
var _hotbar: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
var _selected_slot: int = 0


func _ready() -> void:
	add_to_group("inventory")
	add(MaterialDB.ID_OXYGEN, 1)
	add(MaterialDB.ID_WATER, 1)
	add(MaterialDB.ID_BASIC_SUIT_RECHARGER, 1)
	add(MaterialDB.ID_EMERGENCY_RATION, 3)
	assign_hotbar(0, MaterialDB.ID_OXYGEN)
	assign_hotbar(1, MaterialDB.ID_WATER)
	assign_hotbar(2, MaterialDB.ID_BASIC_SUIT_RECHARGER)
	assign_hotbar(3, MaterialDB.ID_EMERGENCY_RATION)
	select_hotbar(0)


func _unhandled_input(event: InputEvent) -> void:
	if _menu_blocks_hotbar():
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var wheel := (event as InputEventMouseButton).button_index
		if wheel == MOUSE_BUTTON_WHEEL_UP:
			_step_hotbar(-1)
			_mark_input_handled()
			return
		if wheel == MOUSE_BUTTON_WHEEL_DOWN:
			_step_hotbar(1)
			_mark_input_handled()
			return
	for slot in HOTBAR_SIZE:
		var action_name := "slot_%d" % (slot + 1)
		if not InputMap.has_action(action_name):
			continue
		if event.is_action_pressed(action_name):
			select_hotbar(slot)
			_mark_input_handled()
			return


func can_add(id: int, amount: int) -> bool:
	if id == AIR or id == MaterialDB.ID_BEDROCK or amount <= 0:
		return false
	if _counts.has(id):
		return true
	return _counts.size() < Balance.backpack_slots


func add(id: int, amount: int) -> void:
	if not can_add(id, amount):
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
	if count(id) <= 0:
		_blank_hotbar_slots(id)
	changed.emit()
	return true


func count(id: int) -> int:
	return int(_counts.get(id, 0))


func selected_id() -> int:
	if _selected_slot < 0 or _selected_slot >= _hotbar.size():
		return AIR
	var id := _hotbar[_selected_slot]
	if id == AIR or count(id) <= 0:
		return AIR
	return id


func selected_slot() -> int:
	return _selected_slot


func select_hotbar(index: int) -> void:
	if _menu_blocks_hotbar():
		return
	if index < 0 or index >= _hotbar.size():
		return
	if _selected_slot == index:
		return
	_selected_slot = index
	changed.emit()


func assign_hotbar(index: int, id: int) -> void:
	if index < 0 or index >= _hotbar.size():
		return
	if id < 0:
		id = AIR
	if id != AIR and count(id) <= 0:
		id = AIR
	if _hotbar[index] == id:
		return
	_hotbar[index] = id
	changed.emit()


## Bind a held material onto a hotbar slot and select it. Overrides any existing
## shortcut. Returns false when the backpack does not hold that id.
func bind_hotbar(index: int, id: int) -> bool:
	if index < 0 or index >= _hotbar.size():
		return false
	if id == AIR or count(id) <= 0:
		return false
	assign_hotbar(index, id)
	select_hotbar(index)
	return true


func clear_hotbar_slot(index: int) -> void:
	assign_hotbar(index, AIR)


func hotbar_ids() -> Array:
	return _hotbar.duplicate()


func amounts_dict() -> Dictionary:
	return _counts.duplicate()


func _step_hotbar(direction: int) -> void:
	var size := _hotbar.size()
	if size <= 0:
		return
	var next := (_selected_slot + direction) % size
	if next < 0:
		next += size
	select_hotbar(next)


func _blank_hotbar_slots(id: int) -> bool:
	var cleared := false
	for i in _hotbar.size():
		if _hotbar[i] == id:
			_hotbar[i] = AIR
			cleared = true
	return cleared


func _menu_blocks_hotbar() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for node in tree.get_nodes_in_group(&"game_hud"):
		if node.has_method(&"menu_blocks_hotbar") and bool(node.call(&"menu_blocks_hotbar")):
			return true
	return false


func _mark_input_handled() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.set_input_as_handled()
