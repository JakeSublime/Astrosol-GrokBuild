extends Control

@onready var _new_game: Button = $"%NewGameButton"
@onready var _exit: Button = $"%ExitButton"


func _ready() -> void:
	_new_game.pressed.connect(_on_new_game_pressed)
	_exit.pressed.connect(_on_exit_pressed)
	_new_game.grab_focus()


func _on_new_game_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/world.tscn")


func _on_exit_pressed() -> void:
	await VoxelShutdown.prepare_and_wait(get_tree())
	get_tree().quit()
