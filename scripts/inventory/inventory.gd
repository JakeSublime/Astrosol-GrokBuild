extends Node
## Voxel backpack. One stored unit equals one mined voxel. Air is never stored.
## Balance.backpack_slots ordered cells. Each cell is an id and a count. Empty cells stay put.
## The same id always stacks into the cell that already holds it. A new id needs an empty cell.
## Hotbar slots are shortcuts into the backpack, not a second stack.
## Equipment is separate: suit, matter converter, and three upgrade cells.

signal changed

const AIR := 0
const HOTBAR_SIZE := 9
const EQUIP_COUNT := 5
const EQUIP_SUIT := 0
const EQUIP_TOOL := 1
const EQUIP_UPGRADE_0 := 2
const EQUIP_UPGRADE_1 := 3
const EQUIP_UPGRADE_2 := 4

var _slots: Array = []
var _equip: Array = []
var _hotbar: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
var _selected_slot: int = 0
var _hud: Node


func _ready() -> void:
	add_to_group("inventory")
	_reset_storage()
	add(MaterialDB.ID_OXYGEN, 1)
	add(MaterialDB.ID_WATER, 1)
	add(MaterialDB.ID_BASIC_SUIT_RECHARGER, 1)
	add(MaterialDB.ID_EMERGENCY_RATION, 3)
	_equip[EQUIP_SUIT] = {"id": MaterialDB.ID_SURVIVAL_SUIT, "count": 1}
	_equip[EQUIP_TOOL] = {"id": MaterialDB.ID_SURVIVAL_MATTER_CONVERTER, "count": 1}
	changed.emit()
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
	if count(id) > 0:
		return true
	return _first_empty() >= 0


func add(id: int, amount: int) -> void:
	if not can_add(id, amount):
		return
	var index := _index_of(id)
	if index < 0:
		index = _first_empty()
	if index < 0:
		return
	var stack: Dictionary = _slots[index]
	var next := amount
	if int(stack.get("id", AIR)) == id:
		next += int(stack.get("count", 0))
	_slots[index] = {"id": id, "count": next}
	changed.emit()


func try_consume(id: int, amount: int) -> bool:
	if id == AIR or amount <= 0:
		return false
	var have := count(id)
	if have < amount:
		return false
	var left := have - amount
	var index := _index_of(id)
	if index < 0:
		return false
	if left <= 0:
		_slots[index] = _empty_slot()
		_blank_hotbar_slots(id)
	else:
		_slots[index] = {"id": id, "count": left}
	changed.emit()
	return true


func count(id: int) -> int:
	if id == AIR:
		return 0
	var total := 0
	for stack in _slots:
		if int(stack.get("id", AIR)) == id:
			total += int(stack.get("count", 0))
	return total


func free_slots() -> int:
	var free := 0
	for stack in _slots:
		if int(stack.get("id", AIR)) == AIR or int(stack.get("count", 0)) <= 0:
			free += 1
	return free


func backpack_capacity() -> int:
	return _slots.size()


func backpack_slot(index: int) -> Dictionary:
	if index < 0 or index >= _slots.size():
		return _empty_slot()
	return (_slots[index] as Dictionary).duplicate()


func equipment_capacity() -> int:
	return EQUIP_COUNT


func equipment_slot(index: int) -> Dictionary:
	if index < 0 or index >= _equip.size():
		return _empty_slot()
	return (_equip[index] as Dictionary).duplicate()


func equipment_ids() -> Array:
	var ids: Array = []
	for i in EQUIP_COUNT:
		ids.append(int(equipment_slot(i).get("id", AIR)))
	return ids


## 0 when the tool slot is empty or the item is not a matter converter.
func equipped_tool_multiplier() -> float:
	var stack := equipment_slot(EQUIP_TOOL)
	var id := int(stack.get("id", AIR))
	if id == AIR or int(stack.get("count", 0)) <= 0:
		return 0.0
	return MaterialDB.converter_multiplier(id)


func can_equip(index: int, id: int) -> bool:
	if id == AIR or index < 0 or index >= EQUIP_COUNT:
		return false
	var category := MaterialDB.equip_category(id)
	if index == EQUIP_SUIT:
		return category == MaterialDB.EQUIP_SUIT
	if index == EQUIP_TOOL:
		return category == MaterialDB.EQUIP_TOOL
	return category == MaterialDB.EQUIP_UPGRADE


