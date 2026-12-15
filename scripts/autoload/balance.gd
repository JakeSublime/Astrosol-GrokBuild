extends Node
## Loads res://balance.cfg once at startup. Gameplay reads these fields instead of scattered constants.

const PATH := "res://balance.cfg"

var day_length := 480.0
var giant_period := 1200.0
var sun_start_elevation := -6.0
var sun_light_energy := 1.1
var giant_light_energy := 0.30
var ambient_energy := 0.03

var sun_rads := 7.0
var giant_rads := 2.3
var horizon_ramp_deg := 8.0
var uraninite_max_rads := 0.4
var uraninite_max_distance := 6.0
var uraninite_cap := 2.0
var dose_gain_per_rad := 0.10
var dose_recover_per_sec := 0.20
var dose_light_at := 50.0
var dose_heavy_at := 80.0
var dose_light_dps := 1.5
var dose_heavy_dps := 8.0
var suit_radiation_resistance := 0.0

var night_c := -80.0
var sunlit_c := 70.0
var giant_warmth := 12.0
var altitude_floor_c := -110.0
var underground_depth := 6.0
var underground_c := 5.0
var core_follow_rate := 0.0002
var core_safe_min := 35.0
var core_safe_max := 39.0
var core_heavy_min := 30.0
var core_heavy_max := 42.0
var thermal_light_dps := 1.5
var thermal_heavy_dps := 8.0
var suit_thermal_insulation := 0.0

var hunger_drain := 0.15
var thirst_drain := 0.22
var oxygen_drain := 0.35
var suit_integrity_loss_rate := 0.4
var jump_velocity := 3.2
var fall_speed_threshold := 9.0
var fall_damage_scale := 4.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(PATH)
	if err != OK:
		push_warning("Balance could not load %s (%s). Using built-in defaults." % [PATH, error_string(err)])
		return
	day_length = _f(cfg, "sky", "day_length", day_length)
	giant_period = _f(cfg, "sky", "giant_period", giant_period)
	sun_start_elevation = _f(cfg, "sky", "sun_start_elevation", sun_start_elevation)
	sun_light_energy = _f(cfg, "sky", "sun_light_energy", sun_light_energy)
	giant_light_energy = _f(cfg, "sky", "giant_light_energy", giant_light_energy)
	ambient_energy = _f(cfg, "sky", "ambient_energy", ambient_energy)

	sun_rads = _f(cfg, "radiation", "sun_rads", sun_rads)
	giant_rads = _f(cfg, "radiation", "giant_rads", giant_rads)
	horizon_ramp_deg = _f(cfg, "radiation", "horizon_ramp_deg", horizon_ramp_deg)
	uraninite_max_rads = _f(cfg, "radiation", "uraninite_max_rads", uraninite_max_rads)
	uraninite_max_distance = _f(cfg, "radiation", "uraninite_max_distance", uraninite_max_distance)
	uraninite_cap = _f(cfg, "radiation", "uraninite_cap", uraninite_cap)
	dose_gain_per_rad = _f(cfg, "radiation", "dose_gain_per_rad", dose_gain_per_rad)
	dose_recover_per_sec = _f(cfg, "radiation", "dose_recover_per_sec", dose_recover_per_sec)
	dose_light_at = _f(cfg, "radiation", "dose_light_at", dose_light_at)
	dose_heavy_at = _f(cfg, "radiation", "dose_heavy_at", dose_heavy_at)
	dose_light_dps = _f(cfg, "radiation", "dose_light_dps", dose_light_dps)
	dose_heavy_dps = _f(cfg, "radiation", "dose_heavy_dps", dose_heavy_dps)
	suit_radiation_resistance = clampf(_f(cfg, "radiation", "suit_radiation_resistance", suit_radiation_resistance), 0.0, 1.0)

	night_c = _f(cfg, "temperature", "night_c", night_c)
	sunlit_c = _f(cfg, "temperature", "sunlit_c", sunlit_c)
	giant_warmth = _f(cfg, "temperature", "giant_warmth", giant_warmth)
	altitude_floor_c = _f(cfg, "temperature", "altitude_floor_c", altitude_floor_c)
	underground_depth = _f(cfg, "temperature", "underground_depth", underground_depth)
	underground_c = _f(cfg, "temperature", "underground_c", underground_c)
	core_follow_rate = _f(cfg, "temperature", "core_follow_rate", core_follow_rate)
	core_safe_min = _f(cfg, "temperature", "core_safe_min", core_safe_min)
	core_safe_max = _f(cfg, "temperature", "core_safe_max", core_safe_max)
	core_heavy_min = _f(cfg, "temperature", "core_heavy_min", core_heavy_min)
	core_heavy_max = _f(cfg, "temperature", "core_heavy_max", core_heavy_max)
	thermal_light_dps = _f(cfg, "temperature", "thermal_light_dps", thermal_light_dps)
	thermal_heavy_dps = _f(cfg, "temperature", "thermal_heavy_dps", thermal_heavy_dps)
	suit_thermal_insulation = clampf(_f(cfg, "temperature", "suit_thermal_insulation", suit_thermal_insulation), 0.0, 1.0)

	hunger_drain = _f(cfg, "body", "hunger_drain", hunger_drain)
	thirst_drain = _f(cfg, "body", "thirst_drain", thirst_drain)
	oxygen_drain = _f(cfg, "body", "oxygen_drain", oxygen_drain)
	suit_integrity_loss_rate = _f(cfg, "body", "suit_integrity_loss_rate", suit_integrity_loss_rate)
	jump_velocity = _f(cfg, "body", "jump_velocity", jump_velocity)
	fall_speed_threshold = _f(cfg, "body", "fall_speed_threshold", fall_speed_threshold)
	fall_damage_scale = _f(cfg, "body", "fall_damage_scale", fall_damage_scale)


func _f(cfg: ConfigFile, section: String, key: String, fallback: float) -> float:
	return float(cfg.get_value(section, key, fallback))
