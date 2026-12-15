extends CanvasLayer

const HOTBAR_SLOTS := 9
const GROX_LINES := 4

const COLOR_READOUT := Color(0.78, 0.82, 0.78, 1)
const COLOR_WARN := Color(0.86, 0.55, 0.28, 1)
const COLOR_MUTED := Color(0.52, 0.56, 0.54, 1)

@onready var _crosshair: Control = $"%Crosshair"
@onready var _health_bar: ProgressBar = $"%HealthBar"
@onready var _hunger_bar: ProgressBar = $"%HungerBar"
@onready var _thirst_bar: ProgressBar = $"%ThirstBar"
@onready var _oxygen_bar: ProgressBar = $"%OxygenBar"
@onready var _radiation_bar: ProgressBar = $"%RadiationBar"
@onready var _suit_bar: ProgressBar = $"%SuitBar"
@onready var _health_readout: Label = $"%HealthReadout"
@onready var _hunger_readout: Label = $"%HungerReadout"
@onready var _thirst_readout: Label = $"%ThirstReadout"
@onready var _oxygen_readout: Label = $"%OxygenReadout"
@onready var _radiation_readout: Label = $"%RadiationReadout"
@onready var _suit_readout: Label = $"%SuitReadout"
@onready var _temperature_label: Label = $"%TemperatureLabel"
@onready var _radiation_field_label: Label = $"%RadiationFieldLabel"
@onready var _grox_log: Label = $"%GroxLog"
@onready var _inventory_panel: PanelContainer = $"%InventoryPanel"
@onready var _inventory_list: VBoxContainer = $"%InventoryList"
@onready var _death_overlay: Control = $"%DeathOverlay"
@onready var _last_grox_label: Label = $"%LastGroxLabel"

var _slot_panels: Array[PanelContainer] = []
var _slot_swatches: Array[ColorRect] = []
var _slot_initials: Array[Label] = []
var _slot_counts: Array[Label] = []
var _slot_idle: StyleBoxFlat
var _slot_hot: StyleBoxFlat

var _stats: Node
var _inventory: Node
var _grox: Node
var _inventory_open := false
var _dead := false


func _ready() -> void:
	_cache_slots()
	_prepare_slot_styles()
	_inventory_panel.visible = false
	_death_overlay.visible = false
	_crosshair.visible = true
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
	if _dead:
		if _is_restart_key(event):
			get_tree().reload_current_scene()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_inventory"):
		_set_inventory_open(not _inventory_open)
		get_viewport().set_input_as_handled()


func _cache_slots() -> void:
	var bar := $"%Hotbar"
	var count := mini(HOTBAR_SLOTS, bar.get_child_count())
	for i in count:
		var slot := bar.get_child(i) as PanelContainer
		_slot_panels.append(slot)
		_slot_swatches.append(slot.get_node("Box/Swatch") as ColorRect)
		_slot_initials.append(slot.get_node("Box/Initials") as Label)
		_slot_counts.append(slot.get_node("Box/Count") as Label)
		slot.gui_input.connect(_on_slot_gui_input.bind(i))


