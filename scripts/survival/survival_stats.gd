extends Node
## Suit needs. Most stats are 0..100. radiation is accumulated dose, not the sky rate.
## core_c is body temperature in Celsius. exposure_c comes from the environment.
## Rates live in config and content. Gravity does not.
## suit_energy powers the helmet lamp and block edits. It does not recover.

signal stats_changed(snapshot: Dictionary)

const DevFlagsScript := preload("res://scripts/dev/dev_flags.gd")
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

const TICK_SEC := 1.0
const MAX_CATCHUP := 5.0
const RAD_HIGH_AT := 40.0
const NEED_CRITICAL_BELOW := 15.0
## These hurts damage health only. Any other cause also removes
## amount * suit_integrity_damage_fraction from the suit.
const SUIT_HIT_EXEMPT: PackedStringArray = ["Hunger", "Thirst", "Oxygen", "Heat", "Cold", "Radiation"]
const STARVE_DAMAGE := 1.0
const OXYGEN_DAMAGE := 4.0
const START_HEALTH := 100.0
const START_OXYGEN := 100.0
const DEV_TEMP_MIN := -50.0
const DEV_TEMP_MAX := 80.0
const CAUSES: PackedStringArray = ["Cold", "Heat", "Radiation", "Fall", "Hunger", "Thirst", "Oxygen"]

var health: float = START_HEALTH
var hunger: float = 80.0
var thirst: float = 70.0
var oxygen: float = START_OXYGEN
var radiation: float = 0.0
var suit_integrity: float = 50.0
var suit_energy: float = 100.0
var core_c: float = 37.0

var _accum: float = 0.0
var _dead: bool = false
var _radiation_high: bool = false
var _need_below: Dictionary = {}
var _causes: Dictionary = {}
var _report_fall: bool = false
var _env: Node
var _player_node: Node
var _events: Node

func _ready() -> void:
	add_to_group(&"survival_stats")
	call_deferred("_emit_snapshot")

