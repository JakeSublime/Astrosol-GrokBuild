extends CanvasLayer

const HOTBAR_SLOTS := 9
const GROX_LINES := 4
const RADS_BAR_MAX := 12.0
const RADS_WARN_ABOVE := 0.4

const COLOR_READOUT := Color(0.78, 0.82, 0.78, 1)
const COLOR_WARN := Color(0.86, 0.55, 0.28, 1)
const COLOR_MUTED := Color(0.52, 0.56, 0.54, 1)

@onready var _crosshair: Control = $"%Crosshair"
@onready var _health_bar: ProgressBar = $"%HealthBar"
@onready var _hunger_bar: ProgressBar = $"%HungerBar"
@onready var _thirst_bar: ProgressBar = $"%ThirstBar"
@onready var _oxygen_bar: ProgressBar = $"%OxygenBar"
@onready var _rads_bar: ProgressBar = $"%RadsBar"
@onready var _dose_bar: ProgressBar = $"%DoseBar"
@onready var _health_readout: Label = $"%HealthReadout"
@onready var _hunger_readout: Label = $"%HungerReadout"
@onready var _thirst_readout: Label = $"%ThirstReadout"
@onready var _oxygen_readout: Label = $"%OxygenReadout"
@onready var _rads_readout: Label = $"%RadsReadout"
@onready var _dose_readout: Label = $"%DoseReadout"
@onready var _exposure_label: Label = $"%ExposureLabel"
@onready var _core_label: Label = $"%CoreLabel"
@onready var _damage_label: Label = $"%DamageSourcesLabel"
@onready var _grox_log: Label = $"%GroxLog"
@onready var _inventory_panel: PanelContainer = $"%InventoryPanel"
@onready var _inventory_list: VBoxContainer = $"%InventoryList"
@onready var _suit_label: Label = $"%SuitIntegrityLabel"
@onready var _hotbar: HBoxContainer = $"%Hotbar"
@onready var _death_overlay: Control = $"%DeathOverlay"
@onready var _last_grox_label: Label = $"%LastGroxLabel"
@onready var _pause_overlay: Control = $"%PauseOverlay"
@onready var _resume_button: Button = $"%ResumeButton"
@onready var _quit_button: Button = $"%QuitButton"

var _slot_panels: Array[PanelContainer] = []
var _slot_swatches: Array[ColorRect] = []
var _slot_names: Array[Label] = []
var _slot_counts: Array[Label] = []
var _slot_idle: StyleBoxFlat
var _slot_hot: StyleBoxFlat

var _stats: Node
var _inventory: Node
var _grox: Node
var _inventory_open := false
var _paused := false
var _dead := false


