class_name InputProvider
extends Node
## Unified input layer for OpenFPV.
##
## Maps either a selected USB HID radio/gamepad OR the built-in keyboard +
## mouse fallback into four flight channels plus three action channels:
##
##   Throttle  (down .. up)         -1 .. +1  (get_throttle_01() -> 0 .. 1)
##   Roll      (left .. right)      -1 .. +1
##   Pitch     (back .. forward)    -1 .. +1
##   Yaw       (left .. right)      -1 .. +1
##   ARM             (off .. on)
##   Reset / Respawn (off .. on)
##   Flip Over / Turtle Mode (off .. on)
##
## Hardware channels are configured functionally (not by gimbal coordinates):
## each channel binds to a HID axis or button and can be inverted live. Edits
## are made on a working copy and only committed to the active mapping when
## `save_changes()` is called; `discard_changes()` restores the saved mapping.
##
## `begin_calibration()` runs the 4-step Auto-detect Sticks sequence:
## move Throttle up, Roll right, Pitch forward, Yaw right. It detects the
## moving axis, direction/inversion and observed min/max range for each stick.
##
## Settings are persisted to `user://openfpv_input.cfg`. Older files that
## stored four gimbal configs are migrated automatically.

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

enum Channel {
	THROTTLE = 0,
	ROLL = 1,
	PITCH = 2,
	YAW = 3,
	ARM = 4,
	RESET = 5,
	TURTLE = 6,
}

enum BindingType {
	NONE = 0,
	AXIS = 1,
	BUTTON = 2,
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
signal channel_config_changed()
signal binding_state_changed()
signal calibration_requested()
signal calibration_state_changed()
signal calibration_finished(applied: bool)
signal arm_toggle_requested()
signal reset_requested()
signal toggle_tuning_requested()
signal toggle_hud_requested()
signal turtle_mode_changed(active: bool)

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

const CONFIG_PATH := "user://openfpv_input.cfg"
const AXIS_COUNT := 8
const MAX_BUTTONS := 32
const CHANNEL_COUNT := 7
const STICK_CHANNEL_COUNT := 4
const ACTION_CHANNEL_COUNT := 3

const CHANNEL_NAMES: Array[String] = [
	"Throttle",
	"Roll",
	"Pitch",
	"Yaw",
	"ARM",
	"Reset / Respawn",
	"Flip Over / Turtle Mode",
]
const CHANNEL_ENDPOINTS: Array[String] = [
	"down  ..  up",
	"left  ..  right",
	"back  ..  forward",
	"left  ..  right",
	"off  ..  on",
	"off  ..  on",
	"off  ..  on",
]

const AUTO_DETECT_STEP_COUNT := 4
const TOTAL_CALIBRATION_STEPS := AUTO_DETECT_STEP_COUNT
const AUTO_DETECT_CHANNELS: Array[int] = [
	Channel.THROTTLE,
	Channel.ROLL,
	Channel.PITCH,
	Channel.YAW,
]
const AUTO_DETECT_PROMPTS: Array[String] = [
	"Move Throttle up",
	"Move Roll right",
	"Move Pitch forward",
	"Move Yaw right",
]
const AUTO_DETECT_THRESHOLD := 0.30
const AUTO_DETECT_HOLD_TIME := 0.15
const BIND_AXIS_THRESHOLD := 0.30

const FALLBACK_DEVICE_NAME := "Keyboard + Mouse (Fallback)"

const INPUT_MODE_NAMES: Array[String] = ["USB HID", "KEYBOARD + MOUSE"]

# Keyboard fallback tuning (normalized units per second).
const KEY_KB_STICK_RATE := 7.0
const KEY_KB_STICK_RETURN_RATE := 8.0
const KEY_KB_THROTTLE_UP_RATE := 1.5
const KEY_KB_THROTTLE_DOWN_RATE := 2.0
const KEY_KB_THROTTLE_RETURN_RATE := 1.8

# ---------------------------------------------------------------------------
# Channel configuration model
# ---------------------------------------------------------------------------

class ChannelConfig:
	var binding_type: int = 0
	var axis: int = -1
	var button: int = -1
	var invert: bool = false
	var raw_min: float = -1.0
	var raw_max: float = 1.0
	var raw_center: float = 0.0

	func copy_from(other: ChannelConfig) -> void:
		binding_type = other.binding_type
		axis = other.axis
		button = other.button
		invert = other.invert
		raw_min = other.raw_min
		raw_max = other.raw_max
		raw_center = other.raw_center

	func is_bound() -> bool:
		return binding_type != 0