func can_accept_drop(data: Variant, target: String, target_index: int) -> bool:
	var drag := _read_drop(data)
	if drag.is_empty():
		return false
	var source := str(drag["source"])
	var source_index := int(drag["slot"])
	if source == target and source_index == target_index:
		return false
	if not _bin_has(source, source_index) or not _bin_has(target, target_index):
		return false
	var moving := _stack_at(source, source_index)
	var moving_id := int(moving.get("id", AIR))
	if moving_id == AIR or int(moving.get("count", 0)) <= 0:
		return false
	var into := _stack_at(target, target_index)
	var into_id := int(into.get("id", AIR))
	if int(into.get("count", 0)) <= 0:
		into_id = AIR
	if target == "equipment" and not can_equip(target_index, moving_id):
		return false
	if source == "equipment" and into_id != AIR and into_id != moving_id:
		return can_equip(source_index, into_id)
	return true


## data is {source, slot, material_id, count}. target is "backpack" or "equipment".
## Same id merges. A different id swaps when the destination accepts it. Empty cells take the stack.
func handle_drop(data: Variant, target: String, target_index: int) -> bool:
	if not can_accept_drop(data, target, target_index):
		return false
	var drag := _read_drop(data)
	if drag.is_empty():
		return false
	_move_stack(str(drag["source"]), int(drag["slot"]), target, target_index)
	_clear_hotbar_if_missing()
	changed.emit()
	return true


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
		return
	var touched := false
	if id != AIR:
		for i in _hotbar.size():
			if i != index and _hotbar[i] == id:
				_hotbar[i] = AIR
				touched = true
	if _hotbar[index] == id and not touched:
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
	var totals: Dictionary = {}
	for stack in _slots:
		var id := int(stack.get("id", AIR))
		var amount := int(stack.get("count", 0))
		if id == AIR or amount <= 0:
			continue
		totals[id] = int(totals.get(id, 0)) + amount
	return totals


func _reset_storage() -> void:
	_slots.clear()
	var capacity := maxi(Balance.backpack_slots, 0)
	for _i in capacity:
		_slots.append(_empty_slot())
	_equip.clear()
	for _i in EQUIP_COUNT:
		_equip.append(_empty_slot())


func _empty_slot() -> Dictionary:
	return {"id": AIR, "count": 0}


func _index_of(id: int) -> int:
	if id == AIR:
		return -1
	for i in _slots.size():
		if int(_slots[i].get("id", AIR)) == id and int(_slots[i].get("count", 0)) > 0:
			return i
	return -1


func _first_empty() -> int:
	for i in _slots.size():
		if int(_slots[i].get("id", AIR)) == AIR or int(_slots[i].get("count", 0)) <= 0:
			return i
	return -1


func _bins(which: String) -> Array:
	if which == "equipment":
		return _equip
	return _slots


func _bin_has(which: String, index: int) -> bool:
	if which != "backpack" and which != "equipment":
		return false
	return index >= 0 and index < _bins(which).size()


func _stack_at(which: String, index: int) -> Dictionary:
	if not _bin_has(which, index):
		return _empty_slot()
	return (_bins(which)[index] as Dictionary).duplicate()


func _read_drop(data: Variant) -> Dictionary:
	if data is not Dictionary:
		return {}
	var info := data as Dictionary
	var source := str(info.get("source", ""))
	var source_index := int(info.get("slot", -1))
	if source != "backpack" and source != "equipment":
		return {}
	if source_index < 0:
		return {}
	return {"source": source, "slot": source_index}


func _move_stack(source_name: String, from_index: int, target_name: String, to_index: int) -> void:
	var source_bins := _bins(source_name)
	var target_bins := _bins(target_name)
	var moving: Dictionary = (source_bins[from_index] as Dictionary).duplicate()
	var into: Dictionary = (target_bins[to_index] as Dictionary).duplicate()
	var moving_id := int(moving.get("id", AIR))
	var into_id := int(into.get("id", AIR))
	var into_count := int(into.get("count", 0))
	if into_id == AIR or into_count <= 0:
		target_bins[to_index] = moving
		source_bins[from_index] = _empty_slot()
		return
	if into_id == moving_id:
		into["count"] = into_count + int(moving.get("count", 0))
		target_bins[to_index] = into
		source_bins[from_index] = _empty_slot()
		return
	source_bins[from_index] = into
	target_bins[to_index] = moving


func _clear_hotbar_if_missing() -> void:
	for i in _hotbar.size():
		var id := _hotbar[i]
		if id != AIR and count(id) <= 0:
			_hotbar[i] = AIR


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
	var hud := _game_hud()
	if hud == null or not hud.has_method(&"menu_blocks_hotbar"):
		return false
	return bool(hud.call(&"menu_blocks_hotbar"))


func _game_hud() -> Node:
	if is_instance_valid(_hud) and _hud.is_in_group(&"game_hud"):
		return _hud
	_hud = null
	var tree := get_tree()
	if tree == null:
		return null
	_hud = tree.get_first_node_in_group(&"game_hud")
	return _hud


func _mark_input_handled() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.set_input_as_handled()
