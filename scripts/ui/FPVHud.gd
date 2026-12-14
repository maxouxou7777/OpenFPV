class_name FPVHud
extends CanvasLayer
## Minimal in-flight Betaflight-style white OSD plus an ESC pause menu.
##
## Kept on screen:
##   * top-left  : battery voltage (pack + per-cell)
##   * top-right : speed in km/h, optional FPS counter and frame time (ms)
##   * top-center: ARMED / DISARMED status
##   * bottom    : optional compact white stick overlay
##
## ESC opens a matte pause menu with Resume, Settings and Main Menu. Settings
## reuses the shared tabbed SettingsPanel. There are no panels behind the OSD
## and no race/lap/onboarding UI.

signal drone_preset_changed(preset_index: int)

var input_provider: InputProvider = null
var quad: QuadPhysics = null
var arena: Node = null

var _ui_built: bool = false
var _root: Control

# OSD readouts.
var _battery_value: Label
var _battery_cell_label: Label
var _speed_value: Label
var _speed_unit_label: Label
var _fps_label: Label
var _frame_time_label: Label
var _arm_label: Label
var _stick_left: StickIndicator
var _stick_right: StickIndicator

# Pause / settings overlays.
var _pause_root: Control
var _settings_root: Control
var _settings_panel: SettingsPanel
var _sticks_toggle_button: Button
var _wizard: AxisCalibrationWizard

# Runtime flags.
var _was_armed: bool = false
var _hud_visible: bool = true
var _sticks_visible: bool = true
var _settings_from_pause: bool = false
var _frame_time_ms: float = 0.0
var _fps_smoothed: float = 0.0


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func _ready() -> void:
	# HUD input and overlays must keep working while the scene tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.paused:
		tree.paused = false


## Called once by TestArena after all scene nodes are ready.
func setup(provider: InputProvider, quad_node: QuadPhysics, arena_node: Node) -> void:
	input_provider = provider
	quad = quad_node
	arena = arena_node
	if _ui_built:
		return
	_build_osd()
	_build_pause_menu()
	_build_settings_overlay()
	_create_wizard()
	_connect_signals()
	_ui_built = true
	_was_armed = quad.is_armed()
	_sticks_visible = FlightSettings.show_stick_overlay
	_update_arm_ui()
	_update_telemetry()
	_update_sticks()
	_refresh_osd_graphics_state()
	_refresh_sticks_visibility()


func _connect_signals() -> void:
	if quad != null:
		quad.armed_changed.connect(_on_quad_armed_changed)
	if input_provider == null:
		return
	input_provider.toggle_tuning_requested.connect(toggle_settings_hotkey)
	input_provider.toggle_hud_requested.connect(toggle_hud_visibility)
	input_provider.calibration_finished.connect(_on_calibration_finished)


func _create_wizard() -> void:
	_wizard = AxisCalibrationWizard.new()
	_wizard.name = "AxisCalibrationWizard"
	add_child(_wizard)
	_wizard.setup(input_provider)


# ---------------------------------------------------------------------------
# Per-frame updates
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _ui_built or input_provider == null or quad == null:
		return
	var armed: bool = quad.is_armed()
	if armed != _was_armed:
		_was_armed = armed
		_update_arm_ui()
	_update_telemetry()
	_update_sticks()
	_update_performance_telemetry(delta)
	_refresh_osd_graphics_state()
	if _sticks_visible != FlightSettings.show_stick_overlay:
		_sticks_visible = FlightSettings.show_stick_overlay
		_refresh_sticks_visibility()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func toggle_hud_visibility() -> void:
	if not _ui_built:
		return
	_hud_visible = not _hud_visible
	_root.visible = _hud_visible


func is_hud_visible() -> bool:
	return _hud_visible


func open_pause_menu() -> void:
	if not _ui_built:
		return
	_release_capture()
	_settings_root.visible = false
	_pause_root.visible = true
	_settings_from_pause = false
	get_tree().paused = true


