extends RefCounted
class_name VoxelShutdown
## Quit and quit-to-menu. Sets MoonGenerator.shutting_down so in-flight fills
## return without noise or cache writes, waits a few frames, then returns.
## Do not set VoxelViewer.view_distance to 0: that queues more generation.
## Leave the terrain process enabled. Disabling it deadlocks.
## Callers that paused the tree must unpause first: process_frame does not tick
## while the tree is paused, so this wait would never return.
## Death respawn does not call this, so the session database stays.

const _WAIT_FRAMES := 3
const _SessionCache := preload("res://scripts/world/session_cache.gd")
const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")


static func prepare_and_wait(tree: SceneTree, discard_session: bool = true) -> void:
	_MoonGenerator.shutting_down = true
	if not await _wait_frames(tree):
		return
	# Quit and quit-to-menu reach this after the short wait above.
	# Death respawn does not call this, so the session database stays.
	if discard_session:
		_SessionCache.discard_session()


static func _wait_frames(tree: SceneTree) -> bool:
	if tree == null or not is_instance_valid(tree):
		return false
	for _frame in _WAIT_FRAMES:
		await tree.process_frame
		if not is_instance_valid(tree):
			return false
	return true