	func equals(other: ChannelConfig) -> bool:
		if other == null:
			return false
		if binding_type != other.binding_type or axis != other.axis or button != other.button or invert != other.invert:
			return false
		return is_equal_approx(raw_min, other.raw_min) \
			and is_equal_approx(raw_max, other.raw_max) \
			and is_equal_approx(raw_center, other.raw_center)

# ---------------------------------------------------------------------------
# Persisted settings
# ---------------------------------------------------------------------------

var input_mode: int = InputMode.KEYBOARD_MOUSE
var effective_mode: int = -1
var stick_mode: int = StickMode.MODE_2
var deadzone: float = 0.05
var joy_device_id: int = 0
var mouse_sensitivity: float = 0.0035

## Keyboard fallback throttle target, kept in sync with the drone's hover
## throttle by TestArena.
var keyboard_hover_throttle: float = 0.266

# ---------------------------------------------------------------------------
# Live channel outputs (updated at 240 Hz)
# ---------------------------------------------------------------------------

var roll: float = 0.0
var pitch: float = 0.0
var yaw: float = 0.0
var throttle: float = 0.0
var throttle_01: float = 0.0
var turtle_mode_active: bool = false

## Physical gimbal positions used by the HUD stick overlay.
var left_gimbal: Vector2 = Vector2.ZERO
var right_gimbal: Vector2 = Vector2.ZERO

# ---------------------------------------------------------------------------
# Auto-detect / calibration state (read-only for UI code)
# ---------------------------------------------------------------------------

var calibration_active: bool = false
var calibration_stage: int = CalibrationStage.IDLE
var calibration_step: int = 0
var calibration_prompt: String = ""
var calibration_error: String = ""

# ---------------------------------------------------------------------------
# Bind workflow state
# ---------------------------------------------------------------------------

var binding_channel: int = -1
var binding_error: String = ""

# ---------------------------------------------------------------------------
# Automation hooks
# ---------------------------------------------------------------------------
# Tests and scripted demos can bypass physical devices by enabling the debug
# output override or the virtual-controller raw input override.

var debug_override_enabled: bool = false
var debug_roll: float = 0.0
var debug_pitch: float = 0.0
var debug_yaw: float = 0.0
var debug_throttle_01: float = 0.0

var debug_virtual_controller: bool = false
var debug_raw_axes_override_enabled: bool = false
var debug_raw_axes: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var debug_raw_buttons_override_enabled: bool = false
var debug_pressed_buttons: Array[int] = []

# ---------------------------------------------------------------------------
# Internal state
# ---------------------------------------------------------------------------

var _configs: Array[ChannelConfig] = []
var _working_configs: Array[ChannelConfig] = []
var _connected_joypads: PackedInt32Array = PackedInt32Array()

# Keyboard/mouse fallback persistent stick state.
var _kb_left: Vector2 = Vector2.ZERO
var _kb_right: Vector2 = Vector2.ZERO
var _mouse_steering: bool = false
var _mouse_gimbal: Vector2 = Vector2.ZERO

# Hardware switch edge detection.
var _switch_states_initialized: bool = false
var _prev_arm_active: bool = false
var _prev_reset_active: bool = false
var _hardware_turtle_active: bool = false

# Auto-detect working data.
var _auto_pre_configs: Array[ChannelConfig] = []
var _auto_step_baseline: PackedFloat32Array = PackedFloat32Array()
var _auto_used_axes: Array[int] = []
var _auto_candidate_axis: int = -1
var _auto_candidate_peak_raw: float = 0.0
var _auto_hold_time: float = 0.0

# Bind working data.
var _bind_baseline_axes: PackedFloat32Array = PackedFloat32Array()
var _bind_baseline_buttons: PackedByteArray = PackedByteArray()

var _config_loaded: bool = false


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	_configs = _make_default_channel_configs()
	_config_loaded = _load_config()
	_working_configs = _clone_configs(_configs)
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
	# Defensive release: if the RMB-up event was consumed or lost, stop steering.
	if _mouse_steering and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_end_mouse_steering()

	# Hotkeys and fallback keys are suspended while calibrating or binding.
	if calibration_active or binding_channel >= 0:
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

