extends Node

signal booted
signal material_discovered(id: int)
signal stat_critical(stat_name: String, value: float)
signal radiation_high(level: float)
signal day_night_changed(is_day: bool)
signal player_died
signal mined(id: int)
signal block_placed(id: int)
signal ice_processed
