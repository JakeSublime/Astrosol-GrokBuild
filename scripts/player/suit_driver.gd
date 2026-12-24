extends Node3D
class_name SuitDriver

## Suit and helmet on the player. Visor, cracks, leak, and locomotion stay on
## the physics tick. Live camera look and lagged helmet nod run on the render
## frame as well, so the view stays locked to the mouse. During fall_damage
## the camera follows CameraSocket so the look drops with the helmet. When
## that clip ends, the player adopts that ending look. While the converter is
## held, aim starts from the hold_tool pose already on the skeleton. Shoulder.R
## takes the coarse yaw and pitch, then UpperArm.R takes the remainder, so the
## live muzzle points at the physics-tick crosshair. Hold-pose roll stays.
## Pose position and scale stay on the hold. This node does not sample voxels
## and does not cast an aim ray.

const _GameLog := preload("res://scripts/debug/game_log.gd")

const SUIT_SCENE := "res://assets/art/equipment/suit/suit_with_helmet_rig.glb"
const MOVE_EPS := 0.2
const GLASS_ALPHA := 0.18
## Keep visor panes at the default transparent priority so dust overlay and
## motes, which draw at 1, stay after the glass. Do not paint a new shade tint.
const VISOR_PANE_RENDER_PRIORITY := 0
const CRACK_LIGHT_AT := 50.0
const CRACK_HEAVY_BELOW := 20.0
## Soft helmet follow. About a tenth of a second to catch the live look.
const HELMET_LAG_SEC := 0.10
## After each lag step, helmet yaw and pitch stay this close to the live look.
const HELMET_LAG_MAX_DEG := 12.0
## CameraSocket rest is the eye and looks along -Z.
## HelmetRing rest bounds: x +/-0.26, y 0.52..0.91, z -0.27..0.22.
## Local offset puts the lamp on the upper right of the ring, outside the shell.
const HELMET_LAMP_OFFSET := Vector3(0.28, 0.22, -0.08)
## Extra visual layer for HelmetRing and HelmetFloor. Keep layer 1 so sun,
## giant, and HelmetLight still light those meshes. HelmetInteriorLight culls
## to this layer only.
const HELMET_INTERIOR_LAYER_BIT := 2
## Keep the hold readable. The shoulder takes the coarse turn; the upper arm finishes.
const CONVERTER_SHOULDER_AIM_DEG := 40.0
const CONVERTER_UPPER_AIM_DEG := 50.0
const CONVERTER_AIM_MIN_DIST := 0.08

const _HOLD_BONES: PackedStringArray = [
	"Shoulder.L", "UpperArm.L", "Forearm.L", "Hand.L",
	"Shoulder.R", "UpperArm.R", "Forearm.R", "Hand.R",
]
## Full suit meshes stay on the rig as shadows only. Camera copies keep arm triangles.
const _SHADOW_BODY_MESHES: PackedStringArray = [
	"SuitHard", "SuitSoft", "SuitMetal", "SuitRubber",
]
## A vertex counts as arm when this much of its weight sits on the arm bones.
const _ARM_WEIGHT_MIN := 0.5
const _VISOR_BONES: PackedStringArray = [
	"Shoulder.R", "UpperArm.R", "Forearm.R", "Hand.R", "Visor",
]
const _LEAK_MESHES: PackedStringArray = [
	"LeakCore", "LeakFace0", "LeakFace1", "LeakFace2", "LeakFace3",
	"LeakJet", "LeakMist",
	"LeakPulse0", "LeakPulse1", "LeakPulse2", "LeakPulse3", "LeakPulse4",
	"LeakWisp0", "LeakWisp1", "LeakWisp2",
]
const _BODY_CLIPS: PackedStringArray = [
	"jog_forward", "jog_back", "jump", "float", "land", "fall_damage",
	"hold_tool", "hold_item", "visor_down", "visor_up",
]

var _player: CharacterBody3D
var _camera: Camera3D
var _rig: Node3D
var _skeleton: Skeleton3D
var _body_player: AnimationPlayer
var _leak_player: AnimationPlayer
var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _camera_socket: Node3D
var _hand_socket: Node3D
var _tool_socket: Node3D
var _head_bone: int = -1
var _neck_bone: int = -1
var _visor_bone: int = -1
var _shoulder_r_bone: int = -1
var _upper_arm_r_bone: int = -1
var _pitch: float = 0.0
var _look_yaw: float = 0.0
var _look_yaw_set: bool = false
var _helmet_yaw: float = 0.0
var _helmet_pitch: float = 0.0
var _helmet_lag_ready: bool = false
var _lag_process_frame: int = -1
var _neck_anim_pos: Vector3 = Vector3.ZERO
var _neck_anim_rot: Quaternion = Quaternion.IDENTITY
var _neck_anim_scale: Vector3 = Vector3.ONE
var _head_anim_pos: Vector3 = Vector3.ZERO
var _head_anim_rot: Quaternion = Quaternion.IDENTITY
var _head_anim_scale: Vector3 = Vector3.ONE
var _helmet_anim_cached: bool = false
var _holding_item: bool = false
var _sunshade_down: bool = false
## 0 parked up, 1 fully down. During visor_down / visor_up this follows clip progress.
var _sunshade_amount: float = 0.0
var _visor_busy: bool = false
## visor_down or visor_up while that clip time is running. Empty when parked.
## Clip time owns this lifetime. The one-shot active flag does not.
var _visor_slide_clip: String = ""
var _visor_slide_elapsed: float = 0.0
## Latched on a successful H toggle. Stays set until that visor clip time finishes.
## A missing length or an idle one-shot does not clear it.
var _visor_h_locked: bool = false
var _visor_shade: MeshInstance3D
var _visor_up_rot: Quaternion = Quaternion.IDENTITY
var _visor_down_rot: Quaternion = Quaternion.IDENTITY
var _visor_poses_ready: bool = false
var _jump_latched: bool = false
var _land_latched: bool = false
var _land_fall_damage: bool = false
var _leak_active: bool = false
var _gas_sound_on: bool = false
var _ready_ok: bool = false
var _stats: Node
var _logged: Dictionary = {}
var _crack_light: MeshInstance3D
var _crack_heavy: MeshInstance3D
var _leak_nodes: Array[MeshInstance3D] = []
var _clip_len: Dictionary = {}
var _helmet_lamp: SpotLight3D
var _lamp_mounted: bool = false
var _lamp_mount_blocked: bool = false
var _interior_lamp: OmniLight3D
var _interior_lamp_mounted: bool = false
var _interior_layers_ready: bool = false
var _camera_arm_meshes: Array[MeshInstance3D] = []
var _camera_arm_split_done: bool = false
var _converter_aim_valid: bool = false
var _converter_aim_point: Vector3 = Vector3.ZERO
var _voxel_interactor: Node
var _muzzle_tip: Node3D


func _ready() -> void:
	process_physics_priority = 50
	_player = get_parent() as CharacterBody3D
	if _player == null:
		_log_once("parent", "SuitDriver: parent is not the player CharacterBody3D.")
		return
	_camera = _player.get_node_or_null(^"Head/Camera3D") as Camera3D
	if _camera == null:
		_log_once("camera", "SuitDriver: Head/Camera3D is missing, so the visor camera cannot follow CameraSocket.")
	_load_suit()


func set_pitch(pitch: float) -> void:
	_pitch = pitch


## Live mouse look. Yaw is the body yaw; pitch is the clamped camera pitch.
func set_look(yaw: float, pitch: float) -> void:
	_look_yaw = yaw
	_look_yaw_set = true
	_pitch = pitch


func set_hold_item(holding_item: bool) -> void:
	_holding_item = holding_item
	if holding_item:
		_converter_aim_valid = false
	if _tree != null:
		_tree.set("parameters/hold_pick/blend_amount", 1.0 if holding_item else 0.0)


## Crosshair point from the physics-tick aim hit. SuitDriver does not cast a ray.
func set_converter_aim(point: Vector3, valid: bool) -> void:
	_converter_aim_point = point
	_converter_aim_valid = valid


func is_sunshade_down() -> bool:
	return sunshade_amount() >= 0.999


## 0 while the shade is parked up, 1 while it is fully down. Slides follow clip progress.
func sunshade_amount() -> float:
	_refresh_sunshade_amount()
	return _sunshade_amount


func is_visor_busy() -> bool:
	return _visor_slide_running()


func tool_socket() -> Node3D:
	return _tool_socket


func hand_socket() -> Node3D:
	return _hand_socket


## CameraSocket rides the lagged helmet. The camera copies only its position.
func camera_socket() -> Node3D:
	return _camera_socket


func notify_jump() -> void:
	_jump_latched = true
	_land_latched = false


func notify_land(fall_damage: bool) -> void:
	_land_latched = true
	_land_fall_damage = fall_damage
	_jump_latched = false
	if fall_damage:
		_log_hard_land_missing()


## True from a damaging land latch until the fall_damage clip finishes.
## The player locks WASD, jump, and fly vertical while this is true.
func is_fall_damage_playing() -> bool:
	if _land_latched and _land_fall_damage:
		return true
	if _playback == null:
		return false
	if String(_playback.get_current_node()) != "fall_damage":
		return false
	return not _clip_finished("fall_damage")


func hard_land_locked() -> bool:
	return is_fall_damage_playing()


## Snap the lagged helmet onto the live look. Used when fall_damage ends.
func snap_helmet_lag() -> void:
	_snap_helmet_lag()


## Called from the player physics tick after move_and_slide so pose matches this frame.
func drive_physics(_delta: float, flying: bool) -> void:
	if not _ready_ok:
		return
	_update_integrity()
	_update_locomotion(flying)


## Live look follow. advance_lag is true on the render frame only, so the
## 0.10 s helmet catch-up is not applied twice when physics also follows.
func drive_look(delta: float, advance_lag: bool) -> void:
	if not _ready_ok:
		return
	# Adopt the ending hard-land look before live follow, so the view does not
	# pop back to the pre-fall pitch when the visor camera releases.
	_sync_player_hard_land_look()
	if advance_lag:
		_advance_helmet_lag(delta)
	_restore_helmet_anim_pose()
	# fall_damage owns Neck and Head. Ordinary play still nods the lagged helmet.
	if is_fall_damage_playing():
		_force_skeleton_update()
	else:
		_apply_helmet_look()
	_follow_camera()


