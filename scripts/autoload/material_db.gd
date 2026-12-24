extends Node

const ID_AIR := 0
const ID_REGOLITH := 1
const ID_BASALT := 2
const ID_ICE := 3
const ID_IRON := 4
const ID_COPPER := 5
const ID_BAUXITE := 6
const ID_GOLD := 7
const ID_URANINITE := 8
const ID_ILMENITE := 9
const ID_SILICA := 10
const ID_NICKEL := 11
const ID_CRYSTAL := 12
const ID_GABBRO := 13
const ID_PERIDOTITE := 14
const ID_BEDROCK := 15
const ID_WATER := 16
const ID_OXYGEN := 17
const ID_HYDROGEN := 18
const ID_REGOLITH_SAND := 19
const ID_BASALT_SAND := 20
const ID_COPPER_INGOT := 21
const ID_IRON_INGOT := 22
const ID_ALUMINUM_INGOT := 23
const ID_ELECTROLYTE := 24
const ID_BASIC_SUIT_RECHARGER := 25
const ID_EMERGENCY_RATION := 26
const ID_SURVIVAL_SUIT := 27
const ID_SURVIVAL_MATTER_CONVERTER := 28
const ID_MED_KIT := 29
const ID_SUIT_REPAIR_KIT := 30

const EQUIP_SUIT := "suit"
const EQUIP_TOOL := "tool"
const EQUIP_UPGRADE := "upgrade"

const _GameLog := preload("res://scripts/debug/game_log.gd")

var _defs: Dictionary = {}
var _built := false


func _ready() -> void:
	_build_defs()


func _build_defs() -> void:
	_defs.clear()
	if Balance == null or not ("pieces" in Balance):
		_log("MaterialDB load failure: Balance pieces are missing, so material defs stayed empty.")
		_built = true
		return
	var loaded: Variant = Balance.pieces
	if not (loaded is Dictionary) or (loaded as Dictionary).is_empty():
		_log("MaterialDB load failure: Balance pieces are empty, so material defs stayed empty.")
		_built = true
		return
	for id in (loaded as Dictionary).keys():
		var piece: Dictionary = (loaded as Dictionary)[id]
		var def := {
			"id": int(id),
			"name": str(piece.get("name", "")),
			"color": piece.get("color", Color(0, 0, 0, 0)),
			"placeable": bool(piece.get("placeable", false)),
			"radioactive": bool(piece.get("radioactive", false)),
			"volatile": bool(piece.get("volatile", false)),
			"blurb": str(piece.get("blurb", "")),
			"picture": str(piece.get("picture", "")),
			"piece_kind": str(piece.get("piece_kind", "")),
			"kind": str(piece.get("kind", "")),
			"use": str(piece.get("use", "")),
		}
		if piece.has("use_amount"):
			def["use_amount"] = float(piece["use_amount"])
		if piece.has("equip"):
			def["equip"] = str(piece["equip"])
		if piece.has("converter_multiplier"):
			def["converter_multiplier"] = float(piece["converter_multiplier"])
		if piece.has("model"):
			def["model"] = str(piece["model"])
		_defs[int(id)] = def
	_built = true


func _ensure() -> void:
	if not _built:
		_build_defs()


func get_def(id: int) -> Dictionary:
	_ensure()
	if not _defs.has(id):
		return {}
	return (_defs[id] as Dictionary).duplicate()

func display_name(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return "Unknown"
	return str(def["name"])

func color_of(id: int) -> Color:
	var def := get_def(id)
	if def.is_empty():
		return Color(0, 0, 0, 0)
	return def["color"]

func is_placeable(id: int) -> bool:
	var def := get_def(id)
	if def.is_empty():
		return false
	return bool(def["placeable"])

## "suit", "tool", "upgrade", or empty when the item fits no equipment slot.
func equip_category(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return ""
	return str(def.get("equip", ""))


## Time multiplier for an equipped matter converter. 0 when id is not a tool.
## The survival converter stores 1. A missing field uses Balance.matter_converter_multiplier.
func converter_multiplier(id: int) -> float:
	var def := get_def(id)
	if def.is_empty() or str(def.get("equip", "")) != EQUIP_TOOL:
		return 0.0
	if def.has("converter_multiplier"):
		return maxf(float(def["converter_multiplier"]), 0.0)
	if "matter_converter_multiplier" in Balance:
		return maxf(float(Balance.get("matter_converter_multiplier")), 0.0)
	return 1.0


func hotbar_use(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return ""
	return str(def.get("use", ""))


func use_amount(id: int) -> float:
	var def := get_def(id)
	if def.is_empty() or not def.has("use_amount"):
		return 0.0
	return maxf(float(def["use_amount"]), 0.0)


func picture_path(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return ""
	return str(def.get("picture", ""))


func model_path(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return ""
	return str(def.get("model", ""))


func is_voxel(id: int) -> bool:
	var def := get_def(id)
	if def.is_empty():
		return false
	return str(def.get("piece_kind", "")) == "voxel"


func blurb(id: int) -> String:
	var def := get_def(id)
	if def.is_empty():
		return ""
	return str(def.get("blurb", ""))

func model_count() -> int:
	# Library index is the voxel id. Models run through the highest voxel id.
	_ensure()
	if Balance != null and "highest_voxel_id" in Balance:
		return maxi(int(Balance.highest_voxel_id), 0) + 1
	return ID_BEDROCK + 1


func _log(message: String) -> void:
	push_warning(message)
	_GameLog.append_line(message)
