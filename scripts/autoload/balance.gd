extends Node
## Loads res://balance.cfg once at startup. Gameplay reads these fields instead of scattered constants.
## Merge A union: World Gen world/light + Survival temperature + Sound audio defaults/loaders.

const PATH := "res://balance.cfg"
const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")

var game_version := "0.0.1"
var world_seed := 0
var column_depth := 150
var bedrock_thickness := 6
var regolith_depth := 3
var basalt_depth := 40
var gabbro_depth := 90
var hill_amplitude := 1.0
var crater_depth_scale := 0.50
var crater_min_depth := 2.5
var crater_micro_cell := 8
var crater_micro_radius_min := 2
var crater_micro_radius_max := 4
var crater_micro_rarity := 0.75
var crater_small_cell := 14
var crater_small_radius_min := 3
var crater_small_radius_max := 7
var crater_small_rarity := 0.90
var crater_medium_cell := 32
var crater_medium_radius_min := 6
var crater_medium_radius_max := 15
var crater_medium_rarity := 0.70
var crater_large_cell := 96
var crater_large_radius_min := 12
var crater_large_radius_max := 25
var crater_large_rarity := 0.40
var crater_huge_cell := 120
var crater_huge_radius_min := 22
var crater_huge_radius_max := 30
var crater_huge_rarity := 0.32
var crater_wide_cell := 180
var crater_wide_radius_min := 40
var crater_wide_radius_max := 70
var crater_wide_rarity := 0.28
var crater_basin_cell := 280
var crater_basin_radius_min := 90
var crater_basin_radius_max := 113
var crater_basin_rarity := 0.24
var crater_basin_rim := 10
var crater_rim_min_radius := 8
var crater_rim_gain := 0.08
var crater_rim_height_max := 8
var crater_rim_width_scale := 0.22
var crater_rim_width_min := 2
var crater_rim_width_max := 28
var ice_sheet_cell := 8
var ice_sheet_rarity := 0.45
var cave_tunnel_cell := 64
var cave_tunnel_rarity := 0.58
var cave_tunnel_radius_min := 1
var cave_tunnel_radius_max := 4
var cave_tunnel_length_min := 14
var cave_tunnel_length_max := 96
var cave_tunnel_mouth_chance := 0.50
var cave_ravine_cell := 112
var cave_ravine_rarity := 0.12
var cave_ravine_width_min := 3
var cave_ravine_width_max := 9
var cave_ravine_length_min := 40
var cave_ravine_length_max := 150
var cave_ravine_depth_min := 10
var cave_ravine_depth_max := 85
var cave_ravine_open_chance := 0.40
var cave_cavern_cell := 72
var cave_cavern_rarity := 0.41
var cave_cavern_radius_min := 4
var cave_cavern_radius_max := 16
var cave_cavern_height_min := 3
var cave_cavern_height_max := 12
var cave_cavern_open_chance := 0.25
var chunk_sphere_radius := 192
## Chunks on a side of the spawn gate square. Centered on the spawn chunk.
var start_square_chunks := 5
## Each entry is {id, min_depth, max_depth, points:PackedVector2Array}. points.x is depth, points.y is percent.
var ore_curves: Array = []

## Day length in minutes. Default 60. Current play value comes from balance.cfg.
var day_length_minutes := 60.0
## Solar day in seconds. Derived from day_length_minutes * 60 so the sky rig keeps a duration.
var day_length := 3600.0
## Seconds for current dust to finish a full rise or fall at a 60 minute day.
## Live time is this times (day_length_minutes / 60).
var dust_adjust_seconds := 30.0
## Giant orbit in seconds. 1.1 solar days.
var giant_period := 3960.0
## Mote counts at the current surface exposure levels.
var dust_motes_giant := 240
var dust_motes_sun := 600
var dust_motes_both := 800
var sun_start_elevation := -6.0
var sun_light_energy := 2.475
var giant_light_energy := 0.30
var giant_radius := 120.0
var giant_disc_color := Color(0.10, 0.28, 0.18, 1.0)
var giant_light_color := Color(0.16, 0.34, 0.24, 1.0)
var ambient_energy := 0.03
var horizon_light_margin_deg := 0.0
## Elevation in degrees where the sun lamp starts leaving 0.
var sun_horizon_light_start_deg := -4.0
## Elevation in degrees where the sun lamp reaches full energy.
var sun_horizon_light_full_deg := 4.0
## Elevation in degrees where the gas giant lamp starts leaving 0.
var giant_horizon_light_start_deg := -8.0
## Elevation in degrees where the gas giant lamp reaches full energy.
var giant_horizon_light_full_deg := 8.0

