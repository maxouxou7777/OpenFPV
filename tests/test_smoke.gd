extends SceneTree
## Headless integration smoke test for OpenFPV.
## Covers the Main Menu (3D preview, buttons, overlays), the natural freestyle
## field, the stripped white OSD + pause menu, hover/motor physics, rate
## response, reset, calibration safety and drone presets.
##
## Run with:
##   godot --headless --path . --script res://tests/test_smoke.gd

const MENU_PATH := "res://scenes/MainMenu.tscn"
const SCENE_PATH := "res://scenes/TestArena.tscn"

var _failures: int = 0
var _checks: int = 0

var _scene: Node
var _input: InputProvider
var _quad: QuadPhysics
var _hud: FPVHud


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== OpenFPV smoke test ===")
	_check("Main scene is MainMenu.tscn", str(ProjectSettings.get_setting("application/run/main_scene")) == MENU_PATH)
	await _test_main_menu()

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

	_test_field_and_hud()
	_test_input_mapping()
	await _test_hover_and_rates()
	await _test_reset()
	await _test_calibration_safety()
	_test_presets()
	_test_pause_and_settings()
	_finish()


# ---------------------------------------------------------------------------
# Main Menu
# ---------------------------------------------------------------------------

func _test_main_menu() -> void:
	var packed: PackedScene = load(MENU_PATH)
	_check("MainMenu.tscn loads", packed != null)
	if packed == null:
		return
	var menu: Node = packed.instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame

	_check("Main menu UI built", bool(menu.get("_ui_built")))
	_check("Fly button exists", menu.find_child("FlyButton", true, false) != null)
	_check("Settings button exists", menu.find_child("SettingsButton", true, false) != null)
	_check("About button exists", menu.find_child("AboutButton", true, false) != null)

	var bg := menu.get_node_or_null("Background") as ColorRect
	_check("Menu uses gradient background shader", bg != null and bg.material is ShaderMaterial)

	var sv := menu.get_node_or_null("PreviewContainer/SubViewport") as SubViewport
	_check("Quad preview SubViewport is transparent", sv != null and sv.transparent_bg)
	var qp := menu.get_node_or_null("PreviewContainer/SubViewport/QuadPreview")
	_check("Quad preview builds 3D model", qp != null and qp.get_node_or_null("QuadModel") != null)

	# Settings overlay with three tabs.
	menu.call("_on_settings_pressed")
	await process_frame
	var settings_overlay := menu.get_node_or_null("SettingsOverlay") as Control
	_check("Settings overlay opens", settings_overlay != null and settings_overlay.visible)
	var panel := settings_overlay.find_child("SettingsPanel", true, false) as SettingsPanel if settings_overlay != null else null
	_check("Settings panel has Input/Rates/Drone tabs", panel != null and panel.get_node_or_null("TabBar/Tab0") != null and panel.get_node_or_null("TabBar/Tab1") != null and panel.get_node_or_null("TabBar/Tab2") != null)
	menu.call("_close_settings")
	_check("Settings overlay closes", settings_overlay != null and not settings_overlay.visible)

	# About overlay.
	menu.call("_on_about_pressed")
	await process_frame
	var about_overlay := menu.get_node_or_null("AboutOverlay") as Control
	_check("About overlay opens", about_overlay != null and about_overlay.visible)
	menu.call("_close_about")
	_check("About overlay closes", about_overlay != null and not about_overlay.visible)

	menu.queue_free()
	await process_frame
	await process_frame


# ---------------------------------------------------------------------------
# Field & HUD
# ---------------------------------------------------------------------------

func _test_field_and_hud() -> void:
	_check("HUD built", _hud._ui_built)
	_check("Race gates removed", _scene.get_node_or_null("Gates") == null and get_nodes_in_group("fpv_gates").is_empty())
	_check("No lap race logic on TestArena", not _scene.has_method("is_lap_running") and not _scene.has_method("_on_gate_passed"))
	_check("Natural obstacles built", get_nodes_in_group(ArenaDecor.OBSTACLE_GROUP).size() >= 10)
	var ground_mesh := _scene.get_node_or_null("Ground/GroundMesh") as MeshInstance3D
	_check("Ground uses grass/dirt meadow material", ground_mesh != null and ground_mesh.material_override is ShaderMaterial)
	var decor := _scene.get_node_or_null("Decor")
	_check("Shed and launch pad exist", decor != null and decor.get_node_or_null("LaunchPad") != null and decor.get_node_or_null("MetalShed") != null)
	var env := _scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_check("Natural sky environment present", env != null and env.environment != null and env.environment.sky != null and not env.environment.glow_enabled)

	_check("Onboarding modal removed", _hud.get("_onboarding") == null)
	_check("Lap timer/panel removed", _hud.get("_lap_time_label") == null and _hud.get("_lap_state_label") == null)
	_check("Lap logic removed from HUD", not _hud.has_method("_update_lap_ui"))
	_check("Shortcut hint bar removed", _hud.get("_hints_label") == null)
	_check("White OSD readouts present", _hud._battery_value != null and _hud._speed_value != null and _hud._arm_label != null)
	_check("OSD battery shows pack voltage", _hud._battery_value.text.ends_with("V"))
	_check("OSD arm status shows DISARMED", _hud._arm_label.text == "DISARMED")
	_check("Compact stick overlay exists", _hud._stick_left != null and _hud._stick_right != null)
	_check("Pause menu exists and starts hidden", _hud.get_node_or_null("PauseMenu") != null and not _hud.is_pause_menu_open())


func _test_pause_and_settings() -> void:
	_hud.open_pause_menu()
	_check("Pause menu opens and pauses tree", _hud.is_pause_menu_open() and paused)
	_check("Armed status updates in OSD", _hud._arm_label.text in ["ARMED", "DISARMED"])
	_hud.open_settings_overlay(true)
	_check("In-flight settings open from pause", _hud.is_settings_open())
	_hud.close_settings_overlay()
	_check("Closing settings returns to pause menu", _hud.is_pause_menu_open())
	_hud.close_pause_menu()
	_check("Pause menu closes and unpauses tree", not _hud.is_pause_menu_open() and not paused)


# ---------------------------------------------------------------------------
# Input / physics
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
	await process_frame
	_check("OSD shows ARMED", _hud._arm_label.text == "ARMED")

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
	await process_frame
	_check("OSD shows DISARMED after reset", _hud._arm_label.text == "DISARMED")
	# Let gravity settle the disarmed drone onto the pad. The collision sphere
	# radius should keep its centre near y = radius above the ground plane.
	await _wait_physics(90)
	_check("Ground collision holds the drone", _quad.global_position.y > 0.11 and _quad.global_position.y < 0.5)
	await _wait_physics(3)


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
