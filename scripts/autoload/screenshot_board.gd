extends Node
## F12 saves the drawn viewport as a PNG in temp/screenshots/. One press, one shot.

const _TEMP_DIR := "res://temp"
const _SHOT_DIR := "res://temp/screenshots"
const _LOG_PATH := "res://temp/game.log"
const _NAME_PREFIX := "screenshot_"
const _NAME_SUFFIX := ".png"

var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode != KEY_F12 and key.physical_keycode != KEY_F12:
		return
	if _busy:
		return
	_busy = true
	_capture_after_draw()


func _capture_after_draw() -> void:
	await RenderingServer.frame_post_draw
	_save_shot()
	_busy = false


func _save_shot() -> void:
	if not _ensure_shot_dir():
		_log_failure("could not create temp/screenshots/")
		return
	var viewport := get_viewport()
	if viewport == null:
		_log_failure("no viewport to capture")
		return
	var texture := viewport.get_texture()
	if texture == null:
		_log_failure("viewport has no texture")
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		_log_failure("viewport image was empty")
		return
	var path := _next_shot_path()
	if path.is_empty():
		_log_failure("could not pick a free screenshot file name")
		return
	var err := image.save_png(path)
	if err != OK:
		_log_failure("could not write %s (error %d)" % [path, err])
		return
	_announce_saved(path)


func _ensure_temp_dir() -> bool:
	var folder := ProjectSettings.globalize_path(_TEMP_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	return DirAccess.dir_exists_absolute(folder)


func _ensure_shot_dir() -> bool:
	var folder := ProjectSettings.globalize_path(_SHOT_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	return DirAccess.dir_exists_absolute(folder)


func _next_shot_path() -> String:
	var highest := 0
	var dir := DirAccess.open(_SHOT_DIR)
	if dir == null:
		return ""
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.begins_with(_NAME_PREFIX):
			highest = maxi(highest, _shot_number(file_name))
		file_name = dir.get_next()
	dir.list_dir_end()
	var next := highest + 1
	var path := _shot_path(next)
	while FileAccess.file_exists(path):
		next += 1
		path = _shot_path(next)
	return path


func _shot_number(file_name: String) -> int:
	var rest := file_name.substr(_NAME_PREFIX.length())
	var digits := ""
	for i in rest.length():
		var ch := rest[i]
		if ch < "0" or ch > "9":
			break
		digits += ch
	if digits.is_empty():
		return 0
	return int(digits)


func _shot_path(number: int) -> String:
	return "%s/%s%04d%s" % [_SHOT_DIR, _NAME_PREFIX, number, _NAME_SUFFIX]


func _announce_saved(path: String) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var grox := tree.get_first_node_in_group(&"grox")
	if grox == null or not grox.has_method(&"speak"):
		return
	var file_name := path.get_file()
	grox.call(&"speak", "Screenshot saved as %s." % file_name)


func _log_failure(reason: String) -> void:
	var message := "Screenshot failed: %s." % reason
	push_warning(message)
	if not _ensure_temp_dir():
		return
	var file := FileAccess.open(_LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(_LOG_PATH, FileAccess.WRITE)
	else:
		file.seek_end()
	if file == null:
		return
	file.store_line(message)
	file.close()