	# Simple keyboard fallback for Turtle Mode (hold T).
	if effective_mode == InputMode.KEYBOARD_MOUSE:
		_set_turtle_mode(Input.is_physical_key_pressed(KEY_T))


func _physics_process(delta: float) -> void:
	_update_inputs(delta)


func _input(event: InputEvent) -> void:
	if effective_mode != InputMode.KEYBOARD_MOUSE or calibration_active or binding_channel >= 0:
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
	if debug_virtual_controller:
		return true
	return _get_active_joy_id() >= 0


func is_mouse_steering_active() -> bool:
	return _mouse_steering


func get_connected_device_count() -> int:
	if debug_virtual_controller and _connected_joypads.is_empty():
		return 1
	return _connected_joypads.size()


func get_active_device_name() -> String:
	if debug_virtual_controller and not _connected_joypads.has(joy_device_id):
		return "Virtual Controller"
	var id: int = _get_active_joy_id()
	if id < 0:
		return ""
	var n: String = Input.get_joy_name(id)
	return n if not n.is_empty() else "USB Controller"


func get_effective_source_summary() -> String:
	if is_using_hardware():
		return "USB HID · %s" % get_active_device_name()
	return "KEYBOARD + MOUSE"


## Returns all connected USB controllers plus the keyboard fallback entry.
func get_device_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var ids: Array[int] = []
	for id in _connected_joypads:
		ids.append(id)
	if debug_virtual_controller and not ids.has(joy_device_id):
		ids.append(joy_device_id)
	for id in ids:
		var n: String = Input.get_joy_name(id)
		if n.is_empty():
			n = "Virtual Controller" if debug_virtual_controller else "USB Controller"
		entries.append({
			"id": id,
			"name": n,
			"is_fallback": false,
		})
	entries.append({
		"id": -1,
		"name": FALLBACK_DEVICE_NAME,
		"is_fallback": true,
	})
	return entries


## -1 when the keyboard fallback is the active source, else the joypad id.
func get_selected_device_id() -> int:
	if effective_mode == InputMode.KEYBOARD_MOUSE:
		return -1
	return _get_active_joy_id()


func select_device(device_id: int) -> void:
	if device_id < 0:
		input_mode = InputMode.KEYBOARD_MOUSE
		_end_mouse_steering()
		var prev_kb: int = effective_mode
		_update_effective_mode()
		if prev_kb == effective_mode:
			input_mode_changed.emit(effective_mode)
		_save_config()
		return
	if not debug_virtual_controller and not _connected_joypads.has(device_id):
		return
	joy_device_id = device_id
	input_mode = InputMode.HARDWARE
	_end_mouse_steering()
	var prev_hw: int = effective_mode
	_update_effective_mode()
	if prev_hw == effective_mode:
		input_mode_changed.emit(effective_mode)
	_switch_states_initialized = false
	_save_config()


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


## Re-centers the virtual keyboard/mouse sticks and releases mouse steering.
func reset_transient_state() -> void:
	_end_mouse_steering()
	_reset_keyboard_state()


func request_calibration() -> void:
	if calibration_active:
		return
	calibration_requested.emit()


# ---------------------------------------------------------------------------
# Functional channel mapping API (used by SettingsPanel)
# ---------------------------------------------------------------------------

func get_channel_name(channel: int) -> String:
	return CHANNEL_NAMES[clampi(channel, 0, CHANNEL_COUNT - 1)]


func get_channel_endpoints(channel: int) -> String:
	return CHANNEL_ENDPOINTS[clampi(channel, 0, CHANNEL_COUNT - 1)]


func is_stick_channel(channel: int) -> bool:
	return channel >= 0 and channel < STICK_CHANNEL_COUNT


func get_working_channel(channel: int) -> ChannelConfig:
	if _working_configs.is_empty():
		return null
	return _working_configs[clampi(channel, 0, _working_configs.size() - 1)]


func get_active_channel(channel: int) -> ChannelConfig:
	if _configs.is_empty():
		return null
	return _configs[clampi(channel, 0, _configs.size() - 1)]


func get_channel_binding_text(channel: int, working: bool = true) -> String:
	var cfg: ChannelConfig = get_working_channel(channel) if working else get_active_channel(channel)
	if cfg == null or cfg.binding_type == BindingType.NONE:
		return "Unbound"
	if cfg.binding_type == BindingType.AXIS:
		return "Axis %d" % cfg.axis
	return "Button %d" % cfg.button


func has_unsaved_changes() -> bool:
	if _configs.size() != _working_configs.size():
		return true
	for i in _configs.size():
		if not _configs[i].equals(_working_configs[i]):
			return true
	return false


## Live calibrated value for UI bars (uses the working draft configs).
func get_channel_live_value(channel: int) -> float:
	channel = clampi(channel, 0, CHANNEL_COUNT - 1)
	if effective_mode == InputMode.KEYBOARD_MOUSE:
		match channel:
			Channel.THROTTLE:
				return clampf(throttle, -1.0, 1.0)
			Channel.ROLL:
				return clampf(roll, -1.0, 1.0)
			Channel.PITCH:
				return clampf(pitch, -1.0, 1.0)
			Channel.YAW:
				return clampf(yaw, -1.0, 1.0)
			Channel.ARM:
				return 1.0 if Input.is_action_pressed("arm_disarm") else 0.0
			Channel.RESET:
				return 1.0 if Input.is_action_pressed("reset_drone") else 0.0
			_:
				return 1.0 if Input.is_physical_key_pressed(KEY_T) else 0.0

