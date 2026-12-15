extends Node
## Suit needs. Most stats are 0..100. Temperature is degrees C.
## radiation is accumulated dose, not the environment field.

signal stats_changed(snapshot: Dictionary)

const TICK_SEC := 1.0
const MAX_CATCHUP := 5.0
const HUNGER_DRAIN := 0.15
const THIRST_DRAIN := 0.22
const OXYGEN_DRAIN := 0.35
const OXYGEN_SUIT_DRAIN := 0.25
const SUIT_LEAK_BELOW := 50.0
const DOSE_RISE_PER_SEC := 4.0
const DOSE_FALL_PER_SEC := 1.25
const RAD_HURT_ABOVE := 25.0
const RAD_HIGH_AT := 40.0
const SUIT_DEGRADE_FIELD := 0.4
const SUIT_DEGRADE_PER_SEC := 0.4
const TEMP_BLEND := 0.3
const TEMP_SAFE_MIN := 0.0
const TEMP_SAFE_MAX := 30.0
const COLD_DAMAGE_PER_DEGREE := 0.02
const HEAT_DAMAGE_PER_DEGREE := 0.03
const NEED_CRITICAL_BELOW := 15.0
const STARVE_DAMAGE := 1.0
const OXYGEN_DAMAGE := 4.0

var health: float = 100.0
var hunger: float = 80.0
var thirst: float = 70.0
var oxygen: float = 100.0
var radiation: float = 0.0
var temperature: float = 20.0
var suit_integrity: float = 65.0

var _accum: float = 0.0
var _dead: bool = false
var _radiation_high: bool = false
var _need_below: Dictionary = {}
var _env: Node

func _ready() -> void:
	add_to_group(&"survival_stats")
	call_deferred("_emit_snapshot")

func _process(delta: float) -> void:
	if _dead:
		return
	_accum = minf(_accum + delta, MAX_CATCHUP)
	while _accum >= TICK_SEC:
		_accum -= TICK_SEC
		_tick()
		if _dead:
			_accum = 0.0
			return

func restore_from_ice() -> void:
	oxygen = minf(100.0, oxygen + 40.0)
	thirst = minf(100.0, thirst + 25.0)
	_watch_need("oxygen", oxygen)
	_watch_need("thirst", thirst)
	_emit_snapshot()

func snapshot() -> Dictionary:
	return {
		"health": health,
		"hunger": hunger,
		"thirst": thirst,
		"oxygen": oxygen,
		"radiation": radiation,
		"temperature": temperature,
		"suit_integrity": suit_integrity,
		"radiation_field": _env_float(&"radiation_field", 0.0),
	}

func _tick() -> void:
	hunger -= HUNGER_DRAIN
	thirst -= THIRST_DRAIN
	oxygen -= OXYGEN_DRAIN
	if suit_integrity < SUIT_LEAK_BELOW:
		oxygen -= OXYGEN_SUIT_DRAIN

	var field := _env_float(&"radiation_field", 0.0)
	var temp_target := _env_float(&"temperature_target", temperature)
	_approach_dose(field)
	if field > SUIT_DEGRADE_FIELD:
		suit_integrity -= SUIT_DEGRADE_PER_SEC
	temperature = lerpf(temperature, temp_target, TEMP_BLEND)

	hunger = clampf(hunger, 0.0, 100.0)
	thirst = clampf(thirst, 0.0, 100.0)
	oxygen = clampf(oxygen, 0.0, 100.0)
	radiation = clampf(radiation, 0.0, 100.0)
	suit_integrity = clampf(suit_integrity, 0.0, 100.0)

	if hunger <= 0.0:
		health -= STARVE_DAMAGE
	if thirst <= 0.0:
		health -= STARVE_DAMAGE
	if oxygen <= 0.0:
		health -= OXYGEN_DAMAGE
	health -= _radiation_damage()
	health -= _temperature_damage()
	health = clampf(health, 0.0, 100.0)

	_watch_need("hunger", hunger)
	_watch_need("thirst", thirst)
	_watch_need("oxygen", oxygen)
	_watch_need("health", health)
	_watch_need("suit_integrity", suit_integrity)
	_watch_radiation()

	if health <= 0.0:
		health = 0.0
		if not _dead:
			_dead = true
			_emit_player_died()
			_lock_player_input()

	_emit_snapshot()

func _approach_dose(field: float) -> void:
	var target := clampf(field * 100.0, 0.0, 100.0)
	if radiation < target:
		radiation = move_toward(radiation, target, DOSE_RISE_PER_SEC)
	else:
		radiation = move_toward(radiation, target, DOSE_FALL_PER_SEC)

func _radiation_damage() -> float:
	if radiation <= RAD_HURT_ABOVE:
		return 0.0
	var excess := radiation - RAD_HURT_ABOVE
	# Intact plating keeps a fraction of the dose. A ruined suit takes the full hit.
	var resisted := lerpf(0.25, 1.0, _suit_gap())
	return (excess / 30.0) * resisted

func _temperature_damage() -> float:
	var degrees := 0.0
	var per_degree := COLD_DAMAGE_PER_DEGREE
	if temperature < TEMP_SAFE_MIN:
		degrees = TEMP_SAFE_MIN - temperature
	elif temperature > TEMP_SAFE_MAX:
		degrees = temperature - TEMP_SAFE_MAX
		per_degree = HEAT_DAMAGE_PER_DEGREE
	else:
		return 0.0
	return degrees * per_degree * lerpf(0.7, 1.8, _suit_gap())

func _suit_gap() -> float:
	return 1.0 - clampf(suit_integrity, 0.0, 100.0) / 100.0

func _watch_need(stat_name: String, value: float) -> void:
	var latched := bool(_need_below.get(stat_name, false))
	if value < NEED_CRITICAL_BELOW:
		if latched:
			return
		_need_below[stat_name] = true
		_emit(&"stat_critical", stat_name, value, 2)
		return
	_need_below[stat_name] = false

func _watch_radiation() -> void:
	if radiation >= RAD_HIGH_AT:
		if _radiation_high:
			return
		_radiation_high = true
		_emit(&"radiation_high", radiation, null, 1)
		return
	_radiation_high = false

func _emit_player_died() -> void:
	_emit(&"player_died", null, null, 0)

func _lock_player_input() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var player := tree.get_first_node_in_group(&"player")
	if player == null or not player.is_in_group(&"player"):
		return
	if player.has_method(&"set_input_locked"):
		player.call(&"set_input_locked", true)

func _emit_snapshot() -> void:
	stats_changed.emit(snapshot())

func _env_float(method_name: StringName, fallback: float) -> float:
	var env := _environment()
	if env == null or not env.has_method(method_name):
		return fallback
	return float(env.call(method_name))

func _environment() -> Node:
	if is_instance_valid(_env) and _env.is_in_group(&"environment_sim"):
		return _env
	var tree := get_tree()
	if tree == null:
		_env = null
		return null
	_env = tree.get_first_node_in_group(&"environment_sim")
	return _env

func _emit(signal_name: StringName, arg1: Variant, arg2: Variant, argc: int) -> void:
	var events := get_node_or_null(^"/root/GameEvents")
	if events == null or not events.has_signal(signal_name):
		return
	if argc <= 0:
		events.emit_signal(signal_name)
	elif argc == 1:
		events.emit_signal(signal_name, arg1)
	else:
		events.emit_signal(signal_name, arg1, arg2)
