extends Node
## Quiet loop and short cues. No music.

const BED_PATH := "res://assets/audio/bed.wav"
const BED_RATE := 22050
const BED_SECONDS := 24
const BED_PEAK := 0.22
## Just open fifth, integer cycles over the loop: 48 Hz, 72 Hz, 96 Hz.
const BED_ROOT_CYCLES := 1152
const BED_FIFTH_CYCLES := 1728
const BED_OCTAVE_CYCLES := 2304
const CUE_PATHS := {
	"jump": "res://assets/audio/jump.ogg",
	"land": "res://assets/audio/land.ogg",
	"flashlight": "res://assets/audio/flashlight.ogg",
	"mine": "res://assets/audio/mine.ogg",
	"place": "res://assets/audio/place.ogg",
}
const VOICES := 4

var _bed: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _cues: Dictionary = {}
var _env: Node


func _ready() -> void:
	_bed = AudioStreamPlayer.new()
	_bed.name = "Bed"
	_bed.bus = &"Master"
	var bed := _make_bed()
	if bed == null:
		push_warning("SoundBoard generated bed failed; using %s" % BED_PATH)
		bed = _looping(BED_PATH)
	_bed.stream = bed
	_bed.volume_db = _db(_balance_volume(&"bed_volume", 0.50))
	add_child(_bed)
	for cue_name in CUE_PATHS:
		_cues[cue_name] = load(String(CUE_PATHS[cue_name]))
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Cue%d" % i
		voice.bus = &"Master"
		add_child(voice)
		_voices.append(voice)


func _process(_delta: float) -> void:
	if _bed == null or _bed.stream == null:
		return
	if _environment() == null:
		if _bed.playing:
			_bed.stop()
		return
	var shelter := _shelter_amount()
	var open_volume := _balance_volume(&"bed_volume", 0.50)
	var sheltered_volume := _balance_volume(&"bed_sheltered_volume", 0.08)
	var linear := lerpf(open_volume, sheltered_volume, shelter)
	_bed.volume_db = _db(linear)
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
	if env.has_method(&"shelter_amount"):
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
	var tree := get_tree()
	if tree == null:
		return null
	var found := tree.get_first_node_in_group(&"environment_sim")
	if found != null and found.is_inside_tree():
		_env = found
	return _env


func _ensure_bed_playing() -> void:
	if _bed == null or _bed.stream == null:
		return
	if not _bed.playing:
		_bed.play()


func _make_bed() -> AudioStream:
	var period := BED_RATE * BED_SECONDS
	if period < 4:
		return null
	# Whole cycles, so each sine is back in phase when the loop restarts.
	var frames := period + 1
	var samples := PackedFloat32Array()
	if samples.resize(frames) != OK:
		return null
	var peak := 0.0
	for i in period:
		var unit := float(i) / float(period)
		var tone := sin(TAU * float(BED_ROOT_CYCLES) * unit) * 0.72
		tone += sin(TAU * float(BED_FIFTH_CYCLES) * unit) * 0.36
		tone += sin(TAU * float(BED_OCTAVE_CYCLES) * unit) * 0.14
		# One cosine cycle: same level and slope at both ends, no pulse.
		var swell := 0.78 + 0.22 * cos(TAU * unit)
		var sample := tone * swell
		samples[i] = sample
		peak = maxf(peak, absf(sample))
	if peak <= 0.00001:
		return null
	# Forward looping reads loop_end, then resumes at sample 1. This copy of
	# sample 0 is that read, so the heard cycle is the period above.
	samples[period] = samples[0]
	var gain := BED_PEAK / peak
	var bytes := PackedByteArray()
	if bytes.resize(frames * 2) != OK:
		return null
	for i in frames:
		var s16 := clampi(int(round(samples[i] * gain * 32767.0)), -32768, 32767)
		bytes.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = BED_RATE
	wav.stereo = false
	wav.data = bytes
	_force_loop(wav)
	if wav.data.is_empty():
		return null
	return wav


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
	var stream := load(path) as AudioStream
	if stream == null:
		push_warning("SoundBoard missing %s" % path)
		return null
	var copy := stream.duplicate() as AudioStream
	if copy == null:
		return null
	_force_loop(copy)
	return copy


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
