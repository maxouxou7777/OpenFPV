class_name QuadPhysics
extends RigidBody3D
## 5-inch-class FPV quadcopter physics model on top of Godot's RigidBody3D
## (Jolt Physics, 240 Hz).
##
## Model overview
## --------------
## * Four motors at the corners of an X frame, each producing thrust along the
##   body's local +Y axis. Motor thrust uses a first-order spool lag with
##   separate spin-up and spin-down time constants.
## * Attitude control is an acro-mode rate PID. Stick inputs are converted to
##   target angular velocities (deg/s) by BetaflightRates, smoothed slightly,
##   and tracked by a model-following PID whose output is allocated to the four
##   motors by an X-quad mixer.
## * "Air mode" allocation: the throttle base is shifted so the lowest motor
##   stays at idle and the highest never exceeds 100 %, keeping full attitude
##   authority at any throttle position (including zero throttle).
## * Yaw torque comes from propeller drag reaction torques, not from thin air,
##   so yaw authority scales with motor thrust.
## * Quadratic aerodynamic drag: F = -k * |v| * v. A small quadratic angular
##   drag term is applied as well.
## * A simulated LiPo pack (cells, capacity, internal resistance) sags under
##   motor current and drains over time; its loaded voltage feeds the OSD.
##
## Units are SI (metres, kilograms, newtons, seconds); angles exposed to the UI
## are degrees. In Godot's local frame: +X = right, +Y = up, -Z = forward.

signal armed_changed(is_armed: bool)
signal drone_reset()

enum DronePreset {
	TINY_WHOOP = 0,
	CINEWHOOP_3 = 1,
	FREESTYLE_5 = 2,
	LONG_RANGE_7 = 3,
}

# ---------------------------------------------------------------------------
# Drone presets
# ---------------------------------------------------------------------------
# inertia = (pitch about X, yaw about Y, roll about Z) in kg*m^2.
# max_thrust_each is the thrust of one motor at 100 % command, in newtons.
# yaw_torque_coeff is propeller drag torque per newton of thrust (metres).
# battery_internal_resistance is the whole-pack internal resistance in ohms.

const DRONE_PRESETS: Array[Dictionary] = [
	{
		"name": "Tiny Whoop 65",
		"tagline": "1S · 65 mm · 32 g",
		"mass": 0.032,
		"arm_offset": 0.023,
		"max_thrust_each": 0.20,
		"inertia": Vector3(0.000028, 0.000055, 0.000028),
		"yaw_torque_coeff": 0.020,
		"spool_up": 0.025,
		"spool_down": 0.040,
		"idle_throttle": 0.06,
		"drag_k": 0.0035,
		"angular_drag_k": 0.0000015,
		"battery_cells": 1,
		"battery_capacity_mah": 300.0,
		"battery_internal_resistance": 0.060,
		"motor_current_full": 7.0,
		"electronics_current": 0.15,
		"collision_radius": 0.075,
	},
	{
		"name": "Cinewhoop 3\"",
		"tagline": "4S · 3-inch ducted · 280 g",
		"mass": 0.28,
		"arm_offset": 0.055,
		"max_thrust_each": 2.4,
		"inertia": Vector3(0.0012, 0.0024, 0.0012),
		"yaw_torque_coeff": 0.014,
		"spool_up": 0.035,
		"spool_down": 0.055,
		"idle_throttle": 0.06,
		"drag_k": 0.011,
		"angular_drag_k": 0.00008,
		"battery_cells": 4,
		"battery_capacity_mah": 850.0,
		"battery_internal_resistance": 0.030,
		"motor_current_full": 18.0,
		"electronics_current": 0.30,
		"collision_radius": 0.12,
	},
	{
		"name": "Freestyle 5\"",
		"tagline": "4S · 5-inch freestyle · 650 g",
		"mass": 0.65,
		"arm_offset": 0.080,
		"max_thrust_each": 6.0,
		"inertia": Vector3(0.0058, 0.0115, 0.0056),
		"yaw_torque_coeff": 0.016,
		"spool_up": 0.040,
		"spool_down": 0.065,
		"idle_throttle": 0.055,
		"drag_k": 0.016,
		"angular_drag_k": 0.0005,
		"battery_cells": 4,
		"battery_capacity_mah": 1300.0,
		"battery_internal_resistance": 0.015,
		"motor_current_full": 28.0,
		"electronics_current": 0.35,
		"collision_radius": 0.16,
	},
	{
		"name": "Long Range 7\"",
		"tagline": "6S · 7-inch long range · 1150 g",
		"mass": 1.15,
		"arm_offset": 0.110,
		"max_thrust_each": 8.0,
		"inertia": Vector3(0.017, 0.032, 0.017),
		"yaw_torque_coeff": 0.024,
		"spool_up": 0.055,
		"spool_down": 0.085,
		"idle_throttle": 0.055,
		"drag_k": 0.028,
		"angular_drag_k": 0.0012,
		"battery_cells": 6,
		"battery_capacity_mah": 2200.0,
		"battery_internal_resistance": 0.012,
		"motor_current_full": 30.0,
		"electronics_current": 0.50,
		"collision_radius": 0.19,
	},
]

