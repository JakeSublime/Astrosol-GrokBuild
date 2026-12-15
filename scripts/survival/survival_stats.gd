extends Node
## Suit needs. Most stats are 0..100. radiation is accumulated dose, not the sky rate.
## core_c is body temperature in Celsius. exposure_c comes from the environment.

signal stats_changed(snapshot: Dictionary)

const TICK_SEC := 1.0
const MAX_CATCHUP := 5.0
const HUNGER_DRAIN := 0.15
const THIRST_DRAIN := 0.22
const OXYGEN_DRAIN := 0.35
const OXYGEN_SUIT_DRAIN := 0.25
const SUIT_LEAK_BELOW := 50.0
const DOSE_GAIN_PER_RAD := 0.35
const DOSE_RECOVER_PER_SEC := 0.2
const DOSE_LIGHT_AT := 50.0
const DOSE_HEAVY_AT := 80.0
const DOSE_LIGHT_DPS := 1.5
const DOSE_HEAVY_DPS := 8.0
const RAD_HIGH_AT := 40.0
## Rads/sec above this wears the suit. Shade is 0. Full sun is about 7.
const SUIT_DEGRADE_ABOVE := 1.0
const SUIT_DEGRADE_PER_SEC := 0.4
const CORE_STEP_PER_SEC := 1.0
const CORE_SAFE_MIN := 35.0
const CORE_SAFE_MAX := 39.0
const CORE_LIGHT_MIN := 30.0
const CORE_LIGHT_MAX := 42.0
const CORE_LIGHT_DPS := 1.5
const CORE_HEAVY_DPS := 8.0
const IMPACT_SAFE_SPEED := 9.0
const IMPACT_DAMAGE_PER_MPS := 4.0
const NEED_CRITICAL_BELOW := 15.0
const STARVE_DAMAGE := 1.0
const OXYGEN_DAMAGE := 4.0

var health: float = 100.0
var hunger: float = 80.0
var thirst: float = 70.0
var oxygen: float = 100.0
var radiation: float = 0.0
var suit_integrity: float = 65.0
var core_c: float = 37.0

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

func apply_impact(downward_speed: float) -> void:
	if _dead or downward_speed <= IMPACT_SAFE_SPEED:
		return
	health -= (downward_speed - IMPACT_SAFE_SPEED) * IMPACT_DAMAGE_PER_MPS
	health = clampf(health, 0.0, 100.0)
	_watch_need("health", health)
	_commit_death()
	_emit_snapshot()

func snapshot() -> Dictionary:
	var rate := _env_float(&"rads_per_sec", 0.0)
	return {
		"health": health,
		"hunger": hunger,
		"thirst": thirst,
		"oxygen": oxygen,
		"suit_integrity": suit_integrity,
		"rads_per_sec": rate,
		"radiation": radiation,
		"exposure_c": _env_float(&"exposure_celsius", core_c),
		"core_c": core_c,
		"radiation_field": rate,
	}

func _tick() -> void:
	hunger -= HUNGER_DRAIN
	thirst -= THIRST_DRAIN
	oxygen -= OXYGEN_DRAIN
	if suit_integrity < SUIT_LEAK_BELOW:
		oxygen -= OXYGEN_SUIT_DRAIN

	var rate := _env_float(&"rads_per_sec", 0.0)
	radiation += rate * DOSE_GAIN_PER_RAD
	radiation -= DOSE_RECOVER_PER_SEC
	if rate > SUIT_DEGRADE_ABOVE:
		suit_integrity -= SUIT_DEGRADE_PER_SEC

	var exposure := _env_float(&"exposure_celsius", core_c)
	core_c = move_toward(core_c, exposure, CORE_STEP_PER_SEC)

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
	health -= _core_damage()
	health = clampf(health, 0.0, 100.0)

	_watch_need("hunger", hunger)
	_watch_need("thirst", thirst)
	_watch_need("oxygen", oxygen)
	_watch_need("health", health)
	_watch_need("suit_integrity", suit_integrity)
	_watch_radiation()
	_commit_death()

	_emit_snapshot()

func _radiation_damage() -> float:
	if radiation < DOSE_LIGHT_AT:
		return 0.0
	if radiation <= DOSE_HEAVY_AT:
		return DOSE_LIGHT_DPS
	return DOSE_HEAVY_DPS

func _core_damage() -> float:
	if core_c >= CORE_SAFE_MIN and core_c <= CORE_SAFE_MAX:
		return 0.0
	if core_c >= CORE_LIGHT_MIN and core_c <= CORE_LIGHT_MAX:
		return CORE_LIGHT_DPS
	return CORE_HEAVY_DPS

func _commit_death() -> void:
	if health > 0.0 or _dead:
		return
	health = 0.0
	_dead = true
	_emit_player_died()
	_lock_player_input()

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
