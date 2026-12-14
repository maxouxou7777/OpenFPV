class_name InputProvider
extends Node
## Unified input layer for OpenFPV.
##
## The provider turns either USB HID radio/gamepad axes OR a keyboard + mouse
## fallback into four normalized flight channels:
##
##   roll      -1 (left)     .. +1 (right)
##   pitch     -1 (back)     .. +1 (forward / stick up)
##   yaw       -1 (left)     .. +1 (right)
##   throttle  -1 (0 %)      .. +1 (100 %)      (use get_throttle_01() for 0..1)
##
## Physical sticks are modelled as four gimbal axes:
##   LEFT_X, LEFT_Y, RIGHT_X, RIGHT_Y
## Mode 2 maps LEFT_Y -> throttle, RIGHT_Y -> pitch (plus yaw/roll on X).
## Mode 1 maps LEFT_Y -> pitch,    RIGHT_Y -> throttle.
## This mirrors real radios, so a transmitter set to Mode 1 or Mode 2 only
## needs the matching mode selected here; axis calibration stays valid.
##
## Interactive calibration is implemented as a small state machine driven by
## AxisCalibrationWizard.gd. The state is exposed as public properties and
## changes are announced through `calibration_state_changed`.
##
## Settings are persisted to `user://openfpv_input.cfg`.

# ---------------------------------------------------------------------------
# Public types / signals
# ---------------------------------------------------------------------------

enum InputMode {
	HARDWARE = 0,
	KEYBOARD_MOUSE = 1,
}

enum StickMode {
	MODE_1 = 1,
	MODE_2 = 2,
}

enum Gimbal {
	LEFT_X = 0,
	LEFT_Y = 1,
	RIGHT_X = 2,
	RIGHT_Y = 3,
}

enum CalibrationStage {
	IDLE = 0,
	READY = 1,
	CAPTURE = 2,
}

signal input_mode_changed(effective_mode: int)
signal stick_mode_changed(mode: int)
signal deadzone_changed(value: float)
signal hardware_changed(connected_count: int)
signal gimbal_config_changed()
signal calibration_requested()
signal calibration_state_changed()
signal calibration_finished(applied: bool)
signal arm_toggle_requested()
signal reset_requested()
signal toggle_tuning_requested()
signal toggle_hud_requested()

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

const CONFIG_PATH := "user://openfpv_input.cfg"
const AXIS_COUNT := 8
const GIMBAL_COUNT := 4
const CALIBRATION_STEPS_PER_GIMBAL := 3
const TOTAL_CALIBRATION_STEPS := GIMBAL_COUNT * CALIBRATION_STEPS_PER_GIMBAL
const CALIBRATION_PHASES: Array[String] = ["positive", "negative", "center"]

const GIMBAL_NAMES: Array[String] = ["LEFT X", "LEFT Y", "RIGHT X", "RIGHT Y"]
const INPUT_MODE_NAMES: Array[String] = ["USB HID", "KEYBOARD + MOUSE"]

# Keyboard fallback tuning (normalized units per second).
const KEY_KB_STICK_RATE := 7.0
const KEY_KB_STICK_RETURN_RATE := 8.0
const KEY_KB_THROTTLE_UP_RATE := 1.5
const KEY_KB_THROTTLE_DOWN_RATE := 2.0
const KEY_KB_THROTTLE_RETURN_RATE := 1.8

# ---------------------------------------------------------------------------
# Gimbal axis calibration description
# ---------------------------------------------------------------------------

class GimbalConfig:
	var axis: int = 0
	var raw_min: float = -1.0
	var raw_max: float = 1.0
	var raw_center: float = 0.0
	var invert: bool = false

	func copy_from(other: GimbalConfig) -> void:
		axis = other.axis
		raw_min = other.raw_min
		raw_max = other.raw_max
		raw_center = other.raw_center
		invert = other.invert

# ---------------------------------------------------------------------------
# Persisted settings
# ---------------------------------------------------------------------------

## Preferred source. The effective source automatically falls back to
## KEYBOARD_MOUSE when HARDWARE is preferred but no controller is connected.
var input_mode: int = InputMode.KEYBOARD_MOUSE
var effective_mode: int = -1
var stick_mode: int = StickMode.MODE_2
var deadzone: float = 0.05
var joy_device_id: int = 0
var mouse_sensitivity: float = 0.0035

## Keyboard fallback throttle automatically returns to this value (0..1) when
## no throttle key is held. TestArena keeps it in sync with the drone's hover
## throttle, so letting go of the keys results in a stable hover.
var keyboard_hover_throttle: float = 0.266