func _process(delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_process_body(delta)
	_FrameSpikeLog.record_survival(float(Time.get_ticks_usec() - started_usec) / 1000.0)


func _process_body(delta: float) -> void:
	if _dead:
		return
	# The load is not play. Do not tick, and do not bank this delta for later.
	if not _player_world_ready():
		return
	# Once the world is ready, the tick runs. Each paused stat skips only its own change.
	_accum = minf(_accum + delta, MAX_CATCHUP)
	while _accum >= TICK_SEC:
		_accum -= TICK_SEC
		_tick()
		if _dead:
			_accum = 0.0
			return

func drain_suit_energy(amount: float) -> void:
	if amount <= 0.0:
		return
	# Crafting drains between ticks. Paused energy stays put and the craft still counts as paid.
	if _stat_paused("suit_energy"):
		return
	var before := suit_energy
	suit_energy = maxf(0.0, suit_energy - amount)
	if before > 0.0 and suit_energy <= 0.0:
		_force_flashlight_off()
	_emit_snapshot()

func apply_item_use(kind: String, item_id: int = -1) -> void:
	if _dead:
		return
	var amount := 0.0
	if item_id >= 0 and MaterialDB.has_method(&"use_amount"):
		amount = float(MaterialDB.use_amount(item_id))
	if amount <= 0.0:
		return
	match kind:
		"oxygen":
			oxygen = clampf(oxygen + amount, 0.0, 100.0)
		"thirst":
			thirst = clampf(thirst + amount, 0.0, 100.0)
		"energy":
			suit_energy = clampf(suit_energy + amount, 0.0, 100.0)
		"hunger":
			hunger = clampf(hunger + amount, 0.0, 100.0)
		"health":
			health = clampf(health + amount, 0.0, 100.0)
		"suit_integrity":
			suit_integrity = clampf(suit_integrity + amount, 0.0, 100.0)
		_:
			return
	_emit_snapshot()

func apply_impact(downward_speed: float) -> void:
	if _dead or downward_speed <= Balance.fall_speed_threshold:
		return
	_causes.clear()
	var excess := downward_speed - Balance.fall_speed_threshold
	_hurt(excess * Balance.fall_damage_scale, "Fall")
	health = clampf(health, 0.0, 100.0)
	_watch_need("health", health)
	_commit_death()
	_emit_snapshot()

## Back to the script's starting health and oxygen. Inventory and other needs stay.
func restore_for_respawn() -> void:
	health = START_HEALTH
	oxygen = START_OXYGEN
	_dead = false
	_accum = 0.0
	_causes.clear()
	_report_fall = false
	_emit_snapshot()

func try_spend_energy(amount: float) -> bool:
	if amount <= 0.0:
		return true
	# Paused energy lets the edit through and does not change the charge.
	if _stat_paused("suit_energy"):
		return true
	if suit_energy < amount:
		return false
	suit_energy = clampf(suit_energy - amount, 0.0, 100.0)
	if suit_energy <= 0.0:
		_force_flashlight_off()
	_emit_snapshot()
	return true

func snapshot() -> Dictionary:
	var rate := _env_float(&"rads_per_sec", 0.0)
	return {
		"health": health,
		"hunger": hunger,
		"thirst": thirst,
		"oxygen": oxygen,
		"suit_integrity": suit_integrity,
		"suit_energy": suit_energy,
		"rads_per_sec": rate,
		"radiation": radiation,
		"exposure_c": _env_float(&"exposure_celsius", core_c),
		"core_c": core_c,
		"radiation_field": rate,
		"damage_sources": _cause_names(),
	}

func dev_set_stat(stat_name: String, value: float) -> void:
	match stat_name:
		"health":
			health = clampf(value, 0.0, 100.0)
		"hunger":
			hunger = clampf(value, 0.0, 100.0)
		"thirst":
			thirst = clampf(value, 0.0, 100.0)
		"oxygen":
			oxygen = clampf(value, 0.0, 100.0)
		"suit_energy":
			suit_energy = clampf(value, 0.0, 100.0)
			if suit_energy <= 0.0:
				_force_flashlight_off()
		"suit_integrity":
			suit_integrity = clampf(value, 0.0, 100.0)
		"temperature":
			core_c = clampf(value, DEV_TEMP_MIN, DEV_TEMP_MAX)
		"radiation":
			radiation = clampf(value, 0.0, 100.0)
		_:
			return
	_sync_watches()
	_commit_death()
	_emit_snapshot()


func dev_refill_stat(stat_name: String) -> void:
	match stat_name:
		"temperature":
			dev_set_stat(stat_name, Balance.core_neutral)
		"radiation":
			dev_set_stat(stat_name, 0.0)
		"health", "hunger", "thirst", "oxygen", "suit_energy", "suit_integrity":
			dev_set_stat(stat_name, 100.0)


func dev_empty_stat(stat_name: String) -> void:
	if stat_name == "temperature":
		return
	if stat_name == "radiation":
		dev_set_stat(stat_name, 100.0)
		return
	if stat_name == "health" or stat_name == "hunger" or stat_name == "thirst" or stat_name == "oxygen" or stat_name == "suit_energy" or stat_name == "suit_integrity":
		dev_set_stat(stat_name, 0.0)


func _stat_paused(stat_name: String) -> bool:
	return DevFlagsScript.stat_is_paused(stat_name)


func _tick() -> void:
	_causes.clear()
	if not _stat_paused("hunger"):
		hunger -= Balance.hunger_drain * TICK_SEC
	if not _stat_paused("thirst"):
		thirst -= Balance.thirst_drain * TICK_SEC
	if not _stat_paused("oxygen"):
		var oxygen_rate := Balance.oxygen_drain
		if suit_integrity < 20.0:
			oxygen_rate *= 2.0
		oxygen -= oxygen_rate * TICK_SEC
	var lamp_on := _flashlight_on()
	if lamp_on and not _stat_paused("suit_energy"):
		suit_energy -= Balance.helmet_energy_drain * TICK_SEC

	var rate := _env_float(&"rads_per_sec", 0.0)
	var resist := clampf(Balance.suit_radiation_resistance, 0.0, 1.0)
	if not _stat_paused("radiation"):
		radiation += rate * Balance.dose_gain_per_rad * (1.0 - resist) * TICK_SEC
		radiation -= Balance.dose_recover_per_sec * TICK_SEC
	if rate > 0.0 and not _stat_paused("suit_integrity"):
		suit_integrity -= Balance.suit_integrity_loss_rate * TICK_SEC

	if not _stat_paused("temperature"):
		var exposure := _env_float(&"exposure_celsius", core_c)
		var insulation := clampf(Balance.suit_thermal_insulation, 0.0, 1.0)
		var neutral := Balance.core_neutral
		var follow := Balance.core_follow_rate
		var gap := exposure - core_c
		var toward_neutral := (core_c < neutral and gap > 0.0) or (core_c > neutral and gap < 0.0)
		if toward_neutral:
			follow *= Balance.core_recover_multiplier
		var step := gap * follow * (1.0 - insulation) * TICK_SEC
		var next := core_c + step
		if core_c < neutral and next >= neutral:
			core_c = neutral
		elif core_c > neutral and next <= neutral:
			core_c = neutral
		else:
			core_c = next

	hunger = clampf(hunger, 0.0, 100.0)
	thirst = clampf(thirst, 0.0, 100.0)
	oxygen = clampf(oxygen, 0.0, 100.0)
	radiation = clampf(radiation, 0.0, 100.0)
	suit_integrity = clampf(suit_integrity, 0.0, 100.0)
	suit_energy = clampf(suit_energy, 0.0, 100.0)
	if lamp_on and suit_energy <= 0.0 and not _stat_paused("suit_energy"):
		_force_flashlight_off()

	# A paused need does not drain and does not kill from sitting empty.
	if not _stat_paused("hunger"):
		_hurt_if(hunger <= 0.0, STARVE_DAMAGE, "Hunger")
	if not _stat_paused("thirst"):
		_hurt_if(thirst <= 0.0, STARVE_DAMAGE, "Thirst")
	if not _stat_paused("oxygen"):
		_hurt_if(oxygen <= 0.0, OXYGEN_DAMAGE, "Oxygen")
	_hurt(_tier_damage(radiation, radiation < Balance.dose_light_at, radiation <= Balance.dose_heavy_at, Balance.dose_light_dps, Balance.dose_heavy_dps), "Radiation")
	var thermal := _tier_damage(
		core_c,
		core_c >= Balance.core_safe_min and core_c <= Balance.core_safe_max,
		core_c >= Balance.core_heavy_min and core_c <= Balance.core_heavy_max,
		Balance.thermal_light_dps,
		Balance.thermal_heavy_dps
	)
	_hurt(thermal, "Cold" if core_c < Balance.core_safe_min else "Heat")
	health = clampf(health, 0.0, 100.0)

	_watch_need("hunger", hunger)
	_watch_need("thirst", thirst)
	_watch_need("oxygen", oxygen)
	_watch_need("health", health)
	_watch_need("suit_integrity", suit_integrity)
	_watch_radiation()
	_commit_death()
	_emit_snapshot()
	_report_fall = false

func _hurt_if(active: bool, amount: float, cause: String) -> void:
	if active:
		_hurt(amount, cause)

func _hurt(amount: float, cause: String) -> void:
	if _dead or amount <= 0.0:
		return
	var health_paused := _stat_paused("health")
	var suit_paused := _stat_paused("suit_integrity")
	var suit_hit := not SUIT_HIT_EXEMPT.has(cause)
	if health_paused and (suit_paused or not suit_hit):
		return
	if not health_paused:
		health -= amount
	if suit_hit and not suit_paused:
		suit_integrity = clampf(suit_integrity - amount * Balance.suit_integrity_damage_fraction, 0.0, 100.0)
		# Falls and other non-DOT hits. Hunger, thirst, oxygen, heat, cold, and radiation stay quiet.
		SoundBoard.play_damage()
	_causes[cause] = true
	if cause == "Fall":
		_report_fall = true

func _tier_damage(value: float, in_safe: bool, in_light: bool, light_dps: float, heavy_dps: float) -> float:
	if in_safe:
		return 0.0
	if in_light:
		return light_dps
	return heavy_dps

func _cause_names() -> Array:
	var names: Array = []
	for cause in CAUSES:
		if bool(_causes.get(cause, false)) or (cause == "Fall" and _report_fall):
			names.append(cause)
	return names

func _commit_death() -> void:
	if health > 0.0 or _dead:
		return
	health = 0.0
	_dead = true
	_emit_player_died()
	_lock_player_input()

func _sync_watches() -> void:
	_watch_need("hunger", hunger)
	_watch_need("thirst", thirst)
	_watch_need("oxygen", oxygen)
	_watch_need("health", health)
	_watch_need("suit_integrity", suit_integrity)
	_watch_radiation()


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
	var player := _player()
	if player != null and player.has_method(&"set_input_locked"):
		player.call(&"set_input_locked", true)

func _player_world_ready() -> bool:
	var player := _player()
	if player == null or not player.has_method(&"is_world_ready"):
		return false
	return bool(player.call(&"is_world_ready"))

func _player() -> Node:
	if is_instance_valid(_player_node) and _player_node.is_in_group(&"player"):
		return _player_node
	_player_node = null
	var tree := get_tree()
	if tree == null:
		return null
	var player := tree.get_first_node_in_group(&"player")
	if player == null or not player.is_in_group(&"player"):
		return null
	_player_node = player
	return _player_node

func _flashlight_on() -> bool:
	var player := _player()
	if player == null or not player.has_method(&"is_flashlight_on"):
		return false
	return bool(player.call(&"is_flashlight_on"))

func _force_flashlight_off() -> void:
	var player := _player()
	if player == null or not player.has_method(&"force_flashlight_off"):
		return
	player.call(&"force_flashlight_off")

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
	var events := _game_events()
	if events == null or not events.has_signal(signal_name):
		return
	if argc <= 0:
		events.emit_signal(signal_name)
	elif argc == 1:
		events.emit_signal(signal_name, arg1)
	else:
		events.emit_signal(signal_name, arg1, arg2)


func _game_events() -> Node:
	if is_instance_valid(_events):
		return _events
	_events = get_node_or_null(^"/root/GameEvents")
	return _events
