extends MeshInstance3D
## Shadow-only walls on the loaded view box, plus a floor under bedrock.
## A ray onto the real surface passes over a wall. A ray into a buried room hits one.
## Open pits stay lit: those rays come through the dug opening, not this distant wall.
## No collision and no voxel edits. The mesh is not drawn in the color pass.

## One mesh block. The shell is rebuilt after the camera moves about this far.
const REBUILD_DISTANCE := 16.0
## Thick enough that a grazing shadow ray cannot slip between thin triangles.
const WALL_THICKNESS := 4.0
## One column per cell. A 4 m wall is one cell thick and steps by this along its length.
const COLUMN_SPACING := 8.0
## Slab occupying the meter just under bedrock. Top meets the walls at y = 0.
const FLOOR_TOP := -1.0
const FLOOR_THICKNESS := 1.0

const _MoonGenerator := preload("res://scripts/world/moon_generator.gd")

var _box_tris := PackedInt32Array()
var _anchor := Vector2(INF, INF)
var _half := -1.0
var _has_shell := false
var _camera: Camera3D
var _generator: RefCounted


func _ready() -> void:
	_box_tris = PackedInt32Array([
		0, 2, 1, 0, 3, 2,
		4, 5, 6, 4, 6, 7,
		0, 7, 3, 0, 4, 7,
		1, 2, 6, 1, 6, 5,
		0, 1, 5, 0, 5, 4,
		3, 6, 2, 3, 7, 6,
	])
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.WHITE
	material_override = material


func _process(_delta: float) -> void:
	var terrain := get_parent() as VoxelTerrain
	if terrain == null:
		return
	var camera := _viewer_camera(terrain)
	var generator := _terrain_generator(terrain)
	if camera == null or generator == null:
		return
	var extents := _box_half_extents(terrain, camera)
	# Walls stand on the horizontal edges. Vertical is the same axis (ratio 1).
	var half := extents.x
	if half < 1.0 or extents.y <= 0.0:
		return
	var local := terrain.to_local(camera.global_position)
	var flat := Vector2(local.x, local.z)
	if _has_shell and is_equal_approx(_half, half) and flat.distance_to(_anchor) < REBUILD_DISTANCE:
		return
	_rebuild(generator, local, half)
	_anchor = flat
	_half = half
	_has_shell = true


func _box_half_extents(terrain: VoxelTerrain, camera: Camera3D) -> Vector2:
	# terrain_setup stores one axis on max_view_distance and on the viewer.
	# view_distance_vertical_ratio is 1, so both half-extents are that axis.
	var horizontal := float(terrain.max_view_distance)
	var ratio := 1.0
	var viewer := camera.get_node_or_null(^"VoxelViewer") as VoxelViewer
	if viewer != null and viewer.view_distance > 0:
		horizontal = minf(horizontal, float(viewer.view_distance))
		ratio = float(viewer.view_distance_vertical_ratio)
	return Vector2(horizontal, horizontal * ratio)


func _viewer_camera(terrain: Node) -> Camera3D:
	if _camera != null and is_instance_valid(_camera):
		return _camera
	var world := terrain.get_parent()
	if world == null:
		return null
	var player := world.get_node_or_null(^"Player")
	if player == null:
		return null
	_camera = player.get_node_or_null(^"Head/Camera3D") as Camera3D
	return _camera


func _terrain_generator(terrain: Node) -> _MoonGenerator:
	if _generator != null and is_instance_valid(_generator):
		return _generator as _MoonGenerator
	_generator = null
	if terrain == null or not terrain.has_method(&"get_generator"):
		return null
	var found: Variant = terrain.call(&"get_generator")
	if found is _MoonGenerator:
		_generator = found
		return _generator as _MoonGenerator
	return null


func _rebuild(generator: _MoonGenerator, center: Vector3, half: float) -> void:
	var min_x := center.x - half
	var max_x := center.x + half
	var min_z := center.z - half
	var max_z := center.z + half
	var thick := WALL_THICKNESS
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	# Thickness sits inside the view box so the outer face is the loaded boundary.
	_fill_slab(generator, verts, indices, max_x - thick, max_x, min_z, max_z)
	_fill_slab(generator, verts, indices, min_x, min_x + thick, min_z, max_z)
	_fill_slab(generator, verts, indices, min_x + thick, max_x - thick, max_z - thick, max_z)
	_fill_slab(generator, verts, indices, min_x + thick, max_x - thick, min_z, min_z + thick)
	_add_box(
		verts,
		indices,
		Vector3(min_x, FLOOR_TOP, min_z),
		Vector3(max_x - min_x, FLOOR_THICKNESS, max_z - min_z)
	)
	if verts.is_empty():
		mesh = null
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var built := ArrayMesh.new()
	built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = built


## Columns from bedrock (y = 0) up to the highest surface in each ~8 m cell.
## The max keeps a dip from opening a gap between the wall and taller ground beside it.
func _fill_slab(
	generator: _MoonGenerator,
	verts: PackedVector3Array,
	indices: PackedInt32Array,
	x0: float,
	x1: float,
	z0: float,
	z1: float
) -> void:
	if x1 <= x0 or z1 <= z0:
		return
	var x := x0
	while x < x1:
		var cell_x1 := minf(x + COLUMN_SPACING, x1)
		var z := z0
		while z < z1:
			var cell_z1 := minf(z + COLUMN_SPACING, z1)
			var top := _highest_surface(generator, x, cell_x1, z, cell_z1)
			if top > 0.0:
				_add_box(
					verts,
					indices,
					Vector3(x, 0.0, z),
					Vector3(cell_x1 - x, top, cell_z1 - z)
				)
			z = cell_z1
		x = cell_x1


## Four corners and the center. surface_height is the first empty voxel, so the tallest sample closes the wall.
func _highest_surface(generator: _MoonGenerator, x0: float, x1: float, z0: float, z1: float) -> float:
	var ix0 := floori(x0)
	var iz0 := floori(z0)
	var ix1 := maxi(ceili(x1) - 1, ix0)
	var iz1 := maxi(ceili(z1) - 1, iz0)
	var mid_x := clampi(floori((x0 + x1) * 0.5), ix0, ix1)
	var mid_z := clampi(floori((z0 + z1) * 0.5), iz0, iz1)
	var points := PackedVector2Array([
		Vector2(ix0, iz0),
		Vector2(ix1, iz0),
		Vector2(ix0, iz1),
		Vector2(ix1, iz1),
		Vector2(mid_x, mid_z),
	])
	var best := 0.0
	for point in points:
		best = maxf(best, float(generator.surface_height(int(point.x), int(point.y))))
	return best


func _add_box(verts: PackedVector3Array, indices: PackedInt32Array, origin: Vector3, size: Vector3) -> void:
	if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return
	var base := verts.size()
	var x0 := origin.x
	var y0 := origin.y
	var z0 := origin.z
	var x1 := origin.x + size.x
	var y1 := origin.y + size.y
	var z1 := origin.z + size.z
	verts.push_back(Vector3(x0, y0, z0))
	verts.push_back(Vector3(x1, y0, z0))
	verts.push_back(Vector3(x1, y1, z0))
	verts.push_back(Vector3(x0, y1, z0))
	verts.push_back(Vector3(x0, y0, z1))
	verts.push_back(Vector3(x1, y0, z1))
	verts.push_back(Vector3(x1, y1, z1))
	verts.push_back(Vector3(x0, y1, z1))
	for offset in _box_tris:
		indices.push_back(base + int(offset))