# ---------------------------------------------------------------------------
# Live stick state (updated at 240 Hz in _physics_process)
# ---------------------------------------------------------------------------

var roll: float = 0.0
var pitch: float = 0.0
var yaw: float = 0.0
var throttle: float = 0.0
var throttle_01: float = 0.0

## Physical gimbal positions (x = right positive, y = up positive), used by the
## HUD stick overlay and the calibration wizard.
var left_gimbal: Vector2 = Vector2.ZERO
var right_gimbal: Vector2 = Vector2.ZERO

# ---------------------------------------------------------------------------
# Calibration state (read-only for UI code)
# ---------------------------------------------------------------------------

var calibration_active: bool = false
var calibration_stage: int = CalibrationStage.IDLE
var calibration_step: int = 0
var calibration_prompt: String = ""
var calibration_error: String = ""
var calibration_current_gimbal: int = -1
var calibration_current_phase: String = ""
var calibration_detected_axis: int = -1
var calibration_assigned_axes: Array[int] = []

# ---------------------------------------------------------------------------
# Automation hook
# ---------------------------------------------------------------------------
# Tests and scripted demos can bypass physical devices by setting
# `debug_override_enabled = true` and writing the fields below. It has no
# effect on normal play unless explicitly enabled.

var debug_override_enabled: bool = false
var debug_roll: float = 0.0
var debug_pitch: float = 0.0
var debug_yaw: float = 0.0
var debug_throttle_01: float = 0.0

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------

var _configs: Array[GimbalConfig] = []
var _connected_joypads: PackedInt32Array = PackedInt32Array()

# Keyboard/mouse fallback persistent stick state.
var _kb_left: Vector2 = Vector2.ZERO
var _kb_right: Vector2 = Vector2.ZERO
var _mouse_steering: bool = false
var _mouse_gimbal: Vector2 = Vector2.ZERO

# Calibration working data.
var _cal_prev_configs: Array[GimbalConfig] = []
var _cal_work: Array[GimbalConfig] = []
var _cal_baseline: PackedFloat32Array = PackedFloat32Array()
var _cal_positive: PackedFloat32Array = PackedFloat32Array()
var _cal_negative: PackedFloat32Array = PackedFloat32Array()
var _cal_axis_used: Array[bool] = []
var _cal_step_gimbal: PackedInt32Array = PackedInt32Array()
var _cal_step_phase: PackedStringArray = PackedStringArray()

var _config_loaded: bool = false


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	_build_calibration_steps()
	_configs = _make_default_configs()
	_config_loaded = _load_config()
	_refresh_connected_joypads()

	if not _config_loaded:
		# First launch: use the radio/gamepad when one is present, otherwise
		# start in the keyboard + mouse fallback immediately.
		input_mode = InputMode.HARDWARE if not _connected_joypads.is_empty() else InputMode.KEYBOARD_MOUSE

	_update_effective_mode()
	_reset_keyboard_state()
	_update_inputs(0.0)

	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	_end_mouse_steering()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_end_mouse_steering()


func _process(_delta: float) -> void:
	# Defensive release: if the RMB-up event was consumed or lost (window focus
	# changes, a borderless-capture quirk, ...), stop steering as soon as the
	# physical button is no longer held.
	if _mouse_steering and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_end_mouse_steering()

	# Hotkeys are polled once per rendered frame. Calibration owns the keyboard
	# while the wizard is open, so gameplay hotkeys are suspended then.
	if calibration_active:
		return
	if Input.is_action_just_pressed("arm_disarm"):
		arm_toggle_requested.emit()
	if Input.is_action_just_pressed("reset_drone"):
		_end_mouse_steering()
		_reset_keyboard_state()
		reset_requested.emit()
	if Input.is_action_just_pressed("toggle_tuning"):
		toggle_tuning_requested.emit()
	if Input.is_action_just_pressed("toggle_hud"):
		toggle_hud_requested.emit()
	if Input.is_action_just_pressed("calibrate_axes"):
		calibration_requested.emit()
	if Input.is_action_just_pressed("toggle_input_mode"):
		toggle_input_mode()


func _physics_process(delta: float) -> void:
	_update_inputs(delta)


