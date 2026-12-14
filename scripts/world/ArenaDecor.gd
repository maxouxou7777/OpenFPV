class_name ArenaDecor
extends Node3D
## Small procedural set-dressing for the test arena: a glowing launch pad under
## the spawn point and tall perimeter light pylons that give the course scale
## and depth. All geometry is generated from primitives so the scene stays
## lightweight and self-contained.

@export var pad_position: Vector3 = Vector3(0.0, 0.0, 26.0)
@export var pad_size: float = 3.4

const PYLON_POSITIONS: Array[Vector2] = [
	Vector2(-28.0, 26.0),
	Vector2(28.0, 26.0),
	Vector2(-28.0, -34.0),
	Vector2(28.0, -34.0),
	Vector2(-38.0, -4.0),
	Vector2(38.0, -4.0),
]

var _dark_mat: StandardMaterial3D
var _cyan_mat: StandardMaterial3D
var _magenta_mat: StandardMaterial3D


func _ready() -> void:
	_build_materials()
	_build_launch_pad()
	_build_pylons()


func _build_materials() -> void:
	_dark_mat = StandardMaterial3D.new()
	_dark_mat.albedo_color = Color(0.055, 0.07, 0.095, 1.0)
	_dark_mat.metallic = 0.45
	_dark_mat.roughness = 0.42

	_cyan_mat = _make_emissive(Color(0.14, 0.82, 1.0, 1.0), 2.6)
	_magenta_mat = _make_emissive(Color(1.0, 0.30, 0.68, 1.0), 2.4)


func _make_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.3
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _build_launch_pad() -> void:
	var root := Node3D.new()
	root.name = "LaunchPad"
	root.position = pad_position
	add_child(root)

	# Dark pad base, barely raised above the grid floor.
	var base_size: float = pad_size
	_add_box(root, Vector3(base_size, 0.03, base_size), Vector3(0.0, 0.015, 0.0), _dark_mat, "PadBase", false)

	# Inner plate for a subtle two-tone look.
	_add_box(root, Vector3(base_size - 0.5, 0.012, base_size - 0.5), Vector3(0.0, 0.034, 0.0), _make_plate_material(), "PadPlate", false)

	# Glowing outline strips.
	var inset: float = 0.16
	var strip_len: float = base_size - inset * 2.0
	var strip_w: float = 0.065
	for side in [-1.0, 1.0]:
		_add_box(root, Vector3(strip_len, 0.018, strip_w), Vector3(0.0, 0.044, side * (base_size * 0.5 - inset)), _cyan_mat, "PadStrip", true)
		_add_box(root, Vector3(strip_w, 0.018, strip_len), Vector3(side * (base_size * 0.5 - inset), 0.044, 0.0), _cyan_mat, "PadStrip", true)

	# Corner brackets.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var corner := Vector3(sx * (base_size * 0.5 - inset), 0.05, sz * (base_size * 0.5 - inset))
			_add_box(root, Vector3(0.34, 0.03, 0.09), corner, _cyan_mat, "PadCorner", true)
			_add_box(root, Vector3(0.09, 0.03, 0.34), corner, _cyan_mat, "PadCorner", true)

	# Center marker cross on the pad.
	_add_box(root, Vector3(0.75, 0.012, 0.045), Vector3(0.0, 0.047, 0.0), _cyan_mat, "PadCross", true)
	_add_box(root, Vector3(0.045, 0.012, 0.75), Vector3(0.0, 0.047, 0.0), _cyan_mat, "PadCross", true)


func _make_plate_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.085, 0.12, 0.16, 1.0)
	m.metallic = 0.3
	m.roughness = 0.55
	return m


func _build_pylons() -> void:
	var container := Node3D.new()
	container.name = "LightPylons"
	add_child(container)

	var index: int = 0
	for p in PYLON_POSITIONS:
		var accent: StandardMaterial3D = _cyan_mat if index % 2 == 0 else _magenta_mat
		var pylon := Node3D.new()
		pylon.name = "Pylon%d" % (index + 1)
		pylon.position = Vector3(p.x, 0.0, p.y)
		container.add_child(pylon)

		# Solid dark mast with a matching collision box.
		_add_box(pylon, Vector3(0.58, 11.0, 0.58), Vector3(0.0, 5.5, 0.0), _dark_mat, "Mast", false)
		var body := StaticBody3D.new()
		body.name = "MastBody"
		body.collision_layer = 1
		body.collision_mask = 2
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.58, 11.0, 0.58)
		shape.shape = box
		shape.position = Vector3(0.0, 5.5, 0.0)
		body.add_child(shape)
		pylon.add_child(body)

		# Glowing beacon bands.
		_add_box(pylon, Vector3(0.66, 1.2, 0.66), Vector3(0.0, 8.9, 0.0), accent, "BeaconBandA", true)
		_add_box(pylon, Vector3(0.66, 0.28, 0.66), Vector3(0.0, 3.4, 0.0), accent, "BeaconBandB", true)
		_add_box(pylon, Vector3(0.72, 0.18, 0.72), Vector3(0.0, 11.08, 0.0), _dark_mat, "Cap", false)
		_add_box(pylon, Vector3(0.30, 0.10, 0.30), Vector3(0.0, 11.22, 0.0), accent, "BeaconTip", true)

		# A small colored light pools around the base for atmosphere.
		var light := OmniLight3D.new()
		light.name = "BeaconLight"
		light.position = Vector3(0.0, 8.9, 0.0)
		light.light_color = accent.albedo_color
		light.light_energy = 1.6
		light.omni_range = 14.0
		light.shadow_enabled = false
		pylon.add_child(light)
		index += 1


func _add_box(parent: Node3D, box_size: Vector3, box_pos: Vector3, mat: Material, node_name: String, glow_only: bool) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = box_pos
	if glow_only:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