	var cfg: ChannelConfig = get_working_channel(channel)
	if cfg == null or cfg.binding_type == BindingType.NONE:
		return 0.0
	var raw: PackedFloat32Array = _read_raw_axes()
	if channel < STICK_CHANNEL_COUNT:
		if cfg.binding_type != BindingType.AXIS or cfg.axis < 0 or cfg.axis >= AXIS_COUNT:
			return 0.0
		return _normalize_axis_value(cfg, raw[cfg.axis], channel != Channel.THROTTLE)
	var buttons: PackedByteArray = _read_raw_buttons()
	return 1.0 if _eval_action_active(cfg, raw, buttons) else 0.0


func set_channel_invert(channel: int, invert: bool) -> void:
	channel = clampi(channel, 0, _working_configs.size() - 1)
	var cfg: ChannelConfig = _working_configs[channel]
	if cfg.invert == invert:
		return
	cfg.invert = invert
	channel_config_changed.emit()


func clear_channel(channel: int) -> void:
	if calibration_active:
		return
	channel = clampi(channel, 0, _working_configs.size() - 1)
	if binding_channel == channel:
		cancel_bind()
	_working_configs[channel] = ChannelConfig.new()
	_switch_states_initialized = false
	channel_config_changed.emit()


## Commits the working channel mapping to the active/persisted configuration.
func save_changes() -> void:
	if calibration_active:
		calibration_active = false
		calibration_stage = CalibrationStage.IDLE
		calibration_prompt = ""
		calibration_error = ""
	_configs = _clone_configs(_working_configs)
	_switch_states_initialized = false
	_save_config()
	channel_config_changed.emit()


## Restores the working mapping to the last saved configuration.
func discard_changes() -> void:
	if calibration_active:
		cancel_calibration()
	_working_configs = _clone_configs(_configs)
	binding_channel = -1
	binding_error = ""
	_switch_states_initialized = false
	binding_state_changed.emit()
	channel_config_changed.emit()


## Restores factory channel defaults into the working copy (not saved yet).
func restore_default_mapping() -> void:
	if calibration_active or binding_channel >= 0:
		return
	_working_configs = _make_default_channel_configs()
	channel_config_changed.emit()


# ---------------------------------------------------------------------------
# Bind workflow
# ---------------------------------------------------------------------------

func start_bind(channel: int) -> bool:
	if calibration_active:
		return false
	if not has_hardware():
		binding_error = "Select a USB controller to bind channels."
		binding_state_changed.emit()
		return false
	if binding_channel == channel:
		cancel_bind()
		return false
	binding_channel = clampi(channel, 0, CHANNEL_COUNT - 1)
	binding_error = ""
	_bind_baseline_axes = _read_raw_axes()
	_bind_baseline_buttons = _read_raw_buttons()
	binding_state_changed.emit()
	return true


func cancel_bind() -> void:
	if binding_channel < 0 and binding_error.is_empty():
		return
	binding_channel = -1
	binding_error = ""
	binding_state_changed.emit()


## Polls for the next moved HID axis or newly pressed button while binding.
func poll_binding() -> void:
	if binding_channel < 0:
		return
	if not has_hardware():
		binding_error = "Controller disconnected."
		binding_channel = -1
		binding_state_changed.emit()
		return

	var raw: PackedFloat32Array = _read_raw_axes()
	var buttons: PackedByteArray = _read_raw_buttons()

	var best_axis: int = -1
	var best_delta: float = 0.0
	var best_raw: float = 0.0
	for a in AXIS_COUNT:
		var d: float = absf(raw[a] - _bind_baseline_axes[a])
		if d > best_delta:
			best_delta = d
			best_axis = a
			best_raw = raw[a]
	if best_axis >= 0 and best_delta >= BIND_AXIS_THRESHOLD:
		_apply_axis_binding(binding_channel, best_axis, best_raw - _bind_baseline_axes[best_axis])
		_finish_bind()
		return

	if binding_channel >= STICK_CHANNEL_COUNT:
		for b in _bind_baseline_buttons.size():
			if buttons[b] != 0 and _bind_baseline_buttons[b] == 0:
				_apply_button_binding(binding_channel, b)
				_finish_bind()
				return


func _apply_axis_binding(channel: int, axis: int, movement: float) -> void:
	var cfg: ChannelConfig = _working_configs[channel]
	cfg.binding_type = BindingType.AXIS
	cfg.axis = axis
	cfg.button = -1
	cfg.invert = movement < 0.0
	cfg.raw_min = -1.0
	cfg.raw_max = 1.0
	cfg.raw_center = 0.0


func _apply_button_binding(channel: int, button: int) -> void:
	var cfg: ChannelConfig = _working_configs[channel]
	cfg.binding_type = BindingType.BUTTON
	cfg.axis = -1
	cfg.button = button
	cfg.invert = false
	cfg.raw_min = -1.0
	cfg.raw_max = 1.0
	cfg.raw_center = 0.0


func _finish_bind() -> void:
	binding_channel = -1
	binding_error = ""
	_switch_states_initialized = false
	binding_state_changed.emit()
	channel_config_changed.emit()


# ---------------------------------------------------------------------------
# Auto-detect Sticks workflow (4 quick prompts)
# ---------------------------------------------------------------------------

func begin_calibration() -> void:
	if calibration_active:
		return
	_auto_pre_configs = _clone_configs(_working_configs)
	_end_mouse_steering()
	cancel_bind()
	calibration_active = true
	calibration_stage = CalibrationStage.READY
	calibration_step = 0
	calibration_error = ""
	calibration_prompt = ""
	if has_hardware():
		_start_auto_detect()
	else:
		calibration_prompt = "Connect a USB controller to auto-detect sticks."
		calibration_state_changed.emit()


## Alias for begin_calibration() for clarity in new UI code.
func begin_auto_detect() -> void:
	begin_calibration()


func start_calibration() -> void:
	if not calibration_active or calibration_stage != CalibrationStage.READY:
		return
	if not has_hardware():
		calibration_error = "No USB controller detected. Connect your radio or gamepad first."
		calibration_state_changed.emit()
		return
	_start_auto_detect()


func _start_auto_detect() -> void:
	calibration_stage = CalibrationStage.CAPTURE
	calibration_step = 0
	calibration_error = ""
	_auto_used_axes.clear()
	_auto_candidate_axis = -1
	_auto_hold_time = 0.0
	_auto_step_baseline = _read_raw_axes()
	calibration_prompt = AUTO_DETECT_PROMPTS[0]
	calibration_state_changed.emit()


func get_calibration_step_number() -> int:
	return clampi(calibration_step + 1, 1, AUTO_DETECT_STEP_COUNT)


## Advances the 4-step auto-detect sequence using live raw controller input.
func poll_auto_detect(delta: float) -> void:
	if not calibration_active or calibration_stage != CalibrationStage.CAPTURE:
		return
	if not has_hardware():
		calibration_error = "Controller disconnected. Reconnect it or cancel."
		calibration_state_changed.emit()
		return