var gravity := 5.0
var jump_speed := 4.8
var fall_speed_threshold := 9.0
var fall_damage_scale := 4.0
var hunger_drain := 0.15
var thirst_drain := 0.22
var oxygen_drain := 0.35
var suit_integrity_loss_rate := 0.02
var suit_integrity_damage_fraction := 0.05
var backpack_slots := 24
var craft_queue_slots := 8
var craft_energy_per_sec := 0.1
var place_energy_cost := 0.15
## id -> seconds to break with a converter multiplier of 1. Bedrock is absent.
var mine_seconds_by_id: Dictionary = {}
## Suit energy spent when a block breaks: mine seconds * this. Placement spends half.
var mine_energy_scale := 0.01
var place_cooldown := 0.1
## Used when a matter-converter item does not store converter_multiplier.
var matter_converter_multiplier := 1.0
var helmet_energy_drain := 0.02
var step_rate := 2.2
var stride_deg := 28.0

var sunlit_c := 170.0
var night_c := -160.0
var giant_warmth := 12.0
var underground_c := -20.0
var cover_blend_distance := 20.0
var core_follow_rate := 0.0002
var core_safe_min := 33.0
var core_safe_max := 41.0
var core_neutral := 37.0
var core_recover_multiplier := 10.0
var core_heavy_min := 30.0
var core_heavy_max := 42.0
var thermal_light_dps := 1.5
var thermal_heavy_dps := 8.0
var suit_thermal_insulation := 0.0
var shade_radius := 8.0
var shade_rays := 12
var shade_full := 0.85
var shade_open := 0.12
var shade_cone_deg := 32.0
var shade_fill_min := 0.28
var shade_fill_openness := 0.45
var shade_fill_shelter_max := 0.22
## How far around the player, in blocks, a blocked body looks for nearby lit ground.
var shade_nearby_reach := 2.0
## Heat and rads share that remains when the body is shaded and nearby ground is lit.
var shade_reflect := 0.18
var shaft_blend_distance := 12.0
var shaft_enclosure_start := 0.35
var shaft_enclosure_full := 0.85
var chimney_sample_radius := 2
var chimney_closed := 0.06
var chimney_open := 0.22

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

var helmet_color := Color(0.95, 0.97, 1.0)
var helmet_range := 25.0
var helmet_cutoff := 40.0
var helmet_energy := 1.84
var helmet_spot_angle := 42.0
var helmet_beam_wide := 1.55
var ambient_cave_energy := 0.0

var bed_volume := 0.50
var bed_sheltered_volume := 0.12
var one_shot_volume := 0.45


func _init() -> void:
	_FrameSpikeLog.install()