func _input(event: InputEvent) -> void:
	# Right mouse button steering for the keyboard + mouse fallback. Holding RMB
	# captures the pointer while the pointer is over the 3D view; releasing RMB
	# returns the virtual right stick smoothly to center.
	if effective_mode != InputMode.KEYBOARD_MOUSE or calibration_active:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_RIGHT:
			return
		if mb.pressed:
			if not _mouse_steering and not _is_pointer_over_gui():
				_begin_mouse_steering()
		elif _mouse_steering:
			_end_mouse_steering()
	elif event is InputEventMouseMotion and _mouse_steering:
		var mm := event as InputEventMouseMotion
		_mouse_gimbal += Vector2(mm.relative.x, -mm.relative.y) * mouse_sensitivity
		_mouse_gimbal = _mouse_gimbal.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))


# ---------------------------------------------------------------------------
# Public output helpers
# ---------------------------------------------------------------------------

func get_throttle_01() -> float:
	return clampf(throttle_01, 0.0, 1.0)


func get_sticks_rpy() -> Vector3:
	return Vector3(roll, pitch, yaw)


func is_using_hardware() -> bool:
	return effective_mode == InputMode.HARDWARE


func has_hardware() -> bool:
	return _get_active_joy_id() >= 0


func is_mouse_steering_active() -> bool:
	return _mouse_steering


func get_connected_device_count() -> int:
	return _connected_joypads.size()


func get_active_device_name() -> String:
	var id: int = _get_active_joy_id()
	if id < 0:
		return ""
	var n: String = Input.get_joy_name(id)
	return n if not n.is_empty() else "USB Controller"


func get_effective_source_summary() -> String:
	if is_using_hardware():
		return "USB HID · %s" % get_active_device_name()
	return "KEYBOARD + MOUSE"


# ---------------------------------------------------------------------------
# Mode / settings API
# ---------------------------------------------------------------------------

func set_input_mode(mode: int) -> void:
	var wanted: int = InputMode.HARDWARE if mode == InputMode.HARDWARE else InputMode.KEYBOARD_MOUSE
	if input_mode == wanted:
		_update_effective_mode()
		return
	input_mode = wanted
	_end_mouse_steering()
	_update_effective_mode()
	_save_config()


func toggle_input_mode() -> void:
	if effective_mode == InputMode.KEYBOARD_MOUSE and has_hardware():
		set_input_mode(InputMode.HARDWARE)
	else:
		set_input_mode(InputMode.KEYBOARD_MOUSE)


func set_stick_mode(mode: int) -> void:
	var wanted: int = StickMode.MODE_1 if mode == StickMode.MODE_1 else StickMode.MODE_2
	if stick_mode == wanted:
		return
	stick_mode = wanted
	_reset_keyboard_state()
	stick_mode_changed.emit(stick_mode)
	_save_config()


func toggle_stick_mode() -> void:
	set_stick_mode(StickMode.MODE_1 if stick_mode == StickMode.MODE_2 else StickMode.MODE_2)


func set_deadzone(value: float) -> void:
	var wanted: float = clampf(value, 0.0, 0.30)
	if is_equal_approx(deadzone, wanted):
		return
	deadzone = wanted
	deadzone_changed.emit(deadzone)
	_save_config()


func set_keyboard_hover_throttle(throttle_value_01: float) -> void:
	keyboard_hover_throttle = clampf(throttle_value_01, 0.05, 0.95)


## Re-centers the virtual keyboard/mouse sticks: the throttle gimbal snaps to
## the configured hover position and any mouse steering is released. Called
## by TestArena on reset and drone-preset changes.
func reset_transient_state() -> void:
	_end_mouse_steering()
	_reset_keyboard_state()


func request_calibration() -> void:
	if calibration_active:
		return
	calibration_requested.emit()


# ---------------------------------------------------------------------------
# Hardware mapping API (used by the calibration wizard's manual controls)
# ---------------------------------------------------------------------------

func get_gimbal_axis(gimbal: int) -> int:
	return _configs[clampi(gimbal, 0, GIMBAL_COUNT - 1)].axis


func is_gimbal_inverted(gimbal: int) -> bool:
	return _configs[clampi(gimbal, 0, GIMBAL_COUNT - 1)].invert


func get_gimbal_range(gimbal: int) -> Vector3:
	var c: GimbalConfig = _configs[clampi(gimbal, 0, GIMBAL_COUNT - 1)]
	return Vector3(c.raw_min, c.raw_center, c.raw_max)


func set_gimbal_axis(gimbal: int, axis: int) -> void:
	if calibration_stage == CalibrationStage.CAPTURE:
		return
	var g: int = clampi(gimbal, 0, GIMBAL_COUNT - 1)
	var a: int = clampi(axis, 0, AXIS_COUNT - 1)
	if _configs[g].axis == a:
		return
	_configs[g].axis = a
	_sync_manual_edits_into_calibration_snapshot()
	_save_config()
	gimbal_config_changed.emit()


