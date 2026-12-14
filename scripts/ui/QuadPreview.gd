class_name QuadPreview
extends Node3D
## Clean 3D preview of a 5-inch freestyle FPV quadcopter for the Main Menu.
## Builds the frame, motors, props, camera, battery and antennas from simple
## primitives and sets up its own transparent-ready camera and lighting so it
## can live inside a SubViewport with transparent_bg enabled.

var _model: Node3D
var _time: float = 0.0

var _mat_carbon: StandardMaterial3D
var _mat_motor: StandardMaterial3D
var _mat_motor_dark: StandardMaterial3D
var _mat_copper: StandardMaterial3D
var _mat_prop: StandardMaterial3D
var _mat_prop_tip: StandardMaterial3D
var _mat_battery: StandardMaterial3D
var _mat_sage: StandardMaterial3D
var _mat_lens: StandardMaterial3D
var _mat_pcb: StandardMaterial3D
var _mat_metal: StandardMaterial3D


func _ready() -> void:
	_setup_environment_and_lighting()
	_build_materials()
	_build_quad()


func _process(delta: float) -> void:
	if _model == null:
		return
	_time += delta
	_model.rotation.y = 0.62 + sin(_time * 0.55) * 0.38
	_model.position.y = sin(_time * 0.9) * 0.004


func get_model_root() -> Node3D:
	return _model


# ---------------------------------------------------------------------------
# Scene helpers
# ---------------------------------------------------------------------------

func _setup_environment_and_lighting() -> void:
	if get_node_or_null("PreviewEnvironment") == null:
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.80, 0.88, 0.83)
		env.ambient_light_energy = 0.55
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.05
		var we := WorldEnvironment.new()
		we.name = "PreviewEnvironment"
		we.environment = env
		add_child(we)

	if get_node_or_null("PreviewCamera") == null:
		var cam := Camera3D.new()
		cam.name = "PreviewCamera"
		cam.fov = 34.0
		cam.near = 0.02
		cam.far = 20.0
		cam.position = Vector3(0.30, 0.19, 0.36)
		add_child(cam)
		cam.look_at(Vector3(0.0, 0.022, 0.0), Vector3.UP)
		cam.current = true

	if get_node_or_null("KeyLight") == null:
		var key := DirectionalLight3D.new()
		key.name = "KeyLight"
		key.rotation = Vector3(deg_to_rad(-48.0), deg_to_rad(-38.0), 0.0)
		key.light_color = Color(1.0, 0.96, 0.90)
		key.light_energy = 1.55
		add_child(key)

	if get_node_or_null("FillLight") == null:
		var fill := DirectionalLight3D.new()
		fill.name = "FillLight"
		fill.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(140.0), 0.0)
		fill.light_color = Color(0.76, 0.86, 0.92)
		fill.light_energy = 0.55
		add_child(fill)


func _build_materials() -> void:
	_mat_carbon = _std_material(Color(0.11, 0.12, 0.125), 0.28, 0.42)
	_mat_carbon.albedo_texture = ProceduralTextures.carbon_fiber()
	_mat_carbon.uv1_scale = Vector3(2.0, 2.0, 2.0)

	_mat_motor = _std_material(Color(0.45, 0.47, 0.48), 0.86, 0.26)
	_mat_motor_dark = _std_material(Color(0.13, 0.14, 0.15), 0.55, 0.42)
	_mat_copper = _std_material(Color(0.62, 0.36, 0.18), 0.72, 0.34)
	_mat_prop = _std_material(Color(0.17, 0.19, 0.20), 0.12, 0.38)
	_mat_prop_tip = _std_material(Color(0.74, 0.47, 0.23), 0.08, 0.42)
	_mat_battery = _std_material(Color(0.13, 0.15, 0.16), 0.06, 0.62)
	_mat_sage = _std_material(Color(0.47, 0.60, 0.51), 0.05, 0.58)
	_mat_pcb = _std_material(Color(0.10, 0.23, 0.16), 0.15, 0.52)
	_mat_metal = _std_material(Color(0.70, 0.72, 0.72), 0.90, 0.24)

	_mat_lens = StandardMaterial3D.new()
	_mat_lens.albedo_color = Color(0.04, 0.07, 0.12)
	_mat_lens.metallic = 0.75
	_mat_lens.roughness = 0.06