func _ready() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(PATH)
	ore_curves = _default_ore_curves()
	mine_seconds_by_id = _default_mine_seconds()
	if err != OK:
		push_warning("Balance could not load %s (%s). Using built-in defaults." % [PATH, error_string(err)])
		return
	game_version = _s(cfg, "game", "version", game_version)
	world_seed = _i(cfg, "world", "world_seed", world_seed)
	column_depth = _i(cfg, "world", "column_depth", column_depth)
	bedrock_thickness = _i(cfg, "world", "bedrock_thickness", bedrock_thickness)
	regolith_depth = _i(cfg, "world", "regolith_depth", regolith_depth)
	basalt_depth = _i(cfg, "world", "basalt_depth", basalt_depth)
	gabbro_depth = _i(cfg, "world", "gabbro_depth", gabbro_depth)
	hill_amplitude = _f(cfg, "world", "hill_amplitude", hill_amplitude)
	crater_depth_scale = _f(cfg, "world", "crater_depth_scale", crater_depth_scale)
	crater_min_depth = _f(cfg, "world", "crater_min_depth", crater_min_depth)
	crater_micro_cell = _i(cfg, "world", "crater_micro_cell", crater_micro_cell)
	crater_micro_radius_min = _i(cfg, "world", "crater_micro_radius_min", crater_micro_radius_min)
	crater_micro_radius_max = _i(cfg, "world", "crater_micro_radius_max", crater_micro_radius_max)
	crater_micro_rarity = _f(cfg, "world", "crater_micro_rarity", crater_micro_rarity)
	crater_small_cell = _i(cfg, "world", "crater_small_cell", crater_small_cell)
	crater_small_radius_min = _i(cfg, "world", "crater_small_radius_min", crater_small_radius_min)
	crater_small_radius_max = _i(cfg, "world", "crater_small_radius_max", crater_small_radius_max)
	crater_small_rarity = _f(cfg, "world", "crater_small_rarity", crater_small_rarity)
	crater_medium_cell = _i(cfg, "world", "crater_medium_cell", crater_medium_cell)
	crater_medium_radius_min = _i(cfg, "world", "crater_medium_radius_min", crater_medium_radius_min)
	crater_medium_radius_max = _i(cfg, "world", "crater_medium_radius_max", crater_medium_radius_max)
	crater_medium_rarity = _f(cfg, "world", "crater_medium_rarity", crater_medium_rarity)
	crater_large_cell = _i(cfg, "world", "crater_large_cell", crater_large_cell)
	crater_large_radius_min = _i(cfg, "world", "crater_large_radius_min", crater_large_radius_min)
	crater_large_radius_max = _i(cfg, "world", "crater_large_radius_max", crater_large_radius_max)
	crater_large_rarity = _f(cfg, "world", "crater_large_rarity", crater_large_rarity)
	crater_huge_cell = _i(cfg, "world", "crater_huge_cell", crater_huge_cell)
	crater_huge_radius_min = _i(cfg, "world", "crater_huge_radius_min", crater_huge_radius_min)
	crater_huge_radius_max = _i(cfg, "world", "crater_huge_radius_max", crater_huge_radius_max)
	crater_huge_rarity = _f(cfg, "world", "crater_huge_rarity", crater_huge_rarity)
	crater_wide_cell = _i(cfg, "world", "crater_wide_cell", crater_wide_cell)
	crater_wide_radius_min = _i(cfg, "world", "crater_wide_radius_min", crater_wide_radius_min)
	crater_wide_radius_max = _i(cfg, "world", "crater_wide_radius_max", crater_wide_radius_max)
	crater_wide_rarity = _f(cfg, "world", "crater_wide_rarity", crater_wide_rarity)
	crater_basin_cell = _i(cfg, "world", "crater_basin_cell", crater_basin_cell)
	crater_basin_radius_min = _i(cfg, "world", "crater_basin_radius_min", crater_basin_radius_min)
	crater_basin_radius_max = _i(cfg, "world", "crater_basin_radius_max", crater_basin_radius_max)
	crater_basin_rarity = _f(cfg, "world", "crater_basin_rarity", crater_basin_rarity)
	crater_basin_rim = _i(cfg, "world", "crater_basin_rim", crater_basin_rim)
	crater_rim_min_radius = _i(cfg, "world", "crater_rim_min_radius", crater_rim_min_radius)
	crater_rim_gain = _f(cfg, "world", "crater_rim_gain", crater_rim_gain)
	crater_rim_height_max = _i(cfg, "world", "crater_rim_height_max", crater_rim_height_max)
	crater_rim_width_scale = _f(cfg, "world", "crater_rim_width_scale", crater_rim_width_scale)
	crater_rim_width_min = _i(cfg, "world", "crater_rim_width_min", crater_rim_width_min)
	crater_rim_width_max = _i(cfg, "world", "crater_rim_width_max", crater_rim_width_max)
	ice_sheet_cell = _i(cfg, "world", "ice_sheet_cell", ice_sheet_cell)
	ice_sheet_rarity = _f(cfg, "world", "ice_sheet_rarity", ice_sheet_rarity)
	cave_tunnel_cell = _i(cfg, "world", "cave_tunnel_cell", cave_tunnel_cell)
	cave_tunnel_rarity = _f(cfg, "world", "cave_tunnel_rarity", cave_tunnel_rarity)
	cave_tunnel_radius_min = _i(cfg, "world", "cave_tunnel_radius_min", cave_tunnel_radius_min)
	cave_tunnel_radius_max = _i(cfg, "world", "cave_tunnel_radius_max", cave_tunnel_radius_max)
	cave_tunnel_length_min = _i(cfg, "world", "cave_tunnel_length_min", cave_tunnel_length_min)
	cave_tunnel_length_max = _i(cfg, "world", "cave_tunnel_length_max", cave_tunnel_length_max)
	cave_tunnel_mouth_chance = _f(cfg, "world", "cave_tunnel_mouth_chance", cave_tunnel_mouth_chance)
	cave_ravine_cell = _i(cfg, "world", "cave_ravine_cell", cave_ravine_cell)
	cave_ravine_rarity = _f(cfg, "world", "cave_ravine_rarity", cave_ravine_rarity)
	cave_ravine_width_min = _i(cfg, "world", "cave_ravine_width_min", cave_ravine_width_min)
	cave_ravine_width_max = _i(cfg, "world", "cave_ravine_width_max", cave_ravine_width_max)
	cave_ravine_length_min = _i(cfg, "world", "cave_ravine_length_min", cave_ravine_length_min)
	cave_ravine_length_max = _i(cfg, "world", "cave_ravine_length_max", cave_ravine_length_max)
	cave_ravine_depth_min = _i(cfg, "world", "cave_ravine_depth_min", cave_ravine_depth_min)
	cave_ravine_depth_max = _i(cfg, "world", "cave_ravine_depth_max", cave_ravine_depth_max)
	cave_ravine_open_chance = _f(cfg, "world", "cave_ravine_open_chance", cave_ravine_open_chance)
	cave_cavern_cell = _i(cfg, "world", "cave_cavern_cell", cave_cavern_cell)
	cave_cavern_rarity = _f(cfg, "world", "cave_cavern_rarity", cave_cavern_rarity)
	cave_cavern_radius_min = _i(cfg, "world", "cave_cavern_radius_min", cave_cavern_radius_min)
	cave_cavern_radius_max = _i(cfg, "world", "cave_cavern_radius_max", cave_cavern_radius_max)
	cave_cavern_height_min = _i(cfg, "world", "cave_cavern_height_min", cave_cavern_height_min)
	cave_cavern_height_max = _i(cfg, "world", "cave_cavern_height_max", cave_cavern_height_max)
	cave_cavern_open_chance = _f(cfg, "world", "cave_cavern_open_chance", cave_cavern_open_chance)
	chunk_sphere_radius = _i(cfg, "world", "chunk_sphere_radius", chunk_sphere_radius)
	start_square_chunks = maxi(_i(cfg, "world", "start_square_chunks", start_square_chunks), 1)
	ore_curves = _load_ore_curves(cfg)

	day_length_minutes = maxf(_f(cfg, "time", "day_length_minutes", day_length_minutes), 0.001)
	# Sky, clock, and starfield still read day_length as seconds.
	day_length = day_length_minutes * 60.0
	dust_adjust_seconds = maxf(_f(cfg, "time", "dust_adjust_seconds", dust_adjust_seconds), 0.0)
	dust_motes_giant = maxi(_i(cfg, "time", "dust_motes_giant", dust_motes_giant), 0)
	dust_motes_sun = maxi(_i(cfg, "time", "dust_motes_sun", dust_motes_sun), 0)
	dust_motes_both = maxi(_i(cfg, "time", "dust_motes_both", dust_motes_both), 0)
	# Giant orbit is 1.1 solar days. At a 10 minute day the orbit is 11 minutes.
	giant_period = day_length * 1.1
	sun_start_elevation = _f(cfg, "time", "sun_start_elevation", sun_start_elevation)
	sun_light_energy = _f(cfg, "time", "sun_light_energy", sun_light_energy)
	giant_light_energy = _f(cfg, "time", "giant_light_energy", giant_light_energy)
	giant_radius = _f(cfg, "time", "giant_radius", giant_radius)
	giant_disc_color = _color(cfg, "time", "giant_disc_color", giant_disc_color)
	giant_light_color = _color(cfg, "time", "giant_light_color", giant_light_color)
	ambient_energy = _f(cfg, "time", "ambient_energy", ambient_energy)
	horizon_light_margin_deg = _f(cfg, "time", "horizon_light_margin_deg", horizon_light_margin_deg)
	sun_horizon_light_start_deg = _f(cfg, "time", "sun_horizon_light_start_deg", sun_horizon_light_start_deg)
	sun_horizon_light_full_deg = _f(cfg, "time", "sun_horizon_light_full_deg", sun_horizon_light_full_deg)
	giant_horizon_light_start_deg = _f(cfg, "time", "giant_horizon_light_start_deg", giant_horizon_light_start_deg)
	giant_horizon_light_full_deg = _f(cfg, "time", "giant_horizon_light_full_deg", giant_horizon_light_full_deg)

	gravity = _f(cfg, "player", "gravity", gravity)
	jump_speed = _f(cfg, "player", "jump_speed", jump_speed)
	fall_speed_threshold = _f(cfg, "player", "fall_speed_threshold", fall_speed_threshold)
	fall_damage_scale = _f(cfg, "player", "fall_damage_scale", fall_damage_scale)
	hunger_drain = _f(cfg, "player", "hunger_drain", hunger_drain)
	thirst_drain = _f(cfg, "player", "thirst_drain", thirst_drain)
	oxygen_drain = _f(cfg, "player", "oxygen_drain", oxygen_drain)
	suit_integrity_loss_rate = _f(cfg, "player", "suit_integrity_loss_rate", suit_integrity_loss_rate)
	suit_integrity_damage_fraction = maxf(_f(cfg, "player", "suit_integrity_damage_fraction", suit_integrity_damage_fraction), 0.0)
	backpack_slots = maxi(_i(cfg, "player", "backpack_slots", backpack_slots), 0)
	craft_queue_slots = maxi(_i(cfg, "player", "craft_queue_slots", craft_queue_slots), 0)
	craft_energy_per_sec = _f(cfg, "player", "craft_energy_per_sec", craft_energy_per_sec)
	place_energy_cost = _f(cfg, "player", "place_energy_cost", place_energy_cost)
	helmet_energy_drain = _f(cfg, "player", "helmet_energy_drain", helmet_energy_drain)
	step_rate = _f(cfg, "player", "step_rate", step_rate)
	stride_deg = _f(cfg, "player", "stride_deg", stride_deg)

	sunlit_c = _f(cfg, "temperature", "sunlit_c", sunlit_c)
	night_c = _f(cfg, "temperature", "night_c", night_c)
	giant_warmth = _f(cfg, "temperature", "giant_warmth", giant_warmth)
	underground_c = _f(cfg, "temperature", "underground_c", underground_c)
	cover_blend_distance = _f(cfg, "temperature", "cover_blend_distance", cover_blend_distance)
	core_follow_rate = _f(cfg, "temperature", "core_follow_rate", core_follow_rate)
	core_safe_min = _f(cfg, "temperature", "core_safe_min", core_safe_min)
	core_safe_max = _f(cfg, "temperature", "core_safe_max", core_safe_max)
	core_neutral = _f(cfg, "temperature", "core_neutral", core_neutral)
	core_recover_multiplier = maxf(_f(cfg, "temperature", "core_recover_multiplier", core_recover_multiplier), 0.0)
	core_heavy_min = _f(cfg, "temperature", "core_heavy_min", core_heavy_min)
	core_heavy_max = _f(cfg, "temperature", "core_heavy_max", core_heavy_max)
	thermal_light_dps = _f(cfg, "temperature", "thermal_light_dps", thermal_light_dps)
	thermal_heavy_dps = _f(cfg, "temperature", "thermal_heavy_dps", thermal_heavy_dps)
	suit_thermal_insulation = clampf(_f(cfg, "temperature", "suit_thermal_insulation", suit_thermal_insulation), 0.0, 1.0)
	shade_radius = _f(cfg, "temperature", "shade_radius", shade_radius)
	shade_rays = _i(cfg, "temperature", "shade_rays", shade_rays)
	shade_full = _f(cfg, "temperature", "shade_full", shade_full)
	shade_open = _f(cfg, "temperature", "shade_open", shade_open)
	shade_cone_deg = _f(cfg, "temperature", "shade_cone_deg", shade_cone_deg)
	shade_fill_min = _f(cfg, "temperature", "shade_fill_min", shade_fill_min)
	shade_fill_openness = _f(cfg, "temperature", "shade_fill_openness", shade_fill_openness)
	shade_fill_shelter_max = _f(cfg, "temperature", "shade_fill_shelter_max", shade_fill_shelter_max)
	shade_nearby_reach = maxf(_f(cfg, "temperature", "shade_nearby_reach", shade_nearby_reach), 0.0)
	shade_reflect = clampf(_f(cfg, "temperature", "shade_reflect", shade_reflect), 0.0, 1.0)
	shaft_blend_distance = _f(cfg, "temperature", "shaft_blend_distance", shaft_blend_distance)
	shaft_enclosure_start = _f(cfg, "temperature", "shaft_enclosure_start", shaft_enclosure_start)
	shaft_enclosure_full = _f(cfg, "temperature", "shaft_enclosure_full", shaft_enclosure_full)
	chimney_sample_radius = _i(cfg, "temperature", "chimney_sample_radius", chimney_sample_radius)
	chimney_closed = _f(cfg, "temperature", "chimney_closed", chimney_closed)
	chimney_open = _f(cfg, "temperature", "chimney_open", chimney_open)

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

	helmet_color = _color(cfg, "light", "helmet_color", helmet_color)
	helmet_range = _f(cfg, "light", "helmet_range", helmet_range)
	helmet_cutoff = _f(cfg, "light", "helmet_cutoff", helmet_cutoff)
	helmet_energy = _f(cfg, "light", "helmet_energy", helmet_energy)
	helmet_spot_angle = _f(cfg, "light", "helmet_spot_angle", helmet_spot_angle)
	helmet_beam_wide = _f(cfg, "light", "helmet_beam_wide", helmet_beam_wide)
	ambient_cave_energy = maxf(_f(cfg, "light", "ambient_cave_energy", ambient_cave_energy), 0.0)

	bed_volume = _f(cfg, "audio", "bed_volume", bed_volume)
	bed_sheltered_volume = _f(cfg, "audio", "bed_sheltered_volume", bed_sheltered_volume)
	one_shot_volume = _f(cfg, "audio", "one_shot_volume", one_shot_volume)
	_load_mine_seconds(cfg)