func set_gimbal_inverted(gimbal: int, inverted: bool) -> void:
	if calibration_stage == CalibrationStage.CAPTURE:
		return
	var g: int = clampi(gimbal, 0, GIMBAL_COUNT - 1)
	if _configs[g].invert == inverted:
		return
	_configs[g].invert = inverted
	_sync_manual_edits_into_calibration_snapshot()
	_save_config()
	gimbal_config_changed.emit()


## Restores the default gamepad layout (axes 0..3 = LX, LY, RX, RY, Y axes
## inverted so stick-up is positive).
func restore_default_mapping() -> void:
	if calibration_stage == CalibrationStage.CAPTURE:
		return
	_configs = _make_default_configs()
	_sync_manual_edits_into_calibration_snapshot()
	_save_config()
	gimbal_config_changed.emit()


## Returns a snapshot of the raw axes of the active controller (8 values,
## 0.0 when no controller is connected). Used by the calibration UI.
func read_raw_axes_snapshot() -> PackedFloat32Array:
	return _read_raw_axes()


## Manual edits made in READY state become the new "previous" snapshot, so
## cancelling a subsequent capture does not silently undo them.
func _sync_manual_edits_into_calibration_snapshot() -> void:
	if calibration_active and calibration_stage == CalibrationStage.READY:
		_cal_prev_configs = _clone_configs(_configs)
		_cal_work = _clone_configs(_configs)


# ---------------------------------------------------------------------------
# Calibration state machine
# ---------------------------------------------------------------------------

func get_calibration_step_number() -> int:
	return clampi(calibration_step + 1, 1, TOTAL_CALIBRATION_STEPS)


func begin_calibration() -> void:
	if calibration_active:
		return
	_cal_prev_configs = _clone_configs(_configs)
	_cal_work = _clone_configs(_configs)
	_cal_baseline = _read_raw_axes()
	_cal_positive.resize(GIMBAL_COUNT)
	_cal_negative.resize(GIMBAL_COUNT)
	_cal_axis_used.clear()
	_cal_axis_used.resize(AXIS_COUNT)
	_cal_axis_used.fill(false)

	_end_mouse_steering()
	calibration_active = true
	calibration_stage = CalibrationStage.READY
	calibration_step = 0
	calibration_error = ""
	calibration_current_gimbal = -1
	calibration_current_phase = ""
	calibration_detected_axis = -1
	calibration_assigned_axes.clear()
	if has_hardware():
		calibration_prompt = "Center both sticks (throttle mid-travel), then click Start Calibration."
	else:
		calibration_prompt = "Connect a USB radio or gamepad, then click Start Calibration."
	calibration_state_changed.emit()


func start_calibration() -> void:
	if not calibration_active or calibration_stage != CalibrationStage.READY:
		return
	if not has_hardware():
		calibration_error = "No USB controller detected. Connect your radio or gamepad first."
		calibration_state_changed.emit()
		return
	# Re-snapshot the resting values at the moment the user starts, so small
	# stick drifts that happened while the panel was open do not matter.
	_cal_baseline = _read_raw_axes()
	for i in GIMBAL_COUNT:
		_cal_positive[i] = 0.0
		_cal_negative[i] = 0.0
	calibration_stage = CalibrationStage.CAPTURE
	calibration_error = ""
	_set_calibration_step(0)


