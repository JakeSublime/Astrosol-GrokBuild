extends CanvasLayer

const HOTBAR_SLOTS := 9
const GROX_LINES := 4
const RADS_BAR_MAX := 12.0
const RADS_WARN_ABOVE := 0.4

const COLOR_READOUT := Color(0.78, 0.82, 0.78, 1)
const COLOR_WARN := Color(0.86, 0.55, 0.28, 1)
const COLOR_MUTED := Color(0.52, 0.56, 0.54, 1)

## Hunger ticks by about 0.15. Ignore smaller jitter.
const METER_DEADBAND := 0.02
## Core drifts about 0.04°C between one-second snapshots. Stay under that.
const TEMP_DEADBAND := 0.01
## Mid-tick suit_energy emits (mine/place/spend) must not blank sibling arrows.
## Hold the last glyph a bit longer than the 1 Hz survival tick.
const ARROW_HOLD_SEC := 1.25
const DEPTH_SHOW_M := 0.5
const ARROW_LEFT := "←"
const ARROW_RIGHT := "→"
const ARROW_UP := "↑"
const ARROW_DOWN := "↓"
const PAGE_TO_CRAFT := "Crafting  " + ARROW_RIGHT
const PAGE_TO_INVENTORY := ARROW_LEFT + "  Inventory"
## Suit station recipes. Static for_station("suit") -> Array[Dictionary].
const RecipesScript := preload("res://scripts/crafting/recipes.gd")

@onready var _crosshair: Control = $"%Crosshair"
@onready var _health_bar: ProgressBar = $"%HealthBar"
@onready var _hunger_bar: ProgressBar = $"%HungerBar"
@onready var _thirst_bar: ProgressBar = $"%ThirstBar"
@onready var _oxygen_bar: ProgressBar = $"%OxygenBar"
@onready var _energy_bar: ProgressBar = $"%EnergyBar"
@onready var _rads_bar: ProgressBar = $"%RadsBar"
@onready var _dose_bar: ProgressBar = $"%DoseBar"
@onready var _health_readout: Label = $"%HealthReadout"
@onready var _hunger_readout: Label = $"%HungerReadout"
@onready var _thirst_readout: Label = $"%ThirstReadout"
@onready var _oxygen_readout: Label = $"%OxygenReadout"
@onready var _energy_readout: Label = $"%EnergyReadout"
@onready var _rads_readout: Label = $"%RadsReadout"
@onready var _dose_readout: Label = $"%DoseReadout"
@onready var _health_arrow: Label = $"%HealthArrow"
@onready var _hunger_arrow: Label = $"%HungerArrow"
@onready var _thirst_arrow: Label = $"%ThirstArrow"
@onready var _oxygen_arrow: Label = $"%OxygenArrow"
@onready var _energy_arrow: Label = $"%EnergyArrow"
@onready var _rads_arrow: Label = $"%RadsArrow"
@onready var _dose_arrow: Label = $"%DoseArrow"
@onready var _exposure_label: Label = $"%ExposureLabel"
@onready var _exposure_arrow: Label = $"%ExposureArrow"
@onready var _core_label: Label = $"%CoreLabel"
@onready var _core_arrow: Label = $"%CoreArrow"
@onready var _altimeter_label: Label = $"%AltimeterLabel"
@onready var _damage_label: Label = $"%DamageSourcesLabel"
@onready var _grox_log: Label = $"%GroxLog"
@onready var _inventory_panel: PanelContainer = $"%InventoryPanel"
@onready var _inventory_title: Label = $"InventoryPanel/InventoryBox/Title"
@onready var _inventory_hint: Label = $"InventoryPanel/InventoryBox/Hint"
@onready var _page_button: Button = $"%PageButton"
@onready var _craft_status: Label = $"%CraftStatus"
@onready var _inventory_list: VBoxContainer = $"%InventoryList"
@onready var _suit_label: Label = $"%SuitIntegrityLabel"
@onready var _hotbar: HBoxContainer = $"%Hotbar"
@onready var _death_overlay: Control = $"%DeathOverlay"
@onready var _last_grox_label: Label = $"%LastGroxLabel"
@onready var _pause_overlay: Control = $"%PauseOverlay"
@onready var _resume_button: Button = $"%ResumeButton"
@onready var _quit_button: Button = $"%QuitButton"
@onready var _fps_label: Label = $"%FpsLabel"

