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
		await _finish()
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
		await _finish()
		return

	_test_field_and_hud()
	_test_input_mapping()
	await _test_hover_and_rates()
	await _test_reset()
	await _test_calibration_safety()
	_test_channel_mapping_workflow()
	_test_presets()
	await _test_motor_audio()
	_test_pause_and_settings()
	await _test_audio_settings()
	await _test_graphics_settings()
	await _finish()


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
	_check("Settings panel has Input/Rates/Drone/Audio/Graphics tabs", panel != null and panel.get_node_or_null("TabBar/Tab0") != null and panel.get_node_or_null("TabBar/Tab1") != null and panel.get_node_or_null("TabBar/Tab2") != null and panel.get_node_or_null("TabBar/Tab3") != null and panel.get_node_or_null("TabBar/Tab4") != null)
	if panel != null:
		panel.show_tab(SettingsPanel.TAB_AUDIO)
		_check("Audio controls exist (Master Volume, Motor Volume, Mute)", settings_overlay.find_child("MasterVolumeSlider", true, false) != null and settings_overlay.find_child("MotorVolumeSlider", true, false) != null and settings_overlay.find_child("MuteAudioCheck", true, false) != null)
		panel.show_tab(SettingsPanel.TAB_GRAPHICS)
		var graphics_controls_ok: bool = true
		for node_name in ["QualityOption", "WindowModeOption", "VSyncCheck", "FpsLimitOption", "FovSlider", "GraphicsTiltSlider", "ShowFpsCheck", "ShowFrameTimeCheck", "ShowStickOverlayCheck"]:
			if settings_overlay.find_child(node_name, true, false) == null:
				graphics_controls_ok = false
		_check("Graphics & Display controls exist", graphics_controls_ok)
		panel.show_tab(SettingsPanel.TAB_INPUT)
	_check("Device selector exists", settings_overlay != null and settings_overlay.find_child("DeviceSelector", true, false) != null)
	var device_option := settings_overlay.find_child("DeviceSelector", true, false) as OptionButton if settings_overlay != null else null
	_check("Device list ends with Keyboard + Mouse (Fallback)", device_option != null and device_option.item_count >= 1 and device_option.get_item_text(device_option.item_count - 1) == InputProvider.FALLBACK_DEVICE_NAME)
	_check("Auto-detect Sticks button exists", settings_overlay != null and settings_overlay.find_child("AutoDetectButton", true, false) != null)
	var rows_ok: bool = true
	for ch in InputProvider.CHANNEL_COUNT:
		var row := settings_overlay.find_child("ChannelRow%d" % ch, true, false) if settings_overlay != null else null
		var bar := settings_overlay.find_child("ChannelBar%d" % ch, true, false) if settings_overlay != null else null
		var invert_check := settings_overlay.find_child("InvertCheck%d" % ch, true, false) as CheckBox if settings_overlay != null else null
		var bind_btn := settings_overlay.find_child("BindButton%d" % ch, true, false) as Button if settings_overlay != null else null
		var name_label := settings_overlay.find_child("ChannelName%d" % ch, true, false) as Label if settings_overlay != null else null
		if row == null or bar == null or invert_check == null or bind_btn == null or name_label == null:
			rows_ok = false
		elif name_label.text != InputProvider.CHANNEL_NAMES[ch]:
			rows_ok = false
		elif invert_check.text != "Invert":
			rows_ok = false
		elif not (bind_btn.text == "Bind" or bind_btn.text == "Clear"):
			rows_ok = false
	_check("Seven functional channel rows (4 sticks + 3 switches/actions)", rows_ok)
	_check("Save and Discard buttons exist", settings_overlay != null and settings_overlay.find_child("SaveButton", true, false) != null and settings_overlay.find_child("DiscardButton", true, false) != null)
	_check("Old raw Axis 0..7 list removed", settings_overlay != null and settings_overlay.find_child("LiveAxesBox", true, false) == null)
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
	_check("Auto-detect wizard opens", _input.calibration_active)
	var wizard := _hud.get_node_or_null("AxisCalibrationWizard") as AxisCalibrationWizard
	_check("Auto-detect overlay visible", wizard != null and wizard.visible)
	_check("Calibration auto-disarms", not _quad.is_armed())
	if _input.calibration_active:
		_input.cancel_calibration()
	await process_frame
	_check("Calibration cancels cleanly", not _input.calibration_active)