## Records the current stick position for the active step. Returns true when
## the step was accepted (even if that completed calibration). On failure the
## error text is placed in `calibration_error` and the step is left unchanged.
func capture_calibration_step() -> bool:
	if not calibration_active or calibration_stage != CalibrationStage.CAPTURE:
		return false
	if not has_hardware():
		calibration_error = "Controller disconnected. Reconnect it or cancel calibration."
		calibration_state_changed.emit()
		return false

	calibration_error = ""
	var raw: PackedFloat32Array = _read_raw_axes()
	var g: int = _cal_step_gimbal[calibration_step]
	var phase: String = _cal_step_phase[calibration_step]

	match phase:
		"positive":
			# Auto-detect which as-yet-unassigned HID axis moved the most from
			# the resting baseline while the user pushed this stick direction.
			var best_axis: int = -1
			var best_delta: float = 0.0
			for a in AXIS_COUNT:
				if _cal_axis_used[a]:
					continue
				var delta: float = absf(raw[a] - _cal_baseline[a])
				if delta > best_delta:
					best_delta = delta
					best_axis = a
			if best_axis < 0 or best_delta < 0.12:
				calibration_error = "No movement detected. Push the stick fully in the shown direction and hold it, then Capture again."
				calibration_state_changed.emit()
				return false
			_cal_axis_used[best_axis] = true
			var fresh := GimbalConfig.new()
			fresh.axis = best_axis
			_cal_work[g] = fresh
			_cal_positive[g] = raw[best_axis]
			calibration_assigned_axes.append(best_axis)
			calibration_detected_axis = best_axis

		"negative":
			var cfg: GimbalConfig = _cal_work[g]
			var neg: float = raw[cfg.axis]
			var pos: float = _cal_positive[g]
			var span: float = absf(pos - neg)
			if span < 0.35:
				calibration_error = "Travel too small (%.2f). Move the stick further and Capture again." % span
				calibration_state_changed.emit()
				return false
			_cal_negative[g] = neg
			cfg.raw_min = minf(pos, neg)
			cfg.raw_max = maxf(pos, neg)
			cfg.raw_center = (pos + neg) * 0.5
			# Preliminary direction: positive raw above the midpoint means no
			# inversion. The center step refines this if the gimbal is offset.
			cfg.invert = pos < cfg.raw_center

		"center":
			var cfg_c: GimbalConfig = _cal_work[g]
			var half: float = (cfg_c.raw_max - cfg_c.raw_min) * 0.5
			var mid: float = (cfg_c.raw_max + cfg_c.raw_min) * 0.5
			var captured: float = raw[cfg_c.axis]
			# Spring-centered gimbals should be close to the midpoint. For
			# non-centering throttle sticks or unusual trims, fall back to the
			# midpoint instead of producing a badly skewed response curve.
			if absf(captured - mid) > 0.30 * half:
				captured = mid
			cfg_c.raw_center = clampf(captured, cfg_c.raw_min + 0.15 * half, cfg_c.raw_max - 0.15 * half)
			# Positive stick direction must normalize to +1 before inversion.
			cfg_c.invert = (_cal_positive[g] - cfg_c.raw_center) < 0.0
			# Guard against a degenerate center that lands on the wrong side.
			var pos_span: float = maxf(0.001, cfg_c.raw_max - cfg_c.raw_center)
			var neg_span: float = maxf(0.001, cfg_c.raw_center - cfg_c.raw_min)
			var pos_norm: float = (_cal_positive[g] - cfg_c.raw_center) / pos_span if _cal_positive[g] >= cfg_c.raw_center else (_cal_positive[g] - cfg_c.raw_center) / neg_span
			var neg_norm: float = (_cal_negative[g] - cfg_c.raw_center) / pos_span if _cal_negative[g] >= cfg_c.raw_center else (_cal_negative[g] - cfg_c.raw_center) / neg_span
			if absf(pos_norm) < 0.5 or absf(neg_norm) < 0.5 or signf(pos_norm) == signf(neg_norm):
				cfg_c.raw_center = mid
				cfg_c.invert = _cal_positive[g] < mid

	if calibration_step + 1 >= TOTAL_CALIBRATION_STEPS:
		_commit_calibration()
	else:
		_set_calibration_step(calibration_step + 1)
	return true


func cancel_calibration() -> void:
	if not calibration_active:
		return
	if _cal_prev_configs.size() == GIMBAL_COUNT:
		_configs = _clone_configs(_cal_prev_configs)
	_clear_calibration_state()
	calibration_state_changed.emit()
	calibration_finished.emit(false)


func _set_calibration_step(step_index: int) -> void:
	calibration_step = step_index
	calibration_current_gimbal = _cal_step_gimbal[step_index]
	calibration_current_phase = _cal_step_phase[step_index]
	calibration_error = ""
	if calibration_current_phase == "positive":
		calibration_detected_axis = -1
	else:
		calibration_detected_axis = _cal_work[calibration_current_gimbal].axis
	calibration_prompt = _make_calibration_prompt(calibration_current_gimbal, calibration_current_phase)
	calibration_state_changed.emit()


func _commit_calibration() -> void:
	_configs = _clone_configs(_cal_work)
	_clear_calibration_state()
	_save_config()
	calibration_state_changed.emit()
	gimbal_config_changed.emit()
	calibration_finished.emit(true)


func _clear_calibration_state() -> void:
	calibration_active = false
	calibration_stage = CalibrationStage.IDLE
	calibration_step = 0
	calibration_prompt = ""
	calibration_error = ""
	calibration_current_gimbal = -1
	calibration_current_phase = ""
	calibration_detected_axis = -1
	calibration_assigned_axes.clear()


