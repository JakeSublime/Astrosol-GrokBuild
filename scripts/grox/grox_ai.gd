extends Node
## Damaged survival-protocol companion. Speaks in short text lines only.

signal spoke(text: String)

const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

const URANINITE := 8
const CRYSTAL := 12
const HISTORY_LIMIT := 40
const MINE_STREAK := 20
const MINE_WINDOW_SEC := 30.0
const MINE_COOLDOWN_SEC := 60.0
const STATUS_MIN_SEC := 45.0
const STATUS_MAX_SEC := 70.0
const NEED_WARN_BELOW := 25.0
const NEED_WARN_CLEAR := 40.0
const CORE_WARN_MARGIN := 1.5
const CORE_WARN_RESET := 2.5
const DOSE_WARN_GAP := 10.0
const DOSE_WARN_RESET := 15.0
const DAMAGE_CAUSES: PackedStringArray = ["Cold", "Heat", "Radiation", "Fall", "Hunger", "Thirst", "Oxygen"]

var _status_lines: PackedStringArray = PackedStringArray([
	"Status steady. Continue the current task.",
	"No critical alerts. I am still monitoring.",
	"Keep a reserve of ice.",
	"Suit integrity remains a priority.",
	"Background radiation is within coarse limits.",
	"Do not linger in full sun.",
	"I have no new threat to report.",
	"Life support is holding.",
])

var _history: PackedStringArray = PackedStringArray()
var _seen_materials: Dictionary[int, bool] = {}
var _mine_times: Array[float] = []
var _mine_lock_until: float = 0.0
var _status_timer: Timer
var _last_status_index: int = -1
var _death_spoken: bool = false
var _said_mine: bool = false
var _said_place: bool = false
var _said_ice: bool = false
var _said_fall: bool = false
var _said_shelter: bool = false
var _said_sun: bool = false
var _damage_latched: Dictionary = {}
var _approach_latched: Dictionary = {}
var _shelter_wait: float = 1.0
var _env: Node
var _env_can_shelter := false
var _player: Node
var _stats: Node


func _ready() -> void:
	add_to_group("grox")
	_connect_game_events()
	_say("Partial boot. Survival protocols online. Life support is my priority.")
	# Spoken directly so this node does not depend on its own booted handler.
	# The handler must not emit booted, or this call would loop.
	GameEvents.booted.emit()
	_arm_status_timer()
	call_deferred("_bind_stats")