var _slot_panels: Array[PanelContainer] = []
var _slot_swatches: Array[ColorRect] = []
var _slot_names: Array[Label] = []
var _slot_counts: Array[Label] = []
var _slot_idle: StyleBoxFlat
var _slot_hot: StyleBoxFlat

var _stats: Node
var _inventory: Node
var _grox: Node
var _env: Node
var _arrow_font: Font
## Per-stat trend baselines. Only advanced when that stat moves past deadband
## (or after its arrow hold expires). Full-snapshot replace wiped siblings when
## suit_energy emitted between 1 Hz ticks.
var _previous_snapshot: Dictionary = {}
var _has_previous := false
## key -> unix-ish seconds; keep last arrow glyph until then when delta is flat.
var _arrow_hold_until: Dictionary = {}
var _snapshot_has_altitude := false
var _inventory_open := false
## False = backpack list. True = suit crafting rows inside the same panel.
var _crafting_page := false
var _crafter: Node
## recipe index -> last SpinBox count, kept across row rebuilds.
var _craft_batch: Dictionary = {}
var _craft_rebuild_queued := false
var _rebuilding_craft := false
var _spin_field: StyleBoxFlat
var _spin_field_focus: StyleBoxFlat
var _spin_button: StyleBoxFlat
var _icon_up: Texture2D
var _icon_down: Texture2D
var _paused := false
## Set before the one-frame wait so a second Quit click cannot start another scene change.
var _quitting := false
var _dead := false
## Backpack row under the mouse while the inventory panel is open. 0 = none.
var _hovered_material_id := 0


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
	_prepare_arrow_font()
	_prepare_craft_controls()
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
		# Death screen owns the cursor. Escape must not pause, recapture, or consume the event.
		if _dead:
			return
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
		return
	# Inventory open + hovered backpack row + 1–9 → assign that material (override).
	# Closed inventory (or no hover) leaves slot_* to Inventory.select_hotbar.
	if _inventory_open and _try_bind_hovered_hotbar(event):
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
			_refresh_open_page()
	_suit_crafter()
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


func _process(_delta: float) -> void:
	_fps_label.text = str(Engine.get_frames_per_second())
	# Job timer only. Rebuilding rows here would reset the count boxes.
	if _inventory_open and _crafting_page:
		_refresh_craft_status()
	if _snapshot_has_altitude:
		return
	_write_altimeter_from_sim()


func _on_stats_changed(snapshot: Dictionary) -> void:
	_apply_snapshot(snapshot)


