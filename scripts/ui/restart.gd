extends Node
## One-frame hop so world.tscn is not reloaded from inside itself.
## Reloading VoxelTerrain in the running scene was dropping play mode.

func _ready() -> void:
	get_tree().paused = false
	call_deferred("_load_world")


func _load_world() -> void:
	get_tree().change_scene_to_file("res://scenes/world.tscn")
