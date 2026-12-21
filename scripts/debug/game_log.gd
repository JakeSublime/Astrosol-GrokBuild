extends RefCounted
## Append one named line to temp/game.log. Other scripts preload this and call append_line.
## Godot 4.8 has no FileAccess.APPEND. WRITE_READ clears an existing file. READ_WRITE keeps it.
## A missing file is created with WRITE. The cursor then seeks to the end once.
## One FileAccess stays open for the session. A mutex serializes writes from the frame and from workers.
## Named failures flush so a later crash still leaves the line. Slow-frame lines may skip that flush.

const PATH := "res://temp/game.log"

static var _file: FileAccess
static var _io := Mutex.new()


## Opens the session handle once. Later callers reuse it.
static func ensure_open() -> bool:
	_io.lock()
	var ok := _ensure_open_unlocked()
	_io.unlock()
	return ok


## True when the line was stored. Empty text is ignored.
static func append_line(message: String, force_flush: bool = true) -> bool:
	if message.is_empty():
		return false
	_io.lock()
	var ok := false
	if _ensure_open_unlocked() and _file != null:
		_file.store_line(message)
		if force_flush:
			_file.flush()
		ok = true
	_io.unlock()
	return ok


static func _ensure_open_unlocked() -> bool:
	if _file != null:
		return true
	var path := ProjectSettings.globalize_path(PATH)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# Godot 4.8 WRITE_READ clears an existing file. READ_WRITE keeps it.
	# A missing file is created with WRITE. The cursor then seeks to the end once.
	var flags := FileAccess.WRITE
	if FileAccess.file_exists(path):
		flags = FileAccess.READ_WRITE
	var handle := FileAccess.open(path, flags)
	if handle == null:
		return false
	handle.seek_end()
	_file = handle
	return true
