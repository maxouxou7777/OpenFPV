class_name ArenaDecor
extends Node3D
## Natural daytime freestyle field dressing: textured meadow ground with dirt
## patches and a trail, a simple matte launch mat, concrete blocks, leafy trees,
## rocks/bushes and a small open corrugated-metal shed to fly through.
## Everything is built procedurally from primitives and lightweight runtime
## textures so the scene stays self-contained.

@export var pad_position: Vector3 = Vector3(0.0, 0.0, 26.0)
@export var pad_size: float = 3.0

const OBSTACLE_GROUP := "freestyle_obstacles"

var _mat_concrete: StandardMaterial3D
var _mat_metal: StandardMaterial3D
var _mat_metal_dark: StandardMaterial3D
var _mat_bark: StandardMaterial3D
var _mat_foliage: Array[StandardMaterial3D] = []
var _mat_rock: StandardMaterial3D
var _mat_pad: StandardMaterial3D
var _mat_pad_edge: StandardMaterial3D
var _mat_grass_blade: StandardMaterial3D


func _ready() -> void:
	_build_materials()
	_build_ground()
	_build_launch_pad()
	_build_shed()
	_build_concrete_blocks()
	_build_trees()
	_build_rocks_and_bushes()
	_build_grass_tufts()


# ---------------------------------------------------------------------------
# Materials & ground
# ---------------------------------------------------------------------------

func _build_materials() -> void:
	_mat_concrete = _std_material(Color(0.88, 0.88, 0.85), 0.02, 0.92, ProceduralTextures.concrete())
	_mat_concrete.uv1_scale = Vector3(1.4, 1.4, 1.4)
	_mat_concrete.uv1_triplanar = true

	_mat_metal = _std_material(Color(0.86, 0.89, 0.88), 0.55, 0.52, ProceduralTextures.corrugated_metal())
	_mat_metal.uv1_scale = Vector3(2.2, 1.4, 1.0)
	_mat_metal.uv1_triplanar = true
	_mat_metal.uv1_triplanar_sharpness = 4.0

	_mat_metal_dark = _std_material(Color(0.34, 0.38, 0.38), 0.65, 0.45, ProceduralTextures.corrugated_metal())
	_mat_metal_dark.uv1_scale = Vector3(2.0, 2.0, 2.0)

	_mat_bark = _std_material(Color(0.86, 0.82, 0.76), 0.0, 0.95, ProceduralTextures.bark())
	_mat_bark.uv1_scale = Vector3(2.0, 2.0, 2.0)

	var foliage_colors: Array[Color] = [
		Color(0.33, 0.49, 0.23),
		Color(0.41, 0.56, 0.27),
		Color(0.27, 0.42, 0.20),
		Color(0.47, 0.58, 0.30),
	]
	for c in foliage_colors:
		var fm := _std_material(c, 0.0, 0.95)
		fm.roughness = 1.0
		_mat_foliage.append(fm)

	_mat_rock = _std_material(Color(0.70, 0.71, 0.69), 0.0, 0.95, ProceduralTextures.concrete())
	_mat_rock.uv1_scale = Vector3(1.6, 1.6, 1.6)

	_mat_pad = _std_material(Color(0.145, 0.160, 0.165), 0.0, 0.94)
	_mat_pad_edge = _std_material(Color(0.62, 0.67, 0.63), 0.0, 0.88)
	_mat_grass_blade = _std_material(Color(0.34, 0.48, 0.21), 0.0, 0.95)
	_mat_grass_blade.cull_mode = BaseMaterial3D.CULL_DISABLED


