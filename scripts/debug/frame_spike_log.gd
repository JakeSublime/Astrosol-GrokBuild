extends Logger
## Session log for slow frames and engine failures. Not an autoload.
## record_* fills the open bucket. flush arms one deferred commit that runs after
## every _process and before the next physics tick. That commit writes the
## previous frame when its stashed delta, process time, or inverse frame rate
## exceeded 15 ms, then stashes the open bucket. Yaw and pitch stay in that
## stash until the write. One FileAccess stays open for the session.
## The deferred write is the existing flush. It runs only after a frame was
## already slow, so the samples from that frame stay on one line. Slow lines
## are stored without a disk flush. Engine errors still flush when they are
## raised. This does not walk the world.

const _THRESHOLD_SEC := 0.015
const _LOG_PATH := "res://temp/game.log"
const _OLD_LOG_PATH := "res://temp/frame_spikes.log"

static var _terrain_ms := NAN
static var _pasted := -1
static var _autosave := -1
static var _shell_ms := NAN
static var _shell_install := -1
static var _player_ms := NAN
static var _moved_m := NAN
static var _yaw_deg := NAN
static var _pitch_deg := NAN
static var _env_ms := NAN
static var _sky_ms := NAN
static var _sun_elev := NAN
static var _sun_shadow := -1
static var _giant_elev := NAN
static var _giant_shadow := -1
static var _view := -1
static var _hud_ms := NAN
static var _survival_ms := NAN
static var _sound_ms := NAN
static var _grox_ms := NAN
static var _craft_ms := NAN

static var _have_done := false
static var _done_terrain_ms := NAN
static var _done_pasted := -1
static var _done_autosave := -1
static var _done_shell_ms := NAN
static var _done_shell_install := -1
static var _done_player_ms := NAN
static var _done_moved_m := NAN
static var _done_yaw_deg := NAN
static var _done_pitch_deg := NAN
static var _done_env_ms := NAN
static var _done_sky_ms := NAN
static var _done_sun_elev := NAN
static var _done_sun_shadow := -1
static var _done_giant_elev := NAN
static var _done_giant_shadow := -1
static var _done_view := -1
static var _done_hud_ms := NAN
static var _done_survival_ms := NAN
static var _done_sound_ms := NAN
static var _done_grox_ms := NAN
static var _done_craft_ms := NAN
static var _done_delta := 0.0
static var _done_process := 0.0
static var _done_fps := 0.0
static var _done_fps_span := 0.0
static var _done_draws := 0
static var _done_tris := 0

static var _pending_delta := 0.0
static var _armed_frame := -1
static var _applied_frame := -1
static var _runner: Logger
static var _registered := false
static var _file: FileAccess
static var _opened := false
static var _warned_open := false
static var _io := Mutex.new()
static var _writer_thread := -1


static func install() -> void:
	_ensure_runner()
	_open_log()
	if _file == null or _runner == null or _registered:
		return
	OS.add_logger(_runner)
	_registered = true


static func record_terrain(ms: float, pasted: bool, autosave: bool, view: int) -> void:
	_terrain_ms = ms
	_pasted = 1 if pasted else 0
	_autosave = 1 if autosave else 0
	_view = view


static func record_shell(ms: float, installed: bool) -> void:
	if is_nan(_shell_ms):
		_shell_ms = ms
	else:
		_shell_ms += ms
	if installed:
		_shell_install = 1
	elif _shell_install < 0:
		_shell_install = 0


static func record_player(ms: float, moved_m: float, yaw_deg: float, pitch_deg: float) -> void:
	if is_nan(_player_ms):
		_player_ms = ms
		_moved_m = moved_m
		_yaw_deg = yaw_deg
		_pitch_deg = pitch_deg
		return
	_player_ms += ms
	_moved_m += moved_m
	_yaw_deg += yaw_deg
	_pitch_deg += pitch_deg


static func record_env(ms: float) -> void:
	if is_nan(_env_ms):
		_env_ms = ms
	else:
		_env_ms += ms


static func record_sky(ms: float, sun_elev: float, sun_shadow: int, giant_elev: float, giant_shadow: int) -> void:
	if is_nan(_sky_ms):
		_sky_ms = ms
	else:
		_sky_ms += ms
	_sun_elev = sun_elev
	_sun_shadow = sun_shadow
	_giant_elev = giant_elev
	_giant_shadow = giant_shadow