	var raw: PackedFloat32Array = _read_raw_axes()
	var best_axis: int = -1
	var best_delta: float = 0.0
	for a in AXIS_COUNT:
		if _auto_used_axes.has(a):
			continue
		var d: float = absf(raw[a] - _auto_step_baseline[a])
		if d > best_delta:
			best_delta = d
			best_axis = a

	if best_axis < 0:
		return

	if best_delta >= AUTO_DETECT_THRESHOLD:
		if best_axis != _auto_candidate_axis:
			_auto_candidate_axis = best_axis
			_auto_candidate_peak_raw = raw[best_axis]
			_auto_hold_time = 0.0
		else:
			var base: float = _auto_step_baseline[best_axis]
			if absf(raw[best_axis] - base) > absf(_auto_candidate_peak_raw - base):
				_auto_candidate_peak_raw = raw[best_axis]
		_auto_hold_time += delta
		if _auto_hold_time >= AUTO_DETECT_HOLD_TIME:
			_commit_auto_detect_step(_auto_candidate_axis, _auto_candidate_peak_raw)
	elif best_axis == _auto_candidate_axis and best_delta < AUTO_DETECT_THRESHOLD * 0.5:
		_auto_candidate_axis = -1
		_auto_hold_time = 0.0


func _commit_auto_detect_step(axis: int, endpoint_raw: float) -> void:
	if calibration_step < 0 or calibration_step >= AUTO_DETECT_CHANNELS.size():
		return
	var channel: int = AUTO_DETECT_CHANNELS[calibration_step]
	var baseline_raw: float = _auto_step_baseline[axis]
	var movement: float = endpoint_raw - baseline_raw
	if absf(movement) < 0.02:
		return
	var cfg: ChannelConfig = _working_configs[channel]
	cfg.binding_type = BindingType.AXIS
	cfg.axis = axis
	cfg.button = -1
	cfg.invert = movement < 0.0
	if channel == Channel.THROTTLE:
		cfg.raw_min = minf(baseline_raw, endpoint_raw)
		cfg.raw_max = maxf(baseline_raw, endpoint_raw)
		cfg.raw_center = (cfg.raw_min + cfg.raw_max) * 0.5
	else:
		var half: float = maxf(absf(movement), 0.25)
		cfg.raw_center = baseline_raw
		cfg.raw_min = baseline_raw - half
		cfg.raw_max = baseline_raw + half

	_auto_used_axes.append(axis)
	_auto_candidate_axis = -1
	_auto_hold_time = 0.0
	calibration_step += 1
	if calibration_step >= AUTO_DETECT_STEP_COUNT:
		_finish_auto_detect()
	else:
		_auto_step_baseline = _read_raw_axes()
		calibration_error = ""
		calibration_prompt = AUTO_DETECT_PROMPTS[calibration_step]
		calibration_state_changed.emit()


func _finish_auto_detect() -> void:
	calibration_active = false
	calibration_stage = CalibrationStage.IDLE
	calibration_step = 0
	calibration_prompt = ""
	calibration_error = ""
	_switch_states_initialized = false
	calibration_state_changed.emit()
	channel_config_changed.emit()
	calibration_finished.emit(true)


func cancel_calibration() -> void:
	if not calibration_active:
		return
	if _auto_pre_configs.size() == _working_configs.size():
		_working_configs = _clone_configs(_auto_pre_configs)
	_auto_pre_configs.clear()
	_auto_used_axes.clear()
	_auto_candidate_axis = -1
	_auto_hold_time = 0.0
	calibration_active = false
	calibration_stage = CalibrationStage.IDLE
	calibration_step = 0
	calibration_prompt = ""
	calibration_error = ""
	calibration_state_changed.emit()
	channel_config_changed.emit()
	calibration_finished.emit(false)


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
		_sample_hardware_channels()
	else:
		_sample_keyboard_mouse(delta)
		_map_gimbals_to_channels()


func _sample_hardware_channels() -> void:
	var raw: PackedFloat32Array = _read_raw_axes()
	var buttons: PackedByteArray = _read_raw_buttons()

