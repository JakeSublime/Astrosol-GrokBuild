extends RefCounted
class_name DevFlags
## Shared dev toggles. Static so the HUD and gameplay read the same values.
## Not an autoload. Do not register this in project.godot.

static var instant_mine: bool = false
static var instant_craft: bool = false
static var fly: bool = false

## Per-stat pause. There is no global freeze.
## Keys: health, hunger, thirst, oxygen, suit_energy, suit_integrity, temperature, radiation.
static var stat_paused: Dictionary = {
	"health": false,
	"hunger": false,
	"thirst": false,
	"oxygen": false,
	"suit_energy": false,
	"suit_integrity": false,
	"temperature": false,
	"radiation": false,
}


static func stat_is_paused(stat_name: String) -> bool:
	return bool(stat_paused.get(stat_name, false))


static func set_stat_paused(stat_name: String, paused: bool) -> void:
	if not stat_paused.has(stat_name):
		return
	stat_paused[stat_name] = paused
