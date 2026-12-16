extends RefCounted
class_name DevFlags
## Shared dev toggles. Static so the HUD and gameplay read the same values.
## Not an autoload. Do not register this in project.godot.

static var instant_mine: bool = false
static var freeze_stats: bool = false
static var fly: bool = false
