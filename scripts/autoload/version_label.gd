extends CanvasLayer
## Corner build stamp. Reads Balance once. Does not tick and does not take clicks.

const _INSET := 8.0
const _COLOR := Color(0.78, 0.82, 0.78, 1.0)


func _ready() -> void:
	layer = 128
	var label := Label.new()
	label.name = "Version"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE
	label.anchor_left = 0.0
	label.anchor_top = 1.0
	label.anchor_right = 0.0
	label.anchor_bottom = 1.0
	label.offset_left = _INSET
	label.offset_top = -(_INSET + 16.0)
	label.offset_right = 160.0
	label.offset_bottom = -_INSET
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", _COLOR)
	label.text = "v" + Balance.game_version
	add_child(label)