# Physical motor layout: order is FR, FL, RL, RR.
# MOTOR_XZ is the unit corner in body X/Z; multiplied by arm_offset.
const MOTOR_NAMES: Array[String] = ["FR", "FL", "RL", "RR"]
const MOTOR_XZ: Array[Vector2] = [Vector2(1.0, -1.0), Vector2(-1.0, -1.0), Vector2(-1.0, 1.0), Vector2(1.0, 1.0)]
# +1 = propeller spins counter-clockwise seen from above (FR, RL),
# -1 = clockwise (FL, RR). The reaction torque on the frame is opposite.
const MOTOR_SPIN: Array[float] = [1.0, -1.0, 1.0, -1.0]

# Acro rate controller (torque-level, derivative-free rate loop):
#   alpha_des = tracking_gain * (target - omega) + integral_gain * integral
#   torque    = inertia * alpha_des
# Keeping the loop first-order avoids derivative noise at 240 Hz while still
# giving crisp stick response; the small integral slowly removes the tiny
# steady-state error caused by angular drag and motor spool lag.
const RATE_TRACKING_GAIN_RP := 110.0
const RATE_INTEGRAL_GAIN_RP := 9.0
const RATE_TRACKING_GAIN_YAW := 62.0
const RATE_INTEGRAL_GAIN_YAW := 5.0
const RATE_TARGET_SMOOTHING_TAU := 0.012

const MAX_ANGULAR_ACCEL_RP := 1800.0
const MAX_ANGULAR_ACCEL_YAW := 600.0
const INTEGRAL_CLAMP_RP := 0.8
const INTEGRAL_CLAMP_YAW := 1.5

@export_range(0.0, 60.0, 1.0) var camera_tilt_deg: float = 25.0
@export var preset_index: int = DronePreset.FREESTYLE_5

## Set by TestArena before first reset. The quad remains usable standalone
## (without an input provider it simply falls / rests under gravity).
var input_provider: InputProvider = null
var rates: BetaflightRates = null

# Public telemetry (read by the HUD every frame).
var battery_voltage: float = 16.8
var battery_percent: float = 1.0
var battery_current: float = 0.0

# ---------------------------------------------------------------------------
# Runtime state
# ---------------------------------------------------------------------------
var _camera: Camera3D = null
var _armed: bool = false

# Current preset parameters (copied out of DRONE_PRESETS for fast access).
var _mass: float = 0.65
var _arm_offset: float = 0.080
var _max_thrust_each: float = 6.0
var _yaw_torque_coeff: float = 0.016
var _spool_up: float = 0.040
var _spool_down: float = 0.065
var _idle_throttle: float = 0.055
var _drag_k: float = 0.016
var _angular_drag_k: float = 0.0005
var _collision_radius: float = 0.16
var _battery_cells: int = 4
var _battery_capacity_mah: float = 1300.0
var _battery_internal_resistance: float = 0.015
var _motor_current_full: float = 28.0
var _electronics_current: float = 0.35