func _std_material(albedo: Color, metallic: float, roughness: float, emission: Color = Color(0, 0, 0, 0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	if emission.a > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = 1.2
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, node_name: String = "Box", basis: Basis = Basis.IDENTITY) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, node_name: String = "Cylinder", basis: Basis = Basis.IDENTITY, segments: int = 20) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------------------
# Quadcopter model
# ---------------------------------------------------------------------------

func _build_quad() -> void:
	_model = Node3D.new()
	_model.name = "QuadModel"
	add_child(_model)

	var frame := Node3D.new()
	frame.name = "Frame"
	_model.add_child(frame)

	# Carbon fibre bottom plate, top plate and four arms.
	_add_box(frame, Vector3(0.090, 0.004, 0.128), Vector3(0.0, 0.0, 0.0), _mat_carbon, "BottomPlate")
	_add_box(frame, Vector3(0.078, 0.003, 0.104), Vector3(0.0, 0.030, 0.004), _mat_carbon, "TopPlate")
	# Front bumper / camera guard.
	_add_box(frame, Vector3(0.060, 0.004, 0.012), Vector3(0.0, 0.006, -0.066), _mat_carbon, "FrontBumper")

	var corners: Array[Vector2] = [
		Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0)
	]
	var arm_offset: float = 0.080
	for corner in corners:
		var dx: float = corner.x * arm_offset
		var dz: float = corner.y * arm_offset
		var arm_len: float = sqrt(dx * dx + dz * dz) + 0.020
		var angle: float = atan2(dx, dz)
		var arm_basis := Basis(Vector3.UP, angle)
		_add_box(
			frame,
			Vector3(0.016, 0.0045, arm_len),
			Vector3(dx * 0.52, 0.002, dz * 0.52),
			_mat_carbon,
			"Arm",
			arm_basis
		)
		_build_motor_and_prop(frame, Vector3(dx, 0.004, dz), int(round(corner.x + corner.y)) + 2)

	# Flight controller stack between the plates.
	_add_box(frame, Vector3(0.032, 0.0025, 0.036), Vector3(0.0, 0.011, 0.006), _mat_pcb, "ESBBoard")
	_add_box(frame, Vector3(0.030, 0.0025, 0.034), Vector3(0.0, 0.019, 0.006), _mat_pcb, "FCBoard")
	var standoff_offsets: Array[Vector2] = [
		Vector2(-0.028, -0.030), Vector2(0.028, -0.030),
		Vector2(-0.028, 0.038), Vector2(0.028, 0.038),
	]
	for off in standoff_offsets:
		_add_cylinder(frame, 0.0022, 0.026, Vector3(off.x, 0.0145, off.y), _mat_metal, "Standoff", Basis.IDENTITY, 10)

	_build_camera(_model)
	_build_battery(_model)
	_build_antennas(_model)


func _build_motor_and_prop(parent: Node3D, motor_pos: Vector3, variant: int) -> void:
	var mount := Node3D.new()
	mount.name = "MotorMount"
	mount.position = motor_pos
	parent.add_child(mount)

	# Base, copper windings, bell and top cap.
	_add_cylinder(mount, 0.0158, 0.004, Vector3(0.0, 0.002, 0.0), _mat_motor_dark, "MotorBase", Basis.IDENTITY, 20)
	_add_cylinder(mount, 0.0136, 0.007, Vector3(0.0, 0.007, 0.0), _mat_copper, "MotorWindings", Basis.IDENTITY, 20)
	_add_cylinder(mount, 0.0152, 0.013, Vector3(0.0, 0.016, 0.0), _mat_motor, "MotorBell", Basis.IDENTITY, 24)
	_add_cylinder(mount, 0.0090, 0.003, Vector3(0.0, 0.0235, 0.0), _mat_motor_dark, "MotorTop", Basis.IDENTITY, 18)

	# Four small ventilation holes on the bell rim (tiny dark boxes).
	for i in 4:
		var a: float = float(i) * TAU / 4.0 + 0.35
		_add_box(
			mount,
			Vector3(0.0042, 0.0042, 0.0020),
			Vector3(cos(a) * 0.0150, 0.016, sin(a) * 0.0150),
			_mat_motor_dark,
			"BellVent",
			Basis(Vector3.UP, -a)
		)

	# Three-blade propeller with slightly pitched blades and muted orange tips.
	var prop := Node3D.new()
	prop.name = "Propeller"
	prop.position = Vector3(0.0, 0.0265, 0.0)
	prop.rotation.y = float(variant) * 0.63
	mount.add_child(prop)
	_add_cylinder(prop, 0.0065, 0.005, Vector3.ZERO, _mat_motor_dark, "PropHub", Basis.IDENTITY, 14)
	for blade_index in 3:
		var blade_root := Node3D.new()
		blade_root.name = "Blade%d" % blade_index
		blade_root.rotation.y = float(blade_index) * TAU / 3.0
		prop.add_child(blade_root)
		var pitch: Basis = Basis(Vector3.RIGHT, deg_to_rad(13.0))
		_add_box(blade_root, Vector3(0.056, 0.0016, 0.0125), Vector3(0.031, 0.0, 0.0), _mat_prop, "Blade", pitch)
		_add_box(blade_root, Vector3(0.014, 0.0017, 0.0110), Vector3(0.0615, 0.0, 0.0), _mat_prop_tip, "BladeTip", pitch)