func _apply_snapshot(snapshot: Dictionary) -> void:
	var have := _has_previous
	var health := _num(snapshot, "health")
	var hunger := _num(snapshot, "hunger")
	var thirst := _num(snapshot, "thirst")
	var oxygen := _num(snapshot, "oxygen")
	var energy := _num(snapshot, "suit_energy")
	_set_meter(_health_bar, _health_readout, health, false)
	_set_meter(_hunger_bar, _hunger_readout, hunger, false)
	_set_meter(_thirst_bar, _thirst_readout, thirst, false)
	_set_meter(_oxygen_bar, _oxygen_readout, oxygen, false)
	_set_meter(_energy_bar, _energy_readout, energy, false)
	_update_side_arrow(_health_arrow, "health", health, have)
	_update_side_arrow(_hunger_arrow, "hunger", hunger, have)
	_update_side_arrow(_thirst_arrow, "thirst", thirst, have)
	_update_side_arrow(_oxygen_arrow, "oxygen", oxygen, have)
	_update_side_arrow(_energy_arrow, "suit_energy", energy, have)
	var rads := float(snapshot.get("rads_per_sec", snapshot.get("radiation_field", 0.0)))
	_rads_bar.value = clampf(rads, _rads_bar.min_value, _rads_bar.max_value)
	_rads_readout.text = "%.1f" % rads
	_tint(_rads_readout, rads > RADS_WARN_ABOVE)
	_update_side_arrow(_rads_arrow, "rads_per_sec", rads, have)
	var dose := _num(snapshot, "radiation")
	_set_meter(_dose_bar, _dose_readout, dose, true)
	_update_side_arrow(_dose_arrow, "radiation", dose, have)
	_apply_temperatures(snapshot, have)
	_apply_altitude(snapshot)
	_apply_damage_line(snapshot)
	_apply_suit_line(float(snapshot.get("suit_integrity", 0.0)))
	# Non-trend fields can always refresh; trend keys advance inside arrow helpers.
	for key in snapshot.keys():
		if _is_trend_key(str(key)):
			continue
		_previous_snapshot[key] = snapshot[key]
	_has_previous = true


func _apply_temperatures(snapshot: Dictionary, have: bool) -> void:
	var exposure := float(snapshot.get("exposure_c", snapshot.get("temperature", 0.0)))
	var core := float(snapshot.get("core_c", 0.0))
	_exposure_label.text = "Exposure  %d°C" % int(round(exposure))
	_tint(_exposure_label, exposure < 0.0 or exposure > 30.0)
	_core_label.text = "Core  %d°C" % int(round(core))
	_tint(_core_label, core < 30.0 or core > 42.0)
	_update_vertical_arrow(_exposure_arrow, "exposure_c", exposure, have)
	_update_vertical_arrow(_core_arrow, "core_c", core, have)


func _apply_altitude(snapshot: Dictionary) -> void:
	_snapshot_has_altitude = snapshot.has("altitude_m") or snapshot.has("altitude")
	if not _snapshot_has_altitude:
		_write_altimeter_from_sim()
		return
	var altitude := float(snapshot["altitude_m"]) if snapshot.has("altitude_m") else float(snapshot["altitude"])
	_write_altimeter(altitude, _depth_for(snapshot), true)


func _write_altimeter_from_sim() -> void:
	var env := _environment()
	if env == null or not env.has_method("altitude_m"):
		_write_altimeter(0.0, 0.0, false)
		return
	var altitude := float(env.call("altitude_m"))
	var depth := 0.0
	if env.has_method("depth_m"):
		depth = float(env.call("depth_m"))
	_write_altimeter(altitude, depth, true)


func _depth_for(snapshot: Dictionary) -> float:
	if snapshot.has("depth_m"):
		return float(snapshot["depth_m"])
	var env := _environment()
	if env != null and env.has_method("depth_m"):
		return float(env.call("depth_m"))
	return 0.0


func _write_altimeter(altitude: float, depth: float, known: bool) -> void:
	if _altimeter_label == null:
		return
	if not known:
		_altimeter_label.text = "Alt  -- m"
		return
	var line := "Alt  %.0f m" % altitude
	if depth > DEPTH_SHOW_M:
		line += "   %.1f m below surface" % depth
	_altimeter_label.text = line


func _environment() -> Node:
	if is_instance_valid(_env) and _env.is_in_group("environment_sim"):
		return _env
	var tree := get_tree()
	if tree == null:
		_env = null
		return null
	_env = tree.get_first_node_in_group("environment_sim")
	return _env


func _num(snapshot: Dictionary, key: String) -> float:
	return float(snapshot.get(key, 0.0))


