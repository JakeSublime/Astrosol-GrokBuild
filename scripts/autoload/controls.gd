extends Node
## Loads remappable play binds and mouse sensitivity from settings/controls.cfg.
## Writes those binds onto InputMap once at startup. A missing file or bind logs a named line and keeps the default.

const _GameLog := preload("res://scripts/debug/game_log.gd")

const CFG_PATH := "res://settings/controls.cfg"
const DEFAULT_MOUSE_SENSITIVITY: float = 0.0025

## Remappable play actions. Esc, R, F1, F12, and fly-down Left Ctrl stay hardcoded.
const PLAY_ACTIONS: PackedStringArray = [
	"move_forward",
	"move_back",
	"move_left",
	"move_right",
	"jump",
	"mine",
	"place",
	"toggle_inventory",
	"slot_1",
	"slot_2",
	"slot_3",
	"slot_4",
	"slot_5",
	"slot_6",
	"slot_7",
	"slot_8",
	"slot_9",
	"flashlight",
	"toggle_sunshade",
]

const DEFAULT_BINDS := {
	"move_forward": "W",
	"move_back": "S",
	"move_left": "A",
	"move_right": "D",
	"jump": "Space",
	"mine": "mouse_left",
	"place": "mouse_right",
	"toggle_inventory": "Tab",
	"slot_1": "1",
	"slot_2": "2",
	"slot_3": "3",
	"slot_4": "4",
	"slot_5": "5",
	"slot_6": "6",
	"slot_7": "7",
	"slot_8": "8",
	"slot_9": "9",
	"flashlight": "F",
	"toggle_sunshade": "H",
}

var mouse_sensitivity: float = DEFAULT_MOUSE_SENSITIVITY


func _ready() -> void:
	# InputMap already holds the project.godot fallbacks. Apply after that map exists.
	_load_and_apply()


func _load_and_apply() -> void:
	_ensure_play_actions()
	if not FileAccess.file_exists(CFG_PATH):
		_log("Controls load failure: settings/controls.cfg is missing, so play binds and mouse sensitivity stay at the defaults.")
		_apply_missing_defaults()
		return
	var cfg := ConfigFile.new()
	var err := cfg.load(CFG_PATH)
	if err != OK:
		_log("Controls load failure: could not load settings/controls.cfg (%s), so play binds and mouse sensitivity stay at the defaults." % error_string(err))
		_apply_missing_defaults()
		return
	_read_sensitivity(cfg)
	_apply_binds(cfg)


func _read_sensitivity(cfg: ConfigFile) -> void:
	if not cfg.has_section_key("controls", "mouse_sensitivity"):
		_log("Controls load failure: missing key mouse_sensitivity in settings/controls.cfg [controls], so mouse sensitivity stays at 0.0025.")
		return
	var value: Variant = cfg.get_value("controls", "mouse_sensitivity")
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		_log("Controls load failure: mouse_sensitivity in settings/controls.cfg is not a number, so mouse sensitivity stays at 0.0025.")
		return
	var parsed := float(value)
	if parsed <= 0.0:
		_log("Controls load failure: mouse_sensitivity in settings/controls.cfg is not a positive number, so mouse sensitivity stays at 0.0025.")
		return
	mouse_sensitivity = parsed


func _apply_binds(cfg: ConfigFile) -> void:
	for action in PLAY_ACTIONS:
		if not cfg.has_section_key("binds", action):
			_log("Controls load failure: missing bind %s in settings/controls.cfg [binds], so that action keeps its default." % action)
			_apply_default_if_unbound(action)
			continue
		var raw := str(cfg.get_value("binds", action)).strip_edges()
		var event := _event_from_bind(raw)
		if event == null:
			_log("Controls load failure: bind %s in settings/controls.cfg is not a known key or mouse button (%s), so that action keeps its default." % [action, raw])
			_apply_default_if_unbound(action)
			continue
		_write_action_event(action, event)


func _ensure_play_actions() -> void:
	for action in PLAY_ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)


func _apply_missing_defaults() -> void:
	for action in PLAY_ACTIONS:
		_apply_default_if_unbound(action)


func _apply_default_if_unbound(action: String) -> void:
	if InputMap.has_action(action) and not InputMap.action_get_events(action).is_empty():
		return
	var token := str(DEFAULT_BINDS.get(action, ""))
	var event := _event_from_bind(token)
	if event == null:
		_log("Controls load failure: default bind %s (%s) could not be built, so that action stays unbound." % [action, token])
		return
	_write_action_event(action, event)


func _write_action_event(action: String, event: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)


func _event_from_bind(token: String) -> InputEvent:
	if token.is_empty():
		return null
	var lower := token.to_lower()
	if lower == "mouse_left" or lower == "left_mouse":
		var left := InputEventMouseButton.new()
		left.button_index = MOUSE_BUTTON_LEFT
		return left
	if lower == "mouse_right" or lower == "right_mouse":
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		return right
	var keycode := OS.find_keycode_from_string(token)
	if keycode == KEY_NONE and token.length() == 1:
		keycode = OS.find_keycode_from_string(token.to_upper())
	if keycode == KEY_NONE:
		return null
	var key := InputEventKey.new()
	key.physical_keycode = keycode
	return key


func _log(message: String) -> void:
	_GameLog.append_line(message)