static func record_hud(ms: float) -> void:
	if is_nan(_hud_ms):
		_hud_ms = ms
	else:
		_hud_ms += ms


static func record_survival(ms: float) -> void:
	if is_nan(_survival_ms):
		_survival_ms = ms
	else:
		_survival_ms += ms


static func record_sound(ms: float) -> void:
	if is_nan(_sound_ms):
		_sound_ms = ms
	else:
		_sound_ms += ms


static func record_grox(ms: float) -> void:
	if is_nan(_grox_ms):
		_grox_ms = ms
	else:
		_grox_ms += ms


static func record_craft(ms: float) -> void:
	if is_nan(_craft_ms):
		_craft_ms = ms
	else:
		_craft_ms += ms


## One commit per process frame. delta is seconds and times the stashed frame.
## A second call in the same frame only refreshes that delta.
static func flush(frame_delta_sec: float) -> void:
	var frame := Engine.get_process_frames()
	_pending_delta = frame_delta_sec
	if frame == _armed_frame:
		return
	_armed_frame = frame
	_ensure_runner()
	if _runner == null:
		_apply_now()
		return
	_runner.call_deferred(&"_apply")


func _apply() -> void:
	var frame := Engine.get_process_frames()
	if frame == _applied_frame:
		return
	_applied_frame = frame
	_apply_now()


## Godot 4.8 Logger: errors and warnings carry the script and the line.
## Prints and printerr go through _log_message and are not copied.
func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var message := rationale.strip_edges()
	if message.is_empty():
		message = code.strip_edges()
	if message.is_empty():
		message = "Unknown failure"
	if not message.ends_with(".") and not message.ends_with("!") and not message.ends_with("?"):
		message += "."
	var kind := "Warning:" if error_type == Logger.ERROR_TYPE_WARNING else "Error:"
	var script := file if not file.is_empty() else "unknown script"
	_write_line("%s %s Script %s, line %d." % [kind, message, script, line], true)


func _log_message(message: String, error: bool) -> void:
	if message.is_empty() and error:
		return


static func _apply_now() -> void:
	if _have_done and _frame_was_slow():
		# Write the stash first. _stash_open_bucket replaces yaw and pitch after this.
		_write_line(_slow_sentence())
	_done_delta = _pending_delta
	_done_process = Performance.get_monitor(Performance.TIME_PROCESS)
	_done_fps = Engine.get_frames_per_second()
	# A reading below 2 is the counter before it has a real second, not a one-frame stall.
	_done_fps_span = 0.0 if _done_fps < 2.0 else 1.0 / _done_fps
	_done_draws = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_done_tris = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_stash_open_bucket()
	_have_done = true
	_clear()


static func _frame_was_slow() -> bool:
	var worst := _done_delta
	if _done_process > worst:
		worst = _done_process
	if _done_fps_span > worst:
		worst = _done_fps_span
	return worst > _THRESHOLD_SEC


static func _slow_sentence() -> String:
	var worst := _done_delta
	if _done_process > worst:
		worst = _done_process
	if _done_fps_span > worst:
		worst = _done_fps_span
	var moved := not is_nan(_done_moved_m) and _done_moved_m > 0.001
	var turned := _abs_or_zero(_done_yaw_deg) > 0.001 or _abs_or_zero(_done_pitch_deg) > 0.001
	var rate := "The frames-per-second counter had not settled yet."
	if _done_fps >= 2.0:
		rate = "The game drew %s frames per second, and the frame took %s milliseconds." % [
			str(int(roundf(_done_fps))),
			String.num(worst * 1000.0, 1),
		]
	else:
		rate = "The frame took %s milliseconds." % String.num(worst * 1000.0, 1)
	var parts: Array[String] = [
		"Warning: low frame rate.",
		rate,
		"The body moved." if moved else "The body did not move.",
		"The camera turned." if turned else "The camera did not turn.",
		"The sun shadow was on." if _done_sun_shadow == 1 else "The sun shadow was off.",
		"The gas-giant shadow was on." if _done_giant_shadow == 1 else "The gas-giant shadow was off.",
		"The view distance was %d meters." % _done_view if _done_view >= 0 else "The view distance was unavailable.",
		"The frame had %d draw calls and %d triangles." % [_done_draws, _done_tris],
		_script_times(),
		"A block was pasted." if _done_pasted == 1 else "No block was pasted.",
		"The shadow shell was rebuilt." if _done_shell_install == 1 else "The shadow shell was not rebuilt.",
		"The autosave wrote." if _done_autosave == 1 else "The autosave did not write.",
	]
	return " ".join(PackedStringArray(parts))


