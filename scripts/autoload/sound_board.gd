extends Node
## Quiet loop and short cues. No music.

const _FrameSpikeLog := preload("res://scripts/debug/frame_spike_log.gd")
const _GameLog := preload("res://scripts/debug/game_log.gd")

const BED_PATH := "res://assets/audio/bed.ogg"
const CONVERTER_PATH := "res://assets/audio/matter-converter.ogg"
const GAS_LEAK_PATH := "res://assets/audio/gas-leak.ogg"
const CONVERTER_BLIP_SEC := 0.1
const CUE_PATHS := {
	"jump": "res://assets/audio/jump.ogg",
	"land": "res://assets/audio/land.ogg",
	"flashlight": "res://assets/audio/flashlight.ogg",
	"mine": "res://assets/audio/mine.ogg",
	"place": "res://assets/audio/place.ogg",
	"damage": "res://assets/audio/damage.ogg",
}
const VOICES := 4

var _bed: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _cues: Dictionary = {}
var _env: Node
var _env_has_shelter := false
var _converter_loop: AudioStreamPlayer
var _converter_blip: AudioStreamPlayer
var _gas_leak_loop: AudioStreamPlayer
var _blip_left := 0.0
var _open_volume := 0.50
var _sheltered_volume := 0.12
var _last_shelter := -1.0


func _ready() -> void:
	_bed = AudioStreamPlayer.new()
	_bed.name = "Bed"
	_bed.bus = &"Master"
	_bed.stream = _looping(BED_PATH)
	_open_volume = _balance_volume(&"bed_volume", 0.50)
	_sheltered_volume = _balance_volume(&"bed_sheltered_volume", 0.12)
	_bed.volume_db = _db(_open_volume)
	add_child(_bed)
	for cue_name in CUE_PATHS:
		_cues[cue_name] = load(String(CUE_PATHS[cue_name]))
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Cue%d" % i
		voice.bus = &"Master"
		add_child(voice)
		_voices.append(voice)
	_converter_loop = AudioStreamPlayer.new()
	_converter_loop.name = "ConverterLoop"
	_converter_loop.bus = &"Master"
	_converter_loop.stream = _looping(CONVERTER_PATH)
	_converter_loop.volume_db = _db(Balance.one_shot_volume)
	add_child(_converter_loop)
	_converter_blip = AudioStreamPlayer.new()
	_converter_blip.name = "ConverterBlip"
	_converter_blip.bus = &"Master"
	_converter_blip.stream = _unlooped(CONVERTER_PATH)
	_converter_blip.volume_db = _db(Balance.one_shot_volume)
	add_child(_converter_blip)
	_gas_leak_loop = AudioStreamPlayer.new()
	_gas_leak_loop.name = "GasLeakLoop"
	_gas_leak_loop.bus = &"Master"
	_gas_leak_loop.stream = _looping_gas_leak()
	_gas_leak_loop.volume_db = _db(Balance.one_shot_volume)
	add_child(_gas_leak_loop)


func _process(delta: float) -> void:
	var started_usec := Time.get_ticks_usec()
	_process_body(delta)
	_FrameSpikeLog.record_sound(float(Time.get_ticks_usec() - started_usec) / 1000.0)


func _process_body(delta: float) -> void:
	_tick_converter_blip(delta)
	if _bed == null or _bed.stream == null:
		return
	if _environment() == null:
		if _bed.playing:
			_bed.stop()
		return
	var shelter := _shelter_amount()
	if not is_equal_approx(_last_shelter, shelter):
		_last_shelter = shelter
		var linear := lerpf(_open_volume, _sheltered_volume, shelter)
		var volume_db := _db(linear)
		if not is_equal_approx(_bed.volume_db, volume_db):
			_bed.volume_db = volume_db
	_ensure_bed_playing()


func play_jump() -> void:
	_play("jump")


func play_land() -> void:
	_play("land")


func play_flashlight() -> void:
	_play("flashlight")


func play_mine() -> void:
	_play("mine")


func play_place() -> void:
	_play("place")


func play_damage() -> void:
	_play("damage")


## Loops the matter converter while active. Safe to call every frame. Stops only this loop.
func set_converter_loop(active: bool) -> void:
	if _converter_loop == null or _converter_loop.stream == null:
		return
	if active:
		_converter_loop.volume_db = _db(Balance.one_shot_volume)
		if not _converter_loop.playing:
			_converter_loop.play()
	elif _converter_loop.playing:
		_converter_loop.stop()


## Loops the suit gas leak while active. Safe to call every frame. Stops only this loop.
func set_gas_leak_loop(active: bool) -> void:
	if _gas_leak_loop == null or _gas_leak_loop.stream == null:
		return
	if active:
		_gas_leak_loop.volume_db = _db(Balance.one_shot_volume)
		if not _gas_leak_loop.playing:
			_gas_leak_loop.play()
	elif _gas_leak_loop.playing:
		_gas_leak_loop.stop()