## Seconds of contact for a multiplier of 1. Zero means the block cannot be mined.
func block_mine_seconds(id: int) -> float:
	return maxf(float(mine_seconds_by_id.get(id, 0.0)), 0.0)


## Energy spent once, when the block actually breaks. Uses the base seconds, not tool-scaled time.
func block_mine_energy(id: int) -> float:
	return block_mine_seconds(id) * mine_energy_scale


func _default_mine_seconds() -> Dictionary:
	return {
		MaterialDB.ID_REGOLITH: 2.0,
		MaterialDB.ID_ICE: 1.5,
		MaterialDB.ID_IRON: 3.0,
		MaterialDB.ID_COPPER: 3.0,
		MaterialDB.ID_SILICA: 3.0,
		MaterialDB.ID_BASALT: 4.0,
		MaterialDB.ID_BAUXITE: 5.0,
		MaterialDB.ID_GABBRO: 6.0,
		MaterialDB.ID_NICKEL: 6.0,
		MaterialDB.ID_ILMENITE: 6.0,
		MaterialDB.ID_CRYSTAL: 7.0,
		MaterialDB.ID_PERIDOTITE: 8.0,
		MaterialDB.ID_GOLD: 8.0,
		MaterialDB.ID_URANINITE: 8.0,
	}