func _make_calibration_prompt(gimbal: int, phase: String) -> String:
	var stick_name: String = "LEFT" if gimbal <= Gimbal.LEFT_Y else "RIGHT"
	var horizontal: bool = gimbal == Gimbal.LEFT_X or gimbal == Gimbal.RIGHT_X
	match phase:
		"positive":
			return "Push the %s stick fully %s and hold it, then Capture." % [stick_name, "RIGHT" if horizontal else "UP"]
		"negative":
			return "Push the %s stick fully %s and hold it, then Capture." % [stick_name, "LEFT" if horizontal else "DOWN"]
		_:
			if horizontal:
				return "Release the %s stick so it centers, then Capture." % stick_name
			return "Move the %s stick to its CENTER (mid-travel for a throttle stick), then Capture." % stick_name


# ---------------------------------------------------------------------------
# Per-frame sampling
# ---------------------------------------------------------------------------

func _update_inputs(delta: float) -> void:
	if debug_override_enabled:
		roll = clampf(debug_roll, -1.0, 1.0)
		pitch = clampf(debug_pitch, -1.0, 1.0)
		yaw = clampf(debug_yaw, -1.0, 1.0)
		throttle_01 = clampf(debug_throttle_01, 0.0, 1.0)
		throttle = throttle_01 * 2.0 - 1.0
		_gimbals_from_outputs()
		return

	if effective_mode == InputMode.HARDWARE:
		_sample_hardware()
	else:
		_sample_keyboard_mouse(delta)

	_map_gimbals_to_channels()


func _sample_hardware() -> void:
	var joy_id: int = _get_active_joy_id()
	if joy_id < 0:
		left_gimbal = Vector2.ZERO
		right_gimbal = Vector2.ZERO
		return
	left_gimbal = Vector2(
		_normalize_gimbal(_configs[Gimbal.LEFT_X], Input.get_joy_axis(joy_id, _configs[Gimbal.LEFT_X].axis)),
		_normalize_gimbal(_configs[Gimbal.LEFT_Y], Input.get_joy_axis(joy_id, _configs[Gimbal.LEFT_Y].axis))
	)
	right_gimbal = Vector2(
		_normalize_gimbal(_configs[Gimbal.RIGHT_X], Input.get_joy_axis(joy_id, _configs[Gimbal.RIGHT_X].axis)),
		_normalize_gimbal(_configs[Gimbal.RIGHT_Y], Input.get_joy_axis(joy_id, _configs[Gimbal.RIGHT_Y].axis))
	)


func _sample_keyboard_mouse(delta: float) -> void:
	# Digital keys drive the physical gimbals: WASD = left gimbal, arrows =
	# right gimbal. Which vertical axis is throttle then follows Mode 1 / 2.
	var key_lx: float = Input.get_axis("stick_left_left", "stick_left_right")
	var key_ly: float = Input.get_axis("stick_left_down", "stick_left_up")
	var key_rx: float = Input.get_axis("stick_right_left", "stick_right_right")
	var key_ry: float = Input.get_axis("stick_right_down", "stick_right_up")

	_kb_left.x = _step_keyboard_axis(_kb_left.x, key_lx, false, delta)
	_kb_left.y = _step_keyboard_axis(_kb_left.y, key_ly, _is_throttle_gimbal(Gimbal.LEFT_Y), delta)
	_kb_right.x = _step_keyboard_axis(_kb_right.x, key_rx, false, delta)
	_kb_right.y = _step_keyboard_axis(_kb_right.y, key_ry, _is_throttle_gimbal(Gimbal.RIGHT_Y), delta)

	# Virtual right stick from RMB mouse steering decays back to center after
	# the button is released.
	if not _mouse_steering and _mouse_gimbal.length_squared() > 0.000001:
		_mouse_gimbal *= exp(-9.0 * delta)
		if _mouse_gimbal.length_squared() < 0.000001:
			_mouse_gimbal = Vector2.ZERO

	left_gimbal = _kb_left.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))
	right_gimbal = (_kb_right + _mouse_gimbal).clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))


func _step_keyboard_axis(current: float, key_value: float, is_throttle: bool, delta: float) -> float:
	if absf(key_value) > 0.01:
		var rate: float = KEY_KB_STICK_RATE
		if is_throttle:
			rate = KEY_KB_THROTTLE_UP_RATE if key_value > 0.0 else KEY_KB_THROTTLE_DOWN_RATE
		return move_toward(current, signf(key_value), rate * delta)

	# Released: non-throttle axes spring to center; the throttle axis returns
	# to the drone's hover throttle instead of dropping to zero.
	var rest: float = 0.0
	var spring_rate: float = KEY_KB_STICK_RETURN_RATE
	if is_throttle:
		rest = clampf(keyboard_hover_throttle * 2.0 - 1.0, -1.0, 1.0)
		spring_rate = KEY_KB_THROTTLE_RETURN_RATE
	return move_toward(current, rest, spring_rate * delta)


