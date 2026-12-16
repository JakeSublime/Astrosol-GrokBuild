extends RefCounted
## Stations are "suit", "basic", "advanced", and "top". Only suit rows exist.
## inputs and outputs map MaterialDB ids to counts.


static func all() -> Array:
	return _rows()


static func for_station(station: String) -> Array:
	var picked: Array = []
	for row in _rows():
		if str((row as Dictionary).get("station", "")) == station:
			picked.append(row)
	return picked


static func _rows() -> Array:
	return [
		_suit("Water", 3.0, {MaterialDB.ID_ICE: 2}, {MaterialDB.ID_WATER: 1}),
		_suit("Oxygen and hydrogen", 3.0, {MaterialDB.ID_ICE: 2}, {MaterialDB.ID_OXYGEN: 1, MaterialDB.ID_HYDROGEN: 1}, "oxygen_hydrogen"),
		_suit("Regolith sand", 5.0, {MaterialDB.ID_REGOLITH: 2}, {MaterialDB.ID_REGOLITH_SAND: 1}),
		_suit("Basalt sand", 5.0, {MaterialDB.ID_BASALT: 2}, {MaterialDB.ID_BASALT_SAND: 1}),
		_suit("Copper ingots", 10.0, {MaterialDB.ID_COPPER: 5}, {MaterialDB.ID_COPPER_INGOT: 2}),
		_suit("Iron ingots", 10.0, {MaterialDB.ID_IRON: 5}, {MaterialDB.ID_IRON_INGOT: 2}),
		_suit("Aluminum ingots", 10.0, {MaterialDB.ID_BAUXITE: 5}, {MaterialDB.ID_ALUMINUM_INGOT: 2}),
		_suit("Electrolyte from regolith sand", 3.0, {MaterialDB.ID_REGOLITH_SAND: 1, MaterialDB.ID_WATER: 1}, {MaterialDB.ID_ELECTROLYTE: 1}),
		_suit("Electrolyte from basalt sand", 3.0, {MaterialDB.ID_BASALT_SAND: 1, MaterialDB.ID_WATER: 1}, {MaterialDB.ID_ELECTROLYTE: 1}),
		_suit("Basic suit recharger", 8.0, {MaterialDB.ID_COPPER_INGOT: 2, MaterialDB.ID_IRON_INGOT: 1, MaterialDB.ID_ELECTROLYTE: 1}, {MaterialDB.ID_BASIC_SUIT_RECHARGER: 1}),
	]


static func _suit(title: String, seconds: float, inputs: Dictionary, outputs: Dictionary, picture: String = "") -> Dictionary:
	var row := {
		"title": title,
		"station": "suit",
		"seconds": seconds,
		"inputs": inputs.duplicate(),
		"outputs": outputs.duplicate(),
	}
	if not picture.is_empty():
		row["picture"] = picture
	return row
