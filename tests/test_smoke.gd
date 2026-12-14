extends SceneTree
## Headless integration smoke test for the whole test arena.
## Covers scene loading, HUD creation, hover/motor physics, rate response,
## reset, ordered gate checkpoints, lap completion and calibration safety.
##
## Run with:
##   godot --headless --path . --script res://tests/test_smoke.gd

const SCENE_PATH := "res://scenes/TestArena.tscn"

var _failures: int = 0
var _checks: int = 0

var _scene: Node
var _input: InputProvider
var _quad: QuadPhysics
var _hud: FPVHud
var _gates: Array[PassThroughGate] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== OpenFPV smoke test ===")
	var packed: PackedScene = load(SCENE_PATH)
	_check("TestArena.tscn loads", packed != null)
	if packed == null:
		_finish()
		return

	_scene = packed.instantiate()
	root.add_child(_scene)
	await _wait_physics(5)
	await process_frame

	_input = _scene.get_node_or_null("InputProvider") as InputProvider
	_quad = _scene.get_node_or_null("Quad") as QuadPhysics
	_hud = _scene.get_node_or_null("HUD") as FPVHud
	_check("InputProvider exists", _input != null)
	_check("Quad exists", _quad != null)
	_check("HUD exists", _hud != null)
	if _input == null or _quad == null or _hud == null:
		_finish()
		return

	_collect_gates()
	_check("Exactly 5 gates", _gates.size() == 5)
	_check("HUD built", _hud._ui_built)
	_check("Quad rates object ready", _quad.rates != null)

	_test_input_mapping()
	await _test_hover_and_rates()
	await _test_reset()
	await _test_gates_and_lap()
	await _test_calibration_safety()
	_test_presets()

	_finish()


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

func _test_input_mapping() -> void:
	var original_mode: int = _input.stick_mode
	_input.stick_mode = InputProvider.StickMode.MODE_2
	_input.left_gimbal = Vector2(0.40, 0.60)
	_input.right_gimbal = Vector2(-0.30, 0.20)
	_input._map_gimbals_to_channels()
	_check("Mode 2 yaw from left X", absf(_input.yaw - 0.40) < 0.001)
	_check("Mode 2 throttle from left Y", absf(_input.throttle - 0.60) < 0.001)
	_check("Mode 2 roll from right X", absf(_input.roll + 0.30) < 0.001)
	_check("Mode 2 pitch from right Y", absf(_input.pitch - 0.20) < 0.001)

	_input.stick_mode = InputProvider.StickMode.MODE_1
	_input._map_gimbals_to_channels()
	_check("Mode 1 pitch from left Y", absf(_input.pitch - 0.60) < 0.001)
	_check("Mode 1 throttle from right Y", absf(_input.throttle - 0.20) < 0.001)
	_input.stick_mode = original_mode

	_check("Deadzone blocks center", is_zero_approx(InputProvider._apply_deadzone(0.02, 0.05)))
	_check("Deadzone rescales travel", absf(InputProvider._apply_deadzone(0.525, 0.05) - 0.5) < 0.001)
	_check("Deadzone preserves full stick", absf(InputProvider._apply_deadzone(1.0, 0.05) - 1.0) < 0.001)


func _test_hover_and_rates() -> void:
	# Drive the physics deterministically, without a physical radio.
	_input.debug_override_enabled = true
	_input.debug_roll = 0.0
	_input.debug_pitch = 0.0
	_input.debug_yaw = 0.0
	_input.debug_throttle_01 = _quad.get_hover_throttle()

	_quad.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 8.0, 26.0))
	_quad.linear_velocity = Vector3.ZERO
	_quad.angular_velocity = Vector3.ZERO
	_quad.set_armed(true)
	_check("Arming works", _quad.is_armed())

	await _wait_physics(240)
	var altitude: float = _quad.global_position.y
	_check("Hover loses less than 1 m", altitude > 7.0 and altitude < 8.2)
	_check("Hover stays near origin", absf(_quad.global_position.x) < 0.5 and absf(_quad.global_position.z - 26.0) < 0.8)
	var motors: PackedFloat32Array = _quad.get_motor_states()
	var all_spinning: bool = true
	for m in motors:
		if m < 0.15:
			all_spinning = false
	_check("All four motors spinning", all_spinning)
	_check("Hover throttle is sensible", _quad.get_hover_throttle() > 0.2 and _quad.get_hover_throttle() < 0.45)
	_check("Battery voltage sags under load", _quad.battery_voltage > 14.0 and _quad.battery_voltage < 16.8)

	# Roll step: pitch/roll default max rate is 670 deg/s on Actual rates.
	_input.debug_roll = 1.0
	await _wait_physics(90)
	var omega_local: Vector3 = _quad.global_transform.basis.inverse() * _quad.angular_velocity
	var roll_dps: float = -omega_local.z * (180.0 / PI)
	_check("Roll rate reaches target", roll_dps > 450.0 and roll_dps < 800.0)
	_input.debug_roll = 0.0
	await _wait_physics(60)

	# The simulated pack should have drained a tiny amount.
	_check("Battery state of charge < 100%", _quad.battery_percent < 0.999)