func _prev_num(key: String) -> float:
	if key == "rads_per_sec":
		return float(_previous_snapshot.get("rads_per_sec", _previous_snapshot.get("radiation_field", 0.0)))
	if key == "exposure_c":
		return float(_previous_snapshot.get("exposure_c", _previous_snapshot.get("temperature", 0.0)))
	return float(_previous_snapshot.get(key, 0.0))


func _is_trend_key(key: String) -> bool:
	match key:
		"health", "hunger", "thirst", "oxygen", "suit_energy", "rads_per_sec", "radiation_field", "radiation", "exposure_c", "temperature", "core_c":
			return true
		_:
			return false


func _update_side_arrow(arrow: Label, key: String, current: float, have: bool) -> void:
	_update_trend_arrow(arrow, key, current, have, METER_DEADBAND, false)


func _update_vertical_arrow(arrow: Label, key: String, current: float, have: bool) -> void:
	_update_trend_arrow(arrow, key, current, have, TEMP_DEADBAND, true)


func _update_trend_arrow(arrow: Label, key: String, current: float, have: bool, deadband: float, vertical: bool) -> void:
	if arrow == null:
		return
	var previous := _prev_num(key)
	if not have:
		arrow.text = ""
		_arrow_hold_until.erase(key)
		_previous_snapshot[key] = current
		return
	var delta := current - previous
	var now := float(Time.get_ticks_msec()) / 1000.0
	if absf(delta) > deadband:
		if vertical:
			arrow.text = ARROW_UP if delta > 0.0 else ARROW_DOWN
		else:
			arrow.text = ARROW_RIGHT if delta > 0.0 else ARROW_LEFT
		_arrow_hold_until[key] = now + ARROW_HOLD_SEC
		_previous_snapshot[key] = current
		return
	# Flat vs this stat's baseline (common on mid-tick energy emits). Hold glyph;
	# do not advance previous so the next real drain still exceeds deadband.
	if now < float(_arrow_hold_until.get(key, 0.0)):
		return
	arrow.text = ""
	_arrow_hold_until.erase(key)
	_previous_snapshot[key] = current


func _prepare_arrow_font() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Segoe UI Symbol",
		"Segoe UI",
		"DejaVu Sans",
		"Noto Sans",
		"Arial",
	])
	_arrow_font = font
	for arrow in [
		_health_arrow, _hunger_arrow, _thirst_arrow, _oxygen_arrow, _energy_arrow,
		_rads_arrow, _dose_arrow, _exposure_arrow, _core_arrow,
	]:
		if arrow == null:
			continue
		arrow.add_theme_font_override("font", _arrow_font)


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
	if not _inventory_open:
		return
	if _crafting_page:
		_request_craft_rebuild()
		return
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
	var opening := open and not _inventory_open
	_inventory_open = open
	_inventory_panel.visible = open
	_crosshair.visible = not open
	_hotbar.z_index = 2 if open else 0
	if not open:
		_hovered_material_id = 0
	if open:
		# Tab opens on the backpack. The crafting page is only reached from the button.
		if opening:
			_crafting_page = false
		_refresh_open_page()
	_set_player_input_locked(open)


func _refresh_open_page() -> void:
	if _crafting_page:
		_show_crafting_page()
	else:
		_show_inventory_page()


func _on_page_button_pressed() -> void:
	if not _inventory_open or _dead or _paused:
		return
	_crafting_page = not _crafting_page
	_refresh_open_page()


func _show_inventory_page() -> void:
	_crafting_page = false
	_apply_page_chrome()
	_refresh_inventory_list()


func _show_crafting_page() -> void:
	_crafting_page = true
	_apply_page_chrome()
	_rebuild_craft_rows()
	_refresh_craft_status()


func _apply_page_chrome() -> void:
	_page_button.text = PAGE_TO_INVENTORY if _crafting_page else PAGE_TO_CRAFT
	_page_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_inventory_hint.visible = not _crafting_page
	_craft_status.visible = _crafting_page
	_inventory_title.text = "CRAFTING" if _crafting_page else "INVENTORY"
	_inventory_list.add_theme_constant_override("separation", 10 if _crafting_page else 6)