func close_pause_menu() -> void:
	if not _ui_built:
		return
	_pause_root.visible = false
	_settings_root.visible = false
	_settings_from_pause = false
	get_tree().paused = false


func is_pause_menu_open() -> bool:
	return _ui_built and _pause_root != null and _pause_root.visible


func open_settings_overlay(from_pause: bool = false) -> void:
	if not _ui_built:
		return
	_release_capture()
	_settings_from_pause = from_pause
	if from_pause:
		_pause_root.visible = false
	else:
		_pause_root.visible = false
	_settings_root.visible = true
	get_tree().paused = true
	if _settings_panel != null:
		_settings_panel.refresh_all()


func close_settings_overlay() -> void:
	if not _ui_built:
		return
	if input_provider != null:
		if input_provider.calibration_active:
			input_provider.cancel_calibration()
		if input_provider.binding_channel >= 0:
			input_provider.cancel_bind()
		if input_provider.has_unsaved_changes():
			input_provider.discard_changes()
	_settings_root.visible = false
	if _settings_from_pause:
		_pause_root.visible = true
	else:
		_pause_root.visible = false
		get_tree().paused = false
	_settings_from_pause = false


func is_settings_open() -> bool:
	return _ui_built and _settings_root != null and _settings_root.visible


func toggle_settings_hotkey() -> void:
	if not _ui_built:
		return
	if _settings_root.visible:
		close_settings_overlay()
	else:
		open_settings_overlay(_pause_root.visible)


func _release_capture() -> void:
	if input_provider != null:
		input_provider.reset_transient_state()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if not _ui_built or input_provider == null:
		return
	if input_provider.calibration_active or (_wizard != null and _wizard.visible):
		return
	if event.is_action_pressed("ui_cancel"):
		if _settings_root.visible:
			close_settings_overlay()
			get_viewport().set_input_as_handled()
		elif _pause_root.visible:
			close_pause_menu()
			get_viewport().set_input_as_handled()
		else:
			open_pause_menu()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# OSD construction
# ---------------------------------------------------------------------------