	var t_val: float = _eval_stick_channel(Channel.THROTTLE, raw, _configs[Channel.THROTTLE])
	var r_val: float = _eval_stick_channel(Channel.ROLL, raw, _configs[Channel.ROLL])
	var p_val: float = _eval_stick_channel(Channel.PITCH, raw, _configs[Channel.PITCH])
	var y_val: float = _eval_stick_channel(Channel.YAW, raw, _configs[Channel.YAW])

	throttle = clampf(t_val, -1.0, 1.0)
	throttle_01 = clampf((throttle + 1.0) * 0.5, 0.0, 1.0)
	roll = clampf(r_val, -1.0, 1.0)
	pitch = clampf(p_val, -1.0, 1.0)
	yaw = clampf(y_val, -1.0, 1.0)

	# Populate left/right gimbal positions for the HUD stick overlay.
	if stick_mode == StickMode.MODE_1:
		left_gimbal = Vector2(yaw, pitch)
		right_gimbal = Vector2(roll, throttle)
	else:
		left_gimbal = Vector2(yaw, throttle)
		right_gimbal = Vector2(roll, pitch)

	_update_hardware_switches(raw, buttons)


func _eval_stick_channel(channel: int, raw: PackedFloat32Array, cfg: ChannelConfig) -> float:
	if cfg == null or cfg.binding_type != BindingType.AXIS or cfg.axis < 0 or cfg.axis >= AXIS_COUNT:
		return -1.0 if channel == Channel.THROTTLE else 0.0
	return _normalize_axis_value(cfg, raw[cfg.axis], channel != Channel.THROTTLE)


func _normalize_axis_value(cfg: ChannelConfig, raw_value: float, apply_deadzone_flag: bool) -> float:
	var center: float = cfg.raw_center
	var value: float
	if raw_value >= center:
		value = (raw_value - center) / maxf(0.001, cfg.raw_max - center)
	else:
		value = (raw_value - center) / maxf(0.001, center - cfg.raw_min)
	value = clampf(value, -1.0, 1.0)
	if cfg.invert:
		value = -value
	if apply_deadzone_flag:
		value = _apply_deadzone(value, deadzone)
	return value


func _eval_action_active(cfg: ChannelConfig, raw: PackedFloat32Array, buttons: PackedByteArray) -> bool:
	if cfg == null or cfg.binding_type == BindingType.NONE:
		return false
	if cfg.binding_type == BindingType.AXIS:
		if cfg.axis < 0 or cfg.axis >= AXIS_COUNT:
			return false
		var value: float = _normalize_axis_value(cfg, raw[cfg.axis], false)
		return value > 0.5
	if cfg.binding_type == BindingType.BUTTON:
		if cfg.button < 0 or cfg.button >= buttons.size():
			return false
		var pressed: bool = buttons[cfg.button] != 0
		return pressed != cfg.invert
	return false


func _update_hardware_switches(raw: PackedFloat32Array, buttons: PackedByteArray) -> void:
	var arm_active: bool = _eval_action_active(_configs[Channel.ARM], raw, buttons)
	var reset_active: bool = _eval_action_active(_configs[Channel.RESET], raw, buttons)
	var turtle_active: bool = _eval_action_active(_configs[Channel.TURTLE], raw, buttons)

	if not _switch_states_initialized:
		_prev_arm_active = arm_active
		_prev_reset_active = reset_active
		_hardware_turtle_active = turtle_active
		_switch_states_initialized = true
		return

	if arm_active and not _prev_arm_active:
		arm_toggle_requested.emit()
	_prev_arm_active = arm_active

	if reset_active and not _prev_reset_active:
		_end_mouse_steering()
		_reset_keyboard_state()
		reset_requested.emit()
	_prev_reset_active = reset_active

	if turtle_active != _hardware_turtle_active:
		_hardware_turtle_active = turtle_active
		_set_turtle_mode(turtle_active)


func _set_turtle_mode(active: bool) -> void:
	if turtle_mode_active == active:
		return
	turtle_mode_active = active
	turtle_mode_changed.emit(active)


func _sample_keyboard_mouse(delta: float) -> void:
	# Digital keys drive the physical gimbals: WASD = left gimbal, arrows =
	# right gimbal. Which vertical axis is throttle follows Mode 1 / 2.
	var key_lx: float = Input.get_axis("stick_left_left", "stick_left_right")
	var key_ly: float = Input.get_axis("stick_left_down", "stick_left_up")
	var key_rx: float = Input.get_axis("stick_right_left", "stick_right_right")
	var key_ry: float = Input.get_axis("stick_right_down", "stick_right_up")