func _process(delta: float) -> void:
	if not _ready_ok:
		return
	# Glare reads the fade on the sky render frame. Keep amount current this frame.
	_update_sunshade_view()
	drive_look(delta, true)


func _physics_process(delta: float) -> void:
	if not _lamp_mounted and not _lamp_mount_blocked:
		_try_mount_helmet_light()
	if not _interior_lamp_mounted:
		_try_mount_helmet_interior_light()
	if not _ready_ok:
		return
	_advance_visor_slide(delta)
	_refresh_visor_busy()
	_finish_visor_slide_if_clip_done()
	_update_sunshade_view()
	# Snap the parked Visor pose only after the clip time has finished.
	if not _visor_slide_running():
		_apply_held_visor()
	_cache_helmet_anim_pose()
	drive_look(0.0, false)
	# hold_tool is already on the skeleton. Aim after that, then redraw the beam
	# from the live muzzle. Pause while visor_down, visor_up, or the slide owns the arm.
	_apply_converter_aim()
	_refresh_beam_after_aim()


## Player builds HelmetLight, then hands it here so the lamp can ride the helmet.
func mount_helmet_light(lamp: SpotLight3D) -> bool:
	if lamp != null:
		_helmet_lamp = lamp
	return _try_mount_helmet_light()


func _try_mount_helmet_light() -> bool:
	if _lamp_mounted:
		return true
	if _lamp_mount_blocked:
		return false
	if _helmet_lamp == null or not is_instance_valid(_helmet_lamp):
		_helmet_lamp = _find_player_helmet_light()
	if _helmet_lamp == null:
		return false
	if _rig == null or _skeleton == null:
		return false
	if _head_bone < 0:
		_log_once("lamp_head_bone", "SuitDriver: Head bone is missing, so HelmetLight cannot ride the helmet.")
		_lamp_mount_blocked = true
		return false
	var ring := _find_mesh(["HelmetRing"])
	if ring == null:
		_log_once("lamp_helmet_ring", "SuitDriver: HelmetRing is missing, so HelmetLight cannot sit on the helmet.")
		_lamp_mount_blocked = true
		return false
	if _camera_socket == null:
		_log_once("lamp_camera_socket", "SuitDriver: CameraSocket is missing, so HelmetLight cannot follow the helmet look.")
		_lamp_mount_blocked = true
		return false
	if _helmet_lamp.get_parent() != _camera_socket:
		if _helmet_lamp.get_parent() != null:
			_helmet_lamp.reparent(_camera_socket, false)
		else:
			_camera_socket.add_child(_helmet_lamp)
	# Identity rotation: SpotLight3D shines down -Z, matching CameraSocket / helmet look.
	_helmet_lamp.transform = Transform3D(Basis.IDENTITY, HELMET_LAMP_OFFSET)
	_lamp_mounted = true
	return true


## Player builds HelmetInteriorLight. Parent it to the camera so it stays at the eye.
func mount_helmet_interior_light(lamp: OmniLight3D) -> bool:
	if lamp != null:
		_interior_lamp = lamp
	return _try_mount_helmet_interior_light()


func _try_mount_helmet_interior_light() -> bool:
	if _interior_lamp_mounted:
		return true
	if _interior_lamp == null or not is_instance_valid(_interior_lamp):
		_interior_lamp = _find_player_helmet_interior_light()
	if _interior_lamp == null:
		# Player _ready runs after this child. Stay quiet until the lamp exists.
		return false
	if _camera == null and _player != null:
		_camera = _player.get_node_or_null(^"Head/Camera3D") as Camera3D
	if _camera == null:
		_log_once("interior_camera", "SuitDriver: Head/Camera3D is missing, so HelmetInteriorLight cannot sit at the helmet eye.")
		return false
	if _interior_lamp.get_parent() != _camera:
		if _interior_lamp.get_parent() != null:
			_interior_lamp.reparent(_camera, false)
		else:
			_camera.add_child(_interior_lamp)
	if _interior_lamp.get_parent() != _camera:
		_log_once("interior_mount", "SuitDriver: HelmetInteriorLight cannot mount on Head/Camera3D, so the interior lamp is not at the helmet eye.")
		return false
	_interior_lamp.transform = Transform3D.IDENTITY
	_interior_lamp.visible = true
	_interior_lamp.light_cull_mask = HELMET_INTERIOR_LAYER_BIT
	_interior_lamp_mounted = true
	if not _interior_layers_ready:
		_mark_helmet_interior_layers()
	if _rig == null:
		_log_once("interior_rig", "SuitDriver: suit rig is missing, so HelmetInteriorLight has no interior meshes to light.")
	return true


func _find_player_helmet_interior_light() -> OmniLight3D:
	if _player == null:
		return null
	if _player.has_method(&"helmet_interior_light"):
		var handed := _player.call(&"helmet_interior_light") as OmniLight3D
		if handed != null:
			return handed
	var found := _player.find_child("HelmetInteriorLight", true, false)
	return found as OmniLight3D


func _find_player_helmet_light() -> SpotLight3D:
	if _player == null:
		return null
	if _player.has_method(&"helmet_light"):
		var handed := _player.call(&"helmet_light") as SpotLight3D
		if handed != null:
			return handed
	var found := _player.find_child("HelmetLight", true, false)
	return found as SpotLight3D


func try_toggle_sunshade() -> void:
	# Hold H for the full visor clip time. Key repeat never reaches here:
	# the player uses is_action_pressed, which ignores echo. A fast second
	# press does reach here and must wait on this latch.
	if not _ready_ok or _visor_h_locked or not _visor_slide_clip.is_empty() or _visor_slide_running():
		return
	if _player == null or not bool(_player.get("alive")):
		return
	if _player.has_method(&"is_input_locked") and bool(_player.call(&"is_input_locked")):
		return
	_visor_h_locked = true
	if _sunshade_down:
		_fire_visor("visor_up")
		_sunshade_down = false
		_begin_visor_slide("visor_up")
	else:
		_fire_visor("visor_down")
		_sunshade_down = true
		_begin_visor_slide("visor_down")
	_update_sunshade_view()


func _load_suit() -> void:
	# Game glbs are read at runtime. This project does not keep imported PackedScenes for them.
	if not FileAccess.file_exists(SUIT_SCENE):
		_log_once("missing_glb", "SuitDriver: missing suit scene %s." % SUIT_SCENE)
		return
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_file(SUIT_SCENE, state)
	if err != OK:
		_log_once("load_glb", "SuitDriver: failed to read %s (%s)." % [SUIT_SCENE, error_string(err)])
		return
	var generated := gltf.generate_scene(state)
	_rig = generated as Node3D
	if _rig == null:
		if generated is Node:
			(generated as Node).free()
		_log_once("instance_glb", "SuitDriver: %s did not instance a Node3D." % SUIT_SCENE)
		return
	_rig.name = "SuitRig"
	add_child(_rig)
	_skeleton = _find_skeleton(_rig)
	if _skeleton == null:
		_log_once("skeleton", "SuitDriver: suit rig has no Skeleton3D.")
		return
	_head_bone = _find_bone(["Head"])
	_neck_bone = _find_bone(["Neck"])
	_visor_bone = _find_bone(["Visor"])
	_shoulder_r_bone = _find_bone(["Shoulder.R", "Shoulder_R"])
	_upper_arm_r_bone = _find_bone(["UpperArm.R", "UpperArm_R"])
	if _head_bone < 0:
		_log_once("head_bone", "SuitDriver: skeleton has no Head bone.")
	if _neck_bone < 0:
		_log_once("neck_bone", "SuitDriver: skeleton has no Neck bone, so the helmet cannot nod from the neck.")
	if _visor_bone < 0:
		_log_once("visor_bone", "SuitDriver: skeleton has no Visor bone.")
	if _shoulder_r_bone < 0:
		_log_once("shoulder_r_bone", "SuitDriver: skeleton has no Shoulder.R bone, so the converter cannot aim at the crosshair.")
	if _upper_arm_r_bone < 0:
		_log_once("upper_arm_r_bone", "SuitDriver: skeleton has no UpperArm.R bone, so the converter cannot aim at the crosshair.")
	_camera_socket = _find_named(_rig, ["CameraSocket"])
	_hand_socket = _find_named(_rig, ["HandSocket.R", "HandSocket_R"])
	_tool_socket = _find_named(_rig, ["ToolSocket.R", "ToolSocket_R"])
	if _camera_socket == null:
		_log_once("camera_socket", "SuitDriver: CameraSocket was not found on the suit rig.")
	if _hand_socket == null:
		_log_once("hand_socket", "SuitDriver: HandSocket.R / HandSocket_R was not found on the suit rig.")
	if _tool_socket == null:
		_log_once("tool_socket", "SuitDriver: ToolSocket.R / ToolSocket_R was not found on the suit rig.")
	_body_player = _find_animation_player(_rig)
	if _body_player == null:
		_log_once("anim_player", "SuitDriver: suit rig has no AnimationPlayer.")
		return
	_prepare_meshes()
	_cache_visor_end_poses()
	_ensure_rest_clip()
	_setup_leak_player()
	_setup_animation_tree()
	_snap_shade_up()
	# survival_stats may not be in the tree yet. The physics tick reads integrity.
	_ready_ok = _tree != null and _playback != null
	if _ready_ok:
		_snap_helmet_lag()
		_cache_helmet_anim_pose()
		drive_look(0.0, false)
	_try_mount_helmet_light()
	_try_mount_helmet_interior_light()


