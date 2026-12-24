extends Node
## Loads config and content once at startup. Gameplay reads these fields instead of scattered constants.
## Chunk workers must not open these files. Missing files or keys log a named line and keep the current play value.

const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

## Content roots. This pass reads content only. The list is one place so mods can be added later.
const CONTENT_ROOTS: PackedStringArray = ["res://content"]
const MAX_VOXEL_ID := 65535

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
var ice_ring_m := 12.0
var ore_site_size := 10
var ore_pocket_period := 3
var ore_pocket_threshold := 0.82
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
## Each entry is {id, min_depth, max_depth, points:PackedVector2Array, salt, site_span}.
var ore_curves: Array = []

## Day length in minutes. Default 60. Current play value comes from config/sky.cfg.
var day_length_minutes := 60.0
## Solar day in seconds. Derived from day_length_minutes * 60 so the sky rig keeps a duration.
var day_length := 3600.0
## Seconds for current dust to finish a full rise or fall at a 60 minute day.
## Live time is this times (day_length_minutes / 60).
var dust_adjust_seconds := 60.0
## Giant orbit in seconds. 1.1 solar days.
var giant_period := 3960.0
## Mote counts at the current surface exposure levels.
var dust_motes_giant := 240
var dust_motes_sun := 600
var dust_motes_both := 800
var sun_start_elevation := -6.0
## Noon is this many degrees off straight up, toward +Z.
var sun_tilt_deg := 20.0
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
var place_cooldown := 0.05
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
var pit_wall_reach := 24.0
var pit_aspect_start := 0.5
var pit_aspect_full := 3.5
var pit_full_depth := 80.0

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

## Stable name -> frozen number from content/ids.cfg.
var id_by_key: Dictionary = {}
## Frozen number -> stable name.
var key_by_id: Dictionary = {}
## Frozen number -> piece dictionary.
var pieces: Dictionary = {}
## Highest voxel id loaded from content. Library models run through this id.
var highest_voxel_id := 15
## Recipe rows with integer ids, same shape Recipes.for_station already returns.
var recipe_rows: Array = []
## Start backpack stacks: [{id, count}, ...]
var new_game_backpack: Array = []
var new_game_suit := 27
var new_game_tool := 28
var content_loaded := false


func _init() -> void:
	_FrameSpikeLog.install()


func _ready() -> void:
	_load_all()


func _load_all() -> void:
	ore_curves = []
	mine_seconds_by_id = {}
	_load_content()
	_load_config()
	_apply_piece_tables()
	content_loaded = true


func _load_content() -> void:
	id_by_key.clear()
	key_by_id.clear()
	pieces.clear()
	recipe_rows.clear()
	highest_voxel_id = 0
	for root in CONTENT_ROOTS:
		_load_ids(str(root).path_join("ids.cfg"))
		_load_piece_folder(str(root).path_join("voxels"), "voxel")
		_load_piece_folder(str(root).path_join("items"), "item")
		_load_piece_folder(str(root).path_join("equipment"), "equipment")
		_load_recipes(str(root).path_join("recipes"))
	if highest_voxel_id < 0:
		highest_voxel_id = 0


func _load_ids(path: String) -> void:
	var cfg := _open_cfg(path)
	if cfg == null:
		return
	if not cfg.has_section("ids"):
		_log("Balance load failure: missing section ids in %s." % path)
		return
	for key in cfg.get_section_keys("ids"):
		var stable := str(key)
		var number := int(cfg.get_value("ids", key))
		if number < 0 or number > MAX_VOXEL_ID:
			_log("Balance load failure: id %d for %s in %s is outside 0 through 65535 and was refused." % [number, stable, path])
			continue
		if id_by_key.has(stable):
			_log("Balance load failure: stable name %s is already assigned id %d. Numbers are never reused." % [stable, int(id_by_key[stable])])
			continue
		if key_by_id.has(number):
			_log("Balance load failure: id %d is already used by %s. Numbers are never reused." % [number, str(key_by_id[number])])
			continue
		id_by_key[stable] = number
		key_by_id[number] = stable


