class_name TestArena
extends Node3D
## Natural daytime freestyle field.
##
## Coordinates the playable scene:
##   * wires InputProvider hotkeys to the quad (arm/disarm, reset),
##   * applies session flight settings / drone preset changes,
##   * hands state to the minimal OSD and pause menu.
##
## There are no race gates, no lap timer and no checkpoint logic: the field is
## open for free freestyle flight around concrete blocks, trees and a small
## open metal shed.

@onready var input_provider: InputProvider = $InputProvider
@onready var quad: QuadPhysics = $Quad
@onready var spawn_point: Marker3D = $SpawnPoint
@onready var motor_audio: MotorAudio = $MotorAudio
@onready var hud: FPVHud = $HUD


func _ready() -> void:
	_connect_signals()
	_wire_quad()

	if motor_audio != null:
		motor_audio.setup(quad)

	# HUD owns all UI; it only needs state getters from the quad / provider.
	hud.setup(input_provider, quad, self)
	FlightSettings.apply_graphics_settings(self)

	_sync_input_hover()
	input_provider.reset_transient_state()


# ---------------------------------------------------------------------------
# Wiring
# ---------------------------------------------------------------------------

func _wire_quad() -> void:
	quad.input_provider = input_provider
	quad.set_spawn_transform(spawn_point.global_transform, 0.02)
	quad.armed_changed.connect(_on_quad_armed_changed)
	# Apply rates, drone preset and camera tilt chosen in the Main Menu.
	FlightSettings.apply_to_quad(quad)
	quad.reset_to_spawn()
	_sync_input_hover()


func _connect_signals() -> void:
	input_provider.arm_toggle_requested.connect(_on_arm_toggle_requested)
	input_provider.reset_requested.connect(_on_reset_requested)
	input_provider.calibration_state_changed.connect(_on_calibration_state_changed)
	input_provider.turtle_mode_changed.connect(_on_turtle_mode_changed)
	hud.drone_preset_changed.connect(_on_drone_preset_changed)


func _sync_input_hover() -> void:
	# The keyboard fallback throttle springs back to the current drone's hover
	# throttle, keeping it flyable without a physical radio.
	input_provider.set_keyboard_hover_throttle(quad.get_hover_throttle())


# ---------------------------------------------------------------------------
# Input / HUD actions
# ---------------------------------------------------------------------------

func _on_arm_toggle_requested() -> void:
	quad.toggle_armed()


func _on_reset_requested() -> void:
	quad.reset_to_spawn()
	input_provider.reset_transient_state()


func _on_quad_armed_changed(_armed: bool) -> void:
	pass


func _on_calibration_state_changed() -> void:
	# Safety: calibration needs the aircraft on the ground and hands off the
	# sticks. Disarm automatically when the wizard opens.
	if input_provider.calibration_active and quad.is_armed():
		quad.set_armed(false)


func _on_drone_preset_changed(preset_index: int) -> void:
	FlightSettings.preset_index = clampi(preset_index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	quad.apply_drone_preset(FlightSettings.preset_index)
	FlightSettings.sync_from_quad(quad)
	_sync_input_hover()
	input_provider.reset_transient_state()


## Simple Turtle Mode action: if the disarmed quad is resting upside-down,
## stand it back upright without changing the flight model.
func _on_turtle_mode_changed(active: bool) -> void:
	if not active or quad == null:
		return
	if quad.is_armed():
		return
	var up: Vector3 = quad.global_transform.basis.y.normalized()
	if up.dot(Vector3.UP) > 0.3:
		return
	var yaw: float = quad.global_rotation.y
	quad.global_transform = Transform3D(Basis(Vector3.UP, yaw), quad.global_position + Vector3(0.0, 0.12, 0.0))
	quad.linear_velocity = Vector3.ZERO
	quad.angular_velocity = Vector3.ZERO