func _map_gimbals_to_channels() -> void:
	# X axes are the same in both modes: left X = yaw, right X = roll.
	roll = clampf(right_gimbal.x, -1.0, 1.0)
	yaw = clampf(left_gimbal.x, -1.0, 1.0)
	if stick_mode == StickMode.MODE_1:
		pitch = clampf(left_gimbal.y, -1.0, 1.0)
		throttle = clampf(right_gimbal.y, -1.0, 1.0)
	else:
		pitch = clampf(right_gimbal.y, -1.0, 1.0)
		throttle = clampf(left_gimbal.y, -1.0, 1.0)
	throttle_01 = clampf((throttle + 1.0) * 0.5, 0.0, 1.0)


func _gimbals_from_outputs() -> void:
	# Used by the automation hook so the HUD reflects injected stick values.
	if stick_mode == StickMode.MODE_1:
		left_gimbal = Vector2(yaw, pitch)
		right_gimbal = Vector2(roll, throttle)
	else:
		left_gimbal = Vector2(yaw, throttle)
		right_gimbal = Vector2(roll, pitch)


func _normalize_gimbal(config: GimbalConfig, raw: float) -> float:
	var center: float = config.raw_center
	var value: float
	if raw >= center:
		value = (raw - center) / maxf(0.001, config.raw_max - center)
	else:
		value = (raw - center) / maxf(0.001, center - config.raw_min)
	value = clampf(value, -1.0, 1.0)
	if config.invert:
		value = -value
	return _apply_deadzone(value, deadzone)


static func _apply_deadzone(value: float, dz: float) -> float:
	if dz <= 0.0001:
		return value
	var a: float = absf(value)
	if a <= dz:
		return 0.0
	# Rescale the remaining travel so full stick still reaches exactly 1.0.
	return signf(value) * minf(1.0, (a - dz) / (1.0 - dz))


func _is_throttle_gimbal(gimbal: int) -> bool:
	if stick_mode == StickMode.MODE_1:
		return gimbal == Gimbal.RIGHT_Y
	return gimbal == Gimbal.LEFT_Y


func _reset_keyboard_state() -> void:
	var rest: float = clampf(keyboard_hover_throttle * 2.0 - 1.0, -1.0, 1.0)
	_kb_left = Vector2.ZERO
	_kb_right = Vector2.ZERO
	_mouse_gimbal = Vector2.ZERO
	if _is_throttle_gimbal(Gimbal.LEFT_Y):
		_kb_left.y = rest
	if _is_throttle_gimbal(Gimbal.RIGHT_Y):
		_kb_right.y = rest


# ---------------------------------------------------------------------------
# Device / mode helpers
# ---------------------------------------------------------------------------

func _refresh_connected_joypads() -> void:
	_connected_joypads = Input.get_connected_joypads()


func _get_active_joy_id() -> int:
	if _connected_joypads.is_empty():
		return -1
	if _connected_joypads.has(joy_device_id):
		return joy_device_id
	return _connected_joypads[0]


func _update_effective_mode() -> void:
	var wanted: int = InputMode.HARDWARE if (input_mode == InputMode.HARDWARE and not _connected_joypads.is_empty()) else InputMode.KEYBOARD_MOUSE
	if wanted == effective_mode:
		return
	var previous: int = effective_mode
	effective_mode = wanted
	if effective_mode == InputMode.KEYBOARD_MOUSE:
		_end_mouse_steering()
		_reset_keyboard_state()
	else:
		_end_mouse_steering()
	if previous != -1:
		input_mode_changed.emit(effective_mode)


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	_refresh_connected_joypads()
	hardware_changed.emit(_connected_joypads.size())
	_update_effective_mode()


func _read_raw_axes() -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(AXIS_COUNT)
	values.fill(0.0)
	var joy_id: int = _get_active_joy_id()
	if joy_id < 0:
		return values
	for a in AXIS_COUNT:
		values[a] = Input.get_joy_axis(joy_id, a)
	return values


# ---------------------------------------------------------------------------
# Mouse steering helpers
# ---------------------------------------------------------------------------