func _load_piece_folder(folder: String, piece_kind: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		_log("Balance load failure: missing content folder %s." % folder)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if dir.current_is_dir() and not name.begins_with("."):
			_load_one_piece(folder.path_join(name), name, piece_kind)
		name = dir.get_next()
	dir.list_dir_end()


func _load_one_piece(folder: String, folder_name: String, piece_kind: String) -> void:
	var path := folder.path_join("piece.cfg")
	var cfg := _open_cfg(path)
	if cfg == null:
		return
	var stable := "astrosol:%s" % folder_name
	if not id_by_key.has(stable):
		_log("Balance load failure: %s has no number in content/ids.cfg." % stable)
		return
	var id := int(id_by_key[stable])
	var piece := {
		"id": id,
		"key": stable,
		"folder": folder_name,
		"piece_kind": piece_kind,
		"name": _need_s(cfg, path, "piece", "name", folder_name),
		"blurb": _need_s(cfg, path, "piece", "blurb", ""),
		"color": _need_color(cfg, path, "piece", "color", Color(0, 0, 0, 0)),
		"picture": _need_s(cfg, path, "piece", "picture", ""),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	}
	if piece_kind == "voxel":
		piece["kind"] = _need_s(cfg, path, "piece", "kind", "")
		piece["placeable"] = _need_b(cfg, path, "piece", "placeable", false)
		piece["mine_seconds"] = _need_f(cfg, path, "piece", "mine_seconds", 0.0)
		piece["radioactive"] = _need_b(cfg, path, "piece", "radioactive", false)
		piece["volatile"] = _need_b(cfg, path, "piece", "volatile", false)
		highest_voxel_id = maxi(highest_voxel_id, id)
		if str(piece["kind"]) == "ore":
			piece["min_depth"] = _need_i(cfg, path, "piece", "min_depth", 0)
			piece["max_depth"] = _need_i(cfg, path, "piece", "max_depth", 0)
			piece["points"] = _need_s(cfg, path, "piece", "points", "")
			piece["site_span"] = _need_i(cfg, path, "piece", "site_span", 0)
			piece["salt"] = _need_i(cfg, path, "piece", "salt", 0)
		if folder_name == "uraninite":
			piece["uraninite_max_rads"] = _need_f(cfg, path, "piece", "uraninite_max_rads", uraninite_max_rads)
			piece["uraninite_max_distance"] = _need_f(cfg, path, "piece", "uraninite_max_distance", uraninite_max_distance)
	elif piece_kind == "item":
		piece["use"] = _need_s(cfg, path, "piece", "use", "")
		if cfg.has_section_key("piece", "use_amount"):
			piece["use_amount"] = float(cfg.get_value("piece", "use_amount"))
		elif not str(piece["use"]).is_empty():
			_log("Balance load failure: missing key use_amount in %s [piece]." % path)
		if cfg.has_section_key("piece", "model"):
			piece["model"] = str(cfg.get_value("piece", "model"))
	elif piece_kind == "equipment":
		piece["equip"] = _need_s(cfg, path, "piece", "slot", "")
		if folder_name == "survival_suit":
			piece["suit_thermal_insulation"] = _need_f(cfg, path, "piece", "suit_thermal_insulation", suit_thermal_insulation)
			piece["suit_radiation_resistance"] = _need_f(cfg, path, "piece", "suit_radiation_resistance", suit_radiation_resistance)
		if folder_name == "survival_matter_converter":
			piece["converter_multiplier"] = _need_f(cfg, path, "piece", "converter_multiplier", matter_converter_multiplier)
	pieces[id] = piece


func _load_recipes(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		_log("Balance load failure: missing content folder %s." % folder)
		return
	var names: Array[String] = []
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if dir.current_is_dir() and not name.begins_with("."):
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	# Keep the current suit recipe order.
	var order: PackedStringArray = [
		"water",
		"oxygen_and_hydrogen",
		"regolith_sand",
		"basalt_sand",
		"copper_ingots",
		"iron_ingots",
		"aluminum_ingots",
		"electrolyte_from_regolith_sand",
		"electrolyte_from_basalt_sand",
		"basic_suit_recharger",
	]
	var seen := {}
	for folder_name in order:
		if names.has(folder_name):
			_load_one_recipe(folder.path_join(folder_name), folder_name)
			seen[folder_name] = true
	for folder_name in names:
		if seen.has(folder_name):
			continue
		_load_one_recipe(folder.path_join(folder_name), folder_name)


func _load_one_recipe(folder: String, folder_name: String) -> void:
	var path := folder.path_join("piece.cfg")
	var cfg := _open_cfg(path)
	if cfg == null:
		return
	var row := {
		"title": _need_s(cfg, path, "piece", "title", folder_name),
		"station": _need_s(cfg, path, "piece", "station", "suit"),
		"seconds": _need_f(cfg, path, "piece", "seconds", 0.0),
		"inputs": _id_counts(cfg, path, "inputs"),
		"outputs": _id_counts(cfg, path, "outputs"),
	}
	if cfg.has_section_key("piece", "picture"):
		var picture := str(cfg.get_value("piece", "picture"))
		if not picture.is_empty():
			row["picture"] = picture
	recipe_rows.append(row)


func _id_counts(cfg: ConfigFile, path: String, section: String) -> Dictionary:
	var counts := {}
	if not cfg.has_section(section):
		_log("Balance load failure: missing section %s in %s." % [section, path])
		return counts
	for key in cfg.get_section_keys(section):
		var stable := str(key)
		if not id_by_key.has(stable):
			_log("Balance load failure: recipe %s names unknown piece %s." % [path, stable])
			continue
		counts[int(id_by_key[stable])] = int(cfg.get_value(section, key))
	return counts


func _load_config() -> void:
	_read_game(_open_cfg("res://config/game.cfg"), "res://config/game.cfg")
	_read_world(_open_cfg("res://config/world_generation.cfg"), "res://config/world_generation.cfg")
	_read_caves(_open_cfg("res://config/caves.cfg"), "res://config/caves.cfg")
	_read_sky(_open_cfg("res://config/sky.cfg"), "res://config/sky.cfg")
	_read_light(_open_cfg("res://config/light.cfg"), "res://config/light.cfg")
	_read_temperature(_open_cfg("res://config/temperature.cfg"), "res://config/temperature.cfg")
	_read_radiation(_open_cfg("res://config/radiation.cfg"), "res://config/radiation.cfg")
	_read_player(_open_cfg("res://config/player.cfg"), "res://config/player.cfg")
	_read_audio(_open_cfg("res://config/audio.cfg"), "res://config/audio.cfg")
	_read_mining(_open_cfg("res://config/mining.cfg"), "res://config/mining.cfg")
	_read_new_game(_open_cfg("res://config/new_game.cfg"), "res://config/new_game.cfg")


func _read_game(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	game_version = _need_s(cfg, path, "game", "version", game_version)
	world_seed = _need_i(cfg, path, "game", "world_seed", world_seed)


func _read_world(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	column_depth = _need_i(cfg, path, "world", "column_depth", column_depth)
	bedrock_thickness = _need_i(cfg, path, "world", "bedrock_thickness", bedrock_thickness)
	regolith_depth = _need_i(cfg, path, "world", "regolith_depth", regolith_depth)
	basalt_depth = _need_i(cfg, path, "world", "basalt_depth", basalt_depth)
	gabbro_depth = _need_i(cfg, path, "world", "gabbro_depth", gabbro_depth)
	hill_amplitude = _need_f(cfg, path, "world", "hill_amplitude", hill_amplitude)
	crater_depth_scale = _need_f(cfg, path, "world", "crater_depth_scale", crater_depth_scale)
	crater_min_depth = _need_f(cfg, path, "world", "crater_min_depth", crater_min_depth)
	crater_micro_cell = _need_i(cfg, path, "world", "crater_micro_cell", crater_micro_cell)
	crater_micro_radius_min = _need_i(cfg, path, "world", "crater_micro_radius_min", crater_micro_radius_min)
	crater_micro_radius_max = _need_i(cfg, path, "world", "crater_micro_radius_max", crater_micro_radius_max)
	crater_micro_rarity = _need_f(cfg, path, "world", "crater_micro_rarity", crater_micro_rarity)
	crater_small_cell = _need_i(cfg, path, "world", "crater_small_cell", crater_small_cell)
	crater_small_radius_min = _need_i(cfg, path, "world", "crater_small_radius_min", crater_small_radius_min)
	crater_small_radius_max = _need_i(cfg, path, "world", "crater_small_radius_max", crater_small_radius_max)
	crater_small_rarity = _need_f(cfg, path, "world", "crater_small_rarity", crater_small_rarity)
	crater_medium_cell = _need_i(cfg, path, "world", "crater_medium_cell", crater_medium_cell)
	crater_medium_radius_min = _need_i(cfg, path, "world", "crater_medium_radius_min", crater_medium_radius_min)
	crater_medium_radius_max = _need_i(cfg, path, "world", "crater_medium_radius_max", crater_medium_radius_max)
	crater_medium_rarity = _need_f(cfg, path, "world", "crater_medium_rarity", crater_medium_rarity)
	crater_large_cell = _need_i(cfg, path, "world", "crater_large_cell", crater_large_cell)
	crater_large_radius_min = _need_i(cfg, path, "world", "crater_large_radius_min", crater_large_radius_min)
	crater_large_radius_max = _need_i(cfg, path, "world", "crater_large_radius_max", crater_large_radius_max)
	crater_large_rarity = _need_f(cfg, path, "world", "crater_large_rarity", crater_large_rarity)
	crater_huge_cell = _need_i(cfg, path, "world", "crater_huge_cell", crater_huge_cell)
	crater_huge_radius_min = _need_i(cfg, path, "world", "crater_huge_radius_min", crater_huge_radius_min)
	crater_huge_radius_max = _need_i(cfg, path, "world", "crater_huge_radius_max", crater_huge_radius_max)
	crater_huge_rarity = _need_f(cfg, path, "world", "crater_huge_rarity", crater_huge_rarity)
	crater_wide_cell = _need_i(cfg, path, "world", "crater_wide_cell", crater_wide_cell)
	crater_wide_radius_min = _need_i(cfg, path, "world", "crater_wide_radius_min", crater_wide_radius_min)
	crater_wide_radius_max = _need_i(cfg, path, "world", "crater_wide_radius_max", crater_wide_radius_max)
	crater_wide_rarity = _need_f(cfg, path, "world", "crater_wide_rarity", crater_wide_rarity)
	crater_basin_cell = _need_i(cfg, path, "world", "crater_basin_cell", crater_basin_cell)
	crater_basin_radius_min = _need_i(cfg, path, "world", "crater_basin_radius_min", crater_basin_radius_min)
	crater_basin_radius_max = _need_i(cfg, path, "world", "crater_basin_radius_max", crater_basin_radius_max)
	crater_basin_rarity = _need_f(cfg, path, "world", "crater_basin_rarity", crater_basin_rarity)
	crater_basin_rim = _need_i(cfg, path, "world", "crater_basin_rim", crater_basin_rim)
	crater_rim_min_radius = _need_i(cfg, path, "world", "crater_rim_min_radius", crater_rim_min_radius)
	crater_rim_gain = _need_f(cfg, path, "world", "crater_rim_gain", crater_rim_gain)
	crater_rim_height_max = _need_i(cfg, path, "world", "crater_rim_height_max", crater_rim_height_max)
	crater_rim_width_scale = _need_f(cfg, path, "world", "crater_rim_width_scale", crater_rim_width_scale)
	crater_rim_width_min = _need_i(cfg, path, "world", "crater_rim_width_min", crater_rim_width_min)
	crater_rim_width_max = _need_i(cfg, path, "world", "crater_rim_width_max", crater_rim_width_max)
	ice_sheet_cell = _need_i(cfg, path, "world", "ice_sheet_cell", ice_sheet_cell)
	ice_sheet_rarity = _need_f(cfg, path, "world", "ice_sheet_rarity", ice_sheet_rarity)
	ice_ring_m = _need_f(cfg, path, "world", "ice_ring_m", ice_ring_m)
	ore_site_size = maxi(_need_i(cfg, path, "world", "ore_site_size", ore_site_size), 1)
	ore_pocket_period = maxi(_need_i(cfg, path, "world", "ore_pocket_period", ore_pocket_period), 1)
	ore_pocket_threshold = _need_f(cfg, path, "world", "ore_pocket_threshold", ore_pocket_threshold)
	chunk_sphere_radius = _need_i(cfg, path, "world", "chunk_sphere_radius", chunk_sphere_radius)
	start_square_chunks = maxi(_need_i(cfg, path, "world", "start_square_chunks", start_square_chunks), 1)


func _read_caves(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	cave_tunnel_cell = _need_i(cfg, path, "caves", "cave_tunnel_cell", cave_tunnel_cell)
	cave_tunnel_rarity = _need_f(cfg, path, "caves", "cave_tunnel_rarity", cave_tunnel_rarity)
	cave_tunnel_radius_min = _need_i(cfg, path, "caves", "cave_tunnel_radius_min", cave_tunnel_radius_min)
	cave_tunnel_radius_max = _need_i(cfg, path, "caves", "cave_tunnel_radius_max", cave_tunnel_radius_max)
	cave_tunnel_length_min = _need_i(cfg, path, "caves", "cave_tunnel_length_min", cave_tunnel_length_min)
	cave_tunnel_length_max = _need_i(cfg, path, "caves", "cave_tunnel_length_max", cave_tunnel_length_max)
	cave_tunnel_mouth_chance = _need_f(cfg, path, "caves", "cave_tunnel_mouth_chance", cave_tunnel_mouth_chance)
	cave_ravine_cell = _need_i(cfg, path, "caves", "cave_ravine_cell", cave_ravine_cell)
	cave_ravine_rarity = _need_f(cfg, path, "caves", "cave_ravine_rarity", cave_ravine_rarity)
	cave_ravine_width_min = _need_i(cfg, path, "caves", "cave_ravine_width_min", cave_ravine_width_min)
	cave_ravine_width_max = _need_i(cfg, path, "caves", "cave_ravine_width_max", cave_ravine_width_max)
	cave_ravine_length_min = _need_i(cfg, path, "caves", "cave_ravine_length_min", cave_ravine_length_min)
	cave_ravine_length_max = _need_i(cfg, path, "caves", "cave_ravine_length_max", cave_ravine_length_max)
	cave_ravine_depth_min = _need_i(cfg, path, "caves", "cave_ravine_depth_min", cave_ravine_depth_min)
	cave_ravine_depth_max = _need_i(cfg, path, "caves", "cave_ravine_depth_max", cave_ravine_depth_max)
	cave_ravine_open_chance = _need_f(cfg, path, "caves", "cave_ravine_open_chance", cave_ravine_open_chance)
	cave_cavern_cell = _need_i(cfg, path, "caves", "cave_cavern_cell", cave_cavern_cell)
	cave_cavern_rarity = _need_f(cfg, path, "caves", "cave_cavern_rarity", cave_cavern_rarity)
	cave_cavern_radius_min = _need_i(cfg, path, "caves", "cave_cavern_radius_min", cave_cavern_radius_min)
	cave_cavern_radius_max = _need_i(cfg, path, "caves", "cave_cavern_radius_max", cave_cavern_radius_max)
	cave_cavern_height_min = _need_i(cfg, path, "caves", "cave_cavern_height_min", cave_cavern_height_min)
	cave_cavern_height_max = _need_i(cfg, path, "caves", "cave_cavern_height_max", cave_cavern_height_max)
	cave_cavern_open_chance = _need_f(cfg, path, "caves", "cave_cavern_open_chance", cave_cavern_open_chance)


func _read_sky(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	day_length_minutes = maxf(_need_f(cfg, path, "time", "day_length_minutes", day_length_minutes), 0.001)
	day_length = day_length_minutes * 60.0
	dust_adjust_seconds = maxf(_need_f(cfg, path, "time", "dust_adjust_seconds", dust_adjust_seconds), 0.0)
	dust_motes_giant = maxi(_need_i(cfg, path, "time", "dust_motes_giant", dust_motes_giant), 0)
	dust_motes_sun = maxi(_need_i(cfg, path, "time", "dust_motes_sun", dust_motes_sun), 0)
	dust_motes_both = maxi(_need_i(cfg, path, "time", "dust_motes_both", dust_motes_both), 0)
	giant_period = day_length * 1.1
	sun_start_elevation = _need_f(cfg, path, "time", "sun_start_elevation", sun_start_elevation)
	sun_tilt_deg = _need_f(cfg, path, "time", "sun_tilt_deg", sun_tilt_deg)
	sun_light_energy = _need_f(cfg, path, "time", "sun_light_energy", sun_light_energy)
	giant_light_energy = _need_f(cfg, path, "time", "giant_light_energy", giant_light_energy)
	giant_radius = _need_f(cfg, path, "time", "giant_radius", giant_radius)
	giant_disc_color = _need_color(cfg, path, "time", "giant_disc_color", giant_disc_color)
	giant_light_color = _need_color(cfg, path, "time", "giant_light_color", giant_light_color)
	ambient_energy = _need_f(cfg, path, "time", "ambient_energy", ambient_energy)
	horizon_light_margin_deg = _need_f(cfg, path, "time", "horizon_light_margin_deg", horizon_light_margin_deg)
	sun_horizon_light_start_deg = _need_f(cfg, path, "time", "sun_horizon_light_start_deg", sun_horizon_light_start_deg)
	sun_horizon_light_full_deg = _need_f(cfg, path, "time", "sun_horizon_light_full_deg", sun_horizon_light_full_deg)
	giant_horizon_light_start_deg = _need_f(cfg, path, "time", "giant_horizon_light_start_deg", giant_horizon_light_start_deg)
	giant_horizon_light_full_deg = _need_f(cfg, path, "time", "giant_horizon_light_full_deg", giant_horizon_light_full_deg)


func _read_light(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	helmet_color = _need_color(cfg, path, "light", "helmet_color", helmet_color)
	helmet_range = _need_f(cfg, path, "light", "helmet_range", helmet_range)
	helmet_cutoff = _need_f(cfg, path, "light", "helmet_cutoff", helmet_cutoff)
	helmet_energy = _need_f(cfg, path, "light", "helmet_energy", helmet_energy)
	helmet_spot_angle = _need_f(cfg, path, "light", "helmet_spot_angle", helmet_spot_angle)
	helmet_beam_wide = _need_f(cfg, path, "light", "helmet_beam_wide", helmet_beam_wide)
	ambient_cave_energy = maxf(_need_f(cfg, path, "light", "ambient_cave_energy", ambient_cave_energy), 0.0)


func _read_temperature(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	sunlit_c = _need_f(cfg, path, "temperature", "sunlit_c", sunlit_c)
	night_c = _need_f(cfg, path, "temperature", "night_c", night_c)
	giant_warmth = _need_f(cfg, path, "temperature", "giant_warmth", giant_warmth)
	underground_c = _need_f(cfg, path, "temperature", "underground_c", underground_c)
	cover_blend_distance = _need_f(cfg, path, "temperature", "cover_blend_distance", cover_blend_distance)
	core_follow_rate = _need_f(cfg, path, "temperature", "core_follow_rate", core_follow_rate)
	core_safe_min = _need_f(cfg, path, "temperature", "core_safe_min", core_safe_min)
	core_safe_max = _need_f(cfg, path, "temperature", "core_safe_max", core_safe_max)
	core_neutral = _need_f(cfg, path, "temperature", "core_neutral", core_neutral)
	core_recover_multiplier = maxf(_need_f(cfg, path, "temperature", "core_recover_multiplier", core_recover_multiplier), 0.0)
	core_heavy_min = _need_f(cfg, path, "temperature", "core_heavy_min", core_heavy_min)
	core_heavy_max = _need_f(cfg, path, "temperature", "core_heavy_max", core_heavy_max)
	thermal_light_dps = _need_f(cfg, path, "temperature", "thermal_light_dps", thermal_light_dps)
	thermal_heavy_dps = _need_f(cfg, path, "temperature", "thermal_heavy_dps", thermal_heavy_dps)
	shade_radius = _need_f(cfg, path, "temperature", "shade_radius", shade_radius)
	shade_rays = _need_i(cfg, path, "temperature", "shade_rays", shade_rays)
	shade_full = _need_f(cfg, path, "temperature", "shade_full", shade_full)
	shade_open = _need_f(cfg, path, "temperature", "shade_open", shade_open)
	shade_cone_deg = _need_f(cfg, path, "temperature", "shade_cone_deg", shade_cone_deg)
	shade_fill_min = _need_f(cfg, path, "temperature", "shade_fill_min", shade_fill_min)
	shade_fill_openness = _need_f(cfg, path, "temperature", "shade_fill_openness", shade_fill_openness)
	shade_fill_shelter_max = _need_f(cfg, path, "temperature", "shade_fill_shelter_max", shade_fill_shelter_max)
	shade_nearby_reach = maxf(_need_f(cfg, path, "temperature", "shade_nearby_reach", shade_nearby_reach), 0.0)
	shade_reflect = clampf(_need_f(cfg, path, "temperature", "shade_reflect", shade_reflect), 0.0, 1.0)
	shaft_blend_distance = _need_f(cfg, path, "temperature", "shaft_blend_distance", shaft_blend_distance)
	shaft_enclosure_start = _need_f(cfg, path, "temperature", "shaft_enclosure_start", shaft_enclosure_start)
	shaft_enclosure_full = _need_f(cfg, path, "temperature", "shaft_enclosure_full", shaft_enclosure_full)
	chimney_sample_radius = _need_i(cfg, path, "temperature", "chimney_sample_radius", chimney_sample_radius)
	chimney_closed = _need_f(cfg, path, "temperature", "chimney_closed", chimney_closed)
	chimney_open = _need_f(cfg, path, "temperature", "chimney_open", chimney_open)
	pit_wall_reach = maxf(_need_f(cfg, path, "temperature", "pit_wall_reach", pit_wall_reach), 1.0)
	pit_aspect_start = _need_f(cfg, path, "temperature", "pit_aspect_start", pit_aspect_start)
	pit_aspect_full = _need_f(cfg, path, "temperature", "pit_aspect_full", pit_aspect_full)
	pit_full_depth = maxf(_need_f(cfg, path, "temperature", "pit_full_depth", pit_full_depth), 0.0)


func _read_radiation(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	sun_rads = _need_f(cfg, path, "radiation", "sun_rads", sun_rads)
	giant_rads = _need_f(cfg, path, "radiation", "giant_rads", giant_rads)
	horizon_ramp_deg = _need_f(cfg, path, "radiation", "horizon_ramp_deg", horizon_ramp_deg)
	uraninite_cap = _need_f(cfg, path, "radiation", "uraninite_cap", uraninite_cap)
	dose_gain_per_rad = _need_f(cfg, path, "radiation", "dose_gain_per_rad", dose_gain_per_rad)
	dose_recover_per_sec = _need_f(cfg, path, "radiation", "dose_recover_per_sec", dose_recover_per_sec)
	dose_light_at = _need_f(cfg, path, "radiation", "dose_light_at", dose_light_at)
	dose_heavy_at = _need_f(cfg, path, "radiation", "dose_heavy_at", dose_heavy_at)
	dose_light_dps = _need_f(cfg, path, "radiation", "dose_light_dps", dose_light_dps)
	dose_heavy_dps = _need_f(cfg, path, "radiation", "dose_heavy_dps", dose_heavy_dps)


func _read_player(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	gravity = _need_f(cfg, path, "player", "gravity", gravity)
	jump_speed = _need_f(cfg, path, "player", "jump_speed", jump_speed)
	fall_speed_threshold = _need_f(cfg, path, "player", "fall_speed_threshold", fall_speed_threshold)
	fall_damage_scale = _need_f(cfg, path, "player", "fall_damage_scale", fall_damage_scale)
	hunger_drain = _need_f(cfg, path, "player", "hunger_drain", hunger_drain)
	thirst_drain = _need_f(cfg, path, "player", "thirst_drain", thirst_drain)
	oxygen_drain = _need_f(cfg, path, "player", "oxygen_drain", oxygen_drain)
	suit_integrity_loss_rate = _need_f(cfg, path, "player", "suit_integrity_loss_rate", suit_integrity_loss_rate)
	suit_integrity_damage_fraction = maxf(_need_f(cfg, path, "player", "suit_integrity_damage_fraction", suit_integrity_damage_fraction), 0.0)
	backpack_slots = maxi(_need_i(cfg, path, "player", "backpack_slots", backpack_slots), 0)
	craft_queue_slots = maxi(_need_i(cfg, path, "player", "craft_queue_slots", craft_queue_slots), 0)
	craft_energy_per_sec = _need_f(cfg, path, "player", "craft_energy_per_sec", craft_energy_per_sec)
	place_energy_cost = _need_f(cfg, path, "player", "place_energy_cost", place_energy_cost)
	helmet_energy_drain = _need_f(cfg, path, "player", "helmet_energy_drain", helmet_energy_drain)
	step_rate = _need_f(cfg, path, "player", "step_rate", step_rate)
	stride_deg = _need_f(cfg, path, "player", "stride_deg", stride_deg)


func _read_audio(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	bed_volume = _need_f(cfg, path, "audio", "bed_volume", bed_volume)
	bed_sheltered_volume = _need_f(cfg, path, "audio", "bed_sheltered_volume", bed_sheltered_volume)
	one_shot_volume = _need_f(cfg, path, "audio", "one_shot_volume", one_shot_volume)


func _read_mining(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	mine_energy_scale = maxf(_need_f(cfg, path, "mining", "mine_energy_scale", mine_energy_scale), 0.0)
	place_cooldown = maxf(_need_f(cfg, path, "mining", "place_cooldown", place_cooldown), 0.0)
	matter_converter_multiplier = maxf(_need_f(cfg, path, "mining", "matter_converter_multiplier", matter_converter_multiplier), 0.0)


func _read_new_game(cfg: ConfigFile, path: String) -> void:
	if cfg == null:
		return
	new_game_backpack.clear()
	if not cfg.has_section("backpack"):
		_log("Balance load failure: missing section backpack in %s." % path)
	else:
		for folder_name in ["oxygen", "water", "basic_suit_recharger", "emergency_ration", "med_kit", "suit_repair_kit"]:
			if not cfg.has_section_key("backpack", folder_name):
				_log("Balance load failure: missing key %s in %s [backpack]." % [folder_name, path])
				continue
			var stable := "astrosol:%s" % folder_name
			if not id_by_key.has(stable):
				_log("Balance load failure: new game backpack names unknown piece %s." % stable)
				continue
			new_game_backpack.append({
				"id": int(id_by_key[stable]),
				"count": int(cfg.get_value("backpack", folder_name)),
			})
	if cfg.has_section_key("equipment", "suit"):
		var suit_key := str(cfg.get_value("equipment", "suit"))
		if id_by_key.has(suit_key):
			new_game_suit = int(id_by_key[suit_key])
		else:
			_log("Balance load failure: new game suit %s is not in content/ids.cfg." % suit_key)
	else:
		_log("Balance load failure: missing key suit in %s [equipment]." % path)
	if cfg.has_section_key("equipment", "tool"):
		var tool_key := str(cfg.get_value("equipment", "tool"))
		if id_by_key.has(tool_key):
			new_game_tool = int(id_by_key[tool_key])
		else:
			_log("Balance load failure: new game tool %s is not in content/ids.cfg." % tool_key)
	else:
		_log("Balance load failure: missing key tool in %s [equipment]." % path)


func _apply_piece_tables() -> void:
	ore_curves = []
	mine_seconds_by_id = {}
	var ore_ids: Array[int] = []
	for id in pieces.keys():
		var piece: Dictionary = pieces[id]
		if str(piece.get("piece_kind", "")) != "voxel":
			continue
		var seconds := float(piece.get("mine_seconds", 0.0))
		if seconds > 0.0:
			mine_seconds_by_id[int(id)] = seconds
		if str(piece.get("kind", "")) == "ore":
			ore_ids.append(int(id))
		if str(piece.get("folder", "")) == "uraninite":
			if piece.has("uraninite_max_rads"):
				uraninite_max_rads = float(piece["uraninite_max_rads"])
			if piece.has("uraninite_max_distance"):
				uraninite_max_distance = float(piece["uraninite_max_distance"])
	for id in pieces.keys():
		var piece: Dictionary = pieces[id]
		if str(piece.get("folder", "")) == "survival_suit":
			if piece.has("suit_thermal_insulation"):
				suit_thermal_insulation = clampf(float(piece["suit_thermal_insulation"]), 0.0, 1.0)
			if piece.has("suit_radiation_resistance"):
				suit_radiation_resistance = clampf(float(piece["suit_radiation_resistance"]), 0.0, 1.0)
	ore_ids.sort()
	for ore_id in ore_ids:
		var piece: Dictionary = pieces[ore_id]
		ore_curves.append(_ore_curve(
			ore_id,
			int(piece.get("min_depth", 0)),
			int(piece.get("max_depth", 0)),
			str(piece.get("points", "")),
			int(piece.get("salt", 0)),
			int(piece.get("site_span", 0))
		))
	if ore_curves.is_empty():
		_log("Balance load failure: no ore pieces were loaded, so ore curves stayed empty.")
	if mine_seconds_by_id.is_empty():
		_log("Balance load failure: no voxel mine seconds were loaded.")


## Seconds of contact for a multiplier of 1. Zero means the block cannot be mined.
func block_mine_seconds(id: int) -> float:
	return maxf(float(mine_seconds_by_id.get(id, 0.0)), 0.0)


## Energy spent once, when the block actually breaks. Uses the base seconds, not tool-scaled time.
func block_mine_energy(id: int) -> float:
	return block_mine_seconds(id) * mine_energy_scale


func piece_of(id: int) -> Dictionary:
	if not pieces.has(id):
		return {}
	return (pieces[id] as Dictionary).duplicate()


func id_for_key(stable: String) -> int:
	if not id_by_key.has(stable):
		return -1
	return int(id_by_key[stable])


func _open_cfg(path: String) -> ConfigFile:
	var cfg := ConfigFile.new()
	var err := cfg.load(path)
	if err != OK:
		_log("Balance load failure: could not load %s (%s)." % [path, error_string(err)])
		return null
	return cfg


func _need_f(cfg: ConfigFile, path: String, section: String, key: String, fallback: float) -> float:
	if not cfg.has_section_key(section, key):
		_log("Balance load failure: missing key %s in %s [%s]." % [key, path, section])
		return fallback
	return float(cfg.get_value(section, key))


func _need_i(cfg: ConfigFile, path: String, section: String, key: String, fallback: int) -> int:
	if not cfg.has_section_key(section, key):
		_log("Balance load failure: missing key %s in %s [%s]." % [key, path, section])
		return fallback
	return int(cfg.get_value(section, key))


func _need_s(cfg: ConfigFile, path: String, section: String, key: String, fallback: String) -> String:
	if not cfg.has_section_key(section, key):
		_log("Balance load failure: missing key %s in %s [%s]." % [key, path, section])
		return fallback
	return str(cfg.get_value(section, key))


func _need_b(cfg: ConfigFile, path: String, section: String, key: String, fallback: bool) -> bool:
	if not cfg.has_section_key(section, key):
		_log("Balance load failure: missing key %s in %s [%s]." % [key, path, section])
		return fallback
	return bool(cfg.get_value(section, key))


func _need_color(cfg: ConfigFile, path: String, section: String, key: String, fallback: Color) -> Color:
	if not cfg.has_section_key(section, key):
		_log("Balance load failure: missing key %s in %s [%s]." % [key, path, section])
		return fallback
	var value: Variant = cfg.get_value(section, key)
	if value is Color:
		return value
	_log("Balance load failure: key %s in %s [%s] is not a color." % [key, path, section])
	return fallback


func _ore_curve(id: int, min_depth: int, max_depth: int, points_text: String, salt: int, site_span: int) -> Dictionary:
	var lo := mini(min_depth, max_depth)
	var hi := maxi(min_depth, max_depth)
	return {
		"id": id,
		"min_depth": lo,
		"max_depth": hi,
		"points": _parse_points(points_text),
		"salt": salt,
		"site_span": site_span,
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


func _log(message: String) -> void:
	push_warning(message)
	_GameLog.append_line(message)
