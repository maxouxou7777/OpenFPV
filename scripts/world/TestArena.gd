class_name TestArena
extends Node3D
## TestArena coordinates the playable scene:
##   * wires InputProvider hotkeys to the quad (arm/disarm, reset),
##   * applies HUD requests (drone preset changes),
##   * tracks the ordered checkpoints and the lap timer,
##   * feeds gate state and lap state to the HUD.
##
## The scene node structure is:
##   TestArena
##     InputProvider, SpawnPoint, Quad, Gates/Gate1..Gate5, HUD, ...
##
## Lap rules: fly Gate 1 to start the timer, then Gate 2, 3, 4 and 5 in order.
## Passing Gate 5 completes the lap. Gate 1 is the start of the next attempt.
## Wrong-way or out-of-order gate crossings are ignored. R resets the drone and
## the current attempt; session best/last times are kept.

const EXPECTED_GATE_COUNT := 5

@onready var input_provider: InputProvider = $InputProvider
@onready var quad: QuadPhysics = $Quad
@onready var spawn_point: Marker3D = $SpawnPoint
@onready var gates_root: Node3D = $Gates
@onready var hud: FPVHud = $HUD

var _gates: Array[PassThroughGate] = []
var _expected_gate: int = 0
var _lap_running: bool = false
var _lap_time: float = 0.0
var _last_lap_time: float = 0.0
var _best_lap_time: float = 0.0
var _laps_completed: int = 0


func _ready() -> void:
	_collect_gates()
	_connect_signals()
	_wire_quad()

	# HUD owns all UI; it only needs state getters from this node.
	hud.setup(input_provider, quad, self)

	_reset_attempt(false)
	_sync_input_hover()
	input_provider.reset_transient_state()


func _physics_process(delta: float) -> void:
	# Pause the clock while disarmed. This also prevents the calibration wizard
	# (which auto-disarms) from silently consuming time.
	if _lap_running and quad.is_armed():
		_lap_time += delta


# ---------------------------------------------------------------------------
# Wiring
# ---------------------------------------------------------------------------

func _wire_quad() -> void:
	quad.input_provider = input_provider
	quad.set_spawn_transform(spawn_point.global_transform, 0.02)
	quad.reset_to_spawn()
	_sync_input_hover()
	quad.armed_changed.connect(_on_quad_armed_changed)


func _connect_signals() -> void:
	input_provider.arm_toggle_requested.connect(_on_arm_toggle_requested)
	input_provider.reset_requested.connect(_on_reset_requested)
	input_provider.calibration_state_changed.connect(_on_calibration_state_changed)
	hud.drone_preset_changed.connect(_on_drone_preset_changed)


func _collect_gates() -> void:
	_gates.clear()
	for child in gates_root.get_children():
		if child is PassThroughGate:
			var gate := child as PassThroughGate
			_gates.append(gate)
	_gates.sort_custom(func(a: PassThroughGate, b: PassThroughGate) -> bool:
		return a.gate_number < b.gate_number
	)
	if _gates.size() != EXPECTED_GATE_COUNT:
		push_warning("TestArena: expected %d gates, found %d." % [EXPECTED_GATE_COUNT, _gates.size()])

	for gate in _gates:
		gate.track_body(quad)
		gate.passed.connect(_on_gate_passed)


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
	_reset_attempt(true)


func _on_quad_armed_changed(armed: bool) -> void:
	if not armed:
		# The quad was disarmed (Q or calibration wizard). Keep the lap progress
		# paused; the pilot can resume by re-arming or press R to restart.
		pass


func _on_calibration_state_changed() -> void:
	# Safety: calibration needs the aircraft on the ground and hands off the
	# sticks. Disarm automatically when the wizard opens.
	if input_provider.calibration_active and quad.is_armed():
		quad.set_armed(false)


func _on_drone_preset_changed(preset_index: int) -> void:
	quad.apply_drone_preset(preset_index)
	_sync_input_hover()
	input_provider.reset_transient_state()
	_clear_lap_records()
	_reset_attempt(false)


# ---------------------------------------------------------------------------
# Lap / gate logic
# ---------------------------------------------------------------------------

func _on_gate_passed(gate_number: int) -> void:
	if not quad.is_armed():
		return
	var index: int = gate_number - 1
	if index < 0 or index >= _gates.size():
		return
	if index != _expected_gate:
		return

	if not _lap_running:
		_lap_running = true
		_lap_time = 0.0
		hud.show_toast("LAP STARTED", UiStyle.COL_ACCENT, 1.1)

	# Gate order is validated above, so this gate is the next checkpoint.
	if index >= _gates.size() - 1:
		_finish_lap()
	else:
		_expected_gate = index + 1
		_refresh_gate_visuals()
		hud.show_toast("CHECKPOINT %d / %d" % [index + 1, _gates.size()], UiStyle.COL_ACCENT, 0.85)


func _finish_lap() -> void:
	_last_lap_time = _lap_time
	var is_best: bool = _best_lap_time <= 0.0 or _last_lap_time < _best_lap_time
	if is_best:
		_best_lap_time = _last_lap_time
	_laps_completed += 1
	_lap_running = false
	_expected_gate = 0
	_refresh_gate_visuals()

	var message: String = "LAP COMPLETE  " + FPVHud._format_time(_last_lap_time)
	if is_best:
		message = "NEW BEST  " + FPVHud._format_time(_last_lap_time)
	hud.show_toast(message, UiStyle.COL_GREEN, 3.0)


func _reset_attempt(reset_drone: bool) -> void:
	if reset_drone:
		quad.reset_to_spawn()
		input_provider.reset_transient_state()
	_lap_running = false
	_lap_time = 0.0
	_expected_gate = 0
	_refresh_gate_visuals()
	for gate in _gates:
		gate.reset_tracking()


func _clear_lap_records() -> void:
	_last_lap_time = 0.0
	_best_lap_time = 0.0
	_laps_completed = 0


func _refresh_gate_visuals() -> void:
	for i in _gates.size():
		var gate: PassThroughGate = _gates[i]
		if i < _expected_gate:
			gate.set_gate_state(PassThroughGate.GateState.PASSED)
		elif i == _expected_gate:
			gate.set_gate_state(PassThroughGate.GateState.ACTIVE)
		else:
			gate.set_gate_state(PassThroughGate.GateState.PENDING)


# ---------------------------------------------------------------------------
# HUD state getters
# ---------------------------------------------------------------------------

func is_lap_running() -> bool:
	return _lap_running


func get_lap_time() -> float:
	return _lap_time


func get_last_lap_time() -> float:
	return _last_lap_time


func get_best_lap_time() -> float:
	return _best_lap_time


func get_laps_completed() -> int:
	return _laps_completed


func get_next_gate_number() -> int:
	return _expected_gate + 1


func get_gate_count() -> int:
	return _gates.size()