func _load_mine_seconds(cfg: ConfigFile) -> void:
	for id in mine_seconds_by_id.keys():
		var key := _mine_key(int(id))
		if key.is_empty():
			continue
		var fallback := float(mine_seconds_by_id[id])
		mine_seconds_by_id[id] = maxf(_f(cfg, "mining", key, fallback), 0.0)
	mine_energy_scale = maxf(_f(cfg, "mining", "mine_energy_scale", mine_energy_scale), 0.0)
	place_cooldown = maxf(_f(cfg, "mining", "place_cooldown", place_cooldown), 0.0)
	matter_converter_multiplier = maxf(_f(cfg, "mining", "matter_converter_multiplier", matter_converter_multiplier), 0.0)


func _mine_key(id: int) -> String:
	match id:
		MaterialDB.ID_REGOLITH:
			return "regolith"
		MaterialDB.ID_ICE:
			return "ice"
		MaterialDB.ID_IRON:
			return "iron"
		MaterialDB.ID_COPPER:
			return "copper"
		MaterialDB.ID_SILICA:
			return "silica"
		MaterialDB.ID_BASALT:
			return "basalt"
		MaterialDB.ID_BAUXITE:
			return "bauxite"
		MaterialDB.ID_GABBRO:
			return "gabbro"
		MaterialDB.ID_NICKEL:
			return "nickel"
		MaterialDB.ID_ILMENITE:
			return "ilmenite"
		MaterialDB.ID_CRYSTAL:
			return "crystal"
		MaterialDB.ID_PERIDOTITE:
			return "peridotite"
		MaterialDB.ID_GOLD:
			return "gold"
		MaterialDB.ID_URANINITE:
			return "uraninite"
		_:
			return ""