var _gravity_accel: float = 9.8
var _motor_commands: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _motor_state: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])

# Controller state.
var _integral: Vector3 = Vector3.ZERO
var _target_smoothed: Vector3 = Vector3.ZERO
var _control_fresh: bool = true

# Battery state.
var _mah_used: float = 0.0

# Spawn placement.
var _spawn_foot_transform: Transform3D = Transform3D.IDENTITY
var _spawn_clearance: float = 0.02


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	rates = BetaflightRates.new()
	input_provider = null
	_camera = get_node_or_null("FPVCamera") as Camera3D

	# All damping and drag are modelled explicitly.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	gravity_scale = 1.0
	can_sleep = true

	_gravity_accel = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * gravity_scale
	_apply_preset_parameters()

	# Derive a sensible default spawn foot below the scene position. TestArena
	# overrides this with the SpawnPoint marker's transform.
	_spawn_foot_transform = global_transform
	_spawn_foot_transform.origin.y -= _collision_radius + 0.015
	_spawn_clearance = 0.015

	set_camera_tilt(camera_tilt_deg)
	reset_to_spawn()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func is_armed() -> bool:
	return _armed


func toggle_armed() -> void:
	set_armed(not _armed)


func set_armed(value: bool) -> void:
	if _armed == value:
		return
	_armed = value
	_clear_control_state()
	if _armed:
		sleeping = false
	armed_changed.emit(_armed)


## 0..1 throttle needed to hover at the current mass and motor thrust.
func get_hover_throttle() -> float:
	return clampf((_mass * _gravity_accel) / maxf(0.0001, 4.0 * _max_thrust_each), 0.0, 1.0)


func get_thrust_to_weight() -> float:
	return (4.0 * _max_thrust_each) / maxf(0.0001, _mass * _gravity_accel)


func get_preset_name() -> String:
	return str(DRONE_PRESETS[preset_index]["name"])


func get_preset_tagline() -> String:
	return str(DRONE_PRESETS[preset_index]["tagline"])


func get_preset_parameters() -> Dictionary:
	return DRONE_PRESETS[preset_index]


## Switches the physical drone preset. The quad is reset to its spawn pad
## because mass, inertia and collision size all change.
func apply_drone_preset(index: int) -> void:
	preset_index = clampi(index, 0, DRONE_PRESETS.size() - 1)
	_apply_preset_parameters()
	reset_to_spawn()


func set_camera_tilt(degrees: float) -> void:
	camera_tilt_deg = clampf(degrees, 0.0, 60.0)
	if _camera != null:
		# Positive X rotation pitches the camera's view upwards on the quad.
		_camera.rotation = Vector3(deg_to_rad(camera_tilt_deg), 0.0, 0.0)


func set_spawn_transform(foot_transform: Transform3D, clearance: float = 0.02) -> void:
	_spawn_foot_transform = foot_transform
	_spawn_clearance = clearance


## Instant reset: teleport to the launch pad, stop all motion, disarm, clear
## motors, controller state and battery. Wired to the R key by TestArena.
func reset_to_spawn() -> void:
	_armed = false
	_motor_commands.fill(0.0)
	_motor_state.fill(0.0)
	_clear_control_state()
	_mah_used = 0.0
	battery_percent = 1.0
	battery_current = 0.0
	battery_voltage = _battery_cells * 4.2

	global_transform = _make_spawn_transform()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false
	reset_physics_interpolation()

	armed_changed.emit(false)
	drone_reset.emit()


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func get_speed_ms() -> float:
	return linear_velocity.length()


func get_battery_cells() -> int:
	return _battery_cells


func get_battery_capacity_mah() -> float:
	return _battery_capacity_mah


func get_motor_states() -> PackedFloat32Array:
	return _motor_state.duplicate()


func get_motor_commands() -> PackedFloat32Array:
	return _motor_commands.duplicate()


