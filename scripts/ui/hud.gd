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
const GRID_COLUMNS := 6
const CELL_SIZE := 64
const QUEUE_CELL := 64
const EQUIP_LABELS: PackedStringArray = ["Suit", "Converter", "Upgrade", "Upgrade", "Upgrade"]
const TOOLTIP_DELAY_SEC := 0.4
## Fixed wheel step. Marked handled even when the scroll bar cannot move.
const INVENTORY_SCROLL_STEP := 48
const DEFAULT_BACKPACK_SLOTS := 24
const DEFAULT_CRAFT_QUEUE_SLOTS := 8
## One readout line above the queue. Zero minimum height collapses it, and the queue slides up.
const CRAFT_STATUS_LINE := 22.0
## Inventory page floor. Crafting drops it so the scroll fills the card instead of growing it.
const INVENTORY_SCROLL_MIN_Y := 360.0
## Designed InventoryPanel anchors: 496 by 580. Cell size is taken from this, never from the live control.
## The fitted backpack cell is already at least 64, so this card is not widened.
const INVENTORY_CARD_SIZE := Vector2(496.0, 580.0)
const INVENTORY_CARD_TOP := -360.0
## Suit station recipes. Static for_station("suit") -> Array[Dictionary].
const RecipesScript := preload("res://scripts/crafting/recipes.gd")
const ItemIcon := preload("res://scripts/ui/item_icon.gd")
const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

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
@onready var _inventory_scroll: ScrollContainer = $"%InventoryScroll"
@onready var _craft_queue: GridContainer = $"%CraftQueue"
@onready var _item_panel: PanelContainer = $"%ItemPanel"
@onready var _item_name: Label = $"%ItemName"
@onready var _item_blurb: Label = $"%ItemBlurb"
@onready var _tooltip: PanelContainer = $"%ItemTooltip"
@onready var _tooltip_label: Label = $"%ItemTooltipLabel"
@onready var _seed_label: Label = $"%SeedLabel"
@onready var _suit_label: Label = $"%SuitIntegrityLabel"
@onready var _hotbar: HBoxContainer = $"%Hotbar"
@onready var _death_overlay: Control = $"%DeathOverlay"
@onready var _last_grox_label: Label = $"%LastGroxLabel"
@onready var _pause_overlay: Control = $"%PauseOverlay"
@onready var _resume_button: Button = $"%ResumeButton"
@onready var _quit_button: Button = $"%QuitButton"
@onready var _fps_label: Label = $"%FpsLabel"

var _slot_panels: Array[PanelContainer] = []
var _slot_icons: Array[TextureRect] = []
var _slot_counts: Array[Label] = []
var _slot_idle: StyleBoxFlat
var _slot_hot: StyleBoxFlat
var _cell_idle: StyleBoxFlat
var _cell_hot: StyleBoxFlat
var _inventory_cells: Array[PanelContainer] = []
var _craft_cells: Array[PanelContainer] = []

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
## recipe index -> max_queueable at the previous row build. Used to bump 0 -> 1 only when crafting becomes possible.
var _craft_last_max: Dictionary = {}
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
## Backpack cell under the mouse while the inventory panel is open. 0 = none.
var _hovered_material_id := 0
## Material shown in the side panel. 0 = closed.
var _detail_id := 0
## Set when a cell drag starts, so the matching mouse-up does not open the side panel.
var _cell_dragged := false
var _tooltip_timer: Timer
var _tooltip_id := 0
var _tooltip_recipe := ""
var _tooltip_cell: Control
var _use_popup: PanelContainer
var _use_button: Button
var _use_item_id := 0
var _inventory_cell_px := 0
var _dev_panel: PanelContainer
var _dev_instant: CheckButton
var _dev_instant_craft: CheckButton
var _dev_fly: CheckButton
var _dev_open := false
var _dev_stat_fields: Dictionary = {}
var _dev_stat_pauses: Dictionary = {}
var _clock_label: Label
var _sky: Node
var _sky_has_clock := false
var _player: Node
var _interactor: Node
var _loading_overlay: Control
var _load_bar: ProgressBar
var _load_setup: Node