func _process(delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_process_body(delta)
	_FrameSpikeLog.record_grox(float(Time.get_ticks_usec() - started_usec) / 1000.0)


func _process_body(delta: float) -> void:
	if _said_shelter:
		return
	_shelter_wait -= delta
	if _shelter_wait > 0.0:
		return
	_shelter_wait = 0.5
	if not _operator_is_alive():
		return
	var env := _environment()
	if env == null or not _env_can_shelter:
		return
	if bool(env.call(&"is_sheltered")):
		_said_shelter = true
		_say("Shade or underground. Sky exposure is down.")


func speak(text: String) -> void:
	_say(text)


func last_lines(max_count: int) -> PackedStringArray:
	var result := PackedStringArray()
	if max_count <= 0 or _history.is_empty():
		return result
	var start := maxi(0, _history.size() - max_count)
	for i in range(start, _history.size()):
		result.append(_history[i])
	return result


func _connect_game_events() -> void:
	GameEvents.booted.connect(_on_booted)
	GameEvents.material_discovered.connect(_on_material_discovered)
	GameEvents.stat_critical.connect(_on_stat_critical)
	GameEvents.day_night_changed.connect(_on_day_night_changed)
	GameEvents.player_died.connect(_on_player_died)
	GameEvents.mined.connect(_on_mined)
	GameEvents.block_placed.connect(_on_block_placed)
	GameEvents.ice_processed.connect(_on_ice_processed)


func _bind_stats() -> void:
	var stats := _stats_node()
	if stats == null or not stats.has_signal(&"stats_changed"):
		return
	if not stats.is_connected(&"stats_changed", _on_stats):
		stats.connect(&"stats_changed", _on_stats)


func _on_booted() -> void:
	# Boot line is spoken from _ready. Do not emit GameEvents.booted here.
	pass


func _on_material_discovered(id: int) -> void:
	if _seen_materials.get(id, false):
		return
	_seen_materials[id] = true
	var label := _material_label(id)
	if id == URANINITE:
		_say("%s logged. It is radioactive. Limit exposure. It can feed an RTG later." % label)
	elif id == CRYSTAL:
		_say("%s confirmed. High-value find. Keep it intact." % label)
	else:
		_say("%s identified. %s" % [label, _material_note(id)])


func _on_stat_critical(stat_name: String, value: float) -> void:
	if not _operator_is_alive():
		return
	var key := stat_name.strip_edges().to_lower()
	match key:
		"hunger":
			_say("Hunger is critical (%.2f). Use an emergency ration from the hotbar." % value)
		"thirst":
			_say("Thirst is critical (%.2f). Craft water and use it from the hotbar." % value)
		"oxygen":
			_say("Oxygen is critical (%.2f). Craft oxygen and use it from the hotbar." % value)
		"temperature":
			_say("Temperature is critical (%.2f). Get to shelter." % value)
		"suit", "suit_integrity":
			_say("Suit integrity is critical (%.2f). Repair before breach." % value)
		"health":
			_say("Health is critical (%.2f). Stop and stabilize." % value)
		_:
			_say("Critical reading. %s at %.2f." % [stat_name, value])


func _on_day_night_changed(is_day: bool) -> void:
	if not _operator_is_alive():
		return
	if is_day:
		if not _said_sun:
			_said_sun = true
			_say("Sun clear of the horizon.")
		_say("Daylight. Stellar radiation is up. Keep exposure short.")
	else:
		_say("Night. Radiation should ease. Surface work is safer.")


func _on_player_died() -> void:
	if _death_spoken:
		return
	_death_spoken = true
	_say("Operator deceased. Survival protocol terminated.")


func _on_mined(_id: int) -> void:
	if not _operator_is_alive():
		return
	if not _said_mine:
		_said_mine = true
		_say("First voxel mined.")
	var now := _now_sec()
	if now < _mine_lock_until:
		return
	_mine_times.append(now)
	var window_start := now - MINE_WINDOW_SEC
	var kept: Array[float] = []
	for stamp in _mine_times:
		if stamp >= window_start:
			kept.append(stamp)
	_mine_times = kept
	if _mine_times.size() >= MINE_STREAK:
		_say("Extended mining confirmed. Watch oxygen and suit heat.")
		_mine_times.clear()
		_mine_lock_until = now + MINE_COOLDOWN_SEC


func _on_block_placed(_id: int) -> void:
	if _said_place or not _operator_is_alive():
		return
	_said_place = true
	_say("First block placed.")


func _on_ice_processed() -> void:
	if _said_ice or not _operator_is_alive():
		return
	_said_ice = true
	_say("First ice processed.")


func _on_stats(snapshot: Dictionary) -> void:
	if not _operator_is_alive():
		return
	_watch_damage(snapshot)
	_watch_approaches(snapshot)


func _watch_damage(snapshot: Dictionary) -> void:
	var active: Dictionary = {}
	var raw: Variant = snapshot.get("damage_sources", [])
	if raw is Array:
		for item in raw:
			active[str(item)] = true
	for cause in DAMAGE_CAUSES:
		var happening := bool(active.get(cause, false))
		var latched := bool(_damage_latched.get(cause, false))
		if happening:
			if latched:
				continue
			_damage_latched[cause] = true
			if cause == "Fall" and not _said_fall:
				_said_fall = true
				_say("First damaging fall.")
			_say("%s." % cause)
		elif latched:
			_damage_latched[cause] = false


func _watch_approaches(snapshot: Dictionary) -> void:
	var core := float(snapshot.get("core_c", 37.0))
	var safe_min := Balance.core_safe_min
	var safe_max := Balance.core_safe_max
	_approach(
		"cold",
		core <= safe_min + CORE_WARN_MARGIN and core > safe_min,
		core >= safe_min + CORE_WARN_RESET,
		"Cold nearing."
	)
	_approach(
		"heat",
		core >= safe_max - CORE_WARN_MARGIN and core < safe_max,
		core <= safe_max - CORE_WARN_RESET,
		"Heat nearing."
	)
	var dose := float(snapshot.get("radiation", 0.0))
	var light_at := Balance.dose_light_at
	_approach(
		"radiation",
		dose >= light_at - DOSE_WARN_GAP and dose < light_at,
		dose <= light_at - DOSE_WARN_RESET,
		"Radiation nearing."
	)
	_approach("hunger", float(snapshot.get("hunger", 100.0)) <= NEED_WARN_BELOW, float(snapshot.get("hunger", 100.0)) >= NEED_WARN_CLEAR, "Hunger nearing.")
	_approach("thirst", float(snapshot.get("thirst", 100.0)) <= NEED_WARN_BELOW, float(snapshot.get("thirst", 100.0)) >= NEED_WARN_CLEAR, "Thirst nearing.")
	_approach("oxygen", float(snapshot.get("oxygen", 100.0)) <= NEED_WARN_BELOW, float(snapshot.get("oxygen", 100.0)) >= NEED_WARN_CLEAR, "Oxygen nearing.")


func _approach(key: String, entered: bool, receded: bool, line: String) -> void:
	var latched := bool(_approach_latched.get(key, false))
	if not latched and entered:
		_approach_latched[key] = true
		_say(line)
	elif latched and receded:
		_approach_latched[key] = false


func _arm_status_timer() -> void:
	_status_timer = Timer.new()
	_status_timer.one_shot = true
	_status_timer.timeout.connect(_on_status_timeout)
	add_child(_status_timer)
	_schedule_status()


func _schedule_status() -> void:
	_status_timer.wait_time = randf_range(STATUS_MIN_SEC, STATUS_MAX_SEC)
	_status_timer.start()


func _on_status_timeout() -> void:
	if _operator_is_alive() and not _status_lines.is_empty():
		var index := randi() % _status_lines.size()
		if _status_lines.size() > 1 and index == _last_status_index:
			index = (index + 1) % _status_lines.size()
		_last_status_index = index
		_say(_status_lines[index])
	_schedule_status()


func _operator_is_alive() -> bool:
	var player := _player_node()
	if player == null or not ("alive" in player):
		return true
	return bool(player.get("alive"))


func _environment() -> Node:
	if is_instance_valid(_env) and _env.is_in_group(&"environment_sim"):
		return _env
	_env = null
	_env_can_shelter = false
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"environment_sim")
	if found == null:
		return null
	_env = found
	_env_can_shelter = found.has_method(&"is_sheltered")
	return _env