func _build_osd() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiStyle.get_theme()

	# Battery (top-left).
	_battery_value = UiStyle.make_osd_label("16.80V", 34)
	_battery_value.name = "BatteryVoltage"
	_root.add_child(_battery_value)
	_battery_value.anchor_left = 0.0
	_battery_value.anchor_top = 0.0
	_battery_value.anchor_right = 0.0
	_battery_value.anchor_bottom = 0.0
	_battery_value.offset_left = 30.0
	_battery_value.offset_top = 20.0
	_battery_value.offset_right = 330.0
	_battery_value.offset_bottom = 62.0

	_battery_cell_label = UiStyle.make_osd_label("4S · 4.20V/cell", 15)
	_battery_cell_label.name = "BatteryCell"
	_root.add_child(_battery_cell_label)
	_battery_cell_label.anchor_left = 0.0
	_battery_cell_label.anchor_top = 0.0
	_battery_cell_label.anchor_right = 0.0
	_battery_cell_label.anchor_bottom = 0.0
	_battery_cell_label.offset_left = 31.0
	_battery_cell_label.offset_top = 58.0
	_battery_cell_label.offset_right = 330.0
	_battery_cell_label.offset_bottom = 82.0

	# Speed (top-right).
	_speed_value = UiStyle.make_osd_label("000", 34)
	_speed_value.name = "SpeedValue"
	_speed_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_speed_value)
	_speed_value.anchor_left = 1.0
	_speed_value.anchor_top = 0.0
	_speed_value.anchor_right = 1.0
	_speed_value.anchor_bottom = 0.0
	_speed_value.offset_left = -290.0
	_speed_value.offset_top = 20.0
	_speed_value.offset_right = -30.0
	_speed_value.offset_bottom = 62.0

	_speed_unit_label = UiStyle.make_osd_label("km/h", 15)
	_speed_unit_label.name = "SpeedUnit"
	_speed_unit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_speed_unit_label)
	_speed_unit_label.anchor_left = 1.0
	_speed_unit_label.anchor_top = 0.0
	_speed_unit_label.anchor_right = 1.0
	_speed_unit_label.anchor_bottom = 0.0
	_speed_unit_label.offset_left = -230.0
	_speed_unit_label.offset_top = 58.0
	_speed_unit_label.offset_right = -30.0
	_speed_unit_label.offset_bottom = 82.0

	# Optional minimal performance readouts (top-right, below speed).
	_fps_label = UiStyle.make_osd_label("0 FPS", 20)
	_fps_label.name = "FpsLabel"
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.visible = false
	_root.add_child(_fps_label)
	_fps_label.anchor_left = 1.0
	_fps_label.anchor_top = 0.0
	_fps_label.anchor_right = 1.0
	_fps_label.anchor_bottom = 0.0
	_fps_label.offset_left = -260.0
	_fps_label.offset_top = 92.0
	_fps_label.offset_right = -30.0
	_fps_label.offset_bottom = 116.0

	_frame_time_label = UiStyle.make_osd_label("0.0 ms", 16)
	_frame_time_label.name = "FrameTimeLabel"
	_frame_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_frame_time_label.visible = false
	_root.add_child(_frame_time_label)
	_frame_time_label.anchor_left = 1.0
	_frame_time_label.anchor_top = 0.0
	_frame_time_label.anchor_right = 1.0
	_frame_time_label.anchor_bottom = 0.0
	_frame_time_label.offset_left = -260.0
	_frame_time_label.offset_top = 116.0
	_frame_time_label.offset_right = -30.0
	_frame_time_label.offset_bottom = 138.0

	# Arm state (top-center).
	_arm_label = UiStyle.make_osd_label("DISARMED", 28)
	_arm_label.name = "ArmStatus"
	_arm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_arm_label)
	_arm_label.anchor_left = 0.5
	_arm_label.anchor_top = 0.0
	_arm_label.anchor_right = 0.5
	_arm_label.anchor_bottom = 0.0
	_arm_label.offset_left = -180.0
	_arm_label.offset_top = 22.0
	_arm_label.offset_right = 180.0
	_arm_label.offset_bottom = 58.0

	# Optional compact white stick overlay (bottom corners).
	_stick_left = StickIndicator.new()
	_stick_left.name = "LeftStick"
	_stick_left.set_compact(true)
	_root.add_child(_stick_left)
	_stick_left.anchor_left = 0.0
	_stick_left.anchor_top = 1.0
	_stick_left.anchor_right = 0.0
	_stick_left.anchor_bottom = 1.0
	_stick_left.offset_left = 26.0
	_stick_left.offset_top = -116.0
	_stick_left.offset_right = 114.0
	_stick_left.offset_bottom = -28.0

	_stick_right = StickIndicator.new()
	_stick_right.name = "RightStick"
	_stick_right.set_compact(true)
	_root.add_child(_stick_right)
	_stick_right.anchor_left = 1.0
	_stick_right.anchor_top = 1.0
	_stick_right.anchor_right = 1.0
	_stick_right.anchor_bottom = 1.0
	_stick_right.offset_left = -114.0
	_stick_right.offset_top = -116.0
	_stick_right.offset_right = -26.0
	_stick_right.offset_bottom = -28.0


# ---------------------------------------------------------------------------
# Pause menu construction
# ---------------------------------------------------------------------------