func _test_channel_mapping_workflow() -> void:
	# Use the deterministic virtual controller hook so this test does not
	# depend on physical hardware being attached.
	_input.debug_virtual_controller = true
	_input.debug_raw_axes_override_enabled = true
	_input.debug_raw_buttons_override_enabled = true
	_input.debug_pressed_buttons = []
	_input.debug_raw_axes = PackedFloat32Array([0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_input.select_device(_input.joy_device_id)
	_check("Virtual USB device becomes active", _input.is_using_hardware())

	var entries: Array[Dictionary] = _input.get_device_entries()
	_check("Device list includes fallback entry", entries.size() >= 1 and str(entries[entries.size() - 1]["name"]) == InputProvider.FALLBACK_DEVICE_NAME)
	_input.select_device(-1)
	_check("Selecting fallback switches to keyboard + mouse", not _input.is_using_hardware())
	_input.select_device(_input.joy_device_id)
	_check("Selecting USB controller switches back", _input.is_using_hardware())

	# Make the active configuration deterministic before testing the draft flow.
	_input.restore_default_mapping()
	_input.save_changes()

	# --- 4-step Auto-detect Sticks sequence ---
	_input.debug_raw_axes = PackedFloat32Array([0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_input.begin_calibration()
	_check("Auto-detect has only 4 prompts", InputProvider.AUTO_DETECT_STEP_COUNT == 4 and InputProvider.AUTO_DETECT_PROMPTS.size() == 4)
	_check("Prompt 1: Move Throttle up", _input.calibration_active and _input.calibration_prompt == "Move Throttle up")
	_input.debug_raw_axes[1] = 1.0
	for i in 5:
		_input.poll_auto_detect(0.05)
	_check("Prompt 2: Move Roll right", _input.calibration_prompt == "Move Roll right")
	_input.debug_raw_axes[2] = 1.0
	for i in 5:
		_input.poll_auto_detect(0.05)
	_check("Prompt 3: Move Pitch forward", _input.calibration_prompt == "Move Pitch forward")
	_input.debug_raw_axes[3] = 1.0
	for i in 5:
		_input.poll_auto_detect(0.05)
	_check("Prompt 4: Move Yaw right", _input.calibration_prompt == "Move Yaw right")
	_input.debug_raw_axes[0] = 1.0
	for i in 5:
		_input.poll_auto_detect(0.05)
	_check("Auto-detect completes after 4 moves", not _input.calibration_active)

	var throttle_cfg: InputProvider.ChannelConfig = _input.get_working_channel(InputProvider.Channel.THROTTLE)
	var roll_cfg: InputProvider.ChannelConfig = _input.get_working_channel(InputProvider.Channel.ROLL)
	var pitch_cfg: InputProvider.ChannelConfig = _input.get_working_channel(InputProvider.Channel.PITCH)
	var yaw_cfg: InputProvider.ChannelConfig = _input.get_working_channel(InputProvider.Channel.YAW)
	_check("Auto-detect mapped axes", throttle_cfg.axis == 1 and roll_cfg.axis == 2 and pitch_cfg.axis == 3 and yaw_cfg.axis == 0)
	_check("Auto-detect inferred inversion", not throttle_cfg.invert and not roll_cfg.invert and not pitch_cfg.invert and not yaw_cfg.invert)
	_check("Auto-detect captured min/max range", is_equal_approx(throttle_cfg.raw_min, -1.0) and is_equal_approx(throttle_cfg.raw_max, 1.0) and is_equal_approx(roll_cfg.raw_min, -1.0) and is_equal_approx(roll_cfg.raw_max, 1.0))
	_check("Auto-detect edits are not committed until Save", _input.has_unsaved_changes())

	# Live inversion preview before committing.
	_input.set_channel_invert(InputProvider.Channel.ROLL, true)
	_input.debug_raw_axes[2] = 1.0
	_check("Inverted live bar flips before Save", _input.get_channel_live_value(InputProvider.Channel.ROLL) < -0.5)
	_check("Active config unchanged before Save", not _input.get_active_channel(InputProvider.Channel.ROLL).invert)
	_input.discard_changes()
	_check("Discard reverts working mapping", not _input.get_working_channel(InputProvider.Channel.ROLL).invert and not _input.has_unsaved_changes())

	# --- Bind workflow for a stick axis + button/switch action ---
	_input.debug_raw_axes = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_check("Bind starts listening", _input.start_bind(InputProvider.Channel.ROLL) and _input.binding_channel == InputProvider.Channel.ROLL)
	_input.debug_raw_axes[5] = 0.8
	_input.poll_binding()
	_check("Bind detects moved axis", _input.binding_channel == -1 and _input.get_working_channel(InputProvider.Channel.ROLL).binding_type == InputProvider.BindingType.AXIS and _input.get_working_channel(InputProvider.Channel.ROLL).axis == 5 and not _input.get_working_channel(InputProvider.Channel.ROLL).invert)
	_check("Bind edits do not change active config before Save", _input.get_active_channel(InputProvider.Channel.ROLL).axis != 5)

	_input.debug_raw_buttons_override_enabled = true
	_input.debug_pressed_buttons = []
	_check("Action bind starts listening", _input.start_bind(InputProvider.Channel.ARM) and _input.binding_channel == InputProvider.Channel.ARM)
	_input.debug_pressed_buttons = [7]
	_input.poll_binding()
	_input.debug_pressed_buttons = []
	_check("Bind detects pressed button/switch", _input.binding_channel == -1 and _input.get_working_channel(InputProvider.Channel.ARM).binding_type == InputProvider.BindingType.BUTTON and _input.get_working_channel(InputProvider.Channel.ARM).button == 7)

	_input.save_changes()
	_check("Save commits working mapping", not _input.has_unsaved_changes() and _input.get_active_channel(InputProvider.Channel.ROLL).axis == 5 and _input.get_active_channel(InputProvider.Channel.ARM).button == 7)
	_check("Live action bar responds off/on", is_zero_approx(_input.get_channel_live_value(InputProvider.Channel.ARM)))
	_input.debug_pressed_buttons = [7]
	_check("Live action bar shows on when pressed", is_equal_approx(_input.get_channel_live_value(InputProvider.Channel.ARM), 1.0))
	_input.debug_pressed_buttons = []

	_input.clear_channel(InputProvider.Channel.ARM)
	_check("Clear unbinds working channel", _input.get_working_channel(InputProvider.Channel.ARM).binding_type == InputProvider.BindingType.NONE)
	_input.discard_changes()
	_check("Discard restores bound action", _input.get_working_channel(InputProvider.Channel.ARM).binding_type == InputProvider.BindingType.BUTTON)

	_input.debug_virtual_controller = false
	_input.debug_raw_axes_override_enabled = false
	_input.debug_raw_buttons_override_enabled = false
	_input.debug_pressed_buttons.clear()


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


func _test_motor_audio() -> void:
	var audio := _scene.get_node_or_null("MotorAudio") as MotorAudio
	_check("MotorAudio node exists", audio != null)
	if audio == null:
		return
	_check("One acoustic profile per drone preset", MotorAudio.ACOUSTIC_PROFILES.size() == QuadPhysics.DRONE_PRESETS.size())
	var required_keys: Array[String] = ["base_fundamental_hz", "pitch_range_hz", "lowpass_hz", "harmonic_balance", "blade_slap_amount", "turbulence_amount", "motor_gain", "master_gain", "spool_attack", "spool_release"]
	var keys_ok: bool = true
	for p in MotorAudio.ACOUSTIC_PROFILES:
		for key in required_keys:
			if not p.has(key):
				keys_ok = false
	_check("Acoustic profiles expose clear synthesis parameters", keys_ok)

	var micro: Dictionary = MotorAudio.acoustic_profile_for_preset(QuadPhysics.DronePreset.TINY_WHOOP)
	var cine: Dictionary = MotorAudio.acoustic_profile_for_preset(QuadPhysics.DronePreset.CINEWHOOP_3)
	var five: Dictionary = MotorAudio.acoustic_profile_for_preset(QuadPhysics.DronePreset.FREESTYLE_5)
	var seven: Dictionary = MotorAudio.acoustic_profile_for_preset(QuadPhysics.DronePreset.LONG_RANGE_7)
	_check("Larger frames shift fundamental/lower cutoff down", float(micro["base_fundamental_hz"]) > float(cine["base_fundamental_hz"]) and float(cine["base_fundamental_hz"]) > float(five["base_fundamental_hz"]) and float(five["base_fundamental_hz"]) > float(seven["base_fundamental_hz"]) and float(micro["lowpass_hz"]) > float(five["lowpass_hz"]) and float(five["lowpass_hz"]) > float(seven["lowpass_hz"]))
	_check("Larger frames have richer low-mid body and more slap", float(seven["harmonic_balance"].z) > float(five["harmonic_balance"].z) and float(five["harmonic_balance"].z) > float(micro["harmonic_balance"].z) and float(seven["blade_slap_amount"]) > float(micro["blade_slap_amount"]))
	_check("Smaller setups spool quicker", float(micro["spool_attack"]) < float(five["spool_attack"]) and float(micro["spool_release"]) < float(seven["spool_release"]))

	# Profile follows the active preset.
	_quad.apply_drone_preset(QuadPhysics.DronePreset.LONG_RANGE_7)
	audio.apply_profile(QuadPhysics.DronePreset.LONG_RANGE_7)
	_check("Profile follows active drone preset", audio.get_profile_index() == QuadPhysics.DronePreset.LONG_RANGE_7 and str(audio.get_profile()["frame_class"]) == "long_range_7")

	# Disarmed stays silent.
	_quad.apply_drone_preset(QuadPhysics.DronePreset.FREESTYLE_5)
	audio.apply_profile(QuadPhysics.DronePreset.FREESTYLE_5)
	await process_frame
	audio._process(2.0)
	await process_frame
	var state_disarmed: Dictionary = audio.get_audio_debug_state()
	_check("Audio is silent while disarmed", not _quad.is_armed() and not bool(state_disarmed["active"]) and float(state_disarmed["envelope"]) < 0.05)

	# Armed + spinning produces an active synthesis state scaled by flight settings.
	var orig_master: float = FlightSettings.master_volume
	var orig_motor: float = FlightSettings.motor_volume
	var orig_mute: bool = FlightSettings.mute_audio
	FlightSettings.master_volume = 0.8
	FlightSettings.motor_volume = 0.8
	FlightSettings.mute_audio = false
	_input.debug_override_enabled = true
	_input.debug_roll = 0.0
	_input.debug_pitch = 0.0
	_input.debug_yaw = 0.0
	_input.debug_throttle_01 = _quad.get_hover_throttle()
	_quad.set_armed(true)
	for i in 20:
		await process_frame
	var state_armed: Dictionary = audio.get_audio_debug_state()
	_check("Audio activates when armed and motors spin", bool(state_armed["active"]) and float(state_armed["envelope"]) > 0.1 and audio.get_current_frequency_hz() > float(five["base_fundamental_hz"]))
	FlightSettings.mute_audio = true
	for i in 4:
		await process_frame
	var state_muted: Dictionary = audio.get_audio_debug_state()
	_check("Muted audio is silenced", bool(state_muted["muted"]) and not bool(state_muted["active"]) and is_zero_approx(float(state_muted["effective_gain"])))
	FlightSettings.master_volume = orig_master
	FlightSettings.motor_volume = orig_motor
	FlightSettings.mute_audio = orig_mute
	_quad.apply_drone_preset(QuadPhysics.DronePreset.FREESTYLE_5)
	await process_frame


func _test_audio_settings() -> void:
	var had_file: bool = FileAccess.file_exists(FlightSettings.CONFIG_PATH)
	var original_text: String = FileAccess.get_file_as_string(FlightSettings.CONFIG_PATH) if had_file else ""
	var orig_master: float = FlightSettings.master_volume
	var orig_motor: float = FlightSettings.motor_volume
	var orig_mute: bool = FlightSettings.mute_audio

	_hud.open_settings_overlay(false)
	var overlay: Control = _hud.get_node_or_null("SettingsOverlay") as Control
	var panel: SettingsPanel = overlay.find_child("SettingsPanel", true, false) as SettingsPanel if overlay != null else null
	_check("HUD settings expose Audio tab controls", panel != null)
	if panel != null:
		panel.show_tab(SettingsPanel.TAB_AUDIO)
		var master_slider := overlay.find_child("MasterVolumeSlider", true, false) as HSlider
		var motor_slider := overlay.find_child("MotorVolumeSlider", true, false) as HSlider
		var mute_check := overlay.find_child("MuteAudioCheck", true, false) as CheckBox
		_check("Audio sliders and mute toggle present in HUD settings", master_slider != null and motor_slider != null and mute_check != null)
		if master_slider != null and motor_slider != null and mute_check != null:
			var old_master: float = master_slider.value
			var old_motor: float = motor_slider.value
			var old_mute: bool = mute_check.button_pressed
			master_slider.value = 0.35
			motor_slider.value = 0.65
			mute_check.button_pressed = true
			_check("Audio controls update FlightSettings live", is_equal_approx(FlightSettings.master_volume, 0.35) and is_equal_approx(FlightSettings.motor_volume, 0.65) and FlightSettings.mute_audio)
			var cfg := ConfigFile.new()
			var loaded_ok: bool = cfg.load(FlightSettings.CONFIG_PATH) == OK
			_check("Audio settings persist to flight settings file", loaded_ok and is_equal_approx(float(cfg.get_value("audio", "master_volume", -1.0)), 0.35) and is_equal_approx(float(cfg.get_value("audio", "motor_volume", -1.0)), 0.65) and bool(cfg.get_value("audio", "mute", false)))
			# Restore original values and file state.
			master_slider.value = old_master
			motor_slider.value = old_motor
			mute_check.button_pressed = old_mute
	_hud.close_settings_overlay()
	FlightSettings.set_audio_settings(orig_master, orig_motor, orig_mute)
	if had_file:
		var f := FileAccess.open(FlightSettings.CONFIG_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(original_text)
			f.close()
	elif FileAccess.file_exists(FlightSettings.CONFIG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FlightSettings.CONFIG_PATH))


func _test_graphics_settings() -> void:
	var had_file: bool = FileAccess.file_exists(FlightSettings.CONFIG_PATH)
	var original_text: String = FileAccess.get_file_as_string(FlightSettings.CONFIG_PATH) if had_file else ""
	var orig_quality: int = FlightSettings.quality_preset
	var orig_window: int = FlightSettings.window_mode
	var orig_vsync: bool = FlightSettings.vsync_enabled
	var orig_fps_limit: int = FlightSettings.fps_limit
	var orig_fov: float = FlightSettings.camera_fov_deg
	var orig_show_fps: bool = FlightSettings.show_fps_counter
	var orig_show_frame: bool = FlightSettings.show_frame_time
	var orig_show_sticks: bool = FlightSettings.show_stick_overlay
	var orig_tilt: float = FlightSettings.camera_tilt_deg

	# Profiles expose all required quality knobs and scale sensibly.
	var low: Dictionary = FlightSettings.QUALITY_PROFILES[FlightSettings.QualityPreset.LOW]
	var high: Dictionary = FlightSettings.QUALITY_PROFILES[FlightSettings.QualityPreset.HIGH]
	var profile_keys_ok: bool = true
	for key in ["render_scale", "msaa_3d", "shadow_distance", "shadow_mode", "sdfgi_enabled", "glow_enabled", "volumetric_fog_enabled", "ssao_enabled"]:
		if not low.has(key) or not high.has(key):
			profile_keys_ok = false
	_check("Quality profiles expose shadow/MSAA/environment/render-scale keys", profile_keys_ok)
	_check("High quality exceeds Low in shadows, MSAA and render scale", float(high["render_scale"]) > float(low["render_scale"]) and int(high["msaa_3d"]) > int(low["msaa_3d"]) and float(high["shadow_distance"]) > float(low["shadow_distance"]) and int(high["shadow_mode"]) > int(low["shadow_mode"]))

	_hud.open_settings_overlay(false)
	var overlay: Control = _hud.get_node_or_null("SettingsOverlay") as Control
	var panel: SettingsPanel = overlay.find_child("SettingsPanel", true, false) as SettingsPanel if overlay != null else null
	_check("HUD settings expose Graphics tab", panel != null)
	if panel == null or overlay == null:
		_hud.close_settings_overlay()
		return
	panel.show_tab(SettingsPanel.TAB_GRAPHICS)

	var quality_option := overlay.find_child("QualityOption", true, false) as OptionButton
	var window_option := overlay.find_child("WindowModeOption", true, false) as OptionButton
	var vsync_check := overlay.find_child("VSyncCheck", true, false) as CheckBox
	var fps_option := overlay.find_child("FpsLimitOption", true, false) as OptionButton
	var fov_slider := overlay.find_child("FovSlider", true, false) as HSlider
	var tilt_slider := overlay.find_child("GraphicsTiltSlider", true, false) as HSlider
	var show_fps_check := overlay.find_child("ShowFpsCheck", true, false) as CheckBox
	var show_frame_check := overlay.find_child("ShowFrameTimeCheck", true, false) as CheckBox
	var show_sticks_check := overlay.find_child("ShowStickOverlayCheck", true, false) as CheckBox
	_check("Graphics controls present in HUD settings", quality_option != null and window_option != null and vsync_check != null and fps_option != null and fov_slider != null and tilt_slider != null and show_fps_check != null and show_frame_check != null and show_sticks_check != null)
	if quality_option == null or window_option == null or vsync_check == null or fps_option == null or fov_slider == null or tilt_slider == null or show_fps_check == null or show_frame_check == null or show_sticks_check == null:
		_hud.close_settings_overlay()
		return

	_check("Quality options are Low/Medium/High", quality_option.item_count == 3 and quality_option.get_item_text(0) == "Low" and quality_option.get_item_text(1) == "Medium" and quality_option.get_item_text(2) == "High")
	_check("Window mode options are Windowed/Borderless Fullscreen/Fullscreen", window_option.item_count == 3 and window_option.get_item_text(0) == "Windowed" and window_option.get_item_text(1) == "Borderless Fullscreen" and window_option.get_item_text(2) == "Fullscreen")
	_check("FPS limits are Uncapped/60/120/144/240", fps_option.item_count == 5 and fps_option.get_item_text(0) == "Uncapped" and fps_option.get_item_text(1) == "60" and fps_option.get_item_text(2) == "120" and fps_option.get_item_text(3) == "144" and fps_option.get_item_text(4) == "240")
	_check("FOV slider range is 85..130", is_equal_approx(fov_slider.min_value, 85.0) and is_equal_approx(fov_slider.max_value, 130.0))

	var sun := _scene.get_node_or_null("Sun") as DirectionalLight3D
	var env_node := _scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var cam := _scene.get_node_or_null("Quad/FPVCamera") as Camera3D

	# Live quality preset change -> viewport / shadow / environment.
	quality_option.select(0)
	quality_option.item_selected.emit(0)
	_check("Quality preset updates FlightSettings", FlightSettings.quality_preset == FlightSettings.QualityPreset.LOW)
	_check("Quality applies render scale and MSAA live", is_equal_approx(root.scaling_3d_scale, float(low["render_scale"])) and root.msaa_3d == int(low["msaa_3d"]))
	_check("Quality applies directional shadow distance live", sun != null and is_equal_approx(sun.directional_shadow_max_distance, float(low["shadow_distance"])))
	_check("Quality applies environment effects live", env_node != null and env_node.environment != null and env_node.environment.ssao_enabled == bool(low["ssao_enabled"]) and env_node.environment.glow_enabled == bool(low["glow_enabled"]))

	# Window mode, V-Sync, FPS limit.
	window_option.select(1)
	window_option.item_selected.emit(1)
	_check("Window mode updates and persists", FlightSettings.window_mode == FlightSettings.WindowModeSetting.BORDERLESS_FULLSCREEN)
	vsync_check.button_pressed = false
	_check("V-Sync toggle updates FlightSettings", not FlightSettings.vsync_enabled)
	fps_option.select(2)
	fps_option.item_selected.emit(2)
	_check("FPS limit applies live", FlightSettings.fps_limit == 120 and Engine.max_fps == 120)

	# FOV and camera tilt synced live.
	fov_slider.value = 118.0
	_check("FOV slider updates settings and camera live", is_equal_approx(FlightSettings.camera_fov_deg, 118.0) and cam != null and is_equal_approx(cam.fov, 118.0))
	tilt_slider.value = 38.0
	_check("Camera tilt synced with flight settings and quad", is_equal_approx(FlightSettings.camera_tilt_deg, 38.0) and is_equal_approx(_quad.camera_tilt_deg, 38.0))
	if panel._tilt_slider != null:
		_check("Drone tab camera tilt slider stays synced", is_equal_approx(panel._tilt_slider.value, 38.0))

	# OSD telemetry toggles live.
	show_fps_check.button_pressed = true
	show_frame_check.button_pressed = true
	show_sticks_check.button_pressed = false
	await process_frame
	await process_frame
	_check("FPS counter and frame time OSD labels appear when enabled", _hud._fps_label.visible and _hud._frame_time_label.visible and _hud._fps_label.text.contains("FPS") and _hud._frame_time_label.text.contains("ms"))
	_check("Stick overlay hides when disabled", not _hud._stick_left.visible and not _hud._stick_right.visible)

	# Persistence to disk.
	var cfg := ConfigFile.new()
	var loaded_ok: bool = cfg.load(FlightSettings.CONFIG_PATH) == OK
	_check("Graphics settings persist to disk", loaded_ok and int(cfg.get_value("graphics", "quality_preset", -1)) == 0 and int(cfg.get_value("graphics", "window_mode", -1)) == 1 and bool(cfg.get_value("graphics", "vsync", true)) == false and int(cfg.get_value("graphics", "fps_limit", -1)) == 120 and is_equal_approx(float(cfg.get_value("graphics", "camera_fov_deg", 0.0)), 118.0) and bool(cfg.get_value("graphics", "show_fps_counter", false)) and bool(cfg.get_value("graphics", "show_frame_time", false)) and bool(cfg.get_value("graphics", "show_stick_overlay", true)) == false)

	_hud.close_settings_overlay()

	# Restore original settings and persisted file state.
	FlightSettings.quality_preset = orig_quality
	FlightSettings.window_mode = orig_window
	FlightSettings.vsync_enabled = orig_vsync
	FlightSettings.fps_limit = orig_fps_limit
	FlightSettings.camera_fov_deg = orig_fov
	FlightSettings.show_fps_counter = orig_show_fps
	FlightSettings.show_frame_time = orig_show_frame
	FlightSettings.show_stick_overlay = orig_show_sticks
	FlightSettings.camera_tilt_deg = orig_tilt
	_quad.set_camera_tilt(orig_tilt)
	FlightSettings.apply_graphics_settings()
	_hud._sticks_visible = orig_show_sticks
	_hud._refresh_sticks_visibility()
	_hud._refresh_osd_graphics_state()
	await process_frame
	await process_frame
	if had_file:
		var f := FileAccess.open(FlightSettings.CONFIG_PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(original_text)
			f.close()
	elif FileAccess.file_exists(FlightSettings.CONFIG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FlightSettings.CONFIG_PATH))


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
	if _scene != null and is_instance_valid(_scene):
		_scene.queue_free()
		await process_frame
		await process_frame
	if _failures == 0:
		print("SMOKE TEST PASSED (%d checks)" % _checks)
		quit(0)
	else:
		printerr("SMOKE TEST FAILED: %d of %d checks failed" % [_failures, _checks])
		quit(1)