static func _script_times() -> String:
	var parts: Array[String] = []
	for piece in [
		_took("Terrain", _done_terrain_ms),
		_took("The shadow shell", _done_shell_ms),
		_took("The player", _done_player_ms),
		_took("The environment", _done_env_ms),
		_took("The sky", _done_sky_ms),
		_took("The HUD", _done_hud_ms),
		_took("Survival", _done_survival_ms),
		_took("Sound", _done_sound_ms),
		_took("Grox", _done_grox_ms),
		_took("Crafting", _done_craft_ms),
	]:
		var text := str(piece)
		if not text.is_empty():
			parts.append(text)
	if parts.is_empty():
		return "The gameplay scripts were under 1 millisecond."
	return " ".join(PackedStringArray(parts))


static func _took(label: String, ms: float) -> String:
	if is_nan(ms) or ms < 1.0:
		return ""
	return "%s took %s milliseconds." % [label, String.num(ms, 1)]


static func _abs_or_zero(value: float) -> float:
	if is_nan(value):
		return 0.0
	return absf(value)


static func _ensure_runner() -> void:
	if _runner != null:
		return
	var script := load("res://scripts/debug/frame_spike_log.gd") as GDScript
	if script == null:
		return
	_runner = script.new() as Logger


static func _open_log() -> void:
	if _opened:
		return
	_opened = true
	var path := ProjectSettings.globalize_path(_LOG_PATH)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var old_path := ProjectSettings.globalize_path(_OLD_LOG_PATH)
	if FileAccess.file_exists(old_path):
		DirAccess.remove_absolute(old_path)
	# Godot 4.8 WRITE_READ clears an existing file. READ_WRITE keeps it.
	# A missing file is created with WRITE. The cursor then seeks to the end once.
	var flags := FileAccess.WRITE
	if FileAccess.file_exists(path):
		flags = FileAccess.READ_WRITE
	var handle := FileAccess.open(path, flags)
	if handle == null:
		if not _warned_open:
			_warned_open = true
			push_warning("Session log could not open %s" % path)
		return
	handle.seek_end()
	_file = handle


static func _write_line(line: String, force_flush: bool = false) -> void:
	var caller := OS.get_thread_caller_id()
	if caller == _writer_thread:
		return
	if _file == null and not _opened and caller == OS.get_main_thread_id():
		_open_log()
	if _file == null:
		return
	_io.lock()
	_writer_thread = caller
	if _file != null:
		_file.store_line(line)
		if force_flush:
			_file.flush()
	_writer_thread = -1
	_io.unlock()


static func _stash_open_bucket() -> void:
	_done_terrain_ms = _terrain_ms
	_done_pasted = _pasted
	_done_autosave = _autosave
	_done_shell_ms = _shell_ms
	_done_shell_install = _shell_install
	_done_player_ms = _player_ms
	_done_moved_m = _moved_m
	_done_yaw_deg = _yaw_deg
	_done_pitch_deg = _pitch_deg
	_done_env_ms = _env_ms
	_done_sky_ms = _sky_ms
	_done_sun_elev = _sun_elev
	_done_sun_shadow = _sun_shadow
	_done_giant_elev = _giant_elev
	_done_giant_shadow = _giant_shadow
	_done_view = _view
	_done_hud_ms = _hud_ms
	_done_survival_ms = _survival_ms
	_done_sound_ms = _sound_ms
	_done_grox_ms = _grox_ms
	_done_craft_ms = _craft_ms


static func _clear() -> void:
	_terrain_ms = NAN
	_pasted = -1
	_autosave = -1
	_shell_ms = NAN
	_shell_install = -1
	_player_ms = NAN
	_moved_m = NAN
	_yaw_deg = NAN
	_pitch_deg = NAN
	_env_ms = NAN
	_sky_ms = NAN
	_sun_elev = NAN
	_sun_shadow = -1
	_giant_elev = NAN
	_giant_shadow = -1
	_view = -1
	_hud_ms = NAN
	_survival_ms = NAN
	_sound_ms = NAN
	_grox_ms = NAN
	_craft_ms = NAN