func _f(cfg: ConfigFile, section: String, key: String, fallback: float) -> float:
	return float(cfg.get_value(section, key, fallback))


func _i(cfg: ConfigFile, section: String, key: String, fallback: int) -> int:
	return int(cfg.get_value(section, key, fallback))


func _color(cfg: ConfigFile, section: String, key: String, fallback: Color) -> Color:
	var value: Variant = cfg.get_value(section, key, fallback)
	if value is Color:
		return value
	return fallback


func _s(cfg: ConfigFile, section: String, key: String, fallback: String) -> String:
	return str(cfg.get_value(section, key, fallback))


func _default_ore_curves() -> Array:
	return [
		_ore_curve(MaterialDB.ID_IRON, 4, 40, "4:12, 22:40, 40:12"),
		_ore_curve(MaterialDB.ID_COPPER, 4, 40, "4:12, 22:40, 40:12"),
		_ore_curve(MaterialDB.ID_SILICA, 4, 40, "4:12, 22:40, 40:12"),
		_ore_curve(MaterialDB.ID_BAUXITE, 40, 90, "40:12, 65:40, 90:12"),
		_ore_curve(MaterialDB.ID_NICKEL, 40, 90, "40:12, 65:40, 90:12"),
		_ore_curve(MaterialDB.ID_ILMENITE, 40, 90, "40:12, 65:40, 90:12"),
		_ore_curve(MaterialDB.ID_GOLD, 90, column_depth, "90:12, 120:40, 150:12"),
		_ore_curve(MaterialDB.ID_URANINITE, 90, column_depth, "90:12, 120:40, 150:12"),
		_ore_curve(MaterialDB.ID_CRYSTAL, 90, column_depth, "90:12, 120:40, 150:12"),
	]


