extends RefCounted
## Stations are "suit", "basic", "advanced", and "top". Only suit rows exist.
## inputs and outputs map MaterialDB ids to counts.
## Recipe folders are read once at startup through Balance. This script does not open files on a worker.

const _GameLog := preload("res://scripts/debug/game_log.gd")

static var _rows_cache: Array = []
static var _loaded := false


static func for_station(station: String) -> Array:
	_ensure()
	var picked: Array = []
	for row in _rows_cache:
		if str((row as Dictionary).get("station", "")) == station:
			picked.append(row)
	return picked


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		var message := "Recipes load failure: recipe folders were asked for off the main thread."
		push_warning(message)
		_GameLog.append_line(message)
		return
	if Balance == null or not ("recipe_rows" in Balance):
		var missing := "Recipes load failure: Balance recipe rows are missing."
		push_warning(missing)
		_GameLog.append_line(missing)
		return
	var raw: Variant = Balance.recipe_rows
	if not (raw is Array) or (raw as Array).is_empty():
		var empty := "Recipes load failure: no recipe folders were loaded."
		push_warning(empty)
		_GameLog.append_line(empty)
		return
	_rows_cache = (raw as Array).duplicate(true)