func _std_material(albedo: Color, metallic: float, roughness: float, texture: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	if texture != null:
		m.albedo_texture = texture
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _build_ground() -> void:
	var ground_mesh := get_node_or_null("../Ground/GroundMesh") as MeshInstance3D
	if ground_mesh == null:
		return
	var shader: Shader = load("res://assets/shaders/meadow_ground.gdshader") as Shader
	if shader == null:
		return
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("grass_tex", ProceduralTextures.grass())
	mat.set_shader_parameter("dirt_tex", ProceduralTextures.dirt())
	mat.set_shader_parameter("tile_scale", 0.30)
	mat.set_shader_parameter("dirt_trail_strength", 1.0)
	ground_mesh.material_override = mat


# ---------------------------------------------------------------------------
# Launch mat
# ---------------------------------------------------------------------------

func _build_launch_pad() -> void:
	var root := Node3D.new()
	root.name = "LaunchPad"
	root.position = pad_position
	add_child(root)

	_add_mesh_box(root, Vector3(pad_size, 0.025, pad_size), Vector3(0.0, 0.0125, 0.0), _mat_pad, "PadMat")
	var border: float = 0.07
	var half: float = pad_size * 0.5 - border * 0.5
	for side in [-1.0, 1.0]:
		_add_mesh_box(root, Vector3(pad_size, 0.028, border), Vector3(0.0, 0.014, side * half), _mat_pad_edge, "PadBorder")
		_add_mesh_box(root, Vector3(border, 0.028, pad_size), Vector3(side * half, 0.014, 0.0), _mat_pad_edge, "PadBorder")
	# Small matte cross marking the takeoff spot.
	_add_mesh_box(root, Vector3(0.52, 0.002, 0.035), Vector3(0.0, 0.0265, 0.0), _mat_pad_edge, "PadMark")
	_add_mesh_box(root, Vector3(0.035, 0.002, 0.52), Vector3(0.0, 0.0265, 0.0), _mat_pad_edge, "PadMark")


# ---------------------------------------------------------------------------
# Open metal shed / arch
# ---------------------------------------------------------------------------

func _build_shed() -> void:
	var shed := StaticBody3D.new()
	shed.name = "MetalShed"
	shed.collision_layer = 1
	shed.collision_mask = 2
	shed.position = Vector3(1.0, 0.0, -13.0)
	shed.rotation.y = 0.07
	shed.add_to_group(OBSTACLE_GROUP)
	add_child(shed)

	var width: float = 6.2
	var depth: float = 4.8
	var wall_h: float = 2.15
	var post_h: float = 3.35

	# Thin concrete slab floor.
	_add_mesh_box(shed, Vector3(width + 0.7, 0.12, depth + 0.6), Vector3(0.0, 0.06, 0.0), _mat_concrete, "FloorSlab")
	_add_collision_box(shed, Vector3(width + 0.7, 0.12, depth + 0.6), Vector3(0.0, 0.06, 0.0))

	# Corner steel posts.
	var post_x: float = width * 0.5
	var post_z: float = depth * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := Vector3(sx * post_x, post_h * 0.5, sz * post_z)
			_add_mesh_box(shed, Vector3(0.16, post_h, 0.16), p, _mat_metal_dark, "Post")
			_add_collision_box(shed, Vector3(0.16, post_h, 0.16), p)

	# Corrugated side walls (lower half), front and back stay open.
	for sx in [-1.0, 1.0]:
		var wall := Vector3(0.055, wall_h, depth - 0.10)
		var wall_pos := Vector3(sx * (post_x + 0.04), 0.12 + wall_h * 0.5, 0.0)
		_add_mesh_box(shed, wall, wall_pos, _mat_metal, "SideWall")
		_add_collision_box(shed, wall, wall_pos)
		# Top and bottom rails on each side.
		for rail_y in [0.14, 0.12 + wall_h]:
			_add_mesh_box(shed, Vector3(0.10, 0.09, depth + 0.1), Vector3(sx * (post_x + 0.04), rail_y, 0.0), _mat_metal_dark, "SideRail")

	# Roof beams and slightly sloped corrugated roof sheet.
	_add_mesh_box(shed, Vector3(width + 0.5, 0.12, 0.12), Vector3(0.0, post_h - 0.08, -post_z), _mat_metal_dark, "RoofBeamFront")
	_add_mesh_box(shed, Vector3(width + 0.5, 0.12, 0.12), Vector3(0.0, post_h - 0.08, post_z), _mat_metal_dark, "RoofBeamRear")
	var roof_rot := Basis(Vector3.FORWARD, deg_to_rad(-4.5))
	var roof_size := Vector3(width + 0.8, 0.09, depth + 0.8)
	var roof_pos := Vector3(0.0, post_h + 0.10, 0.0)
	_add_mesh_box_basis(shed, roof_size, roof_pos, roof_rot, _mat_metal, "Roof")
	_add_collision_box_basis(shed, roof_size, roof_pos, roof_rot)


# ---------------------------------------------------------------------------
# Concrete blocks
# ---------------------------------------------------------------------------

func _build_concrete_blocks() -> void:
	var container := Node3D.new()
	container.name = "ConcreteBlocks"
	add_child(container)

	# [center position, size, yaw]
	var blocks: Array = [
		[Vector3(-13.0, 0.70, 12.0), Vector3(3.6, 1.4, 1.8), 0.20],
		[Vector3(-10.8, 2.10, 12.2), Vector3(2.0, 1.4, 1.5), 0.55],
		[Vector3(11.0, 0.70, 9.0), Vector3(1.8, 1.4, 3.6), -0.30],
		[Vector3(9.0, 0.60, -6.0), Vector3(3.0, 1.2, 1.6), 0.40],
		[Vector3(13.0, 0.80, -7.0), Vector3(1.6, 1.6, 3.2), -0.10],
		[Vector3(-15.0, 0.60, -15.0), Vector3(3.2, 1.2, 1.8), -0.20],
		[Vector3(-6.0, 0.50, -24.0), Vector3(2.2, 1.0, 2.2), 0.30],
		[Vector3(16.0, 0.90, 18.0), Vector3(2.4, 1.8, 2.4), 0.10],
		[Vector3(5.5, 0.45, 3.0), Vector3(2.8, 0.9, 1.4), -0.45],
	]
	for i in blocks.size():
		var entry: Array = blocks[i]
		var body := StaticBody3D.new()
		body.name = "ConcreteBlock%d" % (i + 1)
		body.collision_layer = 1
		body.collision_mask = 2
		body.position = entry[0]
		body.rotation.y = float(entry[2])
		body.add_to_group(OBSTACLE_GROUP)
		container.add_child(body)
		var size: Vector3 = entry[1]
		_add_mesh_box(body, size, Vector3.ZERO, _mat_concrete, "BlockMesh")
		_add_collision_box(body, size, Vector3.ZERO)
		# Thin darker chamfer strip at the base gives the blocks a grounded feel.
		_add_mesh_box(body, Vector3(size.x + 0.06, 0.08, size.z + 0.06), Vector3(0.0, -size.y * 0.5 + 0.04, 0.0), _mat_metal_dark, "BlockFooting")


# ---------------------------------------------------------------------------
# Trees
# ---------------------------------------------------------------------------

func _build_trees() -> void:
	var container := Node3D.new()
	container.name = "Trees"
	add_child(container)

	var positions: Array[Vector2] = [
		Vector2(-25.0, 22.0), Vector2(-29.0, 6.0), Vector2(-24.0, -10.0),
		Vector2(-20.0, -28.0), Vector2(-9.0, -37.0), Vector2(8.0, -38.0),
		Vector2(21.0, -31.0), Vector2(29.0, -16.0), Vector2(27.0, 2.0),
		Vector2(25.0, 16.0), Vector2(17.0, 31.0), Vector2(-11.0, 35.0),
		Vector2(-27.0, 32.0), Vector2(34.0, 26.0), Vector2(38.0, -6.0),
		Vector2(-36.0, -24.0), Vector2(4.0, -44.0), Vector2(-39.0, 18.0),
		Vector2(14.0, 22.0), Vector2(-18.0, 24.0), Vector2(35.0, 38.0),
		Vector2(-31.0, -38.0), Vector2(26.0, -40.0), Vector2(42.0, 12.0),
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261214
	for i in positions.size():
		var pos: Vector2 = positions[i]
		# Keep the launch pad and spawn column completely clear.
		if pos.distance_to(Vector2(pad_position.x, pad_position.z)) < 9.0:
			continue
		_build_tree(container, i, pos, rng)


func _build_tree(parent: Node3D, index: int, pos: Vector2, rng: RandomNumberGenerator) -> void:
	var trunk_h: float = rng.randf_range(4.6, 7.2)
	var trunk_r: float = rng.randf_range(0.26, 0.42)
	var canopy_r: float = rng.randf_range(1.6, 2.25)

	var tree := StaticBody3D.new()
	tree.name = "Tree%d" % (index + 1)
	tree.collision_layer = 1
	tree.collision_mask = 2
	tree.position = Vector3(pos.x, 0.0, pos.y)
	tree.rotation.y = rng.randf_range(0.0, TAU)
	tree.add_to_group(OBSTACLE_GROUP)
	parent.add_child(tree)

	# Tapered trunk.
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = trunk_r * 0.62
	trunk_mesh.bottom_radius = trunk_r
	trunk_mesh.height = trunk_h
	trunk_mesh.radial_segments = 10
	trunk_mesh.rings = 2
	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	trunk.mesh = trunk_mesh
	trunk.material_override = _mat_bark
	trunk.position = Vector3(0.0, trunk_h * 0.5, 0.0)
	tree.add_child(trunk)

	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = trunk_r * 0.82
	trunk_shape.height = trunk_h
	var trunk_col := CollisionShape3D.new()
	trunk_col.position = Vector3(0.0, trunk_h * 0.5, 0.0)
	trunk_col.shape = trunk_shape
	tree.add_child(trunk_col)

	# Main leafy crown built from overlapping low-poly spheres.
	var crown_y: float = trunk_h + canopy_r * 0.18
	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(canopy_r * 0.62, -canopy_r * 0.28, 0.12),
		Vector3(-canopy_r * 0.55, -canopy_r * 0.18, -0.20),
		Vector3(0.10, -canopy_r * 0.30, canopy_r * 0.58),
		Vector3(-0.08, canopy_r * 0.42, -canopy_r * 0.10),
	]
	var radii: Array[float] = [1.0, 0.72, 0.70, 0.68, 0.64]
	for c in offsets.size():
		var sphere := SphereMesh.new()
		var r: float = canopy_r * radii[c]
		sphere.radius = r
		sphere.height = r * 1.85
		sphere.radial_segments = 12
		sphere.rings = 6
		var leaf := MeshInstance3D.new()
		leaf.name = "Canopy%d" % (c + 1)
		leaf.mesh = sphere
		leaf.material_override = _mat_foliage[(index + c) % _mat_foliage.size()]
		leaf.position = Vector3(0.0, crown_y, 0.0) + offsets[c]
		leaf.scale = Vector3(1.0, rng.randf_range(0.82, 1.05), 1.0)
		tree.add_child(leaf)

	var canopy_shape := SphereShape3D.new()
	canopy_shape.radius = canopy_r * 0.82
	var canopy_col := CollisionShape3D.new()
	canopy_col.name = "CanopyCollision"
	canopy_col.position = Vector3(0.0, crown_y, 0.0)
	canopy_col.shape = canopy_shape
	tree.add_child(canopy_col)


# ---------------------------------------------------------------------------
# Rocks, bushes and grass tufts
# ---------------------------------------------------------------------------

func _build_rocks_and_bushes() -> void:
	var container := Node3D.new()
	container.name = "RocksAndBushes"
	add_child(container)

	var rng := RandomNumberGenerator.new()
	rng.seed = 77031

	var rock_positions: Array[Vector2] = [
		Vector2(-5.5, 18.0), Vector2(6.5, 20.5), Vector2(-19.0, 2.0),
		Vector2(18.0, -2.0), Vector2(-3.0, -30.0), Vector2(12.0, -24.0),
		Vector2(22.0, 5.0), Vector2(-22.0, -24.0),
	]
	for i in rock_positions.size():
		var pos: Vector2 = rock_positions[i]
		var r: float = rng.randf_range(0.45, 0.95)
		var rock := StaticBody3D.new()
		rock.name = "Rock%d" % (i + 1)
		rock.collision_layer = 1
		rock.collision_mask = 2
		rock.position = Vector3(pos.x, r * 0.42, pos.y)
		rock.add_to_group(OBSTACLE_GROUP)
		container.add_child(rock)

		var sphere := SphereMesh.new()
		sphere.radius = r
		sphere.height = r * 1.55
		sphere.radial_segments = 7
		sphere.rings = 4
		var mi := MeshInstance3D.new()
		mi.name = "RockMesh"
		mi.mesh = sphere
		mi.material_override = _mat_rock
		mi.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.0, TAU), rng.randf_range(-0.3, 0.3))
		mi.scale = Vector3(rng.randf_range(0.85, 1.25), 0.82, rng.randf_range(0.85, 1.25))
		rock.add_child(mi)

		var shape := SphereShape3D.new()
		shape.radius = r * 0.78
		var col := CollisionShape3D.new()
		col.shape = shape
		rock.add_child(col)

	var bush_positions: Array[Vector2] = [
		Vector2(-16.0, 18.0), Vector2(15.0, 13.0), Vector2(-8.0, 2.0),
		Vector2(4.0, -4.0), Vector2(20.0, -18.0), Vector2(-23.0, -2.0),
		Vector2(9.0, 24.0), Vector2(-20.0, 30.0), Vector2(24.0, -28.0),
	]
	for i in bush_positions.size():
		var pos: Vector2 = bush_positions[i]
		var bush := Node3D.new()
		bush.name = "Bush%d" % (i + 1)
		bush.position = Vector3(pos.x, 0.0, pos.y)
		container.add_child(bush)
		for j in 3:
			var r: float = rng.randf_range(0.55, 0.95)
			var sphere := SphereMesh.new()
			sphere.radius = r
			sphere.height = r * 1.6
			sphere.radial_segments = 8
			sphere.rings = 5
			var leaf := MeshInstance3D.new()
			leaf.mesh = sphere
			leaf.material_override = _mat_foliage[(i + j) % _mat_foliage.size()]
			leaf.position = Vector3(rng.randf_range(-0.55, 0.55), r * 0.62, rng.randf_range(-0.55, 0.55))
			bush.add_child(leaf)