func _build_pause_menu() -> void:
	_pause_root = Control.new()
	_pause_root.name = "PauseMenu"
	_pause_root.visible = false
	_pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_root.theme = UiStyle.get_theme()
	add_child(_pause_root)
	_pause_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.045, 0.060, 0.065, 0.68)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.name = "PausePanel"
	panel.custom_minimum_size = Vector2(370.0, 0.0)
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(UiStyle.COL_BG_SOLID, UiStyle.COL_BORDER_STRONG, 1, 6, Vector4(30, 26, 30, 28), true))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := UiStyle.ui_label("Paused", 38, UiStyle.COL_TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := UiStyle.ui_label("Freestyle Field", 15, UiStyle.COL_MUTED)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.16)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep)

	var resume_button := _make_pause_button("Resume", "ResumeButton")
	resume_button.pressed.connect(close_pause_menu)
	vbox.add_child(resume_button)

	var settings_button := _make_pause_button("Settings", "SettingsButton")
	settings_button.pressed.connect(_on_pause_settings_pressed)
	vbox.add_child(settings_button)

	var menu_button := _make_pause_button("Main Menu", "MainMenuButton")
	menu_button.pressed.connect(_on_main_menu_pressed)
	vbox.add_child(menu_button)

	var sep2 := ColorRect.new()
	sep2.color = Color(0.86, 0.91, 0.87, 0.12)
	sep2.custom_minimum_size = Vector2(0.0, 1.0)
	sep2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep2)

	_sticks_toggle_button = Button.new()
	_sticks_toggle_button.name = "StickOverlayToggle"
	_sticks_toggle_button.text = "Stick Overlay: %s" % ("On" if FlightSettings.show_stick_overlay else "Off")
	_sticks_toggle_button.toggle_mode = true
	_sticks_toggle_button.button_pressed = FlightSettings.show_stick_overlay
	_sticks_toggle_button.custom_minimum_size = Vector2(0.0, 40.0)
	UiStyle.apply_small_button(_sticks_toggle_button, 15)
	_sticks_toggle_button.toggled.connect(_on_sticks_toggled)
	vbox.add_child(_sticks_toggle_button)


func _make_pause_button(text: String, node_name: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(0.0, 50.0)
	UiStyle.apply_rect_button(button, 22)
	return button


# ---------------------------------------------------------------------------
# Settings overlay construction
# ---------------------------------------------------------------------------

func _build_settings_overlay() -> void:
	_settings_root = Control.new()
	_settings_root.name = "SettingsOverlay"
	_settings_root.visible = false
	_settings_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_root.theme = UiStyle.get_theme()
	add_child(_settings_root)
	_settings_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.045, 0.060, 0.065, 0.70)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.name = "SettingsPanelContainer"
	panel.custom_minimum_size = Vector2(1040.0, 690.0)
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(UiStyle.COL_BG_SOLID, UiStyle.COL_BORDER_STRONG, 1, 6, Vector4(28, 22, 28, 24), true))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := UiStyle.ui_label("Settings", 34, UiStyle.COL_TEXT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var back_button := Button.new()
	back_button.name = "SettingsBackButton"
	back_button.text = "Back"
	back_button.custom_minimum_size = Vector2(116.0, 40.0)
	UiStyle.apply_rect_button(back_button, 17)
	back_button.pressed.connect(close_settings_overlay)
	header.add_child(back_button)

	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.16)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep)

	_settings_panel = SettingsPanel.new()
	_settings_panel.name = "SettingsPanel"
	vbox.add_child(_settings_panel)
	var rates_ref: BetaflightRates = quad.rates if quad != null else FlightSettings.rates
	_settings_panel.setup(
		input_provider,
		rates_ref,
		quad.preset_index if quad != null else FlightSettings.preset_index,
		quad.camera_tilt_deg if quad != null else FlightSettings.camera_tilt_deg
	)
	_settings_panel.rates_changed.connect(_on_panel_rates_changed)
	_settings_panel.preset_changed.connect(_on_panel_preset_changed)
	_settings_panel.tilt_changed.connect(_on_panel_tilt_changed)

	var footer := UiStyle.ui_label("Rate, preset and tilt changes apply live · Input mapping uses Save / Discard", 14, UiStyle.COL_DIM)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(footer)


# ---------------------------------------------------------------------------
# Live updates
# ---------------------------------------------------------------------------

func _on_quad_armed_changed(armed: bool) -> void:
	_was_armed = armed
	_update_arm_ui()


