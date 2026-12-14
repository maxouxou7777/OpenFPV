class_name PassThroughGate
extends Area3D
## Pass-through race gate with directional checkpoint detection.
##
## The gate is an Area3D (with a sensor box inside the opening) and builds its
## frame, glowing LED strips, gate-number sign, omni light and energy field in
## code, so each gate only needs its transform, number, size and colour set in
## the scene. Nothing here blocks the drone: the frame is visual, not a solid
## collider.
##
## Detection is based on the tracked body's centre crossing the gate plane
## from front (+Z local) to back (-Z local) inside the opening. This is:
##   * direction-aware (wrong-way crossings do not count),
##   * independent of frame rate (safe at 240 Hz and high flight speeds),
##   * robust for slow passes and for stopping inside the opening.
##
## Local frame: the opening is centred on the origin in the XY plane, forward
## flight direction is -Z, and the frame surrounds the opening on all sides.

signal passed(gate_number: int)

enum GateState {
	PENDING = 0,
	ACTIVE = 1,
	PASSED = 2,
}

const GATE_SHADER: Shader = preload("res://assets/shaders/gate_field.gdshader")
const PASSED_COLOR := Color(0.30, 1.0, 0.58, 1.0)

@export var gate_number: int = 1
@export var gate_width: float = 4.2
@export var gate_height: float = 3.0
@export var frame_thickness: float = 0.24
@export var frame_depth: float = 0.22
@export var frame_color: Color = Color(0.10, 0.85, 1.0, 1.0)

var state: int = GateState.PENDING

var _tracked_body: PhysicsBody3D = null
var _has_prev: bool = false
var _prev_local: Vector3 = Vector3.ZERO
var _time: float = 0.0

# Runtime visuals / materials.
var _frame_mat: StandardMaterial3D
var _plate_mat: StandardMaterial3D
var _led_mat: StandardMaterial3D
var _field_mat: ShaderMaterial
var _number_labels: Array[Label3D] = []
var _light: OmniLight3D = null


func _ready() -> void:
	add_to_group("fpv_gates")
	_build_visuals()
	_build_sensor()
	set_gate_state(GateState.PENDING)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_gate_state(new_state: int) -> void:
	state = clampi(new_state, GateState.PENDING, GateState.PASSED)
	_apply_state_look()


func track_body(body: PhysicsBody3D) -> void:
	_tracked_body = body
	_has_prev = false
	_prev_local = Vector3.ZERO


## Clears the previous-side history so a teleport/reset cannot be mistaken for
## a gate crossing.
func reset_tracking() -> void:
	_has_prev = false


# ---------------------------------------------------------------------------
# Detection
# ---------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if _tracked_body == null or not is_instance_valid(_tracked_body):
		return
	var local_now: Vector3 = global_transform.affine_inverse() * _tracked_body.global_position
	if _has_prev:
		# Forward (local -Z) crossing: +Z side -> -Z side.
		if _prev_local.z > 0.0 and local_now.z <= 0.0:
			var denom: float = _prev_local.z - local_now.z
			if denom > 0.000001:
				var t: float = _prev_local.z / denom
				var cross: Vector3 = _prev_local.lerp(local_now, t)
				var half_w: float = gate_width * 0.5 - 0.05
				var half_h: float = gate_height * 0.5 - 0.05
				if absf(cross.x) <= half_w and absf(cross.y) <= half_h:
					passed.emit(gate_number)
	_prev_local = local_now
	_has_prev = true


# ---------------------------------------------------------------------------
# Visuals
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if state != GateState.ACTIVE:
		return
	_time += delta
	var pulse: float = 0.5 + 0.5 * sin(_time * 5.5)
	if _led_mat != null:
		_led_mat.emission = frame_color
		_led_mat.albedo_color = frame_color.lerp(Color.WHITE, 0.20 * pulse)
		_led_mat.emission_energy_multiplier = lerpf(2.4, 4.2, pulse)
	if _field_mat != null:
		_field_mat.set_shader_parameter("field_color", frame_color.lerp(Color.WHITE, 0.15 * pulse))
		_field_mat.set_shader_parameter("intensity", 0.65 + 0.35 * pulse)
	if _light != null:
		_light.light_color = frame_color
		_light.light_energy = lerpf(1.2, 2.3, pulse)
	var label_color: Color = frame_color.lerp(Color.WHITE, 0.25 + 0.20 * pulse)
	_set_label_color(label_color)