func _prepare_meshes() -> void:
	_walk_geometry(_rig)
	_crack_light = _find_mesh(["CrackLight"])
	_crack_heavy = _find_mesh(["CrackHeavy"])
	if _crack_light == null:
		_log_once("crack_light", "SuitDriver: CrackLight mesh is missing.")
	if _crack_heavy == null:
		_log_once("crack_heavy", "SuitDriver: CrackHeavy mesh is missing.")
	_leak_nodes.clear()
	for leak_name in _LEAK_MESHES:
		var leak := _find_mesh([leak_name])
		if leak == null:
			_log_once("leak_" + leak_name, "SuitDriver: leak mesh %s is missing." % leak_name)
			continue
		_leak_nodes.append(leak)
	_make_glass_see_through()
	_make_crack_see_through(_crack_light, "crack_light")
	_make_crack_see_through(_crack_heavy, "crack_heavy")
	_set_mesh_visible(_crack_light, false)
	_set_mesh_visible(_crack_heavy, false)
	_set_leaks_visible(false)
	var ring := _find_mesh(["HelmetRing"])
	var floor_mesh := _find_mesh(["HelmetFloor"])
	_visor_shade = _find_mesh(["VisorShade"])
	if ring != null:
		ring.visible = true
		# Keep the outer helmet shell. Interior rim stays as the visor frame.
		_set_mesh_cull(ring, BaseMaterial3D.CULL_BACK, "helmet_ring")
	if floor_mesh != null:
		floor_mesh.visible = true
		# Hide the black top the interior camera sees. The plane still exists for the collar.
		_set_mesh_cull(floor_mesh, BaseMaterial3D.CULL_FRONT, "helmet_floor")
	if ring == null:
		_log_once("helmet_ring", "SuitDriver: HelmetRing mesh is missing.")
	if floor_mesh == null:
		_log_once("helmet_floor", "SuitDriver: HelmetFloor mesh is missing.")
	if _visor_shade == null:
		_log_once("visor_shade", "SuitDriver: VisorShade mesh is missing.")
	_make_shade_write_depth()
	_mark_helmet_interior_layers()
	# Parked up at load. Hide until visor_down starts. Do not paint or override the gold VisorShade.
	_set_visor_shade_visible(false)
	_warn_if_visor_capped()
	# Once at suit load. Camera draws helmet and arms. Full body stays shadows only.
	_split_camera_arms()
	# Walk again after the split so shadows-only bodies and camera-only arm copies keep those settings.
	_walk_geometry(_rig)


## HelmetRing and HelmetFloor face the eye. VisorGlass, cracks, and VisorShade
## stay on the default layer so the interior lamp cannot light them or the world.
func _mark_helmet_interior_layers() -> void:
	if _rig == null:
		return
	var marked := 0
	for mesh_name in ["HelmetRing", "HelmetFloor"]:
		var mesh := _find_mesh([mesh_name])
		if mesh == null:
			_log_once(
				"interior_layer_" + mesh_name,
				"SuitDriver: %s is missing, so HelmetInteriorLight cannot light that interior mesh." % mesh_name
			)
			continue
		mesh.layers = mesh.layers | HELMET_INTERIOR_LAYER_BIT
		marked += 1
	_interior_layers_ready = marked > 0
	if marked <= 0:
		_log_once(
			"interior_layers",
			"SuitDriver: no helmet interior mesh could take the interior lamp layer, so HelmetInteriorLight has nothing to light."
		)


func _walk_geometry(node: Node) -> void:
	if node is GeometryInstance3D:
		var geom := node as GeometryInstance3D
		if _is_camera_arm_mesh(geom):
			# Full body already casts. Arm copies stay camera-only so the arms do not double-shadow.
			geom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif geom.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			# Torso and legs stay hidden from the camera and still cast.
			pass
		else:
			geom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for child in node.get_children():
		_walk_geometry(child)


## Load-time only. Hide the joined suit body from the camera, keep its shadows,
## and add skinned arm copies so a downward look does not show chest or legs.
func _split_camera_arms() -> void:
	if _camera_arm_split_done:
		return
	_camera_arm_split_done = true
	_camera_arm_meshes.clear()
	if _rig == null or _skeleton == null:
		_log_once(
			"arm_split_rig",
			"SuitDriver: suit rig or skeleton is missing, so the camera arm split cannot run."
		)
		return
	var missing_arms: PackedStringArray = PackedStringArray()
	for bone_name in _HOLD_BONES:
		if _find_bone([bone_name]) < 0:
			missing_arms.append(bone_name)
	if missing_arms.size() == _HOLD_BONES.size():
		_log_once(
			"arm_split_bones",
			"SuitDriver: skeleton has no Shoulder, UpperArm, Forearm, or Hand bones, so the camera arm split cannot keep the arms."
		)
		return
	if not missing_arms.is_empty():
		_log_once(
			"arm_split_bones_partial",
			"SuitDriver: skeleton is missing arm bones %s, so those arm triangles cannot stay on the camera." % ", ".join(missing_arms)
		)
	for mesh_name in _SHADOW_BODY_MESHES:
		_split_one_body_mesh(mesh_name)


func _split_one_body_mesh(mesh_name: String) -> void:
	var source := _find_mesh([mesh_name])
	if source == null:
		_log_once(
			"arm_split_missing_" + mesh_name,
			"SuitDriver: %s is missing, so that suit body mesh cannot become shadows only." % mesh_name
		)
		return
	if source.mesh == null:
		_log_once(
			"arm_split_mesh_" + mesh_name,
			"SuitDriver: %s has no mesh, so the camera arm split cannot read its triangles." % mesh_name
		)
		return
	var arm_ids := _arm_weight_ids(source)
	if arm_ids.is_empty():
		_log_once(
			"arm_split_weights_" + mesh_name,
			"SuitDriver: %s has no skin binds for Shoulder, UpperArm, Forearm, or Hand, so the camera arm split cannot keep those triangles." % mesh_name
		)
		return
	var built := _arm_mesh_from(source, arm_ids)
	if built.is_empty():
		return
	if not bool(built.get("ok", false)):
		return
	var arm_mesh := built.get("mesh") as ArrayMesh
	var kept := int(built.get("triangles", 0))
	if arm_mesh == null or kept <= 0:
		if mesh_name == "SuitRubber":
			# Feet only. Hide from the camera and keep the shadows.
			source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			return
		_log_once(
			"arm_split_empty_" + mesh_name,
			"SuitDriver: %s kept no arm triangles, so that mesh stays on the camera." % mesh_name
		)
		return
	# Full body still casts the sun and gas-giant shadows.
	source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var copy := MeshInstance3D.new()
	copy.name = mesh_name + "Arms"
	copy.mesh = arm_mesh
	copy.skin = source.skin
	copy.skeleton = source.skeleton
	copy.transform = source.transform
	copy.layers = source.layers
	copy.visible = true
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_copy_mesh_materials(source, copy)
	var parent := source.get_parent()
	if parent == null:
		parent = _rig
	parent.add_child(copy)
	# Skeleton path is relative to the MeshInstance3D. Reapply after the copy is in the tree.
	copy.skeleton = source.skeleton
	copy.skin = source.skin
	_camera_arm_meshes.append(copy)


func _arm_weight_ids(mesh_instance: MeshInstance3D) -> Dictionary:
	var ids := {}
	if mesh_instance == null:
		return ids
	var skin := mesh_instance.skin
	if skin != null:
		for bind_i in skin.get_bind_count():
			var bone_name := String(skin.get_bind_name(bind_i))
			if bone_name.is_empty() and _skeleton != null:
				var bone_i := skin.get_bind_bone(bind_i)
				if bone_i >= 0 and bone_i < _skeleton.get_bone_count():
					bone_name = _skeleton.get_bone_name(bone_i)
			if _is_arm_bone_name(bone_name):
				ids[bind_i] = true
		if not ids.is_empty():
			return ids
		_log_once(
			"arm_split_skin_binds_" + mesh_instance.name,
			"SuitDriver: %s Skin has no Shoulder, UpperArm, Forearm, or Hand bind names, so the camera arm split will try skeleton bone indices." % mesh_instance.name
		)
	if skin == null:
		_log_once(
			"arm_split_skin_" + mesh_instance.name,
			"SuitDriver: %s has no Skin, so the camera arm split will treat bone indices as skeleton bones." % mesh_instance.name
		)
	if _skeleton == null:
		return ids
	for bone_name in _HOLD_BONES:
		var bone_i := _find_bone([bone_name])
		if bone_i >= 0:
			ids[bone_i] = true
	return ids


func _is_arm_bone_name(bone_name: String) -> bool:
	if bone_name.is_empty():
		return false
	var swapped := bone_name.replace(".", "_")
	for arm_name in _HOLD_BONES:
		if bone_name == arm_name or swapped == String(arm_name).replace(".", "_"):
			return true
	return false


func _arm_mesh_from(source: MeshInstance3D, arm_ids: Dictionary) -> Dictionary:
	var result := {"ok": false, "mesh": null, "triangles": 0}
	if source == null or source.mesh == null:
		return result
	var mesh := source.mesh
	var out := ArrayMesh.new()
	var kept_total := 0
	var surfaces := mesh.get_surface_count()
	if surfaces <= 0:
		_log_once(
			"arm_split_surfaces_" + source.name,
			"SuitDriver: %s has no surfaces, so the camera arm split cannot keep arm triangles." % source.name
		)
		return result
	for surface_i in surfaces:
		var arrays := mesh.surface_get_arrays(surface_i)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
			_log_once(
				"arm_split_arrays_" + source.name,
				"SuitDriver: %s surface %d has no vertices, so the camera arm split cannot read that surface." % [source.name, surface_i]
			)
			return result
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones := _packed_ints(arrays[Mesh.ARRAY_BONES])
		var weights := _packed_floats(arrays[Mesh.ARRAY_WEIGHTS])
		if bones.is_empty() or weights.is_empty():
			_log_once(
				"arm_split_skin_weights_" + source.name,
				"SuitDriver: %s surface %d has no skin weights, so the camera arm split cannot keep arm triangles." % [source.name, surface_i]
			)
			return result
		var bones_per := _bones_per_vertex(mesh, surface_i, verts.size(), bones.size(), weights.size())
		if bones_per <= 0:
			_log_once(
				"arm_split_skin_stride_" + source.name,
				"SuitDriver: %s surface %d skin weights do not match the vertex count, so the camera arm split cannot keep arm triangles." % [source.name, surface_i]
			)
			return result
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices = PackedInt32Array()
			for v in verts.size():
				indices.append(v)
		var kept := PackedInt32Array()
		var tri_count := indices.size() / 3
		for t in tri_count:
			var i0 := indices[t * 3]
			var i1 := indices[t * 3 + 1]
			var i2 := indices[t * 3 + 2]
			if i0 < 0 or i1 < 0 or i2 < 0:
				continue
			if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
				continue
			if (
				_vertex_is_arm(bones, weights, i0, bones_per, arm_ids)
				and _vertex_is_arm(bones, weights, i1, bones_per, arm_ids)
				and _vertex_is_arm(bones, weights, i2, bones_per, arm_ids)
			):
				kept.append(i0)
				kept.append(i1)
				kept.append(i2)
		if kept.is_empty():
			continue
		var filtered := arrays.duplicate()
		filtered[Mesh.ARRAY_INDEX] = kept
		var blend := mesh.surface_get_blend_shape_arrays(surface_i)
		var flags := 0
		if bones_per == 8:
			flags = Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, filtered, blend, {}, flags)
		var mat := source.get_active_material(surface_i)
		if mat == null:
			mat = mesh.surface_get_material(surface_i)
		if mat != null:
			out.surface_set_material(out.get_surface_count() - 1, mat)
		kept_total += kept.size() / 3
	result["ok"] = true
	result["mesh"] = out if kept_total > 0 else null
	result["triangles"] = kept_total
	return result