func _is_pointer_over_gui() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	return vp.gui_get_hovered_control() != null


func _begin_mouse_steering() -> void:
	_mouse_steering = true
	# Start from the current arrow-key right stick so mouse steering is an
	# additive offset and never causes a jump.
	_mouse_gimbal = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end_mouse_steering() -> void:
	if _mouse_steering:
		_mouse_steering = false
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# Configuration persistence
# ---------------------------------------------------------------------------

func _make_default_configs() -> Array[GimbalConfig]:
	# Standard gamepad layout: LX = axis 0, LY = axis 1, RX = axis 2,
	# RY = axis 3. SDL/XInput report stick-up as -1 on the Y axes, so those
	# default to inverted. USB radio sticks often use different axis orders
	# and polarities; the calibration wizard detects both automatically.
	var result: Array[GimbalConfig] = []
	for g in GIMBAL_COUNT:
		var cfg := GimbalConfig.new()
		cfg.axis = g
		cfg.raw_min = -1.0
		cfg.raw_max = 1.0
		cfg.raw_center = 0.0
		cfg.invert = (g == Gimbal.LEFT_Y or g == Gimbal.RIGHT_Y)
		result.append(cfg)
	return result


func _clone_configs(source: Array[GimbalConfig]) -> Array[GimbalConfig]:
	var result: Array[GimbalConfig] = []
	for item in source:
		var copy := GimbalConfig.new()
		copy.copy_from(item)
		result.append(copy)
	return result


func _build_calibration_steps() -> void:
	_cal_step_gimbal.resize(TOTAL_CALIBRATION_STEPS)
	_cal_step_phase.resize(TOTAL_CALIBRATION_STEPS)
	var index: int = 0
	for g in GIMBAL_COUNT:
		for phase in CALIBRATION_PHASES:
			_cal_step_gimbal[index] = g
			_cal_step_phase[index] = phase
			index += 1


func _load_config() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return false
	var saved_mode: int = int(cfg.get_value("general", "input_mode", input_mode))
	input_mode = InputMode.HARDWARE if saved_mode == InputMode.HARDWARE else InputMode.KEYBOARD_MOUSE
	var saved_stick: int = int(cfg.get_value("general", "stick_mode", stick_mode))
	stick_mode = StickMode.MODE_1 if saved_stick == StickMode.MODE_1 else StickMode.MODE_2
	deadzone = clampf(float(cfg.get_value("general", "deadzone", deadzone)), 0.0, 0.30)
	joy_device_id = maxi(0, int(cfg.get_value("general", "joy_device_id", joy_device_id)))

	var loaded: Array[GimbalConfig] = []
	for g in GIMBAL_COUNT:
		var defaults: GimbalConfig = _configs[g]
		var c := GimbalConfig.new()
		c.axis = clampi(int(cfg.get_value("gimbals", "axis_%d" % g, defaults.axis)), 0, AXIS_COUNT - 1)
		c.raw_min = clampf(float(cfg.get_value("gimbals", "min_%d" % g, defaults.raw_min)), -1.5, 1.5)
		c.raw_max = clampf(float(cfg.get_value("gimbals", "max_%d" % g, defaults.raw_max)), -1.5, 1.5)
		c.raw_center = clampf(float(cfg.get_value("gimbals", "center_%d" % g, defaults.raw_center)), -1.5, 1.5)
		c.invert = bool(cfg.get_value("gimbals", "invert_%d" % g, defaults.invert))
		if c.raw_max - c.raw_min < 0.2:
			c.copy_from(defaults)
		else:
			c.raw_center = clampf(c.raw_center, c.raw_min + 0.05, c.raw_max - 0.05)
		loaded.append(c)
	_configs = loaded
	return true


func _save_config() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "input_mode", input_mode)
	cfg.set_value("general", "stick_mode", stick_mode)
	cfg.set_value("general", "deadzone", deadzone)
	cfg.set_value("general", "joy_device_id", joy_device_id)
	for g in GIMBAL_COUNT:
		var c: GimbalConfig = _configs[g]
		cfg.set_value("gimbals", "axis_%d" % g, c.axis)
		cfg.set_value("gimbals", "min_%d" % g, c.raw_min)
		cfg.set_value("gimbals", "max_%d" % g, c.raw_max)
		cfg.set_value("gimbals", "center_%d" % g, c.raw_center)
		cfg.set_value("gimbals", "invert_%d" % g, c.invert)
	var err: Error = cfg.save(CONFIG_PATH)
	if err != OK:
		push_warning("InputProvider: could not save input configuration (%s)." % error_string(err))