## Plays the converter clip for a short blip on its own player, so a mining loop keeps going.
func play_converter_blip() -> void:
	if _converter_blip == null or _converter_blip.stream == null:
		return
	_converter_blip.volume_db = _db(Balance.one_shot_volume)
	_converter_blip.play()
	_blip_left = CONVERTER_BLIP_SEC


func _play(cue_name: String) -> void:
	var stream: AudioStream = _cues.get(cue_name) as AudioStream
	if stream == null or _voices.is_empty():
		return
	var voice := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	voice.stream = stream
	voice.volume_db = _db(Balance.one_shot_volume)
	voice.play()


func _shelter_amount() -> float:
	var env := _environment()
	if env == null:
		return 0.0
	if _env_has_shelter:
		return clampf(float(env.call(&"shelter_amount")), 0.0, 1.0)
	return _cover_amount()


func _cover_amount() -> float:
	var env := _environment()
	if env == null:
		return 0.0
	var cover := 0.0
	if env.has_method(&"sky_cover"):
		cover = clampf(float(env.call(&"sky_cover")), 0.0, 1.0)
	if env.has_method(&"is_sheltered") and bool(env.call(&"is_sheltered")):
		cover = maxf(cover, 1.0)
	return cover


func _balance_volume(field: StringName, fallback: float) -> float:
	var value: Variant = Balance.get(field)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	return maxf(float(value), 0.0)


func _environment() -> Node:
	if is_instance_valid(_env) and _env.is_inside_tree() and _env.is_in_group(&"environment_sim"):
		return _env
	_env = null
	_env_has_shelter = false
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"environment_sim")
	if found != null and found.is_inside_tree():
		_env = found
		_env_has_shelter = found.has_method(&"shelter_amount")
	return _env


func _ensure_bed_playing() -> void:
	if _bed == null or _bed.stream == null:
		return
	if not _bed.playing:
		_bed.play()


func _tick_converter_blip(delta: float) -> void:
	if _blip_left <= 0.0:
		return
	_blip_left = maxf(_blip_left - delta, 0.0)
	if _blip_left <= 0.0 and _converter_blip != null and _converter_blip.playing:
		_converter_blip.stop()


func _wav_frames(wav: AudioStreamWAV) -> int:
	var count := wav.data.size()
	if wav.format == AudioStreamWAV.FORMAT_16_BITS:
		count = int(count / 2.0)
	elif wav.format == AudioStreamWAV.FORMAT_8_BITS:
		pass
	elif wav.mix_rate > 0:
		return maxi(int(round(wav.get_length() * float(wav.mix_rate))), 0)
	else:
		return 0
	if wav.stereo:
		count = int(count / 2.0)
	return count


func _looping(path: String) -> AudioStream:
	var copy := _copied_stream(path)
	if copy == null:
		return null
	_force_loop(copy)
	return copy


## Load and loop the gas leak clip. A missing file warns and writes a named log line.
func _looping_gas_leak() -> AudioStream:
	var stream: AudioStream = null
	# load() errors when the ogg has no import yet. Read the file directly in that case.
	if ResourceLoader.exists(GAS_LEAK_PATH):
		stream = load(GAS_LEAK_PATH) as AudioStream
	elif FileAccess.file_exists(GAS_LEAK_PATH):
		stream = AudioStreamOggVorbis.load_from_file(GAS_LEAK_PATH)
	if stream == null:
		var message := "SoundBoard gas leak loop missing %s" % GAS_LEAK_PATH
		push_warning(message)
		_GameLog.append_line(message)
		return null
	var copy := stream.duplicate() as AudioStream
	if copy == null:
		var message := "SoundBoard gas leak loop could not copy %s" % GAS_LEAK_PATH
		push_warning(message)
		_GameLog.append_line(message)
		return null
	_force_loop(copy)
	return copy


func _unlooped(path: String) -> AudioStream:
	var copy := _copied_stream(path)
	if copy == null:
		return null
	if copy is AudioStreamOggVorbis:
		(copy as AudioStreamOggVorbis).loop = false
	elif copy is AudioStreamWAV:
		(copy as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif copy.get(&"loop") != null:
		copy.set(&"loop", false)
	return copy


func _copied_stream(path: String) -> AudioStream:
	var stream := load(path) as AudioStream
	if stream == null:
		push_warning("SoundBoard missing %s" % path)
		return null
	return stream.duplicate() as AudioStream


func _force_loop(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		var frames := _wav_frames(wav)
		# Last in-range sample. The mixer reads loop_end, then wraps.
		if frames > 1:
			wav.loop_end = frames - 1
		else:
			wav.loop_end = -1
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream.get(&"loop") != null:
		stream.set(&"loop", true)


func _db(linear: float) -> float:
	if linear <= 0.0001:
		return -80.0
	return linear_to_db(linear)