func _test_reset() -> void:
	_input.debug_roll = 0.0
	_input.debug_pitch = 0.0
	_input.debug_yaw = 0.0
	_input.debug_throttle_01 = _quad.get_hover_throttle()
	_scene._on_reset_requested()
	# Check immediately: a few physics ticks later gravity has already started
	# accelerating the disarmed drone towards the pad.
	var spawn: Marker3D = _scene.get_node("SpawnPoint")
	var expected_y: float = spawn.global_position.y + _quad._collision_radius + 0.02
	_check("Reset disarms", not _quad.is_armed())
	_check("Reset returns to pad", _quad.global_position.distance_to(Vector3(spawn.global_position.x, expected_y, spawn.global_position.z)) < 0.08)
	_check("Reset clears velocity", _quad.linear_velocity.length() < 0.001 and _quad.angular_velocity.length() < 0.001)
	_check("Reset restores battery", _quad.battery_percent > 0.999 and _quad.battery_voltage > 16.7)
	# Let gravity settle the disarmed drone onto the pad. The collision sphere
	# radius should keep its centre near y = radius above the ground plane.
	await _wait_physics(90)
	_check("Ground collision holds the drone", _quad.global_position.y > 0.11 and _quad.global_position.y < 0.5)
	await _wait_physics(3)


func _test_gates_and_lap() -> void:
	# Freeze the body and teleport it across gate planes so the checkpoint
	# detection can be exercised deterministically, independent of flying skill.
	_quad.freeze = true
	_quad.set_armed(true)
	await _wait_physics(2)

	# Wrong-way crossing must not start a lap.
	_quad.global_position = _gates[0].global_transform * Vector3(0.0, 0.0, -1.2)
	await _wait_physics(3)
	# Teleporting here from the spawn pad may itself have crossed the plane in
	# the forward direction, so clear the attempt and tracking before testing
	# an explicit wrong-way (back -> front) crossing.
	_scene._reset_attempt(false)
	await _wait_physics(3)
	_quad.global_position = _gates[0].global_transform * Vector3(0.0, 0.0, 1.2)
	await _wait_physics(3)
	_check("Wrong-way gate crossing ignored", not _scene.is_lap_running())

	# Forward crossing of gates 1..5 in order completes a lap.
	for gate in _gates:
		_quad.global_position = gate.global_transform * Vector3(0.0, 0.0, 1.2)
		await _wait_physics(3)
		_quad.global_position = gate.global_transform * Vector3(0.0, 0.0, -1.2)
		await _wait_physics(3)

	_check("Lap completed", _scene.get_laps_completed() == 1)
	_check("Lap stopped after gate 5", not _scene.is_lap_running())
	_check("Lap time recorded", _scene.get_last_lap_time() > 0.0)
	_check("Best lap recorded", _scene.get_best_lap_time() > 0.0)
	_check("Next gate resets to 1", _scene.get_next_gate_number() == 1)

	# Out-of-order crossing after completion is ignored.
	var pre_laps: int = _scene.get_laps_completed()
	_quad.global_position = _gates[1].global_transform * Vector3(0.0, 0.0, 1.2)
	await _wait_physics(3)
	_quad.global_position = _gates[1].global_transform * Vector3(0.0, 0.0, -1.2)
	await _wait_physics(3)
	_check("Out-of-order checkpoint ignored", _scene.get_laps_completed() == pre_laps and not _scene.is_lap_running())

	_quad.freeze = false


func _test_calibration_safety() -> void:
	_quad.set_armed(true)
	await _wait_physics(2)
	_input.request_calibration()
	await process_frame
	await _wait_physics(2)
	_check("Calibration wizard opens", _input.calibration_active)
	_check("Calibration auto-disarms", not _quad.is_armed())
	if _input.calibration_active:
		_input.cancel_calibration()
	await process_frame
	_check("Calibration cancels cleanly", not _input.calibration_active)


func _test_presets() -> void:
	var all_ok: bool = true
	for i in QuadPhysics.DRONE_PRESETS.size():
		_quad.apply_drone_preset(i)
		var hover: float = _quad.get_hover_throttle()
		if hover <= 0.15 or hover >= 0.55:
			all_ok = false
		if _quad.get_battery_cells() < 1:
			all_ok = false
	_check("All drone presets produce sane hover/battery values", all_ok)
	_quad.apply_drone_preset(QuadPhysics.DronePreset.FREESTYLE_5)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _collect_gates() -> void:
	_gates.clear()
	var gates_root: Node3D = _scene.get_node("Gates")
	for child in gates_root.get_children():
		if child is PassThroughGate:
			_gates.append(child as PassThroughGate)
	_gates.sort_custom(func(a: PassThroughGate, b: PassThroughGate) -> bool:
		return a.gate_number < b.gate_number
	)


func _wait_physics(count: int) -> void:
	for i in count:
		await physics_frame


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("PASS  " + label)
	else:
		_failures += 1
		printerr("FAIL  " + label)


func _finish() -> void:
	print("")
	if _failures == 0:
		print("SMOKE TEST PASSED (%d checks)" % _checks)
		quit(0)
	else:
		printerr("SMOKE TEST FAILED: %d of %d checks failed" % [_failures, _checks])
		quit(1)
