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

const _DEFS := {
	ID_AIR: {
		"id": ID_AIR,
		"name": "Air",
		"color": Color(0, 0, 0, 0),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_REGOLITH: {
		"id": ID_REGOLITH,
		"name": "Regolith",
		"color": Color(0.55, 0.52, 0.48),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_BASALT: {
		"id": ID_BASALT,
		"name": "Basalt",
		"color": Color(0.25, 0.25, 0.28),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_ICE: {
		"id": ID_ICE,
		"name": "Ice",
		"color": Color(0.70, 0.85, 0.95),
		"placeable": true,
		"radioactive": false,
		"volatile": true,
	},
	ID_IRON: {
		"id": ID_IRON,
		"name": "Iron",
		"color": Color(0.55, 0.32, 0.22),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_COPPER: {
		"id": ID_COPPER,
		"name": "Copper",
		"color": Color(0.72, 0.45, 0.20),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_BAUXITE: {
		"id": ID_BAUXITE,
		"name": "Bauxite",
		"color": Color(0.62, 0.55, 0.35),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_GOLD: {
		"id": ID_GOLD,
		"name": "Gold",
		"color": Color(0.85, 0.70, 0.20),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_URANINITE: {
		"id": ID_URANINITE,
		"name": "Uraninite",
		"color": Color(0.35, 0.55, 0.25),
		"placeable": true,
		"radioactive": true,
		"volatile": false,
	},
	ID_ILMENITE: {
		"id": ID_ILMENITE,
		"name": "Ilmenite",
		"color": Color(0.35, 0.30, 0.32),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_SILICA: {
		"id": ID_SILICA,
		"name": "Silica",
		"color": Color(0.75, 0.75, 0.78),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_NICKEL: {
		"id": ID_NICKEL,
		"name": "Nickel",
		"color": Color(0.65, 0.68, 0.55),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_CRYSTAL: {
		"id": ID_CRYSTAL,
		"name": "Crystal",
		"color": Color(0.40, 0.75, 0.85),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_GABBRO: {
		"id": ID_GABBRO,
		"name": "Gabbro",
		"color": Color(0.18, 0.24, 0.26),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_PERIDOTITE: {
		"id": ID_PERIDOTITE,
		"name": "Peridotite",
		"color": Color(0.34, 0.36, 0.16),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_BEDROCK: {
		"id": ID_BEDROCK,
		"name": "Bedrock",
		"color": Color(0.07, 0.07, 0.08),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
}

func get_def(id: int) -> Dictionary:
	if not _DEFS.has(id):
		return {}
	return (_DEFS[id] as Dictionary).duplicate()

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

func model_count() -> int:
	return ID_BEDROCK + 1


func all_solid_ids() -> Array:
	var ids: Array = []
	for key in _DEFS:
		var id := int(key)
		if id != ID_AIR:
			ids.append(id)
	ids.sort()
	return ids
