extends RefCounted
## One SQLite connection for the temporary world cache at res://temp/session.sqlite.
##
## Binding: godot-sqlite 4.9 (Piet Bronders / 2shady4u), SQLite 3.51.0.
## Godot loads res://addons/godot-sqlite/gdsqlite.gdextension at startup.
## Entry symbol sqlite_library_init, compatibility_minimum 4.7, so the Godot 4.7.1
## binaries load in Godot 4.8 and register class SQLite. No editor plugin is enabled.
## Desktop debug and release libraries are in addons/godot-sqlite/bin/.
##
## _mutex guards the in-memory chunk map, the pending list, and _db.
## Voxel workers call try_restore, peek_type_bytes, and store_type_bytes. Those only
## copy bytes under the mutex. They do not call SQLite.
##
## flush_pending runs on the main thread and holds _mutex for the whole write.
## A worker therefore cannot be inside try_restore or store_type_channel while
## query_with_bindings runs. That is the only SQL path during play. There is no
## SELECT. The map is not loaded from SQL: open_session deletes the file and
## starts empty. Flush writes a copy. The dictionary keeps every chunk for the
## rest of the run so a later try_restore still skips noise.
##
## Schema version 1:
## schema_meta(version INTEGER)
## world(id INTEGER PRIMARY KEY, seed INTEGER NOT NULL, extra TEXT NOT NULL DEFAULT '{}')
## chunk(cx INTEGER, cy INTEGER, cz INTEGER, lod INTEGER, blocks BLOB NOT NULL,
##       extra TEXT NOT NULL DEFAULT '{}', PRIMARY KEY (cx, cy, cz, lod))
## extra stays at the default '{}'. Chunk keys are origin_in_voxels plus lod.

const SESSION_PATH := "res://temp/session.sqlite"
const SCHEMA_VERSION := 1

static var _session = null

var _mutex := Mutex.new()
var _db: Object
var _broken := false
## Key is "x,y,z,lod". Value is the type-channel bytes for this run.
var _chunks := {}
## Keys still waiting for SQL, in store order. _pending_head is the first live index.
var _pending_order: Array[String] = []
var _pending_head := 0
## Keys at or after _pending_head. Stops one chunk from being queued twice.
var _pending_set := {}


## Opens a new empty database for this run. Call from the main thread, before workers start.
func open_session(world_seed: int) -> bool:
	if _session != null:
		_session.close()
		_session = null
	_broken = false
	# A crashed run can leave the previous file. This run starts with no cache.
	if not _delete_database_files():
		return false
	var folder := ProjectSettings.globalize_path("res://temp")
	DirAccess.make_dir_recursive_absolute(folder)
	if not DirAccess.dir_exists_absolute(folder):
		push_error("Session cache could not create the temp folder.")
		return false
	_mutex.lock()
	_reset_cache_unlocked()
	var opened := _open_unlocked(world_seed)
	if opened:
		_session = self
	else:
		_close_unlocked()
	_mutex.unlock()
	if not opened:
		_delete_database_files()
	return opened