	_kb_left.x = _step_keyboard_axis(_kb_left.x, key_lx, false, delta)
	_kb_left.y = _step_keyboard_axis(_kb_left.y, key_ly, _is_throttle_gimbal(1), delta)
	_kb_right.x = _step_keyboard_axis(_kb_right.x, key_rx, false, delta)
	_kb_right.y = _step_keyboard_axis(_kb_right.y, key_ry, _is_throttle_gimbal(3), delta)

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
	if stick_mode == StickMode.MODE_1:
		left_gimbal = Vector2(yaw, pitch)
		right_gimbal = Vector2(roll, throttle)
	else:
		left_gimbal = Vector2(yaw, throttle)
		right_gimbal = Vector2(roll, pitch)


static func _apply_deadzone(value: float, dz: float) -> float:
	if dz <= 0.0001:
		return value
	var a: float = absf(value)
	if a <= dz:
		return 0.0
	return signf(value) * minf(1.0, (a - dz) / (1.0 - dz))


func _is_throttle_gimbal(gimbal_index: int) -> bool:
	# 1 = LEFT_Y, 3 = RIGHT_Y
	if stick_mode == StickMode.MODE_1:
		return gimbal_index == 3
	return gimbal_index == 1


func _reset_keyboard_state() -> void:
	var rest: float = clampf(keyboard_hover_throttle * 2.0 - 1.0, -1.0, 1.0)
	_kb_left = Vector2.ZERO
	_kb_right = Vector2.ZERO
	_mouse_gimbal = Vector2.ZERO
	if _is_throttle_gimbal(1):
		_kb_left.y = rest
	if _is_throttle_gimbal(3):
		_kb_right.y = rest


# ---------------------------------------------------------------------------
# Raw device reading
# ---------------------------------------------------------------------------

func _read_raw_axes() -> PackedFloat32Array:
	if debug_raw_axes_override_enabled:
		var overridden := PackedFloat32Array()
		overridden.resize(AXIS_COUNT)
		overridden.fill(0.0)
		for a in mini(AXIS_COUNT, debug_raw_axes.size()):
			overridden[a] = debug_raw_axes[a]
		return overridden
	var values := PackedFloat32Array()
	values.resize(AXIS_COUNT)
	values.fill(0.0)
	if debug_virtual_controller and _connected_joypads.is_empty():
		return values
	var joy_id: int = _get_active_joy_id()
	if joy_id < 0:
		return values
	for a in AXIS_COUNT:
		values[a] = Input.get_joy_axis(joy_id, a)
	return values


func _read_raw_buttons() -> PackedByteArray:
	var values := PackedByteArray()
	values.resize(MAX_BUTTONS)
	values.fill(0)
	if debug_raw_buttons_override_enabled:
		for b in debug_pressed_buttons:
			if b >= 0 and b < MAX_BUTTONS:
				values[b] = 1
		return values
	if debug_virtual_controller and _connected_joypads.is_empty():
		return values
	var joy_id: int = _get_active_joy_id()
	if joy_id < 0:
		return values
	for b in MAX_BUTTONS:
		values[b] = 1 if Input.is_joy_button_pressed(joy_id, b) else 0
	return values


func read_raw_axes_snapshot() -> PackedFloat32Array:
	return _read_raw_axes()


# ---------------------------------------------------------------------------
# Device / mode helpers
# ---------------------------------------------------------------------------

func _refresh_connected_joypads() -> void:
	_connected_joypads = Input.get_connected_joypads()


func _get_active_joy_id() -> int:
	if debug_virtual_controller:
		return joy_device_id
	if _connected_joypads.is_empty():
		return -1
	if _connected_joypads.has(joy_device_id):
		return joy_device_id
	return _connected_joypads[0]


func _update_effective_mode() -> void:
	var wanted: int = InputMode.HARDWARE if (input_mode == InputMode.HARDWARE and (not _connected_joypads.is_empty() or debug_virtual_controller)) else InputMode.KEYBOARD_MOUSE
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
	_mouse_gimbal = Vector2.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _end_mouse_steering() -> void:
	if _mouse_steering:
		_mouse_steering = false
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# Configuration helpers & persistence
# ---------------------------------------------------------------------------

func _make_default_channel_configs() -> Array[ChannelConfig]:
	var result: Array[ChannelConfig] = []
	for i in CHANNEL_COUNT:
		result.append(ChannelConfig.new())

	# Standard gamepad layout: left X = 0, left Y = 1, right X = 2, right Y = 3.
	# SDL/XInput report stick-up as -1 on Y axes, hence invert = true there.
	result[Channel.THROTTLE].binding_type = BindingType.AXIS
	result[Channel.THROTTLE].axis = 1
	result[Channel.THROTTLE].invert = true
	result[Channel.ROLL].binding_type = BindingType.AXIS
	result[Channel.ROLL].axis = 2
	result[Channel.ROLL].invert = false
	result[Channel.PITCH].binding_type = BindingType.AXIS
	result[Channel.PITCH].axis = 3
	result[Channel.PITCH].invert = true
	result[Channel.YAW].binding_type = BindingType.AXIS
	result[Channel.YAW].axis = 0
	result[Channel.YAW].invert = false
	return result


func _clone_configs(source: Array[ChannelConfig]) -> Array[ChannelConfig]:
	var result: Array[ChannelConfig] = []
	for item in source:
		var copy := ChannelConfig.new()
		copy.copy_from(item)
		result.append(copy)
	return result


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