func _bones_per_vertex(mesh: Mesh, surface_i: int, vert_count: int, bone_count: int, weight_count: int) -> int:
	if vert_count <= 0:
		return 0
	if bone_count == vert_count * 8 and weight_count == vert_count * 8:
		return 8
	if bone_count == vert_count * 4 and weight_count == vert_count * 4:
		return 4
	if mesh != null and (mesh.surface_get_format(surface_i) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0:
		if bone_count >= vert_count * 8 and weight_count >= vert_count * 8:
			return 8
	return 0


func _vertex_is_arm(
	bones: PackedInt32Array,
	weights: PackedFloat32Array,
	vert_i: int,
	bones_per: int,
	arm_ids: Dictionary
) -> bool:
	var base := vert_i * bones_per
	if base < 0 or base + bones_per > bones.size() or base + bones_per > weights.size():
		return false
	var arm_w := 0.0
	var best_w := -1.0
	var best_b := -1
	for k in bones_per:
		var w := weights[base + k]
		var b := bones[base + k]
		if w > best_w:
			best_w = w
			best_b = b
		if arm_ids.has(b):
			arm_w += w
	if arm_w >= _ARM_WEIGHT_MIN:
		return true
	return arm_ids.has(best_b) and best_w > 0.0


func _packed_ints(value: Variant) -> PackedInt32Array:
	if value is PackedInt32Array:
		return value
	var out := PackedInt32Array()
	if value is PackedByteArray:
		var bytes := value as PackedByteArray
		for b in bytes:
			out.append(int(b))
		return out
	if value is Array:
		for item in value:
			out.append(int(item))
	return out


func _packed_floats(value: Variant) -> PackedFloat32Array:
	if value is PackedFloat32Array:
		return value
	var out := PackedFloat32Array()
	if value is Array:
		for item in value:
			out.append(float(item))
	return out


func _copy_mesh_materials(source: MeshInstance3D, copy: MeshInstance3D) -> void:
	if source == null or copy == null:
		return
	if source.material_override != null:
		copy.material_override = source.material_override
	var surfaces := 1
	if source.mesh != null:
		surfaces = source.mesh.get_surface_count()
	for i in surfaces:
		var override_mat := source.get_surface_override_material(i)
		if override_mat != null:
			copy.set_surface_override_material(i, override_mat)


func _is_camera_arm_mesh(geom: GeometryInstance3D) -> bool:
	if geom == null:
		return false
	for arm_mesh in _camera_arm_meshes:
		if arm_mesh == geom:
			return true
	return String(geom.name).ends_with("Arms") and String(geom.name).begins_with("Suit")


func _make_glass_see_through() -> void:
	var glass := _find_mesh(["VisorGlass"])
	if glass == null:
		_log_once("visor_glass", "SuitDriver: VisorGlass mesh is missing.")
		return
	glass.visible = true
	var source := glass.get_active_material(0)
	if source == null:
		_log_once("visor_glass_mat", "SuitDriver: VisorGlass has no material to make see-through.")
		return
	var copy := source.duplicate()
	if copy is BaseMaterial3D:
		var mat := copy as BaseMaterial3D
		# Keep the imported normal, roughness, and specular maps so lights still catch the pane.
		# The interior camera sees the back of VisorGlass. Draw both sides and blend alpha so
		# the world stays visible. Write depth in the transparent pass so later dust and motes
		# cannot paint the glass. Keep this pane at VISOR_PANE_RENDER_PRIORITY so the overlay
		# and motes draw after it. Alpha stays below the depth-prepass cut, so the opaque depth
		# texture the dust shader reads still sees the world through the visor.
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		mat.render_priority = VISOR_PANE_RENDER_PRIORITY
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var albedo := mat.albedo_color
		albedo.a = GLASS_ALPHA
		mat.albedo_color = albedo
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_apply_surface_material(glass, mat)
		if mat.render_priority != VISOR_PANE_RENDER_PRIORITY:
			_log_once(
				"visor_glass_priority",
				"SuitDriver: VisorGlass render_priority is %d, not %d, so dust may still draw before the glass."
				% [mat.render_priority, VISOR_PANE_RENDER_PRIORITY]
			)
		return
	_log_once("visor_glass_type", "SuitDriver: VisorGlass material is not BaseMaterial3D, so alpha was not opened.")


func _set_mesh_cull(mesh: MeshInstance3D, cull: BaseMaterial3D.CullMode, key: String) -> void:
	if mesh == null:
		return
	var source := mesh.get_active_material(0)
	if source == null:
		_log_once(key + "_mat", "SuitDriver: %s has no material to set helmet cull." % mesh.name)
		return
	var copy := source.duplicate()
	if copy is BaseMaterial3D:
		var mat := copy as BaseMaterial3D
		mat.cull_mode = cull
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_apply_surface_material(mesh, mat)
		return
	_log_once(key + "_mat_type", "SuitDriver: %s material is not BaseMaterial3D, so helmet cull was not set." % mesh.name)


func _apply_surface_material(mesh: MeshInstance3D, mat: Material) -> void:
	if mesh == null or mat == null:
		return
	var surfaces := 1
	if mesh.mesh != null:
		surfaces = mesh.mesh.get_surface_count()
	if surfaces <= 0:
		mesh.set_surface_override_material(0, mat)
		return
	for i in surfaces:
		mesh.set_surface_override_material(i, mat)


func _warn_if_visor_capped() -> void:
	# Load-time only. HelmetRing currently carries near cap faces across the visor hole.
	if _camera_socket == null:
		return
	var ring := _find_mesh(["HelmetRing"])
	var glass := _find_mesh(["VisorGlass"])
	if ring == null or glass == null:
		return
	var origin := _camera_socket.global_transform.origin
	var direction := -_camera_socket.global_transform.basis.z
	if direction.length_squared() < 0.000001:
		return
	direction = direction.normalized()
	var ring_hit := _ray_mesh_distance(ring, origin, direction)
	var glass_hit := _ray_mesh_distance(glass, origin, direction)
	if ring_hit < 0.0:
		return
	if glass_hit < 0.0 or ring_hit + 0.001 < glass_hit:
		_log_once(
			"visor_capped",
			"SuitDriver: HelmetRing is in front of VisorGlass on the interior look ray, so the visor opening may still be capped."
		)


func _ray_mesh_distance(mesh_instance: MeshInstance3D, origin: Vector3, direction: Vector3) -> float:
	if mesh_instance == null or mesh_instance.mesh == null:
		return -1.0
	var mesh := mesh_instance.mesh
	var xform := mesh_instance.global_transform
	var best := -1.0
	for surface_i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface_i)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			var tri_count := verts.size() / 3
			for t in tri_count:
				var hit := _ray_triangle_distance(
					origin,
					direction,
					xform * verts[t * 3],
					xform * verts[t * 3 + 1],
					xform * verts[t * 3 + 2]
				)
				if hit >= 0.0 and (best < 0.0 or hit < best):
					best = hit
			continue
		var index_count := indices.size() - (indices.size() % 3)
		var i := 0
		while i < index_count:
			var i0 := indices[i]
			var i1 := indices[i + 1]
			var i2 := indices[i + 2]
			if i0 < verts.size() and i1 < verts.size() and i2 < verts.size():
				var hit := _ray_triangle_distance(
					origin,
					direction,
					xform * verts[i0],
					xform * verts[i1],
					xform * verts[i2]
				)
				if hit >= 0.0 and (best < 0.0 or hit < best):
					best = hit
			i += 3
	return best


func _ray_triangle_distance(origin: Vector3, direction: Vector3, p0: Vector3, p1: Vector3, p2: Vector3) -> float:
	var e1 := p1 - p0
	var e2 := p2 - p0
	var pvec := direction.cross(e2)
	var det := e1.dot(pvec)
	if absf(det) < 0.0000001:
		return -1.0
	var inv := 1.0 / det
	var tvec := origin - p0
	var u := tvec.dot(pvec) * inv
	if u < 0.0 or u > 1.0:
		return -1.0
	var qvec := tvec.cross(e1)
	var v := direction.dot(qvec) * inv
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var t := e2.dot(qvec) * inv
	if t <= 0.0001:
		return -1.0
	return t


func _make_crack_see_through(mesh: MeshInstance3D, key: String) -> void:
	if mesh == null:
		return
	var source := mesh.get_active_material(0)
	if source == null:
		_log_once(key + "_mat", "SuitDriver: %s has no material to make see-through." % mesh.name)
		return
	var copy := source.duplicate()
	if copy is BaseMaterial3D:
		var mat := copy as BaseMaterial3D
		# Keep the imported crack normal map so lights still catch the crack.
		# The interior camera sees the back of the crack pane. Draw both sides and blend alpha
		# so the world stays visible. Write depth in the transparent pass so later dust and motes
		# cannot paint the glass. Keep this pane at VISOR_PANE_RENDER_PRIORITY so the overlay
		# and motes draw after it.
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		mat.render_priority = VISOR_PANE_RENDER_PRIORITY
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var albedo := mat.albedo_color
		albedo.a = GLASS_ALPHA
		mat.albedo_color = albedo
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_apply_surface_material(mesh, mat)
		if mat.render_priority != VISOR_PANE_RENDER_PRIORITY:
			_log_once(
				key + "_priority",
				"SuitDriver: %s render_priority is %d, not %d, so dust may still draw before the crack pane."
				% [mesh.name, mat.render_priority, VISOR_PANE_RENDER_PRIORITY]
			)
		return
	_log_once(key + "_mat_type", "SuitDriver: %s material is not BaseMaterial3D, so alpha was not opened." % mesh.name)