## True when this run's type channel was copied into the buffer. Caller skips noise.
## Missing keys return false. This does not query SQLite.
func try_restore(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> bool:
	var key := _chunk_key(origin_in_voxels, lod)
	_mutex.lock()
	var found := _chunks.has(key)
	var bytes := PackedByteArray()
	if found:
		bytes = (_chunks[key] as PackedByteArray).duplicate()
	_mutex.unlock()
	if not found:
		return false
	return _apply_type_channel(out_buffer, bytes)


## Same as try_restore, but returns false immediately when a fill already holds the lock.
## The surface sample uses this so it does not wait on _generate_block.
func try_restore_nowait(out_buffer: VoxelBuffer, origin_in_voxels: Vector3i, lod: int) -> bool:
	var key := _chunk_key(origin_in_voxels, lod)
	if not _mutex.try_lock():
		return false
	var found := _chunks.has(key)
	var bytes := PackedByteArray()
	if found:
		bytes = (_chunks[key] as PackedByteArray).duplicate()
	_mutex.unlock()
	if not found:
		return false
	return _apply_type_channel(out_buffer, bytes)


## Copies the type channel into the memory map and queues the key for a later flush.
## Does not call SQLite.
func store_type_channel(origin_in_voxels: Vector3i, lod: int, out_buffer: VoxelBuffer) -> void:
	var bytes := out_buffer.get_channel_as_byte_array(VoxelBuffer.CHANNEL_TYPE)
	if _depth_for_byte_count(_voxel_count(out_buffer), bytes.size()) < 0:
		return
	var stored := bytes.duplicate()
	var key := _chunk_key(origin_in_voxels, lod)
	_mutex.lock()
	_chunks[key] = stored
	if not _pending_set.has(key):
		_pending_set[key] = true
		_pending_order.append(key)
	_mutex.unlock()


## Stores type-channel bytes the generator already built. Does not read a buffer.
func store_type_bytes(origin_in_voxels: Vector3i, lod: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var stored := bytes.duplicate()
	var key := _chunk_key(origin_in_voxels, lod)
	_mutex.lock()
	_chunks[key] = stored
	if not _pending_set.has(key):
		_pending_set[key] = true
		_pending_order.append(key)
	_mutex.unlock()


## A copy of stored bytes, or empty when this run has not filled that block.
func peek_type_bytes(origin_in_voxels: Vector3i, lod: int) -> PackedByteArray:
	var key := _chunk_key(origin_in_voxels, lod)
	_mutex.lock()
	var bytes := PackedByteArray()
	if _chunks.has(key):
		bytes = (_chunks[key] as PackedByteArray).duplicate()
	_mutex.unlock()
	return bytes


## Main thread. Writes up to max_count pending chunks and retires those keys.
## The bytes stay in _chunks. No-op when the database is missing or already broken.
func flush_pending(max_count: int) -> void:
	if max_count <= 0:
		return
	_mutex.lock()
	if _db != null and not _broken:
		var written := 0
		while written < max_count and _pending_head < _pending_order.size():
			var key := _pending_order[_pending_head]
			var parts := key.split(",")
			if parts.size() != 4 or not _chunks.has(key):
				_pending_set.erase(key)
				_pending_head += 1
				written += 1
				continue
			var row: PackedByteArray = _chunks[key]
			# extra is omitted so the schema default '{}' is stored.
			if not _exec(
				"INSERT OR REPLACE INTO chunk(cx, cy, cz, lod, blocks) VALUES (?, ?, ?, ?, ?);",
				[int(parts[0]), int(parts[1]), int(parts[2]), int(parts[3]), row]
			):
				break
			_pending_set.erase(key)
			_pending_head += 1
			written += 1
		_compact_pending_unlocked()
	_mutex.unlock()


## Main thread. Flushes the open session when one exists. Does not lock by itself.
static func flush_active(max_count: int) -> void:
	var session = _session
	if session == null:
		return
	session.flush_pending(max_count)


## Main thread. True when a later flush_active would still write a chunk.
## False when the database is missing or already broken, so a paced wave can stop.
static func has_pending() -> bool:
	var session = _session
	if session == null:
		return false
	return session._has_pending()


## Closes the connection and deletes the database. Safe after voxel tasks have drained.
## Quit throws the file away, so this does not flush the pending map first.
static func discard_session() -> void:
	var session = _session
	_session = null
	if session != null:
		session.close()
	_delete_database_files()


func _has_pending() -> bool:
	_mutex.lock()
	var pending := _db != null and not _broken and _pending_head < _pending_order.size()
	_mutex.unlock()
	return pending


func close() -> void:
	_mutex.lock()
	_close_unlocked()
	_reset_cache_unlocked()
	_mutex.unlock()


func _open_unlocked(world_seed: int) -> bool:
	_broken = false
	if not ClassDB.class_exists(&"SQLite"):
		push_error("Session cache needs godot-sqlite. Godot loads res://addons/godot-sqlite/gdsqlite.gdextension, which registers class SQLite.")
		return false
	var db: Object = ClassDB.instantiate(&"SQLite")
	if db == null:
		push_error("Session cache could not create the SQLite connection.")
		return false
	db.set(&"verbosity_level", 0)
	db.set(&"path", SESSION_PATH)
	if not bool(db.call(&"open_db")):
		push_error("Session cache could not open %s. %s" % [SESSION_PATH, str(db.get(&"error_message"))])
		db.call(&"close_db")
		return false
	_db = db
	return _create_schema(world_seed)


func _create_schema(world_seed: int) -> bool:
	if not _exec("CREATE TABLE schema_meta(version INTEGER);"):
		return false
	if not _exec("CREATE TABLE world(id INTEGER PRIMARY KEY, seed INTEGER NOT NULL, extra TEXT NOT NULL DEFAULT '{}');"):
		return false
	if not _exec("CREATE TABLE chunk(cx INTEGER, cy INTEGER, cz INTEGER, lod INTEGER, blocks BLOB NOT NULL, extra TEXT NOT NULL DEFAULT '{}', PRIMARY KEY (cx, cy, cz, lod));"):
		return false
	if not _exec("INSERT INTO schema_meta(version) VALUES (?);", [SCHEMA_VERSION]):
		return false
	# extra is omitted so the schema default '{}' is stored.
	if not _exec("INSERT INTO world(id, seed) VALUES (1, ?);", [world_seed]):
		return false
	return true


func _close_unlocked() -> void:
	if _db == null:
		return
	var db := _db
	_db = null
	db.call(&"close_db")


func _chunk_key(origin_in_voxels: Vector3i, lod: int) -> String:
	return "%d,%d,%d,%d" % [origin_in_voxels.x, origin_in_voxels.y, origin_in_voxels.z, lod]


# Caller holds _mutex.
func _reset_cache_unlocked() -> void:
	_chunks.clear()
	_pending_order.clear()
	_pending_set.clear()
	_pending_head = 0


# Caller holds _mutex. Drops keys that have already been written.
func _compact_pending_unlocked() -> void:
	if _pending_head <= 0:
		return
	if _pending_head < 256 and _pending_head * 2 < _pending_order.size():
		return
	var rest: Array[String] = []
	for i in range(_pending_head, _pending_order.size()):
		rest.append(_pending_order[i])
	_pending_order = rest
	_pending_head = 0


# Caller holds _mutex. Schema setup and flush_pending are the only callers.
func _exec(sql: String, bindings: Array = []) -> bool:
	if _broken or _db == null:
		return false
	var ok := bool(_db.call(&"query_with_bindings", sql, bindings))
	if ok:
		return true
	_broken = true
	push_error("Session cache SQL failed: %s" % str(_db.get(&"error_message")))
	return false


func _apply_type_channel(buffer: VoxelBuffer, bytes: PackedByteArray) -> bool:
	var count := _voxel_count(buffer)
	var depth := _depth_for_byte_count(count, bytes.size())
	if depth < 0:
		return false
	# The buffer already has a depth. Keep it when the saved bytes match.
	# Otherwise the saved length picks the depth so the raw copy fits.
	if buffer.get_channel_depth(VoxelBuffer.CHANNEL_TYPE) != depth:
		buffer.set_channel_depth(VoxelBuffer.CHANNEL_TYPE, depth)
	buffer.set_channel_from_byte_array(VoxelBuffer.CHANNEL_TYPE, bytes)
	return true


func _voxel_count(buffer: VoxelBuffer) -> int:
	var size := buffer.get_size()
	return size.x * size.y * size.z


func _depth_for_byte_count(voxel_count: int, byte_count: int) -> int:
	if voxel_count <= 0 or byte_count <= 0 or byte_count % voxel_count != 0:
		return -1
	return _depth_for_bytes(int(byte_count / voxel_count))


func _depth_for_bytes(bpp: int) -> int:
	if bpp == 1:
		return VoxelBuffer.DEPTH_8_BIT
	if bpp == 2:
		return VoxelBuffer.DEPTH_16_BIT
	if bpp == 4:
		return VoxelBuffer.DEPTH_32_BIT
	if bpp == 8:
		return VoxelBuffer.DEPTH_64_BIT
	return -1


static func _delete_database_files() -> bool:
	var ok := true
	var suffixes: Array[String] = ["", "-journal", "-wal", "-shm"]
	for suffix in suffixes:
		var absolute := ProjectSettings.globalize_path(SESSION_PATH + suffix)
		if not FileAccess.file_exists(absolute):
			continue
		var err := DirAccess.remove_absolute(absolute)
		if err != OK and FileAccess.file_exists(absolute):
			push_error("Session cache could not delete %s." % absolute)
			ok = false
	return ok