func _player_node() -> Node:
	if is_instance_valid(_player) and _player.is_in_group(&"player"):
		return _player
	_player = null
	var tree := get_tree()
	if tree == null:
		return null
	_player = tree.get_first_node_in_group(&"player")
	return _player


func _stats_node() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	if is_instance_valid(_stats) and _stats.is_in_group(&"survival_stats"):
		return _stats
	_stats = tree.get_first_node_in_group(&"survival_stats")
	return _stats


func _material_label(id: int) -> String:
	var label := str(MaterialDB.display_name(id)).strip_edges()
	if label.is_empty():
		return "Material %d" % id
	return label


func _material_note(id: int) -> String:
	match id:
		1:
			return "Common surface material. Suitable for cover."
		2:
			return "Dense stone. Suitable for structure."
		3:
			return "Craft it into water or oxygen."
		4:
			return "Structural metal."
		5:
			return "Required for conductors."
		6:
			return "Aluminum feedstock."
		7:
			return "Conductive. Spend it carefully."
		9:
			return "Titanium-bearing ore."
		10:
			return "Feedstock for glass and optics."
		11:
			return "Alloy metal for the suit."
		_:
			return "Logged for later use."


func _say(text: String) -> void:
	var line := text.strip_edges()
	if line.is_empty():
		return
	_history.append(line)
	if _history.size() > HISTORY_LIMIT:
		var trimmed := PackedStringArray()
		var start := _history.size() - HISTORY_LIMIT
		for i in range(start, _history.size()):
			trimmed.append(_history[i])
		_history = trimmed
	spoke.emit(line)


func _now_sec() -> float:
	return float(Time.get_ticks_msec()) / 1000.0