## Keep the art gold VisorShade. Only let the pane write depth so later dust and
## motes cannot paint the lowered shade. Keep the pane at VISOR_PANE_RENDER_PRIORITY
## so the overlay and motes draw after it. Do not paint a new tint or open a new alpha.
func _make_shade_write_depth() -> void:
	if _visor_shade == null or not is_instance_valid(_visor_shade):
		return
	var source := _visor_shade.get_active_material(0)
	if source == null:
		_log_once("visor_shade_mat", "SuitDriver: VisorShade has no material to write depth.")
		return
	var copy := source.duplicate()
	if copy is BaseMaterial3D:
		var mat := copy as BaseMaterial3D
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		mat.render_priority = VISOR_PANE_RENDER_PRIORITY
		_apply_surface_material(_visor_shade, mat)
		if mat.render_priority != VISOR_PANE_RENDER_PRIORITY:
			_log_once(
				"visor_shade_priority",
				"SuitDriver: VisorShade render_priority is %d, not %d, so dust may still draw before the shade."
				% [mat.render_priority, VISOR_PANE_RENDER_PRIORITY]
			)
		return
	_log_once(
		"visor_shade_type",
		"SuitDriver: VisorShade material is not BaseMaterial3D, so the shade cannot write depth for dust."
	)


func _cache_visor_end_poses() -> void:
	var up_rot: Variant = _visor_rotation_at_end("visor_up")
	var down_rot: Variant = _visor_rotation_at_end("visor_down")
	if up_rot is Quaternion:
		_visor_up_rot = up_rot
	else:
		_log_once("visor_up_pose", "SuitDriver: visor_up has no Visor rotation to snap the shade up.")
		if _visor_bone >= 0:
			_visor_up_rot = _skeleton.get_bone_pose_rotation(_visor_bone)
	if down_rot is Quaternion:
		_visor_down_rot = down_rot
	else:
		_log_once("visor_down_pose", "SuitDriver: visor_down has no Visor rotation for the lowered shade.")
		_visor_down_rot = _visor_up_rot
	_visor_poses_ready = true


func _visor_rotation_at_end(clip: String) -> Variant:
	var anim := _animation_of(_body_player, clip)
	if anim == null:
		_log_once("clip_" + clip, "SuitDriver: body clip %s is missing." % clip)
		return null
	for i in anim.get_track_count():
		if anim.track_get_type(i) != Animation.TYPE_ROTATION_3D:
			continue
		var path := String(anim.track_get_path(i))
		if path.ends_with(":Visor") or path.ends_with(":Visor_"):
			return anim.rotation_track_interpolate(i, _animation_length(anim))
	return null


func _ensure_rest_clip() -> void:
	var reset_anim := _animation_of(_body_player, "RESET")
	if reset_anim != null:
		reset_anim.loop_mode = Animation.LOOP_LINEAR
		_clip_len["RESET"] = reset_anim.length
		return
	if _animation_of(_body_player, "rest") != null:
		return
	var sample := _animation_of(_body_player, "jog_forward")
	if sample == null or _skeleton == null:
		_log_once("rest_clip", "SuitDriver: cannot build a rest clip because jog_forward or the skeleton is missing.")
		return
	var rest := Animation.new()
	rest.length = 0.001
	var prefix := _track_prefix(sample)
	for bone_i in _skeleton.get_bone_count():
		var bone_name := _skeleton.get_bone_name(bone_i)
		var path := NodePath(prefix + bone_name)
		var rot_i := rest.add_track(Animation.TYPE_ROTATION_3D)
		rest.track_set_path(rot_i, path)
		rest.rotation_track_insert_key(rot_i, 0.0, _skeleton.get_bone_rest(bone_i).basis.get_rotation_quaternion())
		var pos_i := rest.add_track(Animation.TYPE_POSITION_3D)
		rest.track_set_path(pos_i, path)
		rest.position_track_insert_key(pos_i, 0.0, _skeleton.get_bone_rest(bone_i).origin)
	var lib := _library_for_new_clip()
	if lib == null:
		_log_once("rest_lib", "SuitDriver: no animation library to hold the rest clip.")
		return
	rest.loop_mode = Animation.LOOP_LINEAR
	lib.add_animation("rest", rest)
	_clip_len["rest"] = rest.length


func _setup_leak_player() -> void:
	var leak_anim := _animation_of(_body_player, "oxygen_leak")
	if leak_anim == null:
		_log_once("oxygen_leak", "SuitDriver: oxygen_leak clip is missing.")
		return
	_leak_player = AnimationPlayer.new()
	_leak_player.name = "LeakPlayer"
	add_child(_leak_player)
	var lib := AnimationLibrary.new()
	var copy := leak_anim.duplicate() as Animation
	copy.loop_mode = Animation.LOOP_LINEAR
	lib.add_animation("oxygen_leak", copy)
	_leak_player.add_animation_library("", lib)
	_leak_player.root_node = _leak_player.get_path_to(_body_player.get_node(_body_player.root_node))
	_clip_len["oxygen_leak"] = copy.length


func _setup_animation_tree() -> void:
	for clip in _BODY_CLIPS:
		var anim := _animation_of(_body_player, clip)
		if anim == null:
			_log_once("clip_" + clip, "SuitDriver: body clip %s is missing." % clip)
		else:
			_clip_len[clip] = _animation_length(anim)
			if clip.begins_with("jog_") or clip == "float" or clip.begins_with("hold_"):
				anim.loop_mode = Animation.LOOP_LINEAR
			else:
				anim.loop_mode = Animation.LOOP_NONE
	_tree = AnimationTree.new()
	_tree.name = "SuitAnimationTree"
	add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_body_player)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_tree.process_physics_priority = 10
	var blend := AnimationNodeBlendTree.new()
	var loco := _make_locomotion_machine()
	blend.add_node("locomotion", loco, Vector2(0, 0))
	var hold_tool := AnimationNodeAnimation.new()
	hold_tool.animation = _resolved_clip("hold_tool")
	blend.add_node("hold_tool", hold_tool, Vector2(0, 120))
	var hold_item := AnimationNodeAnimation.new()
	hold_item.animation = _resolved_clip("hold_item")
	blend.add_node("hold_item", hold_item, Vector2(0, 200))
	var hold_pick := AnimationNodeBlend2.new()
	blend.add_node("hold_pick", hold_pick, Vector2(200, 160))
	var hold_on := AnimationNodeBlend2.new()
	hold_on.filter_enabled = true
	blend.add_node("hold_on", hold_on, Vector2(400, 40))
	var visor_pick := AnimationNodeTransition.new()
	visor_pick.input_count = 2
	visor_pick.xfade_time = 0.0
	visor_pick.set_input_name(0, "visor_down")
	visor_pick.set_input_name(1, "visor_up")
	blend.add_node("visor_pick", visor_pick, Vector2(400, 200))
	var visor_down := AnimationNodeAnimation.new()
	visor_down.animation = _resolved_clip("visor_down")
	blend.add_node("visor_down_anim", visor_down, Vector2(200, 280))
	var visor_up := AnimationNodeAnimation.new()
	visor_up.animation = _resolved_clip("visor_up")
	blend.add_node("visor_up_anim", visor_up, Vector2(200, 340))
	var visor_seek := AnimationNodeTimeSeek.new()
	blend.add_node("visor_seek", visor_seek, Vector2(520, 200))
	var visor := AnimationNodeOneShot.new()
	visor.fadein_time = 0.0
	visor.fadeout_time = 0.0
	visor.filter_enabled = true
	blend.add_node("visor", visor, Vector2(620, 40))
	blend.connect_node("hold_pick", 0, "hold_tool")
	blend.connect_node("hold_pick", 1, "hold_item")
	blend.connect_node("hold_on", 0, "locomotion")
	blend.connect_node("hold_on", 1, "hold_pick")
	blend.connect_node("visor_pick", 0, "visor_down_anim")
	blend.connect_node("visor_pick", 1, "visor_up_anim")
	blend.connect_node("visor_seek", 0, "visor_pick")
	blend.connect_node("visor", 0, "hold_on")
	blend.connect_node("visor", 1, "visor_seek")
	blend.connect_node("output", 0, "visor")
	_tree.tree_root = blend
	_apply_filters(hold_on, _HOLD_BONES)
	_apply_filters(visor, _VISOR_BONES)
	_tree.active = true
	_tree.set("parameters/hold_pick/blend_amount", 0.0)
	_tree.set("parameters/hold_on/blend_amount", 1.0)
	_playback = _tree.get("parameters/locomotion/playback") as AnimationNodeStateMachinePlayback
	if _playback == null:
		_log_once("playback", "SuitDriver: locomotion state machine playback is missing.")
		return
	_playback.start(_rest_state_name())


func _make_locomotion_machine() -> AnimationNodeStateMachine:
	var sm := AnimationNodeStateMachine.new()
	var rest_name := _rest_state_name()
	_add_loco_state(sm, rest_name, rest_name)
	_add_loco_state(sm, "jog_forward", "jog_forward")
	_add_loco_state(sm, "jog_back", "jog_back")
	_add_loco_state(sm, "jump", "jump")
	_add_loco_state(sm, "float", "float")
	_add_loco_state(sm, "land", "land")
	_add_loco_state(sm, "fall_damage", "fall_damage")
	var states: PackedStringArray = [rest_name, "jog_forward", "jog_back", "jump", "float", "land", "fall_damage"]
	for from_name in states:
		for to_name in states:
			if from_name == to_name:
				continue
			var trans := AnimationNodeStateMachineTransition.new()
			trans.xfade_time = 0.08
			trans.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
			sm.add_transition(from_name, to_name, trans)
	return sm


func _add_loco_state(sm: AnimationNodeStateMachine, state_name: String, clip: String) -> void:
	var node := AnimationNodeAnimation.new()
	node.animation = _resolved_clip(clip)
	sm.add_node(state_name, node)


func _rest_state_name() -> String:
	if _animation_of(_body_player, "RESET") != null:
		return "RESET"
	return "rest"