func _build_camera(parent: Node3D) -> void:
	var cam_mount := Node3D.new()
	cam_mount.name = "FPVCamera"
	cam_mount.position = Vector3(0.0, 0.030, -0.052)
	cam_mount.rotation.x = deg_to_rad(18.0)
	parent.add_child(cam_mount)

	# Side cheeks holding the camera.
	_add_box(cam_mount, Vector3(0.004, 0.026, 0.022), Vector3(-0.016, 0.0, 0.004), _mat_carbon, "CameraCheekL")
	_add_box(cam_mount, Vector3(0.004, 0.026, 0.022), Vector3(0.016, 0.0, 0.004), _mat_carbon, "CameraCheekR")
	_add_box(cam_mount, Vector3(0.028, 0.022, 0.020), Vector3(0.0, 0.002, -0.004), _mat_motor_dark, "CameraBody")
	# Lens barrel pointing forward (-Z).
	var barrel := _add_cylinder(cam_mount, 0.0080, 0.010, Vector3(0.0, 0.002, -0.018), _mat_motor, "LensBarrel", Basis(Vector3.RIGHT, PI * 0.5), 20)
	barrel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glass := _add_cylinder(cam_mount, 0.0064, 0.002, Vector3(0.0, 0.002, -0.0235), _mat_lens, "LensGlass", Basis(Vector3.RIGHT, PI * 0.5), 20)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_battery(parent: Node3D) -> void:
	var pack := Node3D.new()
	pack.name = "LiPoPack"
	pack.position = Vector3(0.0, 0.045, 0.006)
	parent.add_child(pack)

	_add_box(pack, Vector3(0.036, 0.024, 0.072), Vector3.ZERO, _mat_battery, "BatteryWrap")
	_add_box(pack, Vector3(0.039, 0.0022, 0.011), Vector3(0.0, 0.0125, -0.018), _mat_sage, "BatteryStrapFront")
	_add_box(pack, Vector3(0.039, 0.0022, 0.011), Vector3(0.0, 0.0125, 0.020), _mat_sage, "BatteryStrapRear")
	_add_box(pack, Vector3(0.030, 0.0012, 0.020), Vector3(0.0, 0.0122, 0.001), _mat_sage, "BatteryLabel")
	# Balance lead / power connector at the rear.
	_add_box(pack, Vector3(0.010, 0.007, 0.008), Vector3(0.0, 0.002, 0.040), _mat_motor_dark, "XT60")
	_add_box(pack, Vector3(0.030, 0.0012, 0.030), Vector3(0.0, -0.0128, 0.0), _mat_sage, "GripPad")


func _build_antennas(parent: Node3D) -> void:
	var rear := Node3D.new()
	rear.name = "Antennas"
	rear.position = Vector3(0.0, 0.030, 0.050)
	parent.add_child(rear)

	# Two angled VTX antennas with compact lollipop heads.
	var angles: Array[float] = [-0.42, 0.42]
	for i in 2:
		var arm := Node3D.new()
		arm.name = "Antenna%d" % (i + 1)
		arm.rotation = Vector3(deg_to_rad(-24.0), angles[i], 0.0)
		rear.add_child(arm)
		_add_cylinder(arm, 0.0014, 0.052, Vector3(0.0, 0.026, 0.0), _mat_motor_dark, "AntennaStem", Basis.IDENTITY, 8)
		_add_cylinder(arm, 0.0042, 0.014, Vector3(0.0, 0.057, 0.0), _mat_sage, "AntennaHead", Basis.IDENTITY, 12)
		_add_cylinder(arm, 0.0045, 0.004, Vector3(0.0, 0.0645, 0.0), _mat_sage, "AntennaCap", Basis.IDENTITY, 12)