func _prepare_craft_controls() -> void:
	_page_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_page_button.focus_mode = Control.FOCUS_NONE
	_page_button.text = PAGE_TO_CRAFT
	if _arrow_font != null:
		_page_button.add_theme_font_override("font", _arrow_font)
	if not _page_button.pressed.is_connected(_on_page_button_pressed):
		_page_button.pressed.connect(_on_page_button_pressed)
	_craft_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_status.visible = false
	_inventory_hint.visible = true


func _suit_crafter() -> Node:
	if is_instance_valid(_crafter) and _crafter.is_in_group("suit_crafter"):
		_listen(_crafter, "changed", _on_crafter_changed)
		return _crafter
	_crafter = null
	var tree := get_tree()
	if tree == null:
		return null
	_crafter = tree.get_first_node_in_group("suit_crafter")
	if _crafter != null:
		_listen(_crafter, "changed", _on_crafter_changed)
	return _crafter


func _on_crafter_changed() -> void:
	if _inventory_open and _crafting_page:
		_request_craft_rebuild()


func _request_craft_rebuild() -> void:
	if _craft_rebuild_queued:
		return
	_craft_rebuild_queued = true
	call_deferred(&"_flush_craft_rebuild")


func _flush_craft_rebuild() -> void:
	_craft_rebuild_queued = false
	if not is_inside_tree() or not _inventory_open or not _crafting_page:
		return
	_rebuild_craft_rows()
	_refresh_craft_status()


func _suit_recipes() -> Array:
	var found: Variant = RecipesScript.for_station("suit")
	if found is Array:
		return found
	return []


func _rebuild_craft_rows() -> void:
	_capture_craft_counts()
	_rebuilding_craft = true
	_clear_inventory_rows()
	var recipes := _suit_recipes()
	var any := false
	for i in recipes.size():
		var raw: Variant = recipes[i]
		if raw is not Dictionary:
			continue
		var recipe := raw as Dictionary
		var station := str(recipe.get("station", "suit"))
		if station != "suit":
			continue
		any = true
		_add_craft_row(i, recipe)
	if not any:
		var empty := Label.new()
		empty.text = "No suit recipes"
		empty.add_theme_color_override("font_color", COLOR_MUTED)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_inventory_list.add_child(empty)
	_rebuilding_craft = false


func _capture_craft_counts() -> void:
	if _inventory_list == null:
		return
	for child in _inventory_list.get_children():
		if not (child is Node) or not (child as Node).has_meta(&"recipe_index"):
			continue
		var index := int((child as Node).get_meta(&"recipe_index"))
		var spin := (child as Node).find_child("CraftCount", true, false) as SpinBox
		if spin == null:
			continue
		_craft_batch[index] = clampi(int(round(spin.value)), 1, 99)