func _load_ore_curves(cfg: ConfigFile) -> Array:
	var deep := column_depth
	return [
		_ore_curve(MaterialDB.ID_IRON, _i(cfg, "world", "iron_min", 4), _i(cfg, "world", "iron_max", 40), _s(cfg, "world", "iron_points", "4:12, 22:40, 40:12")),
		_ore_curve(MaterialDB.ID_COPPER, _i(cfg, "world", "copper_min", 4), _i(cfg, "world", "copper_max", 40), _s(cfg, "world", "copper_points", "4:12, 22:40, 40:12")),
		_ore_curve(MaterialDB.ID_SILICA, _i(cfg, "world", "silica_min", 4), _i(cfg, "world", "silica_max", 40), _s(cfg, "world", "silica_points", "4:12, 22:40, 40:12")),
		_ore_curve(MaterialDB.ID_BAUXITE, _i(cfg, "world", "bauxite_min", 40), _i(cfg, "world", "bauxite_max", 90), _s(cfg, "world", "bauxite_points", "40:12, 65:40, 90:12")),
		_ore_curve(MaterialDB.ID_NICKEL, _i(cfg, "world", "nickel_min", 40), _i(cfg, "world", "nickel_max", 90), _s(cfg, "world", "nickel_points", "40:12, 65:40, 90:12")),
		_ore_curve(MaterialDB.ID_ILMENITE, _i(cfg, "world", "ilmenite_min", 40), _i(cfg, "world", "ilmenite_max", 90), _s(cfg, "world", "ilmenite_points", "40:12, 65:40, 90:12")),
		_ore_curve(MaterialDB.ID_GOLD, _i(cfg, "world", "gold_min", 90), _i(cfg, "world", "gold_max", deep), _s(cfg, "world", "gold_points", "90:12, 120:40, 150:12")),
		_ore_curve(MaterialDB.ID_URANINITE, _i(cfg, "world", "uraninite_min", 90), _i(cfg, "world", "uraninite_max", deep), _s(cfg, "world", "uraninite_points", "90:12, 120:40, 150:12")),
		_ore_curve(MaterialDB.ID_CRYSTAL, _i(cfg, "world", "crystal_min", gabbro_depth), _i(cfg, "world", "crystal_max", deep), _s(cfg, "world", "crystal_points", "90:12, 120:40, 150:12")),
	]