	if cfg.has_section("channels"):
		for c in CHANNEL_COUNT:
			var defaults: ChannelConfig = _configs[c]
			var ch := ChannelConfig.new()
			ch.binding_type = clampi(int(cfg.get_value("channels", "type_%d" % c, defaults.binding_type)), 0, 2)
			ch.axis = clampi(int(cfg.get_value("channels", "axis_%d" % c, defaults.axis)), -1, AXIS_COUNT - 1)
			ch.button = clampi(int(cfg.get_value("channels", "button_%d" % c, defaults.button)), -1, MAX_BUTTONS - 1)
			ch.invert = bool(cfg.get_value("channels", "invert_%d" % c, defaults.invert))
			ch.raw_min = float(cfg.get_value("channels", "min_%d" % c, defaults.raw_min))
			ch.raw_max = float(cfg.get_value("channels", "max_%d" % c, defaults.raw_max))
			ch.raw_center = float(cfg.get_value("channels", "center_%d" % c, defaults.raw_center))
			if ch.binding_type == BindingType.AXIS:
				if ch.raw_max - ch.raw_min < 0.2:
					ch.raw_min = defaults.raw_min
					ch.raw_max = defaults.raw_max
					ch.raw_center = defaults.raw_center
				else:
					ch.raw_center = clampf(ch.raw_center, ch.raw_min + 0.01, ch.raw_max - 0.01)
			_configs[c] = ch
	else:
		_load_legacy_gimbals(cfg)
	return true


## Migrates old 4-gimbal calibration files into functional stick channels.
func _load_legacy_gimbals(cfg: ConfigFile) -> void:
	if not cfg.has_section("gimbals"):
		return
	var axes: Array[int] = [0, 1, 2, 3]
	var mins: Array[float] = [-1.0, -1.0, -1.0, -1.0]
	var maxs: Array[float] = [1.0, 1.0, 1.0, 1.0]
	var centers: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var inverts: Array[bool] = [false, true, false, true]
	for g in 4:
		axes[g] = clampi(int(cfg.get_value("gimbals", "axis_%d" % g, axes[g])), 0, AXIS_COUNT - 1)
		mins[g] = clampf(float(cfg.get_value("gimbals", "min_%d" % g, mins[g])), -1.5, 1.5)
		maxs[g] = clampf(float(cfg.get_value("gimbals", "max_%d" % g, maxs[g])), -1.5, 1.5)
		centers[g] = clampf(float(cfg.get_value("gimbals", "center_%d" % g, centers[g])), -1.5, 1.5)
		inverts[g] = bool(cfg.get_value("gimbals", "invert_%d" % g, inverts[g]))
		if maxs[g] - mins[g] < 0.2:
			mins[g] = -1.0
			maxs[g] = 1.0
			centers[g] = 0.0

	# Old gimbal indices: 0 = left X, 1 = left Y, 2 = right X, 3 = right Y.
	var old_to_channel: Dictionary = {
		Channel.YAW: 0,
		Channel.ROLL: 2,
	}
	if stick_mode == StickMode.MODE_1:
		old_to_channel[Channel.PITCH] = 1
		old_to_channel[Channel.THROTTLE] = 3
	else:
		old_to_channel[Channel.THROTTLE] = 1
		old_to_channel[Channel.PITCH] = 3

	for ch_index in old_to_channel.keys():
		var g: int = old_to_channel[ch_index]
		var c: ChannelConfig = _configs[ch_index]
		c.binding_type = BindingType.AXIS
		c.axis = axes[g]
		c.button = -1
		c.invert = inverts[g]
		c.raw_min = mins[g]
		c.raw_max = maxs[g]
		c.raw_center = centers[g]


func _save_config() -> void:
	# Automation runs with a virtual controller must not overwrite user settings.
	if debug_virtual_controller:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("general", "input_mode", input_mode)
	cfg.set_value("general", "stick_mode", stick_mode)
	cfg.set_value("general", "deadzone", deadzone)
	cfg.set_value("general", "joy_device_id", joy_device_id)
	for c in CHANNEL_COUNT:
		var ch: ChannelConfig = _configs[c]
		cfg.set_value("channels", "type_%d" % c, ch.binding_type)
		cfg.set_value("channels", "axis_%d" % c, ch.axis)
		cfg.set_value("channels", "button_%d" % c, ch.button)
		cfg.set_value("channels", "invert_%d" % c, ch.invert)
		cfg.set_value("channels", "min_%d" % c, ch.raw_min)
		cfg.set_value("channels", "max_%d" % c, ch.raw_max)
		cfg.set_value("channels", "center_%d" % c, ch.raw_center)
	var err: Error = cfg.save(CONFIG_PATH)
	if err != OK:
		push_warning("InputProvider: could not save input configuration (%s)." % error_string(err))