func _update_arm_ui() -> void:
	if _arm_label == null or quad == null:
		return
	if quad.is_armed():
		_arm_label.text = "ARMED"
		_arm_label.add_theme_color_override("font_color", UiStyle.COL_OSD)
	else:
		_arm_label.text = "DISARMED"
		_arm_label.add_theme_color_override("font_color", Color(0.98, 0.99, 0.96, 0.82))


func _update_telemetry() -> void:
	if quad == null or _battery_value == null:
		return
	var voltage: float = quad.battery_voltage
	var cells: int = maxi(1, quad.get_battery_cells())
	var per_cell: float = voltage / float(cells)
	_battery_value.text = "%.2fV" % voltage
	_battery_cell_label.text = "%dS · %.2fV/cell" % [cells, per_cell]
	_speed_value.text = "%03d" % int(roundf(quad.get_speed_kmh()))
	_battery_value.add_theme_color_override("font_color", UiStyle.COL_OSD)
	_battery_cell_label.add_theme_color_override("font_color", Color(0.98, 0.99, 0.96, 0.84))


func _update_sticks() -> void:
	if input_provider == null or _stick_left == null:
		return
	_stick_left.set_value(input_provider.left_gimbal)
	_stick_right.set_value(input_provider.right_gimbal)


func _refresh_sticks_visibility() -> void:
	if _stick_left != null:
		_stick_left.visible = _sticks_visible
	if _stick_right != null:
		_stick_right.visible = _sticks_visible
	if _sticks_toggle_button != null:
		_sticks_toggle_button.set_pressed_no_signal(_sticks_visible)
		_sticks_toggle_button.text = "Stick Overlay: %s" % ("On" if _sticks_visible else "Off")


func _refresh_osd_graphics_state() -> void:
	if _fps_label != null:
		_fps_label.visible = FlightSettings.show_fps_counter
	if _frame_time_label != null:
		_frame_time_label.visible = FlightSettings.show_frame_time


func _update_performance_telemetry(delta: float) -> void:
	var frame_ms: float = delta * 1000.0
	if frame_ms > 0.0 and frame_ms < 1000.0:
		if _frame_time_ms <= 0.0:
			_frame_time_ms = frame_ms
		else:
			_frame_time_ms = lerpf(_frame_time_ms, frame_ms, 0.12)
		_fps_smoothed = 1000.0 / maxf(0.001, _frame_time_ms)
	if _fps_label != null and FlightSettings.show_fps_counter:
		_fps_label.text = "%d FPS" % roundi(_fps_smoothed)
	if _frame_time_label != null and FlightSettings.show_frame_time:
		_frame_time_label.text = "%.1f ms" % _frame_time_ms


# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

func _on_pause_settings_pressed() -> void:
	open_settings_overlay(true)


func _on_main_menu_pressed() -> void:
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	tree.change_scene_to_file("res://scenes/MainMenu.tscn")


func _on_sticks_toggled(pressed: bool) -> void:
	_sticks_visible = pressed
	if FlightSettings.show_stick_overlay != pressed:
		FlightSettings.update_show_stick_overlay(pressed)
	_refresh_sticks_visibility()


func _on_panel_rates_changed() -> void:
	if quad != null and quad.rates != null:
		FlightSettings.copy_rates(quad.rates, FlightSettings.rates)
	FlightSettings.save_to_disk()


func _on_panel_preset_changed(index: int) -> void:
	drone_preset_changed.emit(index)
	if _settings_panel != null:
		_settings_panel.set_preset(index)
	FlightSettings.preset_index = clampi(index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	FlightSettings.save_to_disk()


func _on_panel_tilt_changed(degrees: float) -> void:
	if quad != null:
		quad.set_camera_tilt(degrees)
	FlightSettings.camera_tilt_deg = clampf(degrees, 0.0, 60.0)
	FlightSettings.save_to_disk()


func _on_calibration_finished(_applied: bool) -> void:
	if _settings_panel != null:
		_settings_panel.refresh_all()