func _ore_curve(id: int, min_depth: int, max_depth: int, points_text: String) -> Dictionary:
	var lo := mini(min_depth, max_depth)
	var hi := maxi(min_depth, max_depth)
	return {
		"id": id,
		"min_depth": lo,
		"max_depth": hi,
		"points": _parse_points(points_text),
	}


## depth:percent pairs. Depths are sorted ascending. Percents are clamped to 0..100.
func _parse_points(text: String) -> PackedVector2Array:
	var pairs: Array[Vector2] = []
	for part in text.split(","):
		var bits := part.strip_edges().split(":")
		if bits.size() != 2:
			continue
		var depth_text := bits[0].strip_edges()
		var percent_text := bits[1].strip_edges()
		if depth_text.is_empty() or percent_text.is_empty() or not depth_text.is_valid_float() or not percent_text.is_valid_float():
			continue
		pairs.append(Vector2(float(depth_text), clampf(float(percent_text), 0.0, 100.0)))
	for i in pairs.size():
		var best := i
		for j in range(i + 1, pairs.size()):
			if pairs[j].x < pairs[best].x:
				best = j
		if best != i:
			var swap := pairs[i]
			pairs[i] = pairs[best]
			pairs[best] = swap
	var packed := PackedVector2Array()
	for pair in pairs:
		packed.append(pair)
	return packed
