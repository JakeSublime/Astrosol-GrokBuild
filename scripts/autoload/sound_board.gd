extends Node
## Quiet loop and short cues. No music.

const BED_PATH := "res://assets/audio/bed.wav"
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
	_bed.stream = _looping(BED_PATH)
	_bed.volume_db = _db(Balance.bed_volume)
	add_child(_bed)
	if _bed.stream != null:
		_bed.play()
	for cue_name in CUE_PATHS:
		_cues[cue_name] = load(String(CUE_PATHS[cue_name]))
	for i in VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Cue%d" % i
		add_child(voice)
		_voices.append(voice)


func _process(_delta: float) -> void:
	if _bed == null or _bed.stream == null:
		return
	var cover := _cover_amount()
	var linear := Balance.bed_volume * lerpf(1.0, 0.35, cover)
	_bed.volume_db = _db(linear)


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


func _environment() -> Node:
	if is_instance_valid(_env) and _env.is_in_group(&"environment_sim"):
		return _env
	var tree := get_tree()
	if tree == null:
		return null
	_env = tree.get_first_node_in_group(&"environment_sim")
	return _env


func _looping(path: String) -> AudioStream:
	var stream := load(path) as AudioStream
	if stream == null:
		push_warning("SoundBoard missing %s" % path)
		return null
	var copy := stream.duplicate() as AudioStream
	if copy is AudioStreamWAV:
		(copy as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif copy is AudioStreamOggVorbis:
		(copy as AudioStreamOggVorbis).loop = true
	return copy


func _db(linear: float) -> float:
	if linear <= 0.0001:
		return -80.0
	return linear_to_db(linear)
