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

const EQUIP_SUIT := "suit"
const EQUIP_TOOL := "tool"
const EQUIP_UPGRADE := "upgrade"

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
		"name": "Iron ore",
		"color": Color(0.55, 0.32, 0.22),
		"placeable": true,
		"radioactive": false,
		"volatile": false,
	},
	ID_COPPER: {
		"id": ID_COPPER,
		"name": "Copper ore",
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
		"name": "Gold ore",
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
		"name": "Nickel ore",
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
	ID_WATER: {
		"id": ID_WATER,
		"name": "Water",
		"color": Color(0.25, 0.55, 0.92),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_OXYGEN: {
		"id": ID_OXYGEN,
		"name": "Oxygen",
		"color": Color(0.72, 0.90, 0.96),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_HYDROGEN: {
		"id": ID_HYDROGEN,
		"name": "Hydrogen",
		"color": Color(0.82, 0.86, 0.90),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_REGOLITH_SAND: {
		"id": ID_REGOLITH_SAND,
		"name": "Regolith sand",
		"color": Color(0.68, 0.62, 0.52),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_BASALT_SAND: {
		"id": ID_BASALT_SAND,
		"name": "Basalt sand",
		"color": Color(0.38, 0.38, 0.42),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_COPPER_INGOT: {
		"id": ID_COPPER_INGOT,
		"name": "Copper ingot",
		"color": Color(0.86, 0.48, 0.22),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_IRON_INGOT: {
		"id": ID_IRON_INGOT,
		"name": "Iron ingot",
		"color": Color(0.72, 0.74, 0.76),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_ALUMINUM_INGOT: {
		"id": ID_ALUMINUM_INGOT,
		"name": "Aluminum ingot",
		"color": Color(0.80, 0.84, 0.86),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_ELECTROLYTE: {
		"id": ID_ELECTROLYTE,
		"name": "Electrolyte",
		"color": Color(0.78, 0.86, 0.32),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_BASIC_SUIT_RECHARGER: {
		"id": ID_BASIC_SUIT_RECHARGER,
		"name": "Basic suit recharger",
		"color": Color(0.45, 0.62, 0.38),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_EMERGENCY_RATION: {
		"id": ID_EMERGENCY_RATION,
		"name": "Emergency ration",
		"color": Color(0.62, 0.42, 0.22),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
	},
	ID_SURVIVAL_SUIT: {
		"id": ID_SURVIVAL_SUIT,
		"name": "Survival suit",
		"color": Color(0.55, 0.60, 0.66),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
		"equip": EQUIP_SUIT,
	},
	ID_SURVIVAL_MATTER_CONVERTER: {
		"id": ID_SURVIVAL_MATTER_CONVERTER,
		"name": "Survival matter converter",
		"color": Color(0.45, 0.70, 0.78),
		"placeable": false,
		"radioactive": false,
		"volatile": false,
		"equip": EQUIP_TOOL,
		"converter_multiplier": 1.0,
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
	if id == ID_OXYGEN:
		return "oxygen"
	if id == ID_WATER:
		return "thirst"
	if id == ID_BASIC_SUIT_RECHARGER:
		return "energy"
	if id == ID_EMERGENCY_RATION:
		return "hunger"
	return ""


func blurb(id: int) -> String:
	match id:
		ID_AIR:
			return "Empty space. It is not a material you can carry or place."
		ID_REGOLITH:
			return "Loose surface dust. Use it for cover, or grind it into sand."
		ID_BASALT:
			return "The shallow host rock. Use it for structure, or grind it into sand."
		ID_ICE:
			return "Frozen water in the regolith. Craft it into water, or into oxygen and hydrogen."
		ID_IRON:
			return "A metal vein in the shallow crust. Smelt it into iron ingots."
		ID_COPPER:
			return "A metal vein in the shallow crust. Smelt it into copper ingots."
		ID_BAUXITE:
			return "Aluminum ore in the middle crust. Smelt it into aluminum ingots."
		ID_GOLD:
			return "A deep conductive metal. Spend it carefully."
		ID_URANINITE:
			return "A deep radioactive ore. Keep exposure short. It can feed an RTG later."
		ID_ILMENITE:
			return "A titanium-bearing ore in the middle crust. Keep it for later alloy work."
		ID_SILICA:
			return "A pale mineral in the shallow crust. Feedstock for glass and optics."
		ID_NICKEL:
			return "An alloy metal in the middle crust. Keep it for suit work."
		ID_CRYSTAL:
			return "A deep, high-value mineral. Keep it intact."
		ID_GABBRO:
			return "The middle host rock. Use it for structure."
		ID_PERIDOTITE:
			return "The deep host rock. Use it for structure."
		ID_BEDROCK:
			return "The floor of the column. It cannot be mined or placed."
		ID_WATER:
			return "Drinking water. Use it to restore thirst."
		ID_OXYGEN:
			return "Breathing gas. Use it to restore oxygen."
		ID_HYDROGEN:
			return "Unused. Reserved for a later jetpack."
		ID_REGOLITH_SAND:
			return "Ground regolith. Combine it with water to make electrolyte."
		ID_BASALT_SAND:
			return "Ground basalt. Combine it with water to make electrolyte."
		ID_COPPER_INGOT:
			return "Smelted copper. Used to craft the basic suit recharger."
		ID_IRON_INGOT:
			return "Smelted iron. Used to craft the basic suit recharger."
		ID_ALUMINUM_INGOT:
			return "Smelted aluminum. A light metal for later crafting."
		ID_ELECTROLYTE:
			return "A suit-craft chemical. Used to craft the basic suit recharger."
		ID_BASIC_SUIT_RECHARGER:
			return "A charged cell for the suit. Use it to restore suit energy."
		ID_EMERGENCY_RATION:
			return "Food. Use it to restore hunger. Nothing crafts it yet."
		ID_SURVIVAL_SUIT:
			return "The suit you start in. Only a suit fits the suit slot."
		ID_SURVIVAL_MATTER_CONVERTER:
			return "A short plasma tool. Mine and place need it in the tool slot. This one cuts at normal speed."
		_:
			return ""

func model_count() -> int:
	# Terrain models stop at bedrock. Later ids are carried items, not voxels.
	return ID_BEDROCK + 1


func all_solid_ids() -> Array:
	var ids: Array = []
	for key in _DEFS:
		var id := int(key)
		if id != ID_AIR:
			ids.append(id)
	ids.sort()
	return ids