func _apply_filters(node: AnimationNode, bones: PackedStringArray) -> void:
	var sample := _animation_of(_body_player, "jog_forward")
	if sample == null:
		sample = _animation_of(_body_player, "hold_tool")
	if sample == null:
		_log_once("filter_sample", "SuitDriver: no body clip to read bone filter paths.")
		return
	for i in sample.get_track_count():
		var path := sample.track_get_path(i)
		var text := String(path)
		for bone in bones:
			if text.ends_with(":" + bone) or text.ends_with(":" + bone.replace(".", "_")):
				node.set_filter_path(path, true)


func _snap_shade_up() -> void:
	_sunshade_down = false
	_sunshade_amount = 0.0
	_visor_slide_clip = ""
	_visor_slide_elapsed = 0.0
	_visor_h_locked = false
	_apply_held_visor()
	_update_sunshade_view()


func _apply_held_visor() -> void:
	if not _visor_poses_ready or _skeleton == null or _visor_bone < 0:
		return
	var rot := _visor_down_rot if _sunshade_down else _visor_up_rot
	_skeleton.set_bone_pose_rotation(_visor_bone, rot)


func _animation_length(anim: Animation) -> float:
	if anim == null:
		return 0.0
	if anim.length > 0.0:
		return anim.length
	# Runtime glTF can leave Animation.length at 0 even when the keys span the clip.
	var longest := 0.0
	for i in anim.get_track_count():
		var keys := anim.track_get_key_count(i)
		if keys > 0:
			longest = maxf(longest, anim.track_get_key_time(i, keys - 1))
	return longest


func _read_clip_length(clip: String) -> float:
	return _animation_length(_animation_of(_body_player, clip))


func _visor_slide_length() -> float:
	if _visor_slide_clip.is_empty():
		return 0.0
	var length := float(_clip_len.get(_visor_slide_clip, 0.0))
	if length <= 0.0:
		length = _read_clip_length(_visor_slide_clip)
		if length > 0.0:
			_clip_len[_visor_slide_clip] = length
	if length <= 0.0:
		_log_once(
			"visor_slide_len",
			"SuitDriver: %s clip length is missing, so sunshade fade cannot follow the slide." % _visor_slide_clip
		)
	return length


## Clip time owns the slide. A one-shot that reports idle does not end it.
## A missing length fails closed while the clip name is still set, so H stays locked.
func _visor_slide_running() -> bool:
	if _visor_slide_clip.is_empty():
		return false
	var length := _visor_slide_length()
	if length <= 0.0:
		return true
	return _visor_slide_elapsed < length


func _refresh_visor_busy() -> void:
	_visor_busy = _visor_slide_running()