# ---------------------------------------------------------------------------
# Physics step (240 Hz)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	# 1. Compute motor commands (zero while disarmed).
	if _armed and input_provider != null and rates != null:
		_motor_commands = _compute_motor_commands(delta)
	else:
		_motor_commands.fill(0.0)

	# 2. Spool motors toward their commands with spin-up / spin-down inertia.
	for i in 4:
		var target: float = _motor_commands[i]
		var current: float = _motor_state[i]
		var tau: float = _spool_up if target > current else _spool_down
		var k: float = 1.0 - exp(-delta / maxf(0.001, tau))
		var next: float = lerpf(current, target, k)
		if target <= 0.0 and next < 0.0005:
			next = 0.0
		_motor_state[i] = next

	# 3. Apply thrust, motor torques and aerodynamic drag.
	_apply_motor_forces_and_drag()

	# 4. Advance the simulated battery.
	_update_battery(delta)


func _compute_motor_commands(delta: float) -> PackedFloat32Array:
	var sticks_roll: float = clampf(input_provider.roll, -1.0, 1.0)
	var sticks_pitch: float = clampf(input_provider.pitch, -1.0, 1.0)
	var sticks_yaw: float = clampf(input_provider.yaw, -1.0, 1.0)

	# Betaflight rate curves -> target angular velocities in deg/s.
	var roll_dps: float = rates.rate_for_axis(BetaflightRates.Axis.ROLL, sticks_roll)
	var pitch_dps: float = rates.rate_for_axis(BetaflightRates.Axis.PITCH, sticks_pitch)
	var yaw_dps: float = rates.rate_for_axis(BetaflightRates.Axis.YAW, sticks_yaw)

	# Convert pilot conventions to Godot's body axes:
	#   +X rotation = nose up     -> pitch stick forward (+1) needs negative X
	#   +Y rotation = yaw left    -> yaw stick right (+1) needs negative Y
	#   +Z rotation = roll left   -> roll stick right (+1) needs negative Z
	var limit_rad: float = deg_to_rad(BetaflightRates.DEFAULT_RATE_LIMIT_DPS)
	var raw_target := Vector3(
		clampf(-deg_to_rad(pitch_dps), -limit_rad, limit_rad),
		clampf(-deg_to_rad(yaw_dps), -limit_rad, limit_rad),
		clampf(-deg_to_rad(roll_dps), -limit_rad, limit_rad)
	)

	# World-space angular velocity -> body-local.
	var basis: Basis = global_transform.basis.orthonormalized()
	var omega_local: Vector3 = basis.inverse() * angular_velocity

	if _control_fresh:
		# Start from a clean controller state after arming or resetting.
		_control_fresh = false
		_target_smoothed = Vector3.ZERO
		_integral = Vector3.ZERO

	# Light setpoint smoothing (comparable to Betaflight RC smoothing).
	var smooth_k: float = 1.0 - exp(-delta / RATE_TARGET_SMOOTHING_TAU)
	_target_smoothed = _target_smoothed.lerp(raw_target, smooth_k)

	var error: Vector3 = _target_smoothed - omega_local
	_integral += error * delta
	_integral = _integral.clamp(
		Vector3(-INTEGRAL_CLAMP_RP, -INTEGRAL_CLAMP_YAW, -INTEGRAL_CLAMP_RP),
		Vector3(INTEGRAL_CLAMP_RP, INTEGRAL_CLAMP_YAW, INTEGRAL_CLAMP_RP)
	)

	# Rate error -> desired angular acceleration (rad/s^2).
	var alpha := Vector3(
		RATE_TRACKING_GAIN_RP * error.x + RATE_INTEGRAL_GAIN_RP * _integral.x,
		RATE_TRACKING_GAIN_YAW * error.y + RATE_INTEGRAL_GAIN_YAW * _integral.y,
		RATE_TRACKING_GAIN_RP * error.z + RATE_INTEGRAL_GAIN_RP * _integral.z
	)
	alpha.x = clampf(alpha.x, -MAX_ANGULAR_ACCEL_RP, MAX_ANGULAR_ACCEL_RP)
	alpha.y = clampf(alpha.y, -MAX_ANGULAR_ACCEL_YAW, MAX_ANGULAR_ACCEL_YAW)
	alpha.z = clampf(alpha.z, -MAX_ANGULAR_ACCEL_RP, MAX_ANGULAR_ACCEL_RP)

	# Desired torque about body axes = inertia * angular acceleration.
	var torque_local := Vector3(
		alpha.x * inertia.x,
		alpha.y * inertia.y,
		alpha.z * inertia.z
	)

	# Convert desired torque into normalized motor differentials.
	#   pitch torque (+X): front motors - rear motors
	#   roll  torque (+Z): right motors - left motors
	#   yaw   torque (+Y): clockwise props (FL, RR) - counter-clockwise props (FR, RL)
	var rp_scale: float = 1.0 / maxf(0.000001, 4.0 * _arm_offset * _max_thrust_each)
	var yaw_scale: float = 1.0 / maxf(0.000001, 4.0 * _yaw_torque_coeff * _max_thrust_each)
	var mix_pitch: float = clampf(torque_local.x * rp_scale, -1.0, 1.0)
	var mix_roll: float = clampf(torque_local.z * rp_scale, -1.0, 1.0)
	var mix_yaw: float = clampf(torque_local.y * yaw_scale, -1.0, 1.0)

	# Per-motor mixing (order: FR, FL, RL, RR).
	var delta_cmds: Array[float] = [
		mix_roll + mix_pitch - mix_yaw,   # FR: right, front, CCW
		-mix_roll + mix_pitch + mix_yaw,  # FL: left,  front, CW
		-mix_roll - mix_pitch - mix_yaw,  # RL: left,  rear,  CCW
		mix_roll - mix_pitch + mix_yaw,   # RR: right, rear,  CW
	]

	# Air-mode allocation: fit the differential inside [idle, 1.0] around the
	# throttle base. If the request is too large to fit, scale it symmetrically
	# so torque direction is preserved.
	var min_d: float = delta_cmds.min()
	var max_d: float = delta_cmds.max()
	var span: float = max_d - min_d
	var capacity: float = 1.0 - _idle_throttle
	if span > capacity and span > 0.000001:
		var scale: float = capacity / span
		for i in 4:
			delta_cmds[i] *= scale
		min_d *= scale
		max_d *= scale

	var lower_base: float = _idle_throttle - min_d
	var upper_base: float = 1.0 - max_d
	var throttle_01: float = input_provider.get_throttle_01()
	var base: float = clampf(throttle_01, lower_base, upper_base)

	var commands := PackedFloat32Array()
	commands.resize(4)
	for i in 4:
		commands[i] = clampf(base + delta_cmds[i], 0.0, 1.0)
	return commands


