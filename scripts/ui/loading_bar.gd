extends CanvasLayer
## Blank screen and a "Loading world" bar until TerrainSetup opens the start gate.
## This does not pause the tree, so --quit-after still counts frames.

var _dim: ColorRect
var _bar: ProgressBar
var _setup: Node
var _player_node: Node
var _closed := false


func _ready() -> void:
	layer = 20
	_build()
	# Player _ready captures the mouse after this node is added. _input and
	# _process release it again for every frame the gate stays closed.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(_event: InputEvent) -> void:
	if _closed:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(_delta: float) -> void:
	if _closed:
		return
	var setup := _terrain_setup()
	if setup != null and setup.has_method(&"is_load_gate_ready") and bool(setup.call(&"is_load_gate_ready")):
		_close()
		return
	if _bar != null and setup != null and setup.has_method(&"load_progress"):
		_bar.value = clampf(float(setup.call(&"load_progress")), 0.0, 1.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _build() -> void:
	var dim := ColorRect.new()
	dim.name = &"LoadingWorld"
	dim.color = Color(0.02, 0.022, 0.028, 1.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.focus_mode = Control.FOCUS_NONE
	var column := VBoxContainer.new()
	column.name = &"LoadingColumn"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.focus_mode = Control.FOCUS_NONE
	column.set_anchors_preset(Control.PRESET_CENTER)
	column.grow_horizontal = Control.GROW_DIRECTION_BOTH
	column.grow_vertical = Control.GROW_DIRECTION_BOTH
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 10)
	column.custom_minimum_size = Vector2(280, 0)
	column.offset_left = -140.0
	column.offset_top = -28.0
	column.offset_right = 140.0
	column.offset_bottom = 28.0
	var label := Label.new()
	label.text = "Loading world"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override(&"font_color", Color(0.78, 0.82, 0.78, 1))
	label.add_theme_font_size_override(&"font_size", 18)
	column.add_child(label)
	var bar := ProgressBar.new()
	bar.name = &"LoadBar"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.focus_mode = Control.FOCUS_NONE
	bar.custom_minimum_size = Vector2(280, 12)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.12, 0.13, 0.15, 1.0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.78, 0.82, 0.78, 1.0)
	bar.add_theme_stylebox_override(&"background", track)
	bar.add_theme_stylebox_override(&"fill", fill)
	column.add_child(bar)
	dim.add_child(column)
	add_child(dim)
	_dim = dim
	_bar = bar


func _close() -> void:
	_closed = true
	visible = false
	if _dim != null:
		_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var player := _player()
	var menu_locked := false
	if player != null and player.has_method(&"is_world_ready") and bool(player.call(&"is_world_ready")):
		if player.has_method(&"is_input_locked"):
			menu_locked = bool(player.call(&"is_input_locked"))
	if not menu_locked:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _terrain_setup() -> Node:
	var parent := get_parent()
	if parent != null and parent.has_method(&"is_load_gate_ready"):
		return parent
	if is_instance_valid(_setup) and _setup.has_method(&"is_load_gate_ready"):
		return _setup
	_setup = null
	var tree := get_tree()
	if tree == null:
		return null
	var terrain := tree.get_first_node_in_group(&"voxel_terrain")
	if terrain == null:
		return null
	_setup = terrain.get_node_or_null(^"TerrainSetup")
	return _setup


func _player() -> Node:
	if is_instance_valid(_player_node) and _player_node.is_in_group(&"player"):
		return _player_node
	_player_node = null
	var tree := get_tree()
	if tree == null:
		return null
	_player_node = tree.get_first_node_in_group(&"player")
	return _player_node