func _fire_visor(clip: String) -> void:
	if _tree == null:
		_log_once(
			"visor_fire_tree",
			"SuitDriver: animation tree is missing, so the visor one-shot cannot fire."
		)
		return
	# Every H toggle restarts the chosen clip from the start so the shade and
	# the pull arm play again. TimeSeek keeps a finished clip from sitting at its end.
	_tree.set("parameters/visor_pick/transition_request", clip)
	_tree.set("parameters/visor_seek/seek_request", 0.0)
	_tree.set("parameters/visor/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	_visor_busy = true


func _begin_visor_slide(clip: String) -> void:
	_visor_slide_clip = clip
	_visor_slide_elapsed = 0.0
	_visor_h_locked = true
	_refresh_sunshade_amount()


func _advance_visor_slide(delta: float) -> void:
	if _visor_slide_clip.is_empty():
		return
	if delta > 0.0:
		_visor_slide_elapsed += delta


func _finish_visor_slide_if_clip_done() -> void:
	if _visor_slide_clip.is_empty():
		return
	var length := _visor_slide_length()
	# Missing length keeps the latch. Do not treat that as a finished clip.
	if length <= 0.0:
		return
	if _visor_slide_elapsed < length:
		return
	_visor_slide_clip = ""
	_visor_slide_elapsed = 0.0
	_sunshade_amount = 1.0 if _sunshade_down else 0.0
	_visor_busy = false
	_visor_h_locked = false


func _visor_clip_progress() -> float:
	if _visor_slide_clip.is_empty():
		return 0.0
	var length := _visor_slide_length()
	if length <= 0.0:
		return 1.0
	return clampf(_visor_slide_elapsed / length, 0.0, 1.0)


func _refresh_sunshade_amount() -> void:
	if _visor_slide_clip == "visor_down":
		_sunshade_amount = _visor_clip_progress()
		return
	if _visor_slide_clip == "visor_up":
		_sunshade_amount = 1.0 - _visor_clip_progress()
		return
	_sunshade_amount = 1.0 if _sunshade_down else 0.0


func _visor_shade_should_show() -> bool:
	# Show as soon as visor_down starts, keep shown while down, and keep shown
	# through visor_up. Hide only while parked up.
	if _visor_slide_running() or not _visor_slide_clip.is_empty():
		return true
	return _sunshade_down


func _update_sunshade_view() -> void:
	_refresh_sunshade_amount()
	_set_visor_shade_visible(_visor_shade_should_show())


func _set_visor_shade_visible(visible: bool) -> void:
	if _visor_shade == null or not is_instance_valid(_visor_shade):
		_log_once(
			"visor_shade_visible",
			"SuitDriver: VisorShade mesh is missing, so sunshade visibility cannot be wired."
		)
		return
	_visor_shade.visible = visible


func _update_locomotion(flying: bool) -> void:
	if _playback == null or _player == null:
		return
	var current := String(_playback.get_current_node())
	# Hold jump, land, and fall_damage until the clip finishes. Do not cut them
	# short for fly, a new latch, or a return to rest.
	if current == "jump" and not _clip_finished("jump"):
		return
	if current == "land" and not _clip_finished("land"):
		return
	if current == "fall_damage" and not _clip_finished("fall_damage"):
		return
	# Fly loops float. A leftover land latch must not leave that pose.
	if flying:
		_jump_latched = false
		_land_latched = false
		_playback.travel("float")
		return
	if _jump_latched:
		_jump_latched = false
		_playback.travel("jump")
		return
	if _land_latched:
		_land_latched = false
		if _land_fall_damage:
			if float(_clip_len.get("fall_damage", 0.0)) <= 0.0:
				_log_once(
					"hard_land_clip",
					"SuitDriver: fall_damage clip is missing, so a hard land cannot play the recovery pose."
				)
			_playback.travel("fall_damage")
		else:
			_playback.travel("land")
		return
	var on_floor := _player.is_on_floor()
	if not on_floor:
		_playback.travel("float")
		return
	var local_vel := _player.transform.basis.inverse() * _player.velocity
	var horizontal := Vector2(local_vel.x, local_vel.z).length()
	if horizontal <= MOVE_EPS:
		_playback.travel(_rest_state_name())
		return
	# Godot forward is -Z, so a backward wish is +Z.
	if local_vel.z > MOVE_EPS and absf(local_vel.z) >= absf(local_vel.x):
		_playback.travel("jog_back")
		return
	_playback.travel("jog_forward")


func _clip_finished(clip: String) -> bool:
	if _playback == null:
		return true
	var length := float(_clip_len.get(clip, 0.0))
	if length <= 0.0:
		return true
	return _playback.get_current_play_position() >= length - 0.02


func _update_integrity() -> void:
	_apply_integrity_view(_read_integrity())


func _read_integrity() -> float:
	var stats := _survival_stats()
	if stats == null or not ("suit_integrity" in stats):
		if _ready_ok:
			_log_once("integrity_missing", "SuitDriver: survival_stats suit_integrity is missing, so cracks stay on the spawn light-crack band.")
		return CRACK_LIGHT_AT
	return float(stats.get(&"suit_integrity"))


func _apply_integrity_view(integrity: float) -> void:
	if integrity > CRACK_LIGHT_AT:
		_set_mesh_visible(_crack_light, false)
		_set_mesh_visible(_crack_heavy, false)
		_set_leak_state(false)
		return
	if integrity >= CRACK_HEAVY_BELOW:
		_set_mesh_visible(_crack_light, true)
		_set_mesh_visible(_crack_heavy, false)
		_set_leak_state(false)
		return
	_set_mesh_visible(_crack_light, false)
	_set_mesh_visible(_crack_heavy, true)
	_set_leak_state(true)


func _set_leak_state(active: bool) -> void:
	if active == _leak_active and active == _gas_sound_on:
		if active:
			_set_leaks_visible(true)
		return
	_leak_active = active
	_set_leaks_visible(active)
	if _leak_player != null:
		if active:
			if not _leak_player.is_playing() or _leak_player.current_animation != "oxygen_leak":
				_leak_player.play("oxygen_leak")
		elif _leak_player.is_playing():
			_leak_player.stop()
	_set_gas_sound(active)


func _set_leaks_visible(visible: bool) -> void:
	for leak in _leak_nodes:
		_set_mesh_visible(leak, visible)


func _set_gas_sound(active: bool) -> void:
	if active == _gas_sound_on:
		return
	_gas_sound_on = active
	var board := get_node_or_null(^"/root/SoundBoard")
	if board != null and board.has_method(&"set_gas_leak_loop"):
		board.call(&"set_gas_leak_loop", active)


func _sync_player_hard_land_look() -> void:
	if _player == null:
		return
	if _player.has_method(&"sync_hard_land_look"):
		_player.call(&"sync_hard_land_look")
		return
	if not _land_fall_damage:
		return
	_log_once(
		"hard_land_look_adopt",
		"SuitDriver: player cannot adopt the hard-land ending look, so the view may pop back when fall_damage ends."
	)


func _live_yaw() -> float:
	if _look_yaw_set:
		return _look_yaw
	if _player != null:
		return _player.global_rotation.y
	return 0.0


func _snap_helmet_lag() -> void:
	_helmet_yaw = _live_yaw()
	_helmet_pitch = _pitch
	_helmet_lag_ready = true


func _advance_helmet_lag(delta: float) -> void:
	if not _helmet_lag_ready:
		_snap_helmet_lag()
		return
	var frame := Engine.get_process_frames()
	if frame == _lag_process_frame:
		return
	_lag_process_frame = frame
	if delta <= 0.0:
		return
	var weight := 1.0 - exp(-delta / HELMET_LAG_SEC)
	_helmet_yaw = lerp_angle(_helmet_yaw, _live_yaw(), weight)
	_helmet_pitch = lerpf(_helmet_pitch, _pitch, weight)
	_clamp_helmet_lag()


## Keep the lagged helmet within 12 degrees of the live look so a fast flick
## cannot swing the mesh far enough to show its back.
func _clamp_helmet_lag() -> void:
	var max_lag := deg_to_rad(HELMET_LAG_MAX_DEG)
	var live_yaw := _live_yaw()
	var yaw_off := angle_difference(live_yaw, _helmet_yaw)
	_helmet_yaw = live_yaw + clampf(yaw_off, -max_lag, max_lag)
	_helmet_pitch = clampf(_helmet_pitch, _pitch - max_lag, _pitch + max_lag)


func _cache_helmet_anim_pose() -> void:
	if _skeleton == null:
		return
	if _neck_bone >= 0:
		_neck_anim_pos = _skeleton.get_bone_pose_position(_neck_bone)
		_neck_anim_rot = _skeleton.get_bone_pose_rotation(_neck_bone)
		_neck_anim_scale = _skeleton.get_bone_pose_scale(_neck_bone)
	if _head_bone >= 0:
		_head_anim_pos = _skeleton.get_bone_pose_position(_head_bone)
		_head_anim_rot = _skeleton.get_bone_pose_rotation(_head_bone)
		_head_anim_scale = _skeleton.get_bone_pose_scale(_head_bone)
	_helmet_anim_cached = _neck_bone >= 0 or _head_bone >= 0


func _restore_helmet_anim_pose() -> void:
	if _skeleton == null:
		return
	if not _helmet_anim_cached:
		_cache_helmet_anim_pose()
		return
	if _neck_bone >= 0:
		_skeleton.set_bone_pose_position(_neck_bone, _neck_anim_pos)
		_skeleton.set_bone_pose_rotation(_neck_bone, _neck_anim_rot)
		_skeleton.set_bone_pose_scale(_neck_bone, _neck_anim_scale)
	if _head_bone >= 0:
		_skeleton.set_bone_pose_position(_head_bone, _head_anim_pos)
		_skeleton.set_bone_pose_rotation(_head_bone, _head_anim_rot)
		_skeleton.set_bone_pose_scale(_head_bone, _head_anim_scale)
	_force_skeleton_update()


func _force_skeleton_update() -> void:
	if _skeleton != null and _skeleton.has_method(&"force_update_all_dirty_bones"):
		_skeleton.call(&"force_update_all_dirty_bones")


## Nod the Neck so the Head origin, helmet, and CameraSocket move with the look.
## Body yaw is immediate; counter-rotate the neck so the helmet mesh lags, then catch up.
func _apply_helmet_look() -> void:
	if _skeleton == null or _player == null:
		return
	if not _helmet_lag_ready:
		_snap_helmet_lag()
	if _neck_bone < 0:
		_log_once("neck_bone_look", "SuitDriver: Neck bone is missing, so helmet look cannot nod from the neck.")
		return
	var skel_xform := _skeleton.global_transform
	var bone_global := _skeleton.get_bone_global_pose(_neck_bone)
	var world := skel_xform * bone_global
	var live_yaw := _live_yaw()
	var yaw_offset := angle_difference(live_yaw, _helmet_yaw)
	var pitch_axis := _player.global_transform.basis.x
	if pitch_axis.length_squared() < 0.000001:
		_log_once("pitch_axis", "SuitDriver: player right axis is degenerate, so the helmet cannot nod.")
		return
	pitch_axis = pitch_axis.normalized()
	# Counter-rotate yaw so the mesh still faces the lagged helmet yaw, then
	# nod around the lagged right axis. Neck origin stays; Head origin moves.
	var yaw_turn := Basis(Vector3.UP, yaw_offset)
	var yawed_basis := yaw_turn * world.basis
	var lagged_right := (yaw_turn * pitch_axis).normalized()
	if lagged_right.length_squared() < 0.000001:
		_log_once("lagged_right", "SuitDriver: lagged helmet right axis is degenerate, so the helmet cannot nod.")
		return
	var nodded := Transform3D(Basis(lagged_right, _helmet_pitch) * yawed_basis, world.origin)
	var nodded_skel := skel_xform.affine_inverse() * nodded
	var parent := _skeleton.get_bone_parent(_neck_bone)
	var local := nodded_skel
	if parent >= 0:
		local = _skeleton.get_bone_global_pose(parent).affine_inverse() * nodded_skel
	_skeleton.set_bone_pose_position(_neck_bone, local.origin)
	_skeleton.set_bone_pose_rotation(_neck_bone, local.basis.get_rotation_quaternion())
	_skeleton.set_bone_pose_scale(_neck_bone, local.basis.get_scale())
	_force_skeleton_update()


func _live_look_basis() -> Basis:
	var body := Basis.IDENTITY
	if _player != null:
		body = _player.global_transform.basis.orthonormalized()
	return (body * Basis(Vector3.RIGHT, _pitch)).orthonormalized()


func _follow_camera() -> void:
	if _camera == null:
		return
	if _camera_socket == null:
		_log_once("camera_follow_socket", "SuitDriver: CameraSocket is missing, so the camera cannot sit at the helmet eye.")
		if is_fall_damage_playing():
			_follow_hard_land_without_socket()
		return
	# Position stays on the helmet socket. Ordinary look is the live mouse, not
	# the helmet, so the view stays locked while the mesh catches up.
	var origin := _camera_socket.global_transform.origin
	if is_fall_damage_playing():
		# CameraSocket rides Head. Copying its basis lets the fall clip drop the look.
		var socket_basis := _camera_socket.global_transform.basis.orthonormalized()
		if socket_basis.z.length_squared() >= 0.000001:
			_camera.global_transform = Transform3D(socket_basis, origin)
			return
		_log_once(
			"hard_land_socket_basis",
			"SuitDriver: CameraSocket basis is degenerate during fall_damage, so the camera cannot follow the visor."
		)
	_camera.global_transform = Transform3D(_live_look_basis(), origin)


## Hard land still needs a visor look if CameraSocket is gone. Visor bone is the fallback.
func _follow_hard_land_without_socket() -> void:
	if _camera == null:
		return
	var visor_basis := _visor_look_basis()
	if visor_basis.z.length_squared() < 0.000001:
		_log_once(
			"hard_land_visor",
			"SuitDriver: Visor bone and CameraSocket are missing, so a hard land cannot drop the camera look with the helmet."
		)
		return
	_camera.global_transform = Transform3D(visor_basis, _camera.global_transform.origin)


func _visor_look_basis() -> Basis:
	if _skeleton == null or _visor_bone < 0:
		return Basis()
	var world := _skeleton.global_transform * _skeleton.get_bone_global_pose(_visor_bone)
	return world.basis.orthonormalized()


func _log_hard_land_missing() -> void:
	if float(_clip_len.get("fall_damage", 0.0)) <= 0.0:
		_log_once(
			"hard_land_clip",
			"SuitDriver: fall_damage clip is missing, so a hard land cannot play the recovery pose."
		)
	if _camera_socket == null and _visor_bone < 0:
		_log_once(
			"hard_land_visor",
			"SuitDriver: Visor bone and CameraSocket are missing, so a hard land cannot drop the camera look with the helmet."
		)
	elif _camera_socket == null:
		_log_once(
			"hard_land_socket",
			"SuitDriver: CameraSocket is missing on a hard land, so the camera will follow the Visor bone."
		)
	elif _visor_bone < 0:
		_log_once(
			"hard_land_visor_bone",
			"SuitDriver: Visor bone is missing on a hard land, so the camera follows CameraSocket orientation."
		)


func _survival_stats() -> Node:
	if is_instance_valid(_stats) and _stats.is_in_group(&"survival_stats"):
		return _stats
	_stats = null
	var tree := get_tree()
	if tree == null:
		return null
	_stats = tree.get_first_node_in_group(&"survival_stats")
	return _stats


func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _find_named(root: Node, names: Array) -> Node3D:
	if root.name in names and root is Node3D:
		return root as Node3D
	for child in root.get_children():
		var found := _find_named(child, names)
		if found != null:
			return found
	return null


func _find_mesh(names: Array) -> MeshInstance3D:
	var node := _find_named(_rig, names)
	return node as MeshInstance3D


func _find_bone(names: Array) -> int:
	if _skeleton == null:
		return -1
	for bone_name in names:
		var idx := _skeleton.find_bone(String(bone_name))
		if idx >= 0:
			return idx
		var swapped := String(bone_name).replace(".", "_")
		idx = _skeleton.find_bone(swapped)
		if idx >= 0:
			return idx
	return -1


func _animation_of(player: AnimationPlayer, clip: String) -> Animation:
	if player == null:
		return null
	if player.has_animation(clip):
		return player.get_animation(clip)
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		if lib == null:
			continue
		if lib.has_animation(clip):
			return lib.get_animation(clip)
		for anim_name in lib.get_animation_list():
			if String(anim_name) == clip or String(anim_name).ends_with("/" + clip):
				return lib.get_animation(anim_name)
	return null


func _resolved_clip(clip: String) -> StringName:
	if _body_player != null and _body_player.has_animation(clip):
		return StringName(clip)
	if _body_player == null:
		return StringName(clip)
	for lib_name in _body_player.get_animation_library_list():
		var lib := _body_player.get_animation_library(lib_name)
		if lib == null:
			continue
		if lib.has_animation(clip):
			if String(lib_name).is_empty():
				return StringName(clip)
			return StringName(String(lib_name) + "/" + clip)
	return StringName(clip)


func _library_for_new_clip() -> AnimationLibrary:
	if _body_player.has_animation_library(""):
		return _body_player.get_animation_library("")
	var names := _body_player.get_animation_library_list()
	if names.is_empty():
		var lib := AnimationLibrary.new()
		_body_player.add_animation_library("", lib)
		return lib
	return _body_player.get_animation_library(names[0])


func _track_prefix(anim: Animation) -> String:
	if anim.get_track_count() <= 0:
		return ""
	var text := String(anim.track_get_path(0))
	var colon := text.rfind(":")
	if colon < 0:
		return ""
	return text.substr(0, colon + 1)


func _set_mesh_visible(mesh: MeshInstance3D, visible: bool) -> void:
	if mesh != null:
		mesh.visible = visible


## After hold_tool, yaw and pitch Shoulder.R for the coarse aim, then UpperArm.R
## for the remainder, so the live muzzle points at the physics-tick crosshair.
## Hold-item stays on its own pose. visor_down and visor_up keep the shade-pull arm.
## Pose position and scale stay on the hold. Hold-pose roll stays so the glove
## and converter do not spin.
func _apply_converter_aim() -> void:
	if not _ready_ok or _skeleton == null:
		return
	if _holding_item or not _converter_aim_valid:
		return
	if _visor_busy or not _visor_slide_clip.is_empty():
		return
	if _player != null and "alive" in _player and not bool(_player.get("alive")):
		return
	if _shoulder_r_bone < 0 or _upper_arm_r_bone < 0:
		_log_once(
			"converter_aim_bones",
			"SuitDriver: Shoulder.R or UpperArm.R is missing, so the converter cannot aim at the crosshair."
		)
		return
	if _tool_socket == null or not is_instance_valid(_tool_socket):
		_log_once(
			"converter_aim_socket",
			"SuitDriver: ToolSocket.R is missing, so the converter cannot aim at the crosshair."
		)
		return
	# Animation already wrote hold_tool this physics tick. Do not rebuild that pose.
	_force_skeleton_update()
	_aim_bone_yaw_pitch(_shoulder_r_bone, CONVERTER_SHOULDER_AIM_DEG)
	_force_skeleton_update()
	_aim_bone_yaw_pitch(_upper_arm_r_bone, CONVERTER_UPPER_AIM_DEG)
	_force_skeleton_update()


## Yaw, then pitch, toward the live muzzle-to-crosshair direction. Clamped.
## Writes rotation only.
func _aim_bone_yaw_pitch(bone_idx: int, max_deg: float) -> void:
	var current := _tool_forward()
	if current.length_squared() < 0.000001:
		_log_once(
			"converter_aim_forward",
			"SuitDriver: converter muzzle forward is degenerate, so the converter cannot aim at the crosshair."
		)
		return
	var from := _tool_aim_origin()
	var to_target := _converter_aim_point - from
	if to_target.length() < CONVERTER_AIM_MIN_DIST:
		return
	var desired := to_target.normalized()
	if current.dot(desired) > 0.9995:
		return
	var hold_up := _tool_hold_up(current)
	var turn := _yaw_pitch_turn(current, desired, hold_up).normalized()
	if turn.w < 0.0:
		turn = Quaternion(-turn.x, -turn.y, -turn.z, -turn.w)
	var angle := turn.get_angle()
	if angle <= 0.00001:
		return
	var max_rad := deg_to_rad(max_deg)
	if angle > max_rad:
		turn = Quaternion.IDENTITY.slerp(turn, max_rad / angle)
	_apply_bone_world_turn_keep_hold(bone_idx, turn)


## Hold-pose converter up, kept off the muzzle so yaw and pitch do not spin the glove.
## After the Y-up export the converter up is local +Y. ToolSocket.R holds it at identity.
func _tool_hold_up(forward: Vector3) -> Vector3:
	var up := Vector3.UP
	if _tool_socket != null and is_instance_valid(_tool_socket):
		var socket_up := _tool_socket.global_transform.basis.y
		if socket_up.length_squared() >= 0.000001:
			up = socket_up
	up = up - forward * up.dot(forward)
	if up.length_squared() < 0.000001:
		up = Vector3.UP - forward * Vector3.UP.dot(forward)
	if up.length_squared() < 0.000001:
		up = Vector3.RIGHT - forward * Vector3.RIGHT.dot(forward)
	if up.length_squared() < 0.000001:
		_log_once(
			"converter_aim_hold_up",
			"SuitDriver: hold-pose converter up is degenerate, so aim keeps world up as the roll reference."
		)
		return Vector3.UP
	return up.normalized()


func _aim_yaw_up() -> Vector3:
	if _player != null:
		var player_up := _player.global_transform.basis.y
		if player_up.length_squared() >= 0.000001:
			return player_up.normalized()
	return Vector3.UP


## Yaw around player up, then pitch around the hold-pose right. No twist around the muzzle.
func _yaw_pitch_turn(current: Vector3, desired: Vector3, hold_up: Vector3) -> Quaternion:
	var yaw_up := _aim_yaw_up()
	var yaw := _signed_angle_around(current, desired, yaw_up)
	var yaw_q := Quaternion.IDENTITY
	if absf(yaw) > 0.00001:
		yaw_q = Quaternion(yaw_up, yaw)
	var yawed := (yaw_q * current).normalized()
	var yawed_up := (yaw_q * hold_up)
	yawed_up = yawed_up - yawed * yawed_up.dot(yawed)
	if yawed_up.length_squared() < 0.000001:
		yawed_up = yaw_up - yawed * yaw_up.dot(yawed)
	if yawed_up.length_squared() < 0.000001:
		yawed_up = Vector3.RIGHT - yawed * Vector3.RIGHT.dot(yawed)
	if yawed_up.length_squared() >= 0.000001:
		yawed_up = yawed_up.normalized()
	else:
		yawed_up = hold_up
	var pitch_axis := yawed_up.cross(yawed)
	if pitch_axis.length_squared() < 0.0000001:
		pitch_axis = yaw_up.cross(yawed)
	if pitch_axis.length_squared() < 0.0000001:
		pitch_axis = yawed.cross(desired)
	if pitch_axis.length_squared() < 0.0000001:
		if yawed.dot(desired) < -0.9995:
			_log_once(
				"converter_aim_axis",
				"SuitDriver: converter aim pitch axis is degenerate, so the right arm stays on the hold pose."
			)
		return yaw_q.normalized()
	pitch_axis = pitch_axis.normalized()
	var pitch := _signed_angle_around(yawed, desired, pitch_axis)
	var pitch_q := Quaternion.IDENTITY
	if absf(pitch) > 0.00001:
		pitch_q = Quaternion(pitch_axis, pitch)
	return (pitch_q * yaw_q).normalized()


func _signed_angle_around(from_dir: Vector3, to_dir: Vector3, axis: Vector3) -> float:
	if axis.length_squared() < 0.0000001:
		return 0.0
	var axis_n := axis.normalized()
	var from_p := from_dir - axis_n * from_dir.dot(axis_n)
	var to_p := to_dir - axis_n * to_dir.dot(axis_n)
	if from_p.length_squared() < 0.000001 or to_p.length_squared() < 0.000001:
		return 0.0
	from_p = from_p.normalized()
	to_p = to_p.normalized()
	return atan2(from_p.cross(to_p).dot(axis_n), clampf(from_p.dot(to_p), -1.0, 1.0))


## Live muzzle when the converter is on the socket. Converter muzzle is local +X.
## ToolSocket.R holds the converter at identity. Fallback boxes use local -Z.
func _tool_forward() -> Vector3:
	_cache_muzzle_tip()
	if (
		_muzzle_tip != null
		and is_instance_valid(_muzzle_tip)
		and _tool_socket != null
		and is_instance_valid(_tool_socket)
	):
		var along := _muzzle_tip.global_position - _tool_socket.global_transform.origin
		if along.length_squared() >= 0.000001:
			return along.normalized()
	if _tool_socket == null or not is_instance_valid(_tool_socket):
		return Vector3.ZERO
	var basis := _tool_socket.global_transform.basis
	var plus_x := basis.x
	if plus_x.length_squared() >= 0.000001:
		return plus_x.normalized()
	var minus_z := -basis.z
	if minus_z.length_squared() >= 0.000001:
		return minus_z.normalized()
	return Vector3.ZERO


func _tool_aim_origin() -> Vector3:
	_cache_muzzle_tip()
	if _muzzle_tip != null and is_instance_valid(_muzzle_tip):
		return _muzzle_tip.global_position
	if _tool_socket != null and is_instance_valid(_tool_socket):
		return _tool_socket.global_transform.origin
	return _converter_aim_point


func _cache_muzzle_tip() -> void:
	if _muzzle_tip != null and is_instance_valid(_muzzle_tip) and _muzzle_tip.is_inside_tree():
		return
	_muzzle_tip = null
	if _tool_socket == null or not is_instance_valid(_tool_socket):
		return
	var found := _tool_socket.get_node_or_null(^"MatterConverter/MuzzleTip")
	if found is Node3D:
		_muzzle_tip = found as Node3D


## Turn the bone in world space. Hold-pose position and scale stay untouched.
func _apply_bone_world_turn_keep_hold(bone_idx: int, turn: Quaternion) -> void:
	if _skeleton == null or bone_idx < 0:
		return
	if turn.get_angle() <= 0.00001:
		return
	var skel_xform := _skeleton.global_transform
	var bone_global := _skeleton.get_bone_global_pose(bone_idx)
	var world := skel_xform * bone_global
	var world_basis := world.basis.orthonormalized()
	if world_basis.x.length_squared() < 0.000001:
		_log_once(
			"converter_aim_bone_basis",
			"SuitDriver: Shoulder.R or UpperArm.R world basis is degenerate, so converter aim cannot turn that bone."
		)
		return
	var turned := Transform3D(Basis(turn.normalized()) * world_basis, world.origin)
	var turned_skel := skel_xform.affine_inverse() * turned
	var parent := _skeleton.get_bone_parent(bone_idx)
	var local := turned_skel
	if parent >= 0:
		local = _skeleton.get_bone_global_pose(parent).affine_inverse() * turned_skel
	_skeleton.set_bone_pose_rotation(bone_idx, local.basis.orthonormalized().get_rotation_quaternion())


func _refresh_beam_after_aim() -> void:
	var interactor := _voxel_interactor_node()
	if interactor == null:
		return
	if interactor.has_method(&"refresh_beam_after_aim"):
		interactor.call(&"refresh_beam_after_aim")


func _voxel_interactor_node() -> Node:
	if is_instance_valid(_voxel_interactor) and _voxel_interactor.is_inside_tree():
		return _voxel_interactor
	_voxel_interactor = null
	if _player == null:
		return null
	_voxel_interactor = _player.get_node_or_null(^"Head/VoxelInteractor")
	if _voxel_interactor == null:
		_log_once(
			"converter_aim_interactor",
			"SuitDriver: Head/VoxelInteractor is missing, so the beam cannot redraw after converter aim."
		)
	return _voxel_interactor


func _log_once(key: String, message: String) -> void:
	if _logged.has(key):
		return
	_logged[key] = true
	push_warning(message)
	_GameLog.append_line(message)