func _apply_state_look() -> void:
	if _led_mat == null:
		return
	match state:
		GateState.ACTIVE:
			_time = 0.0
			_led_mat.emission = frame_color
			_led_mat.albedo_color = frame_color
			_led_mat.emission_energy_multiplier = 3.2
			_field_mat.set_shader_parameter("field_color", frame_color)
			_field_mat.set_shader_parameter("intensity", 0.85)
			if _light != null:
				_light.light_color = frame_color
				_light.light_energy = 1.8
			_set_label_color(frame_color.lerp(Color.WHITE, 0.30))
		GateState.PASSED:
			var dim_green: Color = PASSED_COLOR.darkened(0.15)
			_led_mat.emission = PASSED_COLOR
			_led_mat.albedo_color = dim_green
			_led_mat.emission_energy_multiplier = 1.5
			_field_mat.set_shader_parameter("field_color", PASSED_COLOR)
			_field_mat.set_shader_parameter("intensity", 0.28)
			if _light != null:
				_light.light_color = PASSED_COLOR
				_light.light_energy = 0.45
			_set_label_color(PASSED_COLOR)
		_:
			var idle_color: Color = frame_color.darkened(0.35)
			_led_mat.emission = idle_color
			_led_mat.albedo_color = idle_color
			_led_mat.emission_energy_multiplier = 0.45
			_field_mat.set_shader_parameter("field_color", frame_color)
			_field_mat.set_shader_parameter("intensity", 0.0)
			if _light != null:
				_light.light_color = frame_color
				_light.light_energy = 0.0
			_set_label_color(frame_color.darkened(0.10))


func _set_label_color(color: Color) -> void:
	for label in _number_labels:
		if label != null:
			label.modulate = color