func _apply_motor_forces_and_drag() -> void:
	var basis: Basis = global_transform.basis.orthonormalized()

	var force_local := Vector3.ZERO
	var torque_local := Vector3.ZERO

	# Motor thrust and the torques they create about the centre of mass.
	for i in 4:
		var thrust: float = _max_thrust_each * _motor_state[i]
		force_local.y += thrust

		var motor_pos := Vector3(MOTOR_XZ[i].x * _arm_offset, 0.0, MOTOR_XZ[i].y * _arm_offset)
		var thrust_vec := Vector3(0.0, thrust, 0.0)
		torque_local += motor_pos.cross(thrust_vec)
		# Propeller drag reaction torque about the body Y (yaw) axis.
		torque_local.y += -MOTOR_SPIN[i] * _yaw_torque_coeff * thrust

	# Quadratic aerodynamic drag: F = -k * |v| * v (world space).
	var velocity: Vector3 = linear_velocity
	var speed: float = velocity.length()
	if speed > 0.0001:
		apply_central_force(-velocity * (_drag_k * speed))

	# Quadratic angular drag in body space (subtle, keeps spins in check).
	var omega_local: Vector3 = basis.inverse() * angular_velocity
	var omega_speed: float = omega_local.length()
	if omega_speed > 0.0001:
		torque_local -= omega_local * (_angular_drag_k * omega_speed)

	# Convert body forces/torques back to world space for the physics server.
	apply_central_force(basis * force_local)
	apply_torque(basis * torque_local)