func _ready() -> void:
	add_to_group(&"game_hud")
	# Escape is read here while the tree is running and while it is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_loading_overlay()
	_connect_load_gate()
	_pause_overlay.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	_cache_slots()
	_prepare_slot_styles()
	_prepare_grid_styles()
	_prepare_tooltip_timer()
	_inventory_panel.visible = false
	_item_panel.visible = false
	_tooltip.visible = false
	_craft_queue.visible = false
	_death_overlay.visible = false
	_pause_overlay.visible = false
	_damage_label.visible = false
	_crosshair.visible = true
	_rads_bar.max_value = RADS_BAR_MAX
	_resume_button.pressed.connect(_on_resume_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_prepare_arrow_font()
	_prepare_craft_controls()
	_prepare_use_popup()
	_lock_inventory_card()
	_build_clock_label()
	_build_dev_panel()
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
	_connect_load_gate()


func _input(event: InputEvent) -> void:
	if _use_popup != null and _use_popup.visible and event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var click := event as InputEventMouseButton
		if not _use_popup.get_global_rect().has_point(click.global_position):
			_hide_use_popup()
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
	if _is_dev_key(event):
		if not _dead and not _quitting:
			_set_dev_open(not _dev_open)
			_handle_input()
		return
	# Runs before GUI and before Inventory._unhandled_input. Swallowing here keeps the
	# wheel off the hotbar and off craft SpinBoxes, including at the scroll limits.
	if menu_blocks_hotbar() and _swallow_blocked_hotbar_input(event):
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


## True while the inventory panel is open or the pause overlay is visible.
func menu_blocks_hotbar() -> bool:
	return _inventory_open or _pause_overlay.visible


func _swallow_blocked_hotbar_input(event: InputEvent) -> bool:
	if _is_mouse_wheel(event):
		_scroll_inventory_by_wheel(event)
		_handle_input()
		return true
	if not _is_hotbar_slot_press(event):
		return false
	# A focused craft count box still accepts digits. Every other number press is eaten
	# so Inventory.select_hotbar does not move the highlight.
	if _spin_line_has_focus():
		return false
	if _inventory_open and not _paused and not _dead:
		_try_bind_hovered_hotbar(event)
	_handle_input()
	return true


func _is_mouse_wheel(event: InputEvent) -> bool:
	if event is not InputEventMouseButton:
		return false
	var button := (event as InputEventMouseButton).button_index
	return (
		button == MOUSE_BUTTON_WHEEL_UP
		or button == MOUSE_BUTTON_WHEEL_DOWN
		or button == MOUSE_BUTTON_WHEEL_LEFT
		or button == MOUSE_BUTTON_WHEEL_RIGHT
	)


func _scroll_inventory_by_wheel(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse == null or not mouse.pressed or _inventory_scroll == null:
		return
	var direction := 0
	if mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = -1
	elif mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		direction = 1
	else:
		return
	var current := _inventory_scroll.scroll_vertical
	var next := current + direction * INVENTORY_SCROLL_STEP
	var bar := _inventory_scroll.get_v_scroll_bar()
	if bar != null:
		next = clampi(next, int(round(bar.min_value)), int(round(bar.max_value)))
	# Assign even when next == current (already at the top or the bottom).
	_inventory_scroll.scroll_vertical = next


func _is_hotbar_slot_press(event: InputEvent) -> bool:
	for slot in HOTBAR_SLOTS:
		var action_name := "slot_%d" % (slot + 1)
		if InputMap.has_action(action_name) and event.is_action_pressed(action_name):
			return true
	return false


func _spin_line_has_focus() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	var focus := viewport.gui_get_focus_owner()
	if focus is LineEdit:
		return focus.get_parent() is SpinBox
	return false


func _restart_world() -> void:
	if _quitting:
		return
	# Same world, same terrain, same bags. Do not drain voxels or delete the session database.
	_respawn_player()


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
		var root := _hotbar.get_child(i) as Control
		var square := root.get_node("Square") as PanelContainer
		_slot_panels.append(square)
		var number := root.get_node("Number") as Label
		number.text = str(i + 1)
		number.add_theme_font_size_override("font_size", 11)
		var icon := square.get_node("Icon") as TextureRect
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.visible = false
		_slot_icons.append(icon)
		var stack_count := square.get_node("Count") as Label
		stack_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_slot_counts.append(stack_count)
		root.mouse_filter = Control.MOUSE_FILTER_STOP
		square.mouse_filter = Control.MOUSE_FILTER_STOP
		square.gui_input.connect(_on_slot_gui_input.bind(i))
		root.gui_input.connect(_on_slot_gui_input.bind(i))
		square.set_drag_forwarding(Callable(), _can_drop_on_slot, _drop_on_slot.bind(i))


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


func _prepare_grid_styles() -> void:
	if _slot_idle != null:
		_cell_idle = _slot_idle.duplicate() as StyleBoxFlat
	else:
		_cell_idle = _make_slot_style(Color(0.32, 0.34, 0.32, 0.7), Color(0.05, 0.06, 0.07, 0.82))
	_cell_idle.content_margin_left = 3.0
	_cell_idle.content_margin_top = 3.0
	_cell_idle.content_margin_right = 3.0
	_cell_idle.content_margin_bottom = 3.0
	_cell_hot = _cell_idle.duplicate() as StyleBoxFlat
	_cell_hot.border_color = Color(0.9, 0.72, 0.36, 0.95)
	_cell_hot.set_border_width_all(2)


func _prepare_tooltip_timer() -> void:
	_tooltip_timer = Timer.new()
	_tooltip_timer.name = "TooltipTimer"
	_tooltip_timer.one_shot = true
	_tooltip_timer.wait_time = TOOLTIP_DELAY_SEC
	_tooltip_timer.timeout.connect(_on_tooltip_timeout)
	add_child(_tooltip_timer)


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
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(group_name)


func _sync_already_dead() -> void:
	if _dead:
		return
	var player := _player_node()
	if player == null:
		return
	var alive: Variant = player.get("alive")
	if alive is bool and not bool(alive):
		_on_player_died()


func _process(_delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_process_body(_delta)
	_FrameSpikeLog.record_hud(float(Time.get_ticks_usec() - started_usec) / 1000.0)


func _process_body(_delta: float) -> void:
	_refresh_load_bar()
	var fps_text := str(Engine.get_frames_per_second())
	if _fps_label.text != fps_text:
		_fps_label.text = fps_text
	_refresh_clock()
	# Job timer only. Rebuilding rows here would reset the count boxes.
	if _inventory_open and _crafting_page:
		_refresh_craft_status()
		_sync_recipe_hover()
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
	_sync_dev_stat_fields_from(snapshot)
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
		if _altimeter_label.text != "Alt  -- m":
			_altimeter_label.text = "Alt  -- m"
		return
	var line := "Alt  %.0f m" % altitude
	if depth > DEPTH_SHOW_M:
		line += "   %.1f m below surface" % depth
	if _altimeter_label.text != line:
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
			var amount := _amount_of(amounts, id)
			_slot_icons[i].texture = ItemIcon.texture_for(id)
			_slot_icons[i].visible = true
			_slot_counts[i].text = str(amount) if amount > 0 else ""
		else:
			_slot_icons[i].texture = null
			_slot_icons[i].visible = false
			_slot_counts[i].text = ""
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
	var id := _material_id_from_drag(data)
	if id <= 0 or _inventory == null:
		return false
	return int(_inventory.call(&"count", id)) > 0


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
	_hotbar.z_index = 2 if open else 0
	if not open:
		_hovered_material_id = 0
		_detail_id = 0
		_hide_tooltip()
		_hide_use_popup()
	_sync_detail_panel()
	if open:
		# Tab opens on the backpack. The crafting page is only reached from the button.
		if opening:
			_crafting_page = false
		_refresh_open_page()
	_apply_look_lock()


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
	_suit_label.visible = not _crafting_page
	_set_craft_chrome_visible(_crafting_page)
	_inventory_title.text = "CRAFTING" if _crafting_page else "INVENTORY"
	_inventory_list.add_theme_constant_override("separation", 10 if _crafting_page else 6)
	if _crafting_page:
		_place_craft_status_in_suit_spot()
	_fit_recipe_scroll()
	_lock_inventory_card()
	_sync_detail_panel()


func _prepare_craft_controls() -> void:
	_page_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_page_button.focus_mode = Control.FOCUS_NONE
	_page_button.text = PAGE_TO_CRAFT
	if _arrow_font != null:
		_page_button.add_theme_font_override("font", _arrow_font)
	if not _page_button.pressed.is_connected(_on_page_button_pressed):
		_page_button.pressed.connect(_on_page_button_pressed)
	_craft_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_status.clip_text = true
	_craft_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_craft_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_craft_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_craft_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_craft_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_craft_status.custom_minimum_size = Vector2(0, CRAFT_STATUS_LINE)
	# Autowrap keeps a long recipe title from reporting the full string as minimum width.
	_craft_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_craft_status.max_lines_visible = 1
	_place_craft_status_in_suit_spot()
	_set_craft_chrome_visible(false)
	_inventory_hint.visible = true
	_suit_label.visible = true


func _place_craft_status_in_suit_spot() -> void:
	var row := _craft_queue.get_parent() if _craft_queue != null else null
	var box: Node = row.get_parent() if row != null else _suit_label.get_parent()
	if box == null or _craft_status == null:
		return
	if _craft_status.get_parent() != box:
		_craft_status.reparent(box)
	if row != null and row.get_parent() == box:
		var row_index := row.get_index()
		var status_index := _craft_status.get_index()
		# Immediately above the queue. move_child's index is the slot after removal.
		var target := row_index if status_index > row_index else maxi(row_index - 1, 0)
		if status_index != target:
			box.move_child(_craft_status, target)
	_craft_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_craft_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_craft_status.custom_minimum_size = Vector2(0, CRAFT_STATUS_LINE)


func _set_craft_chrome_visible(show: bool) -> void:
	if _craft_status != null:
		_craft_status.visible = show
	if _craft_queue == null:
		return
	_craft_queue.visible = show
	var row := _craft_queue.get_parent() as CanvasItem
	if row != null and row != _craft_status:
		row.visible = show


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
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
		_add_craft_row(grid, i, recipe)
	if any:
		_inventory_list.add_child(grid)
	else:
		grid.free()
		var empty := Label.new()
		empty.text = "No suit recipes"
		empty.add_theme_color_override("font_color", COLOR_MUTED)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_inventory_list.add_child(empty)
	_rebuilding_craft = false
	_refresh_craft_queue()
	_lock_inventory_card()


func _capture_craft_counts() -> void:
	if _inventory_list == null:
		return
	_capture_craft_counts_under(_inventory_list)


func _capture_craft_counts_under(node: Node) -> void:
	for child in node.get_children():
		if child.has_meta(&"recipe_index"):
			var index := int(child.get_meta(&"recipe_index"))
			var spin := child.find_child("CraftCount", true, false) as SpinBox
			if spin != null:
				_craft_batch[index] = int(round(spin.value))
		_capture_craft_counts_under(child)


func _add_craft_row(grid: GridContainer, index: int, recipe: Dictionary) -> void:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 4)
	wrap.mouse_filter = Control.MOUSE_FILTER_PASS
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.set_meta(&"recipe_index", index)
	wrap.set_meta(&"recipe_tip", _recipe_line(recipe))

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picture := TextureRect.new()
	# Recipe rows stay 32. texture_for_recipe is the half-size copy of the 64 slot icon.
	picture.custom_minimum_size = Vector2(32, 32)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picture.texture = ItemIcon.texture_for_recipe(recipe)
	header.add_child(picture)
	var title := Label.new()
	title.text = str(recipe.get("title", "Recipe"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.clip_text = true
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 1
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", COLOR_READOUT)
	title.add_theme_font_size_override("font_size", 14)
	header.add_child(title)

	var max_count := _max_queueable(index)
	var stored := int(_craft_batch.get(index, 1))
	# Only when crafting was impossible and now is not. A chosen 0 stays 0 while ingredients remain.
	if stored <= 0 and int(_craft_last_max.get(index, -1)) == 0 and max_count >= 1:
		stored = 1
	var clamped := clampi(stored, 0, max_count)
	_craft_batch[index] = clamped
	_craft_last_max[index] = max_count

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 4)
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var min_button := _make_craft_limit_button("Min")
	var spin := SpinBox.new()
	spin.name = "CraftCount"
	spin.min_value = 0.0
	spin.max_value = float(max_count)
	spin.step = 1.0
	spin.rounded = true
	spin.allow_greater = false
	spin.allow_lesser = false
	spin.alignment = HORIZONTAL_ALIGNMENT_CENTER
	spin.custom_minimum_size = Vector2(54, 26)
	spin.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	spin.mouse_filter = Control.MOUSE_FILTER_STOP
	spin.value = float(clamped)
	_style_spin(spin)
	spin.value_changed.connect(_on_craft_count_changed.bind(index))
	var max_button := _make_craft_limit_button("Max")
	var craft := _make_craft_limit_button("Craft")
	craft.custom_minimum_size = Vector2(52, 26)
	craft.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	min_button.pressed.connect(_on_craft_min_pressed.bind(spin))
	max_button.pressed.connect(_on_craft_max_pressed.bind(index, spin))
	craft.pressed.connect(_on_craft_pressed.bind(index, spin))
	controls.add_child(min_button)
	controls.add_child(spin)
	controls.add_child(max_button)
	controls.add_child(craft)

	wrap.add_child(header)
	wrap.add_child(controls)
	grid.add_child(wrap)


func _make_craft_limit_button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(36, 26)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	_style_like_page_button(button)
	_tighten_button(button)
	button.add_theme_font_size_override("font_size", 12)
	return button


func _tighten_button(button: Button) -> void:
	for state_name in ["normal", "hover", "pressed", "focus"]:
		var style := button.get_theme_stylebox(state_name)
		if style is StyleBoxFlat:
			var box := (style as StyleBoxFlat).duplicate() as StyleBoxFlat
			box.content_margin_left = 4.0
			box.content_margin_right = 4.0
			box.content_margin_top = 2.0
			box.content_margin_bottom = 2.0
			button.add_theme_stylebox_override(state_name, box)


func _on_craft_min_pressed(spin: SpinBox) -> void:
	if is_instance_valid(spin):
		spin.value = 0.0


func _on_craft_max_pressed(index: int, spin: SpinBox) -> void:
	if not is_instance_valid(spin):
		return
	var cap := _max_queueable(index)
	spin.max_value = float(cap)
	spin.value = float(cap)


func _recipe_line(recipe: Dictionary) -> String:
	var inputs := _stack_plain(recipe.get("inputs", {}))
	var outputs := _stack_plain(recipe.get("outputs", {}))
	if inputs.is_empty():
		inputs = "—"
	if outputs.is_empty():
		outputs = "—"
	return "%s  %s  %s" % [inputs, ARROW_RIGHT, outputs]


func _stack_plain(raw: Variant) -> String:
	if typeof(raw) != TYPE_DICTIONARY:
		return ""
	var stacks: Dictionary = raw
	var parts := PackedStringArray()
	for key in stacks.keys():
		var id := int(key)
		var amount := int(stacks[key])
		if amount <= 0:
			continue
		parts.append("%d %s" % [amount, MaterialDB.display_name(id)])
	return ", ".join(parts)


func _on_craft_count_changed(value: float, index: int) -> void:
	if _rebuilding_craft:
		return
	_craft_batch[index] = maxi(0, int(round(value)))


func _on_craft_pressed(index: int, spin: SpinBox) -> void:
	var max_count := _max_queueable(index)
	var count := 0
	if is_instance_valid(spin):
		count = clampi(int(round(spin.value)), 0, max_count)
		_craft_batch[index] = count
	if count <= 0 or max_count <= 0:
		return
	var crafter := _suit_crafter()
	if crafter == null or not crafter.has_method(&"queue_jobs"):
		_show_crafter_unavailable()
		return
	crafter.call(&"queue_jobs", index, count)


func _max_queueable(recipe_index: int) -> int:
	var crafter := _suit_crafter()
	if crafter == null or not crafter.has_method(&"max_queueable"):
		return 0
	return maxi(0, int(crafter.call(&"max_queueable", recipe_index)))


func _refresh_craft_queue() -> void:
	if _craft_queue == null:
		return
	var slot_count := _craft_queue_slot_count()
	var row := _craft_queue.get_parent()
	if row is BoxContainer:
		(row as BoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	if row is Control and row != _craft_status:
		(row as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_craft_queue.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_craft_queue.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_craft_queue.columns = mini(maxi(slot_count, 1), 8)
	_craft_queue.add_theme_constant_override("h_separation", 4)
	_craft_queue.add_theme_constant_override("v_separation", 0)
	var stale := _craft_cells.is_empty() or _craft_cells[0].custom_minimum_size.x != float(QUEUE_CELL)
	if _craft_cells.size() != slot_count or _craft_queue.get_child_count() != slot_count or stale:
		var old := _craft_queue.get_children()
		for child in old:
			_craft_queue.remove_child(child)
			child.free()
		_craft_cells.clear()
		for _i in slot_count:
			var cell := _make_square(false, QUEUE_CELL)
			_craft_queue.add_child(cell)
			_craft_cells.append(cell)
	var icons: Array = []
	var crafter := _suit_crafter()
	if crafter != null and crafter.has_method(&"queue_icons"):
		var raw: Variant = crafter.call(&"queue_icons")
		if raw is Array:
			icons = raw
	var recipes := _suit_recipes()
	for i in _craft_cells.size():
		var recipe_index := -1
		var amount := 0
		if i < icons.size() and icons[i] is Dictionary:
			var entry: Dictionary = icons[i]
			recipe_index = int(entry.get("recipe_index", -1))
			amount = int(entry.get("count", 0))
		var recipe: Dictionary = {}
		if recipe_index >= 0 and recipe_index < recipes.size() and recipes[recipe_index] is Dictionary:
			recipe = recipes[recipe_index]
		_paint_recipe_square(_craft_cells[i], recipe, amount)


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
	_fit_craft_status(status)


func _show_crafter_unavailable() -> void:
	if _craft_status == null:
		return
	_set_craft_chrome_visible(_crafting_page)
	_fit_craft_status("Crafter unavailable")


func _fit_craft_status(status: String) -> void:
	if _craft_status.text == status and is_equal_approx(_craft_status.custom_minimum_size.y, CRAFT_STATUS_LINE):
		return
	_craft_status.text = status
	# Full width of the card, one line tall. A long title must not grow the panel.
	_craft_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_craft_status.custom_minimum_size = Vector2(0, CRAFT_STATUS_LINE)


func _fit_recipe_scroll() -> void:
	if _inventory_scroll == null:
		return
	_inventory_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _crafting_page:
		# No 360px floor. The locked card stays 496x580 and this scroll takes what remains.
		_inventory_scroll.custom_minimum_size = Vector2.ZERO
	else:
		_inventory_scroll.custom_minimum_size = Vector2(0, INVENTORY_SCROLL_MIN_Y)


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
	if not _inventory_open:
		return
	_hide_use_popup()
	_clear_inventory_rows()
	var cell_px := _backpack_cell_px()
	var equipment := _make_equipment_row(cell_px)
	equipment.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_inventory_list.add_child(equipment)
	var grid := GridContainer.new()
	grid.columns = GRID_COLUMNS
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_inventory_list.add_child(grid)
	var slots := _backpack_slot_count()
	for i in slots:
		var stack := _backpack_stack(i)
		var id := int(stack.get("id", 0))
		var amount := int(stack.get("count", 0))
		var cell := _make_square(true, cell_px)
		_paint_square(cell, id, amount)
		_bind_storage_cell(cell, "backpack", i, id, true)
		grid.add_child(cell)
		_inventory_cells.append(cell)
	if _detail_id > 0 and _visible_stack_count(_detail_id) <= 0:
		_detail_id = 0
	_mark_selected_cell()
	_sync_detail_panel()
	_lock_inventory_card()
	call_deferred(&"_resync_hovered_inventory_row")


func _lock_inventory_card() -> void:
	if _inventory_panel == null:
		return
	_inventory_panel.clip_contents = true
	_inventory_panel.custom_minimum_size = INVENTORY_CARD_SIZE
	_inventory_panel.offset_left = -INVENTORY_CARD_SIZE.x * 0.5
	_inventory_panel.offset_right = INVENTORY_CARD_SIZE.x * 0.5
	_inventory_panel.offset_top = INVENTORY_CARD_TOP
	_inventory_panel.offset_bottom = INVENTORY_CARD_TOP + INVENTORY_CARD_SIZE.y


func _backpack_cell_px() -> int:
	if _inventory_cell_px > 0:
		return _inventory_cell_px
	# Inner area of the locked card. Style margins are 12 and 12; the old height reserve was 176.
	var inner_w := INVENTORY_CARD_SIZE.x - 24.0
	var inner_h := INVENTORY_CARD_SIZE.y - 176.0
	var sep := 4.0
	var from_w := int((inner_w - sep * float(GRID_COLUMNS - 1)) / float(GRID_COLUMNS))
	# One equipment row, its caption, the gap, and four backpack rows.
	var chrome := 16.0 + 8.0 + sep * 3.0
	var from_h := int((inner_h - chrome) / 5.0)
	# Floor is 64. Width and height of the locked card already fit a larger cell.
	_inventory_cell_px = clampi(mini(from_w, from_h), 64, 84)
	return _inventory_cell_px


func _make_equipment_row(cell_px: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var count := 5
	if _inventory != null and _inventory.has_method(&"equipment_capacity"):
		count = int(_inventory.call(&"equipment_capacity"))
	for i in count:
		var stack := _equipment_stack(i)
		var id := int(stack.get("id", 0))
		var amount := int(stack.get("count", 0))
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		column.mouse_filter = Control.MOUSE_FILTER_STOP
		column.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var cell := _make_square(true, cell_px)
		_paint_square(cell, id, amount)
		_bind_storage_cell(cell, "equipment", i, id, false)
		column.add_child(cell)
		var caption := Label.new()
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var label := "Upgrade"
		if i < EQUIP_LABELS.size():
			label = EQUIP_LABELS[i]
		caption.text = label
		caption.add_theme_font_size_override("font_size", 11)
		caption.add_theme_color_override("font_color", COLOR_MUTED)
		column.add_child(caption)
		column.gui_input.connect(_on_cell_gui_input.bind(id, false))
		column.set_drag_forwarding(_cancel_drag, _can_drop_storage.bind("equipment", i), _drop_storage.bind("equipment", i))
		row.add_child(column)
		_inventory_cells.append(cell)
	return row


func _backpack_stack(index: int) -> Dictionary:
	if _inventory == null or not _inventory.has_method(&"backpack_slot"):
		return {"id": 0, "count": 0}
	var raw: Variant = _inventory.call(&"backpack_slot", index)
	if raw is Dictionary:
		return raw
	return {"id": 0, "count": 0}


func _equipment_stack(index: int) -> Dictionary:
	if _inventory == null or not _inventory.has_method(&"equipment_slot"):
		return {"id": 0, "count": 0}
	var raw: Variant = _inventory.call(&"equipment_slot", index)
	if raw is Dictionary:
		return raw
	return {"id": 0, "count": 0}


func _visible_stack_count(id: int) -> int:
	var total := _held_count(id)
	if _inventory != null and _inventory.has_method(&"equipment_capacity") and _inventory.has_method(&"equipment_slot"):
		var count := int(_inventory.call(&"equipment_capacity"))
		for i in count:
			var stack := _equipment_stack(i)
			if int(stack.get("id", 0)) == id:
				total += int(stack.get("count", 0))
	return total


func _clear_inventory_rows() -> void:
	_hide_use_popup()
	_hovered_material_id = 0
	_inventory_cells.clear()
	_hide_tooltip()
	for child in _inventory_list.get_children():
		_inventory_list.remove_child(child)
		child.free()


func _held_count(id: int) -> int:
	if _inventory == null or id <= 0 or not _inventory.has_method(&"count"):
		return 0
	return int(_inventory.call(&"count", id))


func _make_square(interactive: bool, size: int = -1) -> PanelContainer:
	if size < 0:
		size = CELL_SIZE
	var cell := PanelContainer.new()
	cell.custom_minimum_size = Vector2(size, size)
	cell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	cell.focus_mode = Control.FOCUS_NONE
	cell.clip_contents = true
	if _cell_idle != null:
		cell.add_theme_stylebox_override("panel", _cell_idle)
	# PanelContainer fits every child to the content rect, so the count sits on the icon.
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cell.add_child(icon)
	var count := Label.new()
	count.name = "Count"
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	count.clip_text = true
	count.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	count.add_theme_font_size_override("font_size", 12 if size >= 40 else 10)
	count.add_theme_color_override("font_color", Color(0.93, 0.95, 0.92, 1))
	count.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.02, 0.95))
	count.add_theme_constant_override("outline_size", 4)
	cell.add_child(count)
	return cell


func _paint_square(cell: PanelContainer, id: int, amount: int) -> void:
	cell.set_meta(&"material_id", id)
	var icon := cell.get_node("Icon") as TextureRect
	var count := cell.get_node("Count") as Label
	if id <= 0 or amount <= 0:
		icon.texture = null
		count.text = ""
		return
	icon.texture = ItemIcon.texture_for(id)
	count.text = str(amount)


func _bind_storage_cell(cell: Control, source: String, index: int, id: int, allow_use: bool) -> void:
	cell.gui_input.connect(_on_cell_gui_input.bind(id, allow_use))
	cell.mouse_entered.connect(_on_cell_hover.bind(id, cell))
	cell.mouse_exited.connect(_on_cell_unhover.bind(id, cell))
	cell.set_drag_forwarding(
		_drag_storage.bind(cell, source, index),
		_can_drop_storage.bind(source, index),
		_drop_storage.bind(source, index)
	)


func _on_cell_gui_input(event: InputEvent, id: int, allow_use: bool) -> void:
	if event is not InputEventMouseButton:
		return
	var mouse := event as InputEventMouseButton
	if mouse.button_index == MOUSE_BUTTON_RIGHT and mouse.pressed:
		if allow_use:
			_open_use_popup(id, mouse.global_position)
		return
	if mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse.pressed:
		_cell_dragged = false
		return
	if _cell_dragged:
		_cell_dragged = false
		return
	if id <= 0:
		_detail_id = 0
		_sync_detail_panel()
		_mark_selected_cell()
		return
	_detail_id = id
	_sync_detail_panel()
	_mark_selected_cell()


func _mark_selected_cell() -> void:
	for cell in _inventory_cells:
		if not is_instance_valid(cell):
			continue
		var id := int(cell.get_meta(&"material_id", 0))
		var selected := id > 0 and id == _detail_id
		var style := _cell_hot if selected else _cell_idle
		if style != null:
			cell.add_theme_stylebox_override("panel", style)


func _sync_detail_panel() -> void:
	if _item_panel == null:
		return
	var show := (
		_detail_id > 0
		and _inventory_open
		and not _crafting_page
		and not _paused
		and not _dead
	)
	_item_panel.visible = show
	if not show:
		return
	_item_name.text = MaterialDB.display_name(_detail_id)
	var blurb := _material_blurb(_detail_id)
	_item_blurb.text = blurb
	_item_blurb.visible = not blurb.is_empty()


func _material_blurb(id: int) -> String:
	if not MaterialDB.has_method(&"blurb"):
		return ""
	return str(MaterialDB.call(&"blurb", id)).strip_edges()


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
		if event is InputEventKey and (event as InputEventKey).echo:
			return true
		# assign_hotbar only. bind_hotbar also selects the slot; number keys must not.
		_inventory.call(&"assign_hotbar", slot, id)
		return true
	return false


func _on_cell_hover(id: int, cell: Control) -> void:
	_hovered_material_id = id
	if id <= 0:
		cell.modulate = Color(1, 1, 1, 1)
		_hide_tooltip()
		return
	cell.modulate = Color(1.18, 1.12, 0.92, 1.0)
	_arm_tooltip(id, cell)


func _on_cell_unhover(id: int, cell: Control) -> void:
	cell.modulate = Color(1, 1, 1, 1)
	if _hovered_material_id == id:
		_hovered_material_id = 0
	if _tooltip_cell == cell:
		_hide_tooltip()


func _arm_tooltip(id: int, cell: Control) -> void:
	_tooltip_id = id
	_tooltip_recipe = ""
	_tooltip_cell = cell
	if _tooltip != null:
		_tooltip.visible = false
	if _tooltip_timer != null:
		_tooltip_timer.start()


func _arm_recipe_tooltip(text: String, row: Control) -> void:
	if text.is_empty():
		_hide_tooltip()
		return
	_tooltip_id = 0
	_tooltip_recipe = text
	_tooltip_cell = row
	if _tooltip != null:
		_tooltip.visible = false
	if _tooltip_timer != null:
		_tooltip_timer.start()


func _sync_recipe_hover() -> void:
	var row := _recipe_row_at_pointer()
	if row == null:
		if _tooltip_cell != null and _tooltip_cell.has_meta(&"recipe_tip"):
			_hide_tooltip()
		return
	var text := str(row.get_meta(&"recipe_tip", ""))
	if _tooltip_cell == row and _tooltip_recipe == text:
		return
	_arm_recipe_tooltip(text, row)


func _recipe_row_at_pointer() -> Control:
	var viewport := get_viewport()
	if viewport == null:
		return null
	var node: Node = viewport.gui_get_hovered_control()
	while node != null:
		if node is Control and (node as Control).has_meta(&"recipe_tip"):
			return node as Control
		if node == _inventory_list:
			return null
		node = node.get_parent()
	return null


func _hide_tooltip() -> void:
	_tooltip_id = 0
	_tooltip_recipe = ""
	_tooltip_cell = null
	if _tooltip_timer != null:
		_tooltip_timer.stop()
	if _tooltip != null:
		_tooltip.visible = false


func _on_tooltip_timeout() -> void:
	if _tooltip == null or _tooltip_label == null:
		return
	if not is_instance_valid(_tooltip_cell):
		return
	var text := _tooltip_recipe
	if text.is_empty():
		if _tooltip_id <= 0:
			return
		text = MaterialDB.display_name(_tooltip_id)
	_tooltip_label.text = text
	_tooltip.visible = true
	_tooltip.reset_size()
	var rect := _tooltip_cell.get_global_rect()
	var tip_size := _tooltip.get_combined_minimum_size()
	var pos := Vector2(rect.position.x, rect.position.y + rect.size.y + 4.0)
	var viewport := get_viewport()
	if viewport != null:
		var view_size := viewport.get_visible_rect().size
		if pos.x + tip_size.x > view_size.x - 8.0:
			pos.x = maxf(8.0, view_size.x - tip_size.x - 8.0)
		if pos.y + tip_size.y > view_size.y - 8.0:
			pos.y = maxf(8.0, rect.position.y - tip_size.y - 4.0)
	_tooltip.global_position = pos


func _resync_hovered_inventory_row() -> void:
	if not _inventory_open or _crafting_page or not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var id := _material_id_from_hovered_control(viewport.gui_get_hovered_control())
	_hovered_material_id = id
	var hovered_cell: Control = null
	for cell in _inventory_cells:
		if not is_instance_valid(cell):
			continue
		var cell_id := int(cell.get_meta(&"material_id", 0))
		var hot := cell_id == id and id > 0
		cell.modulate = Color(1.18, 1.12, 0.92, 1.0) if hot else Color(1, 1, 1, 1)
		if hot:
			hovered_cell = cell
	if hovered_cell != null:
		_arm_tooltip(id, hovered_cell)
	else:
		_hide_tooltip()


func _material_id_from_hovered_control(control: Control) -> int:
	var node: Node = control
	while node != null:
		if node is Control and (node as Control).has_meta(&"material_id"):
			return int((node as Control).get_meta(&"material_id"))
		if node == _inventory_list:
			break
		node = node.get_parent()
	return 0


func _drag_storage(_at: Vector2, row: Control, source: String, index: int) -> Variant:
	var id := int(row.get_meta(&"material_id", 0))
	if id <= 0:
		return null
	_cell_dragged = true
	_hide_tooltip()
	_hide_use_popup()
	var preview := HBoxContainer.new()
	preview.add_theme_constant_override("separation", 8)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = ItemIcon.texture_for(id)
	var label := Label.new()
	label.text = MaterialDB.display_name(id)
	label.add_theme_color_override("font_color", COLOR_READOUT)
	preview.add_child(icon)
	preview.add_child(label)
	row.set_drag_preview(preview)
	var amount := 0
	var count_label := row.get_node_or_null("Count") as Label
	if count_label != null and count_label.text.is_valid_int():
		amount = int(count_label.text)
	return {"source": source, "slot": index, "material_id": id, "count": amount}


func _can_drop_storage(_at: Vector2, data: Variant, source: String, index: int) -> bool:
	if _inventory == null or not _inventory.has_method(&"can_accept_drop"):
		return false
	return bool(_inventory.call(&"can_accept_drop", data, source, index))


func _drop_storage(_at: Vector2, data: Variant, source: String, index: int) -> void:
	if _dead or _paused or _inventory == null or not _inventory.has_method(&"handle_drop"):
		return
	_inventory.call(&"handle_drop", data, source, index)


func _cancel_drag(_at: Vector2) -> Variant:
	return null


func _prepare_use_popup() -> void:
	_use_popup = PanelContainer.new()
	_use_popup.name = "UsePopup"
	_use_popup.visible = false
	_use_popup.z_index = 30
	_use_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.05, 0.058, 0.068, 0.96)
	panel.border_color = Color(0.42, 0.4, 0.34, 0.75)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(2)
	panel.content_margin_left = 4.0
	panel.content_margin_top = 4.0
	panel.content_margin_right = 4.0
	panel.content_margin_bottom = 4.0
	_use_popup.add_theme_stylebox_override("panel", panel)
	_use_button = Button.new()
	_use_button.text = "Use"
	_use_button.custom_minimum_size = Vector2(72, 28)
	_use_button.focus_mode = Control.FOCUS_NONE
	_style_like_page_button(_use_button)
	_use_button.pressed.connect(_on_use_pressed)
	_use_popup.add_child(_use_button)
	add_child(_use_popup)


func _open_use_popup(id: int, at: Vector2) -> void:
	if _use_popup == null or id <= 0 or MaterialDB.hotbar_use(id).is_empty() or _held_count(id) <= 0:
		_hide_use_popup()
		return
	_use_item_id = id
	_use_popup.visible = true
	_use_popup.reset_size()
	var tip := _use_popup.get_combined_minimum_size()
	var pos := at
	var viewport := get_viewport()
	if viewport != null:
		var view_size := viewport.get_visible_rect().size
		if pos.x + tip.x > view_size.x - 8.0:
			pos.x = maxf(8.0, view_size.x - tip.x - 8.0)
		if pos.y + tip.y > view_size.y - 8.0:
			pos.y = maxf(8.0, at.y - tip.y - 4.0)
	_use_popup.global_position = pos


func _hide_use_popup() -> void:
	_use_item_id = 0
	if _use_popup != null:
		_use_popup.visible = false


func _on_use_pressed() -> void:
	var id := _use_item_id
	_hide_use_popup()
	_use_stack(id)


func _use_stack(id: int) -> void:
	var kind := MaterialDB.hotbar_use(id)
	if kind.is_empty():
		return
	var interactor := _voxel_interactor()
	if interactor != null and interactor.has_method(&"use_item"):
		interactor.call(&"use_item", id)
		return
	if _inventory == null or not bool(_inventory.call(&"try_consume", id, 1)):
		return
	if _stats != null and _stats.has_method(&"apply_item_use"):
		_stats.call(&"apply_item_use", kind)


func _player_node() -> Node:
	if is_instance_valid(_player) and _player.is_in_group(&"player"):
		return _player
	_player = null
	_interactor = null
	var tree := get_tree()
	if tree == null:
		return null
	_player = tree.get_first_node_in_group(&"player")
	return _player


func _voxel_interactor() -> Node:
	if is_instance_valid(_interactor):
		return _interactor
	var player := _player_node()
	if player == null:
		return null
	_interactor = player.find_child("VoxelInteractor", true, false)
	return _interactor


func _paint_recipe_square(cell: PanelContainer, recipe: Dictionary, amount: int) -> void:
	var icon := cell.get_node("Icon") as TextureRect
	var count := cell.get_node("Count") as Label
	if recipe.is_empty() or amount <= 0:
		icon.texture = null
		count.text = ""
		cell.set_meta(&"material_id", 0)
		return
	icon.texture = ItemIcon.texture_for_recipe(recipe)
	count.text = str(amount)
	cell.set_meta(&"material_id", 0)


func _balance_int(key: String, fallback: int) -> int:
	if not (key in Balance):
		return fallback
	return int(Balance.get(key))


func _backpack_slot_count() -> int:
	if _inventory != null and _inventory.has_method(&"backpack_capacity"):
		return maxi(0, int(_inventory.call(&"backpack_capacity")))
	return maxi(0, _balance_int("backpack_slots", DEFAULT_BACKPACK_SLOTS))


func _craft_queue_slot_count() -> int:
	return maxi(0, _balance_int("craft_queue_slots", DEFAULT_CRAFT_QUEUE_SLOTS))


func _refresh_seed_label() -> void:
	if _seed_label == null:
		return
	_seed_label.text = "Seed %d" % _balance_int("world_seed", 0)


func _set_player_input_locked(locked: bool) -> void:
	if _dead:
		return
	var player := _player_node()
	if player != null and player.has_method("set_input_locked"):
		player.call("set_input_locked", locked)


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
	_detail_id = 0
	_inventory_panel.visible = false
	_hide_tooltip()
	_hide_use_popup()
	_sync_detail_panel()
	_crosshair.visible = false
	_hotbar.z_index = 0
	_dev_open = false
	if _dev_panel != null:
		_dev_panel.visible = false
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
		_hide_tooltip()
		_hide_use_popup()
		_sync_detail_panel()
		_refresh_seed_label()
		_set_player_input_locked(true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_resume_button.grab_focus()
		return
	_inventory_panel.visible = _inventory_open
	_hotbar.z_index = 2 if _inventory_open else 0
	_sync_detail_panel()
	_apply_look_lock()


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
	await _await_voxel_shutdown(tree)
	if not is_inside_tree():
		return
	tree.change_scene_to_file("res://scenes/main_menu.tscn")


## The terrain process stays enabled. prepare_and_wait only stops new viewer loads.
func _await_voxel_shutdown(tree: SceneTree) -> void:
	if tree == null:
		return
	await VoxelShutdown.prepare_and_wait(tree)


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


func _is_dev_key(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		return key.keycode == KEY_F1 or key.physical_keycode == KEY_F1
	return false


func _respawn_player() -> void:
	var tree := get_tree()
	if tree == null:
		return
	if _stats != null and _stats.has_method(&"restore_for_respawn"):
		_stats.call(&"restore_for_respawn")
	var player := _player_node()
	if player == null or not player.has_method(&"respawn_at_world_spawn"):
		return
	player.call(&"respawn_at_world_spawn")
	_dead = false
	_paused = false
	if _pause_overlay != null:
		_pause_overlay.visible = false
	tree.paused = false
	_dev_open = false
	if _dev_panel != null:
		_dev_panel.visible = false
	_death_overlay.visible = false
	_inventory_open = false
	if _inventory_panel != null:
		_inventory_panel.visible = false
	_hotbar.z_index = 0
	_apply_look_lock()


func _apply_look_lock() -> void:
	if _dead or _paused:
		return
	var locked := _inventory_open or _dev_open
	_crosshair.visible = not locked
	_set_player_input_locked(locked)


func _set_dev_open(open: bool) -> void:
	if not open:
		_release_dev_stat_focus()
	_dev_open = open
	if _dev_panel != null:
		_dev_panel.visible = open
	if open:
		_sync_dev_checks()
	if _paused or _dead:
		return
	_apply_look_lock()


func _sync_dev_checks() -> void:
	if _dev_instant != null:
		_dev_instant.set_pressed_no_signal(DevFlagsScript.instant_mine)
	if _dev_instant_craft != null:
		_dev_instant_craft.set_pressed_no_signal(DevFlagsScript.instant_craft)
	if _dev_fly != null:
		_dev_fly.set_pressed_no_signal(DevFlagsScript.fly)
	for key in _dev_stat_pauses.keys():
		var pause := _dev_stat_pauses[key] as CheckBox
		if pause != null:
			pause.set_pressed_no_signal(DevFlagsScript.stat_is_paused(str(key)))
	_sync_dev_stat_fields()


func _on_dev_instant_toggled(on: bool) -> void:
	DevFlagsScript.instant_mine = on


func _on_dev_instant_craft_toggled(on: bool) -> void:
	DevFlagsScript.instant_craft = on


func _on_dev_fly_toggled(on: bool) -> void:
	DevFlagsScript.fly = on


func _build_loading_overlay() -> void:
	if _loading_overlay != null:
		return
	var dim := ColorRect.new()
	dim.name = "LoadingWorld"
	# Opaque so the world stays hidden. This control does not pause the tree.
	dim.color = Color(0.02, 0.022, 0.028, 1.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.focus_mode = Control.FOCUS_NONE
	dim.z_index = 80
	var column := VBoxContainer.new()
	column.name = "LoadingColumn"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.focus_mode = Control.FOCUS_NONE
	column.set_anchors_preset(Control.PRESET_CENTER)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.grow_vertical = Control.GROW_DIRECTION_BOTH
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size = Vector2(280, 0)
	column.offset_left = -140.0
	column.offset_top = -28.0
	column.offset_right = 140.0
	column.offset_bottom = 28.0
	var label := Label.new()
	label.text = "Loading world"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", COLOR_READOUT)
	label.add_theme_font_size_override("font_size", 18)
	column.add_child(label)
	var bar := ProgressBar.new()
	bar.name = "LoadBar"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.focus_mode = Control.FOCUS_NONE
	bar.custom_minimum_size = Vector2(280, 12)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.12, 0.13, 0.15, 1.0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = COLOR_READOUT
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", fill)
	column.add_child(bar)
	_load_bar = bar
	dim.add_child(column)
	_loading_overlay = dim
	add_child(dim)


func _connect_load_gate() -> void:
	var setup := _terrain_setup()
	if setup == null or not setup.has_signal(&"load_gate_ready"):
		return
	if not setup.is_connected(&"load_gate_ready", _on_load_gate_ready):
		setup.connect(&"load_gate_ready", _on_load_gate_ready)
	if setup.has_method(&"is_load_gate_ready") and bool(setup.call(&"is_load_gate_ready")):
		_on_load_gate_ready()


func _terrain_setup() -> Node:
	if is_instance_valid(_load_setup):
		return _load_setup
	_load_setup = null
	var tree := get_tree()
	if tree == null:
		return null
	var terrain := tree.get_first_node_in_group(&"voxel_terrain")
	if terrain == null:
		return null
	_load_setup = terrain.get_node_or_null(^"TerrainSetup")
	return _load_setup


func _refresh_load_bar() -> void:
	if _loading_overlay == null or not _loading_overlay.visible:
		return
	# Keep trying until TerrainSetup exists. Nothing here waits, so --quit-after still counts frames.
	_connect_load_gate()
	var setup := _terrain_setup()
	if setup != null and setup.has_method(&"is_load_gate_ready") and bool(setup.call(&"is_load_gate_ready")):
		_on_load_gate_ready()
		return
	if _load_bar == null:
		return
	if setup == null or not setup.has_method(&"load_progress"):
		return
	_load_bar.value = clampf(float(setup.call(&"load_progress")), 0.0, 1.0)


func _on_load_gate_ready() -> void:
	if _loading_overlay != null:
		_loading_overlay.visible = false


func _build_clock_label() -> void:
	_clock_label = Label.new()
	_clock_label.name = "ClockLabel"
	_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_label.anchor_left = 1.0
	_clock_label.anchor_top = 0.0
	_clock_label.anchor_right = 1.0
	_clock_label.anchor_bottom = 0.0
	_clock_label.offset_left = -120.0
	_clock_label.offset_top = 12.0
	_clock_label.offset_right = -16.0
	_clock_label.offset_bottom = 34.0
	_clock_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_clock_label.add_theme_color_override("font_color", COLOR_READOUT)
	_clock_label.add_theme_font_size_override("font_size", 14)
	_clock_label.visible = false
	add_child(_clock_label)


func _sky_rig() -> Node:
	if is_instance_valid(_sky) and _sky.is_in_group(&"sky_rig"):
		return _sky
	_sky = null
	_sky_has_clock = false
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"sky_rig")
	if found == null:
		return null
	_sky = found
	_sky_has_clock = found.has_method(&"clock_text")
	return _sky


func _refresh_clock() -> void:
	if _clock_label == null:
		return
	var text := ""
	var sky := _sky_rig()
	if sky != null and _sky_has_clock:
		text = str(sky.call(&"clock_text")).strip_edges()
	var show := not text.is_empty()
	if _clock_label.text != text:
		_clock_label.text = text
	if _clock_label.visible != show:
		_clock_label.visible = show


func _build_dev_panel() -> void:
	_dev_panel = PanelContainer.new()
	_dev_panel.name = "DevPanel"
	_dev_panel.visible = false
	_dev_panel.z_index = 40
	_dev_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_dev_panel.position = Vector2(16, 16)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.05, 0.058, 0.068, 0.94)
	panel.border_color = Color(0.42, 0.4, 0.34, 0.75)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(2)
	panel.content_margin_left = 10.0
	panel.content_margin_top = 8.0
	panel.content_margin_right = 10.0
	panel.content_margin_bottom = 8.0
	_dev_panel.add_theme_stylebox_override("panel", panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dev_panel.add_child(box)
	var title := Label.new()
	title.text = "Dev"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.9, 0.86, 0.74, 1))
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)
	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 8)
	toggles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dev_instant = _make_dev_check("Instant mine")
	_dev_instant_craft = _make_dev_check("Instant craft")
	_dev_fly = _make_dev_check("Fly")
	toggles.add_child(_dev_instant)
	toggles.add_child(_dev_instant_craft)
	toggles.add_child(_dev_fly)
	box.add_child(toggles)
	_dev_instant.toggled.connect(_on_dev_instant_toggled)
	_dev_instant_craft.toggled.connect(_on_dev_instant_craft_toggled)
	_dev_fly.toggled.connect(_on_dev_fly_toggled)
	var stats_title := Label.new()
	stats_title.text = "Stats"
	stats_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_title.add_theme_color_override("font_color", COLOR_MUTED)
	stats_title.add_theme_font_size_override("font_size", 13)
	box.add_child(stats_title)
	_add_dev_stat_row(box, "health", "Health", true)
	_add_dev_stat_row(box, "hunger", "Hunger", true)
	_add_dev_stat_row(box, "thirst", "Thirst", true)
	_add_dev_stat_row(box, "oxygen", "Oxygen", true)
	_add_dev_stat_row(box, "suit_energy", "Suit energy", true)
	_add_dev_stat_row(box, "suit_integrity", "Suit integrity", true)
	_add_dev_stat_row(box, "temperature", "Temperature", false)
	_add_dev_stat_row(box, "radiation", "Radiation", true)
	add_child(_dev_panel)


func _add_dev_stat_row(box: VBoxContainer, key: String, label_text: String, with_empty: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name := Label.new()
	name.text = label_text
	name.custom_minimum_size = Vector2(108, 0)
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name.add_theme_color_override("font_color", COLOR_READOUT)
	name.add_theme_font_size_override("font_size", 13)
	row.add_child(name)
	var edit := LineEdit.new()
	edit.name = "DevStat_" + key
	edit.custom_minimum_size = Vector2(72, 26)
	edit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.mouse_filter = Control.MOUSE_FILTER_STOP
	edit.focus_mode = Control.FOCUS_CLICK
	edit.text = "0"
	_style_dev_edit(edit)
	edit.text_submitted.connect(_on_dev_stat_submitted.bind(key))
	edit.focus_exited.connect(_on_dev_stat_focus_exited.bind(key, edit))
	row.add_child(edit)
	_dev_stat_fields[key] = edit
	var pause := CheckBox.new()
	pause.text = "Pause"
	pause.focus_mode = Control.FOCUS_NONE
	pause.mouse_filter = Control.MOUSE_FILTER_STOP
	pause.add_theme_color_override("font_color", COLOR_READOUT)
	pause.add_theme_color_override("font_hover_color", COLOR_READOUT)
	pause.add_theme_color_override("font_pressed_color", COLOR_READOUT)
	pause.add_theme_font_size_override("font_size", 13)
	pause.toggled.connect(_on_dev_stat_pause_toggled.bind(key))
	row.add_child(pause)
	_dev_stat_pauses[key] = pause
	var refill := _make_dev_button("Refill")
	refill.pressed.connect(_on_dev_stat_refill.bind(key))
	row.add_child(refill)
	if with_empty:
		var empty := _make_dev_button("Empty")
		empty.pressed.connect(_on_dev_stat_empty.bind(key))
		row.add_child(empty)
	box.add_child(row)


func _style_dev_edit(edit: LineEdit) -> void:
	_ensure_spin_styles()
	edit.add_theme_color_override("font_color", COLOR_READOUT)
	edit.add_theme_font_size_override("font_size", 14)
	edit.add_theme_color_override("caret_color", Color(0.9, 0.86, 0.74, 1))
	if _spin_field != null:
		edit.add_theme_stylebox_override("normal", _spin_field)
	if _spin_field_focus != null:
		edit.add_theme_stylebox_override("focus", _spin_field_focus)


func _make_dev_button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(58, 26)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	_style_like_page_button(button)
	_tighten_button(button)
	button.add_theme_font_size_override("font_size", 12)
	return button


func _on_dev_stat_submitted(text: String, key: String) -> void:
	_apply_dev_stat_text(key, text)


func _on_dev_stat_focus_exited(key: String, edit: LineEdit) -> void:
	if is_instance_valid(edit):
		_apply_dev_stat_text(key, edit.text)


func _apply_dev_stat_text(key: String, text: String) -> void:
	if not is_inside_tree():
		return
	var cleaned := text.strip_edges()
	if not cleaned.is_valid_float():
		_sync_dev_stat_fields()
		return
	if _stats == null or not is_instance_valid(_stats) or not _stats.has_method(&"dev_set_stat"):
		return
	_stats.call(&"dev_set_stat", key, float(cleaned))


func _on_dev_stat_pause_toggled(on: bool, key: String) -> void:
	DevFlagsScript.set_stat_paused(key, on)


func _on_dev_stat_refill(key: String) -> void:
	if _stats != null and is_instance_valid(_stats) and _stats.has_method(&"dev_refill_stat"):
		_stats.call(&"dev_refill_stat", key)


func _on_dev_stat_empty(key: String) -> void:
	if _stats != null and is_instance_valid(_stats) and _stats.has_method(&"dev_empty_stat"):
		_stats.call(&"dev_empty_stat", key)


func _release_dev_stat_focus() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var focused := viewport.gui_get_focus_owner()
	if focused == null:
		return
	for key in _dev_stat_fields.keys():
		var edit := _dev_stat_fields[key] as LineEdit
		if edit != null and focused == edit:
			edit.release_focus()
			return


func _sync_dev_stat_fields() -> void:
	if _stats == null or not is_instance_valid(_stats) or not _stats.has_method(&"snapshot"):
		return
	var snap: Variant = _stats.call(&"snapshot")
	if snap is Dictionary:
		_sync_dev_stat_fields_from(snap)


func _sync_dev_stat_fields_from(snapshot: Dictionary) -> void:
	for key in _dev_stat_fields.keys():
		var edit := _dev_stat_fields[key] as LineEdit
		if edit == null or edit.has_focus():
			continue
		var shown := _format_dev_stat(_dev_stat_live(snapshot, str(key)))
		if edit.text != shown:
			edit.text = shown


func _dev_stat_live(snapshot: Dictionary, key: String) -> float:
	if key == "temperature":
		return float(snapshot.get("core_c", 0.0))
	return float(snapshot.get(key, 0.0))


func _format_dev_stat(value: float) -> String:
	if absf(value - roundf(value)) < 0.05:
		return str(int(round(value)))
	return "%.1f" % value


func _make_dev_check(label: String) -> CheckButton:
	var box := CheckButton.new()
	box.text = label
	box.focus_mode = Control.FOCUS_NONE
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.add_theme_color_override("font_color", COLOR_READOUT)
	box.add_theme_color_override("font_hover_color", COLOR_READOUT)
	box.add_theme_color_override("font_pressed_color", COLOR_READOUT)
	box.add_theme_color_override("font_hover_pressed_color", COLOR_READOUT)
	box.add_theme_font_size_override("font_size", 14)
	return box