func _build_visuals() -> void:
	_frame_mat = StandardMaterial3D.new()
	_frame_mat.albedo_color = Color(0.045, 0.055, 0.075, 1.0)
	_frame_mat.metallic = 0.55
	_frame_mat.roughness = 0.38

	_plate_mat = StandardMaterial3D.new()
	_plate_mat.albedo_color = Color(0.085, 0.10, 0.13, 1.0)
	_plate_mat.metallic = 0.35
	_plate_mat.roughness = 0.45

	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = frame_color
	_led_mat.roughness = 0.3
	_led_mat.emission_enabled = true
	_led_mat.emission = frame_color
	_led_mat.emission_energy_multiplier = 1.0

	var w: float = gate_width
	var h: float = gate_height
	var t: float = frame_thickness
	var d: float = frame_depth

	# Main rectangular frame.
	_add_box(Vector3(t, h + 2.0 * t, d), Vector3(-(w * 0.5 + t * 0.5), 0.0, 0.0), _frame_mat, "PostLeft")
	_add_box(Vector3(t, h + 2.0 * t, d), Vector3(w * 0.5 + t * 0.5, 0.0, 0.0), _frame_mat, "PostRight")
	_add_box(Vector3(w, t, d), Vector3(0.0, h * 0.5 + t * 0.5, 0.0), _frame_mat, "BarTop")
	_add_box(Vector3(w, t, d), Vector3(0.0, -(h * 0.5 + t * 0.5), 0.0), _frame_mat, "BarBottom")

	# Corner gussets make the gate silhouette read clearly from a distance.
	var corner_size := Vector3(t * 1.55, t * 1.55, d * 1.16)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_add_box(corner_size, Vector3(sx * (w * 0.5 + t * 0.5), sy * (h * 0.5 + t * 0.5), 0.0), _plate_mat, "Corner")

	# Glowing strips around the opening on both faces of the frame.
	var strip_t: float = 0.058
	var strip_z: float = d * 0.5 + 0.018
	var strip_size_v := Vector3(strip_t, h, 0.036)
	var strip_size_h := Vector3(w, strip_t, 0.036)
	for face in [-1.0, 1.0]:
		var z: float = face * strip_z
		_add_led_box(strip_size_v, Vector3(-(w * 0.5 + 0.045), 0.0, z), "LedV")
		_add_led_box(strip_size_v, Vector3(w * 0.5 + 0.045, 0.0, z), "LedV")
		_add_led_box(strip_size_h, Vector3(0.0, h * 0.5 + 0.045, z), "LedH")
		_add_led_box(strip_size_h, Vector3(0.0, -(h * 0.5 + 0.045), z), "LedH")

	# Gate-number sign mounted above the top bar.
	var sign_y: float = h * 0.5 + t + 0.40
	var sign_size := Vector3(1.65, 0.72, 0.14)
	_add_box(sign_size, Vector3(0.0, sign_y, 0.0), _plate_mat, "SignPlate")
	_add_box(Vector3(0.08, 0.34, 0.08), Vector3(-0.55, h * 0.5 + t + 0.08, 0.0), _frame_mat, "SignStrut")
	_add_box(Vector3(0.08, 0.34, 0.08), Vector3(0.55, h * 0.5 + t + 0.08, 0.0), _frame_mat, "SignStrut")
	# Small glowing accent strip on the front and back of the sign.
	for face in [-1.0, 1.0]:
		_add_led_box(Vector3(1.36, 0.045, 0.02), Vector3(0.0, sign_y - 0.28, face * (0.07 + 0.012)), "SignStrip")

	# Two-sided number labels so the gate reads correctly from either side.
	var digit_font: Font = null
	if ResourceLoader.exists(UiStyle.FONT_MONO_PATH):
		digit_font = load(UiStyle.FONT_MONO_PATH) as Font
	var number_text: String = "%02d" % gate_number
	for face in [-1.0, 1.0]:
		var label := Label3D.new()
		label.name = "GateNumberFront" if face > 0.0 else "GateNumberBack"
		label.text = number_text
		if digit_font != null:
			label.font = digit_font
		label.font_size = 96
		label.pixel_size = 0.0042
		label.outline_size = 14
		label.outline_modulate = Color(0.01, 0.02, 0.035, 1.0)
		label.position = Vector3(0.0, sign_y, face * (0.07 + 0.012))
		label.rotation = Vector3(0.0, 0.0 if face > 0.0 else PI, 0.0)
		label.no_depth_test = false
		add_child(label)
		_number_labels.append(label)

	# Translucent energy field inside the opening (shader-driven).
	var field_mesh := QuadMesh.new()
	field_mesh.size = Vector2(w - 0.16, h - 0.16)
	_field_mat = ShaderMaterial.new()
	_field_mat.shader = GATE_SHADER
	_field_mat.set_shader_parameter("field_color", frame_color)
	_field_mat.set_shader_parameter("intensity", 0.0)
	var field := MeshInstance3D.new()
	field.name = "EnergyField"
	field.mesh = field_mesh
	field.material_override = _field_mat
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	field.position = Vector3.ZERO
	add_child(field)

	# Soft coloured light pooling around the active gate.
	_light = OmniLight3D.new()
	_light.name = "GateLight"
	_light.position = Vector3(0.0, 0.0, -0.25)
	_light.light_color = frame_color
	_light.light_energy = 0.0
	_light.omni_range = 9.0
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)


func _build_sensor() -> void:
	# Area3D sensor volume covering the opening. Detection itself uses the
	# plane-crossing logic above, which is exact for any tick rate.
	var sensor_shape := BoxShape3D.new()
	sensor_shape.size = Vector3(maxf(0.5, gate_width - 0.30), maxf(0.5, gate_height - 0.30), 0.55)
	var collision := CollisionShape3D.new()
	collision.name = "SensorShape"
	collision.shape = sensor_shape
	add_child(collision)


func _add_box(box_size: Vector3, box_pos: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = box_pos
	add_child(mi)
	return mi


func _add_led_box(box_size: Vector3, box_pos: Vector3, node_name: String) -> MeshInstance3D:
	var mi: MeshInstance3D = _add_box(box_size, box_pos, _led_mat, node_name)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