func _ready() -> void:
	# Escape is read here while the tree is running and while it is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_overlay.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	_cache_slots()
	_prepare_slot_styles()
	_inventory_panel.visible = false
	_death_overlay.visible = false
	_pause_overlay.visible = false
	_damage_label.visible = false
	_crosshair.visible = true
	_rads_bar.max_value = RADS_BAR_MAX
	_resume_button.pressed.connect(_on_resume_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_connect_runtime()
	var waits := 0
	while (_stats == null or _inventory == null or _grox == null) and waits < 3:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		_connect_runtime()
		waits += 1
	_connect_death()
	_sync_already_dead()


func _input(event: InputEvent) -> void:
	if _is_escape(event):
		if not _dead:
			if _inventory_open and not _paused:
				_set_inventory_open(false)
			else:
				_set_paused(not _paused)
		_handle_input()
		return
	if _dead:
		if _is_restart_key(event):
			_restart_world()
		return
	if _paused:
		return
	if event.is_action_pressed("toggle_inventory"):
		_set_inventory_open(not _inventory_open)
		_handle_input()


func _restart_world() -> void:
	var tree := get_tree()
	if tree == null:
		return
	tree.call_deferred(&"change_scene_to_file", "res://scenes/restart.tscn")


func _handle_input() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.set_input_as_handled()


func _cache_slots() -> void:
	var count := mini(HOTBAR_SLOTS, _hotbar.get_child_count())
	for i in count:
		var slot := _hotbar.get_child(i) as PanelContainer
		_slot_panels.append(slot)
		var number := slot.get_node("Number") as Label
		number.text = str(i + 1)
		_slot_swatches.append(slot.get_node("Box/Swatch") as ColorRect)
		var name_label := slot.get_node("Box/Initials") as Label
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.clip_text = true
		_slot_names.append(name_label)
		_slot_counts.append(slot.get_node("Box/Count") as Label)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		slot.gui_input.connect(_on_slot_gui_input.bind(i))
		slot.set_drag_forwarding(Callable(), _can_drop_on_slot, _drop_on_slot.bind(i))


func _prepare_slot_styles() -> void:
	if _slot_panels.is_empty():
		return
	var base := _slot_panels[0].get_theme_stylebox("panel")
	if base is StyleBoxFlat:
		_slot_idle = (base as StyleBoxFlat).duplicate() as StyleBoxFlat
	else:
		_slot_idle = _make_slot_style(Color(0.32, 0.34, 0.32, 0.7), Color(0.05, 0.06, 0.07, 0.82))
	_slot_hot = _slot_idle.duplicate() as StyleBoxFlat
	_slot_hot.bg_color = Color(0.16, 0.13, 0.08, 0.92)
	_slot_hot.border_color = Color(0.9, 0.72, 0.36, 0.95)
	_slot_hot.set_border_width_all(2)


func _make_slot_style(border: Color, bg: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(2)
	box.content_margin_left = 4.0
	box.content_margin_top = 4.0
	box.content_margin_right = 4.0
	box.content_margin_bottom = 4.0
	return box


func _connect_runtime() -> void:
	var stats := _first_in_group("survival_stats")
	if stats != null:
		_stats = stats
		_listen(stats, "stats_changed", _on_stats_changed)
		if stats.has_method("snapshot"):
			var snap: Variant = stats.call("snapshot")
			if snap is Dictionary:
				_apply_snapshot(snap)
	var inventory := _first_in_group("inventory")
	if inventory != null:
		_inventory = inventory
		_listen(inventory, "changed", _on_inventory_changed)
		_refresh_hotbar()
		if _inventory_open:
			_refresh_inventory_list()
	var grox := _first_in_group("grox")
	if grox != null:
		_grox = grox
		_listen(grox, "spoke", _on_grox_spoke)
		_refresh_grox()


func _listen(node: Node, sig_name: String, callback: Callable) -> void:
	if node.has_signal(sig_name) and not node.is_connected(sig_name, callback):
		node.connect(sig_name, callback)


func _connect_death() -> void:
	if not GameEvents.player_died.is_connected(_on_player_died):
		GameEvents.player_died.connect(_on_player_died)


func _first_in_group(group_name: String) -> Node:
	var nodes := get_tree().get_nodes_in_group(group_name)
	if nodes.is_empty():
		return null
	return nodes[0]


func _sync_already_dead() -> void:
	if _dead:
		return
	for node in get_tree().get_nodes_in_group("player"):
		var alive: Variant = node.get("alive")
		if alive is bool and not bool(alive):
			_on_player_died()
			return


func _on_stats_changed(snapshot: Dictionary) -> void:
	_apply_snapshot(snapshot)


func _apply_snapshot(snapshot: Dictionary) -> void:
	_set_meter(_health_bar, _health_readout, float(snapshot.get("health", 0.0)), false)
	_set_meter(_hunger_bar, _hunger_readout, float(snapshot.get("hunger", 0.0)), false)
	_set_meter(_thirst_bar, _thirst_readout, float(snapshot.get("thirst", 0.0)), false)
	_set_meter(_oxygen_bar, _oxygen_readout, float(snapshot.get("oxygen", 0.0)), false)
	var rads := float(snapshot.get("rads_per_sec", snapshot.get("radiation_field", 0.0)))
	_rads_bar.value = clampf(rads, _rads_bar.min_value, _rads_bar.max_value)
	_rads_readout.text = "%.1f" % rads
	_tint(_rads_readout, rads > RADS_WARN_ABOVE)
	_set_meter(_dose_bar, _dose_readout, float(snapshot.get("radiation", 0.0)), true)
	_apply_temperatures(snapshot)
	_apply_damage_line(snapshot)
	_apply_suit_line(float(snapshot.get("suit_integrity", 0.0)))


func _apply_temperatures(snapshot: Dictionary) -> void:
	var exposure := float(snapshot.get("exposure_c", snapshot.get("temperature", 0.0)))
	var core := float(snapshot.get("core_c", 0.0))
	_exposure_label.text = "Exposure  %d°C" % int(round(exposure))
	_tint(_exposure_label, exposure < 0.0 or exposure > 30.0)
	_core_label.text = "Core  %d°C" % int(round(core))
	_tint(_core_label, core < 30.0 or core > 42.0)


func _apply_damage_line(snapshot: Dictionary) -> void:
	var parts := _source_names(snapshot.get("damage_sources", []))
	_damage_label.visible = not parts.is_empty()
	_damage_label.text = ", ".join(parts)
	_tint(_damage_label, true)


func _source_names(raw: Variant) -> PackedStringArray:
	var parts := PackedStringArray()
	if raw is PackedStringArray:
		return raw
	if raw is Array:
		for item in raw:
			parts.append(str(item))
	return parts


func _apply_suit_line(integrity: float) -> void:
	var clamped := clampf(integrity, 0.0, 100.0)
	_suit_label.text = "Suit integrity %d%%" % int(round(clamped))
	_tint(_suit_label, clamped <= 50.0)


func _set_meter(bar: ProgressBar, readout: Label, value: float, warn_when_high: bool) -> void:
	var clamped := clampf(value, bar.min_value, bar.max_value)
	bar.value = clamped
	readout.text = str(int(round(clamped)))
	var warn := clamped >= 40.0 if warn_when_high else clamped <= 15.0
	_tint(readout, warn)


func _tint(label: Label, warn: bool) -> void:
	label.add_theme_color_override("font_color", COLOR_WARN if warn else COLOR_READOUT)


func _on_inventory_changed() -> void:
	_refresh_hotbar()
	if _inventory_open:
		_refresh_inventory_list()


func _refresh_hotbar() -> void:
	if _inventory == null:
		return
	var ids: Array = _inventory.call("hotbar_ids")
	var selected_index := 0
	if _inventory.has_method("selected_slot"):
		selected_index = int(_inventory.call("selected_slot"))
	var amounts: Dictionary = _inventory.call("amounts_dict")
	for i in _slot_panels.size():
		var id := int(ids[i]) if i < ids.size() else 0
		if id != 0:
			_slot_names[i].text = MaterialDB.display_name(id)
			var amount := _amount_of(amounts, id)
			_slot_counts[i].text = str(amount) if amount > 0 else ""
			_slot_swatches[i].color = MaterialDB.color_of(id)
		else:
			_slot_names[i].text = ""
			_slot_counts[i].text = ""
			_slot_swatches[i].color = Color(0, 0, 0, 0)
		var style := _slot_hot if i == selected_index else _slot_idle
		if style != null:
			_slot_panels[i].add_theme_stylebox_override("panel", style)


func _on_slot_gui_input(event: InputEvent, index: int) -> void:
	if _dead or _paused or _inventory == null:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			_inventory.call("select_hotbar", index)
			_refresh_hotbar()
			_handle_input()
		elif mouse.button_index == MOUSE_BUTTON_RIGHT:
			_inventory.call("clear_hotbar_slot", index)
			_refresh_hotbar()
			_handle_input()


func _can_drop_on_slot(_at: Vector2, data: Variant) -> bool:
	return _material_id_from_drag(data) > 0


func _drop_on_slot(_at: Vector2, data: Variant, index: int) -> void:
	if _dead or _paused or _inventory == null:
		return
	var id := _material_id_from_drag(data)
	if id <= 0:
		return
	_inventory.call("assign_hotbar", index, id)


func _material_id_from_drag(data: Variant) -> int:
	if data is Dictionary:
		return int((data as Dictionary).get("material_id", 0))
	if data is int or data is float:
		return int(data)
	return 0


func _amount_of(amounts: Dictionary, id: int) -> int:
	if amounts.has(id):
		return int(amounts[id])
	if _inventory != null:
		return int(_inventory.call("count", id))
	return 0


func _set_inventory_open(open: bool) -> void:
	if _dead or _paused:
		return
	_inventory_open = open
	_inventory_panel.visible = open
	_crosshair.visible = not open
	_hotbar.z_index = 2 if open else 0
	if open:
		_refresh_inventory_list()
	_set_player_input_locked(open)


func _refresh_inventory_list() -> void:
	_clear_inventory_rows()
	if _inventory == null:
		return
	var amounts: Dictionary = _inventory.call("amounts_dict")
	var any := false
	for raw_id in MaterialDB.all_solid_ids():
		var id := int(raw_id)
		var amount := _amount_of(amounts, id)
		if amount <= 0:
			continue
		any = true
		_add_inventory_row(id, amount)
	if not any:
		var empty := Label.new()
		empty.text = "No material stored"
		empty.add_theme_color_override("font_color", COLOR_MUTED)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_inventory_list.add_child(empty)


func _clear_inventory_rows() -> void:
	for child in _inventory_list.get_children():
		child.free()


func _add_inventory_row(id: int, amount: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.set_drag_forwarding(_drag_material.bind(row, id), Callable(), Callable())
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(14, 14)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.color = MaterialDB.color_of(id)
	var label := Label.new()
	label.text = "%s    %d" % [MaterialDB.display_name(id), amount]
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", COLOR_READOUT)
	row.add_child(swatch)
	row.add_child(label)
	_inventory_list.add_child(row)


func _drag_material(_at: Vector2, row: Control, id: int) -> Variant:
	var preview := HBoxContainer.new()
	preview.add_theme_constant_override("separation", 8)
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(14, 14)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.color = MaterialDB.color_of(id)
	var label := Label.new()
	label.text = MaterialDB.display_name(id)
	label.add_theme_color_override("font_color", COLOR_READOUT)
	preview.add_child(swatch)
	preview.add_child(label)
	row.set_drag_preview(preview)
	return {"material_id": id}


func _set_player_input_locked(locked: bool) -> void:
	if _dead:
		return
	for node in get_tree().get_nodes_in_group("player"):
		if node.has_method("set_input_locked"):
			node.call("set_input_locked", locked)


func _on_grox_spoke(_text: String) -> void:
	_refresh_grox()


func _refresh_grox() -> void:
	if _grox == null or not _grox.has_method("last_lines"):
		return
	var raw: Variant = _grox.call("last_lines", GROX_LINES)
	var lines := PackedStringArray()
	if raw is PackedStringArray:
		lines = raw
	elif raw is Array:
		for item in raw:
			lines.append(str(item))
	_grox_log.text = "\n".join(lines)
	_last_grox_label.text = "" if lines.is_empty() else lines[lines.size() - 1]


func _on_player_died() -> void:
	if _dead:
		return
	_dead = true
	_inventory_open = false
	_inventory_panel.visible = false
	_crosshair.visible = false
	_hotbar.z_index = 0
	if _paused:
		_paused = false
		_pause_overlay.visible = false
		get_tree().paused = false
	_refresh_grox()
	_death_overlay.visible = true


func _set_paused(pause_on: bool) -> void:
	if _dead:
		return
	_paused = pause_on
	get_tree().paused = pause_on
	_pause_overlay.visible = pause_on
	if pause_on:
		_inventory_panel.visible = false
		_crosshair.visible = false
		_set_player_input_locked(true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_resume_button.grab_focus()
		return
	_inventory_panel.visible = _inventory_open
	_crosshair.visible = not _inventory_open
	_hotbar.z_index = 2 if _inventory_open else 0
	_set_player_input_locked(_inventory_open)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _inventory_open else Input.MOUSE_MODE_CAPTURED


func _on_resume_pressed() -> void:
	_set_paused(false)


func _on_quit_pressed() -> void:
	_paused = false
	_pause_overlay.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _is_escape(event: InputEvent) -> bool:
	if event.is_action_pressed(&"ui_cancel"):
		return true
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			return key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE
	return false


func _is_restart_key(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		return key.keycode == KEY_R or key.physical_keycode == KEY_R
	return false