func _add_craft_row(index: int, recipe: Dictionary) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.set_meta(&"recipe_index", index)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := Label.new()
	title.text = str(recipe.get("title", "Recipe"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_color_override("font_color", COLOR_READOUT)
	title.add_theme_font_size_override("font_size", 14)
	var pending := Label.new()
	pending.custom_minimum_size = Vector2(84, 0)
	pending.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pending.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pending.add_theme_color_override("font_color", COLOR_MUTED)
	pending.add_theme_font_size_override("font_size", 13)
	pending.text = "Queued %d" % _pending_of(index)
	header.add_child(title)
	header.add_child(pending)

	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.selection_enabled = false
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_color_override("default_color", COLOR_MUTED)
	line.add_theme_font_size_override("normal_font_size", 13)
	if _arrow_font != null:
		line.add_theme_font_override("normal_font", _arrow_font)
	line.text = _recipe_line(recipe)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 8)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var spin := SpinBox.new()
	spin.name = "CraftCount"
	spin.min_value = 1.0
	spin.max_value = 99.0
	spin.step = 1.0
	spin.rounded = true
	spin.allow_greater = false
	spin.allow_lesser = false
	spin.alignment = HORIZONTAL_ALIGNMENT_CENTER
	spin.custom_minimum_size = Vector2(88, 28)
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.mouse_filter = Control.MOUSE_FILTER_STOP
	spin.value = float(clampi(int(_craft_batch.get(index, 1)), 1, 99))
	_style_spin(spin)
	spin.value_changed.connect(_on_craft_count_changed.bind(index))
	var craft := Button.new()
	craft.text = "Craft"
	craft.custom_minimum_size = Vector2(88, 28)
	craft.mouse_filter = Control.MOUSE_FILTER_STOP
	_style_like_page_button(craft)
	craft.pressed.connect(_on_craft_pressed.bind(index, spin))
	controls.add_child(spin)
	controls.add_child(craft)

	row.add_child(header)
	row.add_child(line)
	row.add_child(controls)
	_inventory_list.add_child(row)


func _recipe_line(recipe: Dictionary) -> String:
	var inputs := _stack_bbcode(recipe.get("inputs", {}))
	var outputs := _stack_bbcode(recipe.get("outputs", {}))
	if inputs.is_empty():
		inputs = "—"
	if outputs.is_empty():
		outputs = "—"
	return "%s   [color=#85908a]%s[/color]   %s" % [inputs, ARROW_RIGHT, outputs]


func _stack_bbcode(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var stacks: Dictionary = raw
	var parts := PackedStringArray()
	for key in stacks.keys():
		var id := int(key)
		var amount := int(stacks[key])
		var color := MaterialDB.color_of(id)
		var name := _bbcode_escape(MaterialDB.display_name(id))
		parts.append("[color=#%s]%d %s[/color]" % [color.to_html(false), amount, name])
	return ", ".join(parts)


func _bbcode_escape(text: String) -> String:
	return text.replace("[", "[lb]")


func _on_craft_count_changed(value: float, index: int) -> void:
	if _rebuilding_craft:
		return
	_craft_batch[index] = clampi(int(round(value)), 1, 99)


func _on_craft_pressed(index: int, spin: SpinBox) -> void:
	var count := 1
	if is_instance_valid(spin):
		count = clampi(int(round(spin.value)), 1, 99)
		_craft_batch[index] = count
	var crafter := _suit_crafter()
	if crafter == null or not crafter.has_method(&"queue_jobs"):
		_show_crafter_unavailable()
		return
	crafter.call(&"queue_jobs", index, count)


func _pending_of(index: int) -> int:
	var crafter := _suit_crafter()
	if crafter == null or not crafter.has_method(&"pending_of"):
		return 0
	return maxi(0, int(crafter.call(&"pending_of", index)))


func _refresh_craft_status() -> void:
	if _craft_status == null:
		return
	var crafter := _suit_crafter()
	if crafter == null or not crafter.has_method(&"status_text"):
		_show_crafter_unavailable()
		return
	var status := str(crafter.call(&"status_text")).strip_edges()
	if status.is_empty():
		status = "Idle"
	_craft_status.text = status


func _show_crafter_unavailable() -> void:
	if _craft_status == null:
		return
	_craft_status.visible = _crafting_page
	_craft_status.text = "Crafter unavailable"


func _style_like_page_button(button: Button) -> void:
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_color_override("font_color", _page_button.get_theme_color("font_color"))
	button.add_theme_color_override("font_hover_color", _page_button.get_theme_color("font_hover_color"))
	button.add_theme_color_override("font_pressed_color", _page_button.get_theme_color("font_pressed_color"))
	var font_size := _page_button.get_theme_font_size("font_size")
	if font_size > 0:
		button.add_theme_font_size_override("font_size", font_size)
	var font := _page_button.get_theme_font("font")
	if font != null:
		button.add_theme_font_override("font", font)
	for state_name in ["normal", "hover", "pressed", "focus"]:
		if _page_button.has_theme_stylebox_override(state_name):
			button.add_theme_stylebox_override(state_name, _page_button.get_theme_stylebox(state_name))


func _style_spin(spin: SpinBox) -> void:
	_ensure_spin_styles()
	spin.add_theme_constant_override("buttons_width", 18)
	if _spin_button != null:
		for state_name in [
			"up_background", "up_background_hovered", "up_background_pressed", "up_background_disabled",
			"down_background", "down_background_hovered", "down_background_pressed", "down_background_disabled",
		]:
			spin.add_theme_stylebox_override(state_name, _spin_button)
	if _icon_up != null:
		for icon_name in ["up_icon", "up_hover_icon", "up_pressed_icon", "up_disabled_icon"]:
			spin.add_theme_icon_override(icon_name, _icon_up)
	if _icon_down != null:
		for icon_name in ["down_icon", "down_hover_icon", "down_pressed_icon", "down_disabled_icon"]:
			spin.add_theme_icon_override(icon_name, _icon_down)
	var edit := spin.get_line_edit()
	if edit == null:
		return
	edit.mouse_filter = Control.MOUSE_FILTER_STOP
	edit.add_theme_color_override("font_color", COLOR_READOUT)
	edit.add_theme_font_size_override("font_size", 14)
	edit.add_theme_color_override("caret_color", Color(0.9, 0.86, 0.74, 1))
	edit.add_theme_color_override("font_selected_color", Color(0.12, 0.1, 0.06, 1))
	edit.add_theme_color_override("selection_color", Color(0.9, 0.72, 0.36, 0.45))
	if _arrow_font != null:
		edit.add_theme_font_override("font", _arrow_font)
	if _spin_field != null:
		edit.add_theme_stylebox_override("normal", _spin_field)
		edit.add_theme_stylebox_override("read_only", _spin_field)
	if _spin_field_focus != null:
		edit.add_theme_stylebox_override("focus", _spin_field_focus)


func _ensure_spin_styles() -> void:
	if _spin_field != null:
		return
	var normal := _page_button.get_theme_stylebox("normal")
	var hover := _page_button.get_theme_stylebox("hover")
	if normal is StyleBoxFlat:
		_spin_field = (normal as StyleBoxFlat).duplicate() as StyleBoxFlat
		_spin_field.content_margin_left = 4.0
		_spin_field.content_margin_right = 4.0
		_spin_field.content_margin_top = 2.0
		_spin_field.content_margin_bottom = 2.0
		_spin_button = (normal as StyleBoxFlat).duplicate() as StyleBoxFlat
		_spin_button.content_margin_left = 1.0
		_spin_button.content_margin_right = 1.0
		_spin_button.content_margin_top = 1.0
		_spin_button.content_margin_bottom = 1.0
	if hover is StyleBoxFlat:
		_spin_field_focus = (hover as StyleBoxFlat).duplicate() as StyleBoxFlat
		_spin_field_focus.content_margin_left = 4.0
		_spin_field_focus.content_margin_right = 4.0
		_spin_field_focus.content_margin_top = 2.0
		_spin_field_focus.content_margin_bottom = 2.0
	_icon_up = _chevron_texture(true)
	_icon_down = _chevron_texture(false)


func _chevron_texture(point_up: bool) -> Texture2D:
	var width := 9
	var height := 6
	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var color := Color(0.9, 0.86, 0.74, 1)
	var mid := width >> 1
	for y in height:
		var from_tip := y if point_up else height - 1 - y
		for x in width:
			if absi(x - mid) <= from_tip:
				image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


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
	call_deferred(&"_resync_hovered_inventory_row")


func _clear_inventory_rows() -> void:
	_hovered_material_id = 0
	for child in _inventory_list.get_children():
		child.free()


func _add_inventory_row(id: int, amount: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.set_meta(&"material_id", id)
	row.set_drag_forwarding(_drag_material.bind(row, id), Callable(), Callable())
	row.mouse_entered.connect(_on_inventory_row_hover.bind(id, row))
	row.mouse_exited.connect(_on_inventory_row_unhover.bind(id, row))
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


func _try_bind_hovered_hotbar(event: InputEvent) -> bool:
	if _dead or _paused or _inventory == null:
		return false
	var id := _hovered_material_id
	if id <= 0:
		return false
	if int(_inventory.call(&"count", id)) <= 0:
		return false
	for slot in HOTBAR_SLOTS:
		var action_name := "slot_%d" % (slot + 1)
		if not InputMap.has_action(action_name):
			continue
		if not event.is_action_pressed(action_name):
			continue
		if _inventory.has_method(&"bind_hotbar"):
			return bool(_inventory.call(&"bind_hotbar", slot, id))
		_inventory.call(&"assign_hotbar", slot, id)
		if _inventory.has_method(&"select_hotbar"):
			_inventory.call(&"select_hotbar", slot)
		return true
	return false


func _on_inventory_row_hover(id: int, row: Control) -> void:
	_hovered_material_id = id
	row.modulate = Color(1.18, 1.12, 0.92, 1.0)


func _on_inventory_row_unhover(_id: int, row: Control) -> void:
	row.modulate = Color(1, 1, 1, 1)


func _resync_hovered_inventory_row() -> void:
	if not _inventory_open or not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var hovered := viewport.gui_get_hovered_control()
	var id := _material_id_from_hovered_control(hovered)
	_hovered_material_id = id
	for child in _inventory_list.get_children():
		if not (child is Control):
			continue
		var row := child as Control
		if row.has_meta(&"material_id") and int(row.get_meta(&"material_id")) == id and id > 0:
			row.modulate = Color(1.18, 1.12, 0.92, 1.0)
		else:
			row.modulate = Color(1, 1, 1, 1)


func _material_id_from_hovered_control(control: Control) -> int:
	var node: Node = control
	while node != null:
		if node is Control and (node as Control).has_meta(&"material_id"):
			return int((node as Control).get_meta(&"material_id"))
		if node == _inventory_list:
			break
		node = node.get_parent()
	return 0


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
	_hovered_material_id = 0
	_inventory_panel.visible = false
	_crosshair.visible = false
	_hotbar.z_index = 0
	if _paused:
		_paused = false
		_pause_overlay.visible = false
		get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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
	if _quitting:
		return
	_quitting = true
	_paused = false
	_pause_overlay.visible = false
	var tree := get_tree()
	tree.paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# VoxelTerrain finishes meshes inside _process. Stopping process, then freeing the
	# node, deadlocks those worker threads against the main thread. Leave it running
	# and only stop new viewer work so in-flight meshes can finish.
	var terrain := tree.get_first_node_in_group(&"voxel_terrain")
	if terrain == null and tree.current_scene != null:
		terrain = tree.current_scene.find_child("VoxelTerrain", true, false)
	if terrain != null and "automatic_loading_enabled" in terrain:
		terrain.set(&"automatic_loading_enabled", false)
	var scene := tree.current_scene
	if scene != null:
		var pending: Array[Node] = [scene]
		while not pending.is_empty():
			var node: Node = pending.pop_back()
			if node is VoxelViewer:
				var viewer := node as VoxelViewer
				viewer.view_distance = 0
				viewer.requires_visuals = false
				viewer.requires_collisions = false
			for child in node.get_children():
				pending.append(child)
	# process_frame does not resume while the tree is paused, so this wait is after unpause.
	for _frame in 3:
		await tree.process_frame
		if not is_inside_tree():
			return
	tree.change_scene_to_file("res://scenes/main_menu.tscn")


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