func _update_battery(delta: float) -> void:
	# Approximate per-motor current draw: full-throttle current scaled by
	# throttle^1.8, plus avionics current.
	var current: float = _electronics_current
	for i in 4:
		current += _motor_current_full * pow(_motor_state[i], 1.8)
	battery_current = current

	# Drain capacity (mAh): current [A] * time [s] / 3.6 = mAh.
	_mah_used += current * delta / 3.6
	var soc: float = clampf(1.0 - _mah_used / maxf(1.0, _battery_capacity_mah), 0.0, 1.0)
	battery_percent = soc

	# Open-circuit voltage per cell: 3.30 V empty .. 4.20 V full, slightly
	# curved like a real LiPo discharge. Loaded pack voltage sags by I * R.
	var ocv_cell: float = 3.30 + 0.90 * (0.85 * soc + 0.15 * sqrt(soc))
	var loaded_pack: float = float(_battery_cells) * ocv_cell - current * _battery_internal_resistance
	battery_voltage = maxf(float(_battery_cells) * 2.65, loaded_pack)


# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func _clear_control_state() -> void:
	_integral = Vector3.ZERO
	_target_smoothed = Vector3.ZERO
	_control_fresh = true


func _make_spawn_transform() -> Transform3D:
	var t := Transform3D.IDENTITY
	t.basis = _spawn_foot_transform.basis.orthonormalized()
	t.origin = _spawn_foot_transform.origin + Vector3(0.0, _collision_radius + _spawn_clearance, 0.0)
	return t


## Read-only telemetry snapshot for the procedural audio engine. This does
## not modify any flight, motor, rate or battery state.
func get_audio_telemetry() -> Dictionary:
	return {
		"armed": _armed,
		"motors": _motor_state.duplicate(),
		"preset_index": preset_index,
		"velocity": linear_velocity,
		"angular_velocity": angular_velocity,
		"basis": global_transform.basis,
		"hover_throttle": get_hover_throttle(),
		"speed_ms": linear_velocity.length(),
	}


func get_motor_thrust_norm() -> PackedFloat32Array:
	return _motor_state.duplicate()


func _apply_preset_parameters() -> void:
	var p: Dictionary = DRONE_PRESETS[preset_index]
	_mass = float(p["mass"])
	_arm_offset = float(p["arm_offset"])
	_max_thrust_each = float(p["max_thrust_each"])
	_yaw_torque_coeff = float(p["yaw_torque_coeff"])
	_spool_up = float(p["spool_up"])
	_spool_down = float(p["spool_down"])
	_idle_throttle = float(p["idle_throttle"])
	_drag_k = float(p["drag_k"])
	_angular_drag_k = float(p["angular_drag_k"])
	_collision_radius = float(p["collision_radius"])
	_battery_cells = int(p["battery_cells"])
	_battery_capacity_mah = float(p["battery_capacity_mah"])
	_battery_internal_resistance = float(p["battery_internal_resistance"])
	_motor_current_full = float(p["motor_current_full"])
	_electronics_current = float(p["electronics_current"])

	mass = _mass
	var preset_inertia: Vector3 = p["inertia"]
	inertia = preset_inertia

	# Resize the collision sphere to match the selected frame size.
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node != null and shape_node.shape is SphereShape3D:
		var sphere: SphereShape3D = shape_node.shape.duplicate() as SphereShape3D
		sphere.radius = _collision_radius
		shape_node.shape = sphere

	# Mass changed, so refresh the defaults for a fresh battery.
	battery_percent = 1.0
	battery_voltage = float(_battery_cells) * 4.2
	battery_current = 0.0