func _prepare_slot_styles() -> void:
	if _slot_panels.is_empty():
		return
	var base := _slot_panels[0].get_theme_stylebox("panel")
	if base is StyleBoxFlat:
		_slot_idle = base as StyleBoxFlat
		_slot_hot = _slot_idle.duplicate() as StyleBoxFlat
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
		if stats.has_signal("stats_changed") and not stats.is_connected("stats_changed", _on_stats_changed):
			stats.connect("stats_changed", _on_stats_changed)
		if stats.has_method("snapshot"):
			var snap: Variant = stats.call("snapshot")
			if snap is Dictionary:
				_apply_snapshot(snap)
	var inventory := _first_in_group("inventory")
	if inventory != null:
		_inventory = inventory
		if inventory.has_signal("changed") and not inventory.is_connected("changed", _on_inventory_changed):
			inventory.connect("changed", _on_inventory_changed)
		_refresh_hotbar()
		if _inventory_open:
			_refresh_inventory_list()
	var grox := _first_in_group("grox")
	if grox != null:
		_grox = grox
		if grox.has_signal("spoke") and not grox.is_connected("spoke", _on_grox_spoke):
			grox.connect("spoke", _on_grox_spoke)
		_refresh_grox()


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
	_set_meter(_radiation_bar, _radiation_readout, float(snapshot.get("radiation", 0.0)), true)
	_set_meter(_suit_bar, _suit_readout, float(snapshot.get("suit_integrity", 0.0)), false)
	var temperature := float(snapshot.get("temperature", 0.0))
	_temperature_label.text = "Temperature  %d°C" % int(round(temperature))
	_temperature_label.add_theme_color_override(
		"font_color",
		COLOR_WARN if temperature < 0.0 or temperature > 30.0 else COLOR_READOUT
	)
	var field := float(snapshot.get("radiation_field", 0.0))
	_radiation_field_label.text = "Radiation field  %.2f" % field
	_radiation_field_label.add_theme_color_override(
		"font_color",
		COLOR_WARN if field > 0.4 else COLOR_READOUT
	)


func _set_meter(bar: ProgressBar, readout: Label, value: float, warn_when_high: bool) -> void:
	var clamped := clampf(value, bar.min_value, bar.max_value)
	bar.value = clamped
	readout.text = str(int(round(clamped)))
	var warn := clamped >= 40.0 if warn_when_high else clamped <= 15.0
	readout.add_theme_color_override("font_color", COLOR_WARN if warn else COLOR_READOUT)


func _on_inventory_changed() -> void:
	_refresh_hotbar()
	if _inventory_open:
		_refresh_inventory_list()


func _refresh_hotbar() -> void:
	if _inventory == null:
		return
	var ids: Array = _inventory.call("hotbar_ids")
	var selected := int(_inventory.call("selected_id"))
	var amounts: Dictionary = _inventory.call("amounts_dict")
	for i in _slot_panels.size():
		var id := 0
		if i < ids.size():
			id = int(ids[i])
		var filled := id != 0
		if filled:
			_slot_initials[i].text = _initials(MaterialDB.display_name(id))
			_slot_counts[i].text = str(_amount_of(amounts, id))
			_slot_swatches[i].color = MaterialDB.color_of(id)
		else:
			_slot_initials[i].text = ""
			_slot_counts[i].text = ""
			_slot_swatches[i].color = Color(0, 0, 0, 0)
		var style := _slot_hot if filled and id == selected else _slot_idle
		if style != null:
			_slot_panels[i].add_theme_stylebox_override("panel", style)


func _on_slot_gui_input(event: InputEvent, index: int) -> void:
	if _dead or _inventory == null:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_inventory.call("select_hotbar", index)
			_refresh_hotbar()
			get_viewport().set_input_as_handled()


func _amount_of(amounts: Dictionary, id: int) -> int:
	if amounts.has(id):
		return int(amounts[id])
	if _inventory != null:
		return int(_inventory.call("count", id))
	return 0


func _initials(material_name: String) -> String:
	var parts := material_name.split(" ", false)
	if parts.is_empty():
		return ""
	if parts.size() == 1:
		var word := parts[0]
		return word.substr(0, mini(3, word.length())).to_upper()
	var letters := ""
	for part in parts:
		if str(part).is_empty():
			continue
		letters += str(part).substr(0, 1).to_upper()
	return letters


func _set_inventory_open(open: bool) -> void:
	if _dead:
		return
	_inventory_open = open
	_inventory_panel.visible = open
	_crosshair.visible = not open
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
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	if lines.is_empty():
		_last_grox_label.text = ""
	else:
		_last_grox_label.text = lines[lines.size() - 1]


func _on_player_died() -> void:
	if _dead:
		return
	_dead = true
	_inventory_open = false
	_inventory_panel.visible = false
	_crosshair.visible = false
	_refresh_grox()
	_death_overlay.visible = true


func _is_restart_key(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		return key.keycode == KEY_R or key.physical_keycode == KEY_R
	return false