func _build_grass_tufts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 918273
	var count: int = 900

	var blade := CylinderMesh.new()
	blade.top_radius = 0.0
	blade.bottom_radius = 0.085
	blade.height = 0.42
	blade.radial_segments = 4
	blade.rings = 1
	blade.cap_top = false
	blade.cap_bottom = false

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = blade
	multimesh.instance_count = count

	for i in count:
		var radius: float = sqrt(rng.randf()) * 58.0
		var angle: float = rng.randf_range(0.0, TAU)
		var x: float = cos(angle) * radius
		var z: float = sin(angle) * radius
		# Keep the launch pad and dirt trail mostly clear.
		if Vector2(x, z).distance_to(Vector2(pad_position.x, pad_position.z)) < pad_size * 0.72:
			z += 5.0
		var s: float = rng.randf_range(0.65, 1.5)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.8, 1.35), s))
		var origin := Vector3(x, 0.21 * s, z)
		multimesh.set_instance_transform(i, Transform3D(basis, origin))

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GrassTufts"
	mmi.multimesh = multimesh
	mmi.material_override = _mat_grass_blade
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

func _add_mesh_box(parent: Node3D, box_size: Vector3, box_pos: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	return _add_mesh_box_basis(parent, box_size, box_pos, Basis.IDENTITY, mat, node_name)


func _add_mesh_box_basis(parent: Node3D, box_size: Vector3, box_pos: Vector3, basis: Basis, mat: Material, node_name: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, box_pos)
	parent.add_child(mi)
	return mi


func _add_collision_box(parent: StaticBody3D, box_size: Vector3, box_pos: Vector3) -> void:
	_add_collision_box_basis(parent, box_size, box_pos, Basis.IDENTITY)


func _add_collision_box_basis(parent: StaticBody3D, box_size: Vector3, box_pos: Vector3, basis: Basis) -> void:
	var shape := BoxShape3D.new()
	shape.size = box_size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.transform = Transform3D(basis, box_pos)
	parent.add_child(col)
