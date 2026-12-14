class_name FPVHud
extends CanvasLayer
## Betaflight-inspired FPV OSD and Tuning & Calibration interface.
##
## Layout:
##   * top-left  : telemetry (battery voltage, speed, active input source)
##   * top-center: lap timer, best/last lap, next gate
##   * bottom    : live gimbal stick overlay + throttle % + arm state
##   * top-right : collapsible Tuning & Calibration panel with three tabs:
##                 INPUT (source, Mode 1/2, deadzone, calibration), RATES
##                 (Actual / Betaflight curves with live preview) and DRONE
##                 (drone preset, camera tilt 0-60 deg)
##   * overlay   : onboarding card while disarmed + axis calibration wizard
##
## The HUD only reads state from InputProvider, QuadPhysics and TestArena and
## sends user intent back through methods/signals; it owns no flight logic.

signal drone_preset_changed(preset_index: int)

const TAB_INPUT := 0
const TAB_RATES := 1
const TAB_DRONE := 2

const AXIS_DISPLAY_NAMES: Array[String] = ["ROLL", "PITCH", "YAW"]
const RATE_FIELDS_ACTUAL: Array[String] = ["CENTER", "MAX RATE", "EXPO"]
const RATE_FIELDS_BETAFLIGHT: Array[String] = ["RC RATE", "SUPER RATE", "EXPO"]

var input_provider: InputProvider = null
var quad: QuadPhysics = null
var arena: Node = null

var _ui_built: bool = false
var _root: Control

# Telemetry block.
var _battery_value: Label
var _battery_cell_label: Label
var _speed_value: Label
var _source_label: Label

# Lap block.
var _lap_time_label: Label
var _lap_state_label: Label
var _lap_best_label: Label
var _lap_last_label: Label

# Stick dock.
var _stick_left: StickIndicator
var _stick_right: StickIndicator
var _throttle_label: Label
var _stick_mode_label: Label
var _arm_label: Label

# Onboarding.
var _onboarding: PanelContainer
var _onboard_source_title: Label
var _onboard_controls_label: Label

# Hints / toast.
var _hints_label: Label
var _toast_label: Label
var _toast_tween: Tween

# Tuning panel.
var _tuning_wrapper: VBoxContainer
var _tuning_header: Button
var _tuning_body: VBoxContainer
var _tuning_tab_buttons: Array[Button] = []
var _tab_panels: Array[Control] = []
var _current_tab: int = TAB_INPUT
var _tuning_expanded: bool = true

# Input tab.
var _source_button: Button
var _source_detail_label: Label
var _stick_mode_button: Button
var _deadzone_slider: HSlider
var _deadzone_value_label: Label

# Rates tab.
var _rate_type_buttons: Array[Button] = []
var _rate_rows: Array[Dictionary] = []
var _rate_graph: RateCurveGraph
var _refreshing_rates: bool = false

# Drone tab.
var _preset_option: OptionButton
var _tilt_slider: HSlider
var _tilt_value_label: Label
var _preset_info_label: Label

# Calibration overlay.
var _wizard: AxisCalibrationWizard

# Runtime flags.
var _was_armed: bool = false
var _onboarding_dismissed: bool = false
var _hud_visible: bool = true


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Called once by TestArena after all scene nodes are ready.
func setup(provider: InputProvider, quad_node: QuadPhysics, arena_node: Node) -> void:
	input_provider = provider
	quad = quad_node
	arena = arena_node
	if _ui_built:
		return
	_build_ui()
	_create_wizard()
	_connect_signals()
	_ui_built = true
	_refresh_everything()
	_was_armed = quad.is_armed()
	_update_arm_ui()


func _connect_signals() -> void:
	if input_provider == null:
		return
	input_provider.input_mode_changed.connect(_on_input_mode_changed)
	input_provider.stick_mode_changed.connect(_on_stick_mode_changed)
	input_provider.deadzone_changed.connect(_on_deadzone_changed)
	input_provider.hardware_changed.connect(_on_hardware_changed)
	input_provider.calibration_requested.connect(_on_calibration_requested)
	input_provider.calibration_finished.connect(_on_calibration_finished)
	input_provider.toggle_tuning_requested.connect(toggle_tuning_panel)
	input_provider.toggle_hud_requested.connect(toggle_hud_visibility)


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
	if armed and not _was_armed:
		_onboarding_dismissed = true
		if _onboarding != null:
			_onboarding.visible = false
	if armed != _was_armed:
		_was_armed = armed
		_update_arm_ui()

	_update_telemetry()
	_update_lap_ui()
	_update_sticks()


# ---------------------------------------------------------------------------
# Public HUD API
# ---------------------------------------------------------------------------

## Shows a short, fading centre-screen message (checkpoint and lap feedback).
func show_toast(message: String, color: Color, duration: float = 2.2) -> void:
	if not _ui_built or _toast_label == null:
		return
	_toast_label.text = message.to_upper()
	_toast_label.add_theme_color_override("font_color", color)
	_toast_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_toast_label.visible = true
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(_hide_toast)


func _hide_toast() -> void:
	if _toast_label != null:
		_toast_label.visible = false


func toggle_tuning_panel() -> void:
	if not _ui_built:
		return
	_tuning_expanded = not _tuning_expanded
	_tuning_body.visible = _tuning_expanded
	_update_tuning_header()


func set_tuning_panel_expanded(expanded: bool) -> void:
	if not _ui_built or _tuning_expanded == expanded:
		return
	_tuning_expanded = expanded
	_tuning_body.visible = _tuning_expanded
	_update_tuning_header()


func toggle_hud_visibility() -> void:
	if not _ui_built:
		return
	_hud_visible = not _hud_visible
	_root.visible = _hud_visible


# ---------------------------------------------------------------------------
# UI construction - root & HUD panels
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiStyle.get_theme()

	_build_telemetry_panel()
	_build_lap_panel()
	_build_stick_dock()
	_build_hints()
	_build_onboarding()
	_build_toast()
	_build_tuning_panel()


func _build_telemetry_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "TelemetryPanel"
	panel.add_theme_stylebox_override("panel", UiStyle.hud_panel_box(Vector4(16, 11, 16, 12), 0.86, 10, true))
	panel.custom_minimum_size = Vector2(304.0, 0.0)
	_root.add_child(panel)
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 22.0
	panel.offset_right = 22.0
	panel.offset_top = 18.0
	panel.offset_bottom = 18.0
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_END

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	panel.add_child(vbox)

	# Title strip.
	var title_row := HBoxContainer.new()
	vbox.add_child(title_row)
	var title := UiStyle.mono_label("OPENFPV // TEST ARENA", 12, UiStyle.COL_ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	title_row.add_child(UiStyle.mono_label("ACRO · 240 HZ", 11, UiStyle.COL_DIM))

	# Battery row.
	var batt_row := HBoxContainer.new()
	batt_row.add_theme_constant_override("separation", 8)
	vbox.add_child(batt_row)
	var batt_tag := UiStyle.mono_label("BATT", 11, UiStyle.COL_MUTED)
	batt_tag.custom_minimum_size = Vector2(38.0, 0.0)
	batt_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	batt_row.add_child(batt_tag)
	_battery_value = UiStyle.mono_label("16.80V", 31, UiStyle.COL_GREEN)
	batt_row.add_child(_battery_value)
	_battery_cell_label = UiStyle.mono_label("4S · 4.20V/cell", 11, UiStyle.COL_MUTED)
	_battery_cell_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_battery_cell_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_battery_cell_label.size_flags_vertical = Control.SIZE_SHRINK_END
	_battery_cell_label.add_theme_constant_override("line_spacing", 0)
	batt_row.add_child(_battery_cell_label)

	# Speed row.
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 8)
	vbox.add_child(speed_row)
	var speed_tag := UiStyle.mono_label("SPD", 11, UiStyle.COL_MUTED)
	speed_tag.custom_minimum_size = Vector2(38.0, 0.0)
	speed_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_row.add_child(speed_tag)
	_speed_value = UiStyle.mono_label("000", 31, UiStyle.COL_TEXT)
	speed_row.add_child(_speed_value)
	var speed_unit := UiStyle.mono_label("km/h", 12, UiStyle.COL_MUTED)
	speed_unit.size_flags_vertical = Control.SIZE_SHRINK_END
	speed_row.add_child(speed_unit)

	# Input source strip.
	_source_label = UiStyle.mono_label("SRC  KEYBOARD + MOUSE (FALLBACK)", 11, UiStyle.COL_MUTED)
	_source_label.clip_text = true
	vbox.add_child(_source_label)

	_ignore_subtree(panel)


func _build_lap_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "LapPanel"
	panel.add_theme_stylebox_override("panel", UiStyle.hud_panel_box(Vector4(18, 9, 18, 10), 0.86, 10, true))
	_root.add_child(panel)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -252.0
	panel.offset_right = 252.0
	panel.offset_top = 18.0
	panel.offset_bottom = 18.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_END

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", -1)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)

	_lap_state_label = UiStyle.mono_label("CROSS GATE 1 TO START · NEXT GATE 1 / 5", 12, UiStyle.COL_ACCENT)
	_lap_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_lap_state_label)

	_lap_time_label = UiStyle.mono_label("--:--.---", 38, UiStyle.COL_TEXT)
	_lap_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_lap_time_label)

	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 14)
	vbox.add_child(bottom)
	_lap_best_label = UiStyle.mono_label("BEST --:--.---", 12, UiStyle.COL_GREEN)
	bottom.add_child(_lap_best_label)
	var sep_label := UiStyle.mono_label("|", 12, UiStyle.COL_DIM)
	bottom.add_child(sep_label)
	_lap_last_label = UiStyle.mono_label("LAST --:--.---", 12, UiStyle.COL_MUTED)
	bottom.add_child(_lap_last_label)

	_ignore_subtree(panel)


func _build_stick_dock() -> void:
	var panel := PanelContainer.new()
	panel.name = "StickDock"
	panel.add_theme_stylebox_override("panel", UiStyle.hud_panel_box(Vector4(14, 8, 14, 8), 0.86, 10, true))
	_root.add_child(panel)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -248.0
	panel.offset_right = 248.0
	panel.offset_top = -170.0
	panel.offset_bottom = -14.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(row)

	_stick_left = StickIndicator.new()
	_stick_left.name = "LeftStick"
	_stick_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stick_left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stick_left.set_accent(UiStyle.COL_ACCENT)
	row.add_child(_stick_left)

	var center := VBoxContainer.new()
	center.custom_minimum_size = Vector2(170.0, 0.0)
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", -2)
	row.add_child(center)

	var thr_tag := UiStyle.mono_label("THROTTLE", 11, UiStyle.COL_MUTED)
	thr_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(thr_tag)

	_throttle_label = UiStyle.mono_label("0%", 36, UiStyle.COL_TEXT)
	_throttle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_throttle_label)

	_stick_mode_label = UiStyle.mono_label("MODE 2 · ACRO", 12, UiStyle.COL_ACCENT)
	_stick_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_stick_mode_label)

	_arm_label = UiStyle.make_label("DISARMED", UiStyle.font_mono(), 17, UiStyle.COL_AMBER)
	_arm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_arm_label)

	_stick_right = StickIndicator.new()
	_stick_right.name = "RightStick"
	_stick_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stick_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stick_right.set_accent(UiStyle.COL_PITCH)
	row.add_child(_stick_right)

	_ignore_subtree(panel)


func _build_hints() -> void:
	_hints_label = UiStyle.mono_label("Q ARM · R RESET · TAB TUNE · F2 INPUT · C CALIB · H HUD", 10, Color(0.62, 0.76, 0.88, 0.88))
	_root.add_child(_hints_label)
	_hints_label.anchor_left = 0.0
	_hints_label.anchor_right = 0.0
	_hints_label.anchor_top = 1.0
	_hints_label.anchor_bottom = 1.0
	_hints_label.offset_left = 24.0
	_hints_label.offset_right = 372.0
	_hints_label.offset_top = -36.0
	_hints_label.offset_bottom = -16.0
	_hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _build_onboarding() -> void:
	var center := CenterContainer.new()
	center.name = "OnboardingCenter"
	_root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_onboarding = PanelContainer.new()
	_onboarding.name = "Onboarding"
	_onboarding.custom_minimum_size = Vector2(682.0, 0.0)
	_onboarding.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.018, 0.038, 0.066, 0.90), Color(0.35, 0.75, 0.95, 0.36), 1, 12, Vector4(28, 20, 28, 20), true))
	center.add_child(_onboarding)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_onboarding.add_child(vbox)

	# Tag line.
	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 10)
	vbox.add_child(tag_row)
	tag_row.add_child(UiStyle.ui_label("OPENFPV", 18, UiStyle.COL_ACCENT_BRIGHT, true))
	var tag_rest := UiStyle.mono_label("TEST ARENA // ACRO MODE // 240 HZ PHYSICS", 11, UiStyle.COL_MUTED)
	tag_rest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_row.add_child(tag_rest)

	vbox.add_child(UiStyle.ui_label("READY TO FLY", 35, UiStyle.COL_TEXT, true))

	var line := ColorRect.new()
	line.color = Color(0.35, 0.72, 0.95, 0.20)
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(line)

	# Hotkey grid.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 3)
	vbox.add_child(grid)
	var hotkeys: Array = [
		["Q", "Arm / disarm"],
		["R", "Instant reset to launch pad"],
		["TAB", "Tuning & calibration panel"],
		["C", "Axis calibration wizard"],
		["H", "Show / hide HUD"],
	]
	for entry in hotkeys:
		var key_label := UiStyle.mono_label(entry[0], 16, UiStyle.COL_ACCENT)
		key_label.custom_minimum_size = Vector2(64.0, 0.0)
		grid.add_child(key_label)
		grid.add_child(UiStyle.ui_label(entry[1], 17, UiStyle.COL_TEXT))

	# Input-specific controls.
	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.03, 0.08, 0.12, 0.80), Color(0.30, 0.65, 0.9, 0.24), 1, 7, Vector4(12, 8, 12, 9)))
	vbox.add_child(info_panel)
	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 4)
	info_panel.add_child(info_vbox)
	_onboard_source_title = UiStyle.mono_label("KEYBOARD + MOUSE FALLBACK", 12, UiStyle.COL_ACCENT)
	info_vbox.add_child(_onboard_source_title)
	_onboard_controls_label = UiStyle.mono_label("", 12, UiStyle.COL_TEXT)
	_onboard_controls_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_vbox.add_child(_onboard_controls_label)

	var goal := UiStyle.mono_label("FLY GATE 1 > 2 > 3 > 4 > 5 · GATE 1 STARTS THE LAP TIMER", 12, UiStyle.COL_AMBER)
	goal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(goal)

	_ignore_subtree(center)


func _build_toast() -> void:
	_toast_label = UiStyle.make_label("", UiStyle.font_bold(), 31, UiStyle.COL_GREEN)
	_root.add_child(_toast_label)
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.anchor_top = 0.0
	_toast_label.anchor_bottom = 0.0
	_toast_label.offset_left = -400.0
	_toast_label.offset_right = 400.0
	_toast_label.offset_top = 136.0
	_toast_label.offset_bottom = 180.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.04, 0.92))
	_toast_label.add_theme_constant_override("outline_size", 10)
	_toast_label.visible = false


# ---------------------------------------------------------------------------
# UI construction - collapsible Tuning & Calibration panel
# ---------------------------------------------------------------------------

func _build_tuning_panel() -> void:
	_tuning_wrapper = VBoxContainer.new()
	_tuning_wrapper.name = "TuningPanel"
	_tuning_wrapper.add_theme_constant_override("separation", 0)
	_root.add_child(_tuning_wrapper)
	_tuning_wrapper.anchor_left = 1.0
	_tuning_wrapper.anchor_right = 1.0
	_tuning_wrapper.anchor_top = 0.0
	_tuning_wrapper.anchor_bottom = 0.0
	_tuning_wrapper.offset_left = -370.0
	_tuning_wrapper.offset_right = -18.0
	_tuning_wrapper.offset_top = 18.0
	_tuning_wrapper.offset_bottom = 18.0
	_tuning_wrapper.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tuning_wrapper.grow_vertical = Control.GROW_DIRECTION_END
	_tuning_wrapper.mouse_filter = Control.MOUSE_FILTER_STOP

	_tuning_header = Button.new()
	_tuning_header.name = "TuningHeader"
	_tuning_header.text = ""
	_tuning_header.tooltip_text = "Collapse / expand the tuning panel (Tab)"
	UiStyle.apply_header_button(_tuning_header)
	_tuning_header.pressed.connect(toggle_tuning_panel)
	_tuning_wrapper.add_child(_tuning_header)
	_update_tuning_header()

	var panel := PanelContainer.new()
	panel.name = "TuningBodyPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.hud_panel_box(Vector4(12, 10, 12, 10), 0.94, 10, true))
	_tuning_wrapper.add_child(panel)

	_tuning_body = VBoxContainer.new()
	_tuning_body.add_theme_constant_override("separation", 8)
	panel.add_child(_tuning_body)

	# --- Tab bar ---
	var tabs_row := HBoxContainer.new()
	tabs_row.add_theme_constant_override("separation", 6)
	_tuning_body.add_child(tabs_row)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	var tab_names: Array[String] = ["INPUT", "RATES", "DRONE"]
	for i in 3:
		var button := Button.new()
		button.text = tab_names[i]
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiStyle.make_segment_button(button, 13)
		button.pressed.connect(_on_tab_pressed.bind(i))
		tabs_row.add_child(button)
		_tuning_tab_buttons.append(button)

	# --- Tab pages ---
	var input_tab := _build_input_tab()
	_tuning_body.add_child(input_tab)
	_tab_panels.append(input_tab)

	var rates_tab := _build_rates_tab()
	_tuning_body.add_child(rates_tab)
	_tab_panels.append(rates_tab)

	var drone_tab := _build_drone_tab()
	_tuning_body.add_child(drone_tab)
	_tab_panels.append(drone_tab)

	var footer := UiStyle.mono_label("CHANGES APPLY LIVE · NO REBOOT NEEDED", 10, UiStyle.COL_DIM)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tuning_body.add_child(footer)

	_show_tab(TAB_INPUT)


func _update_tuning_header() -> void:
	if _tuning_header == null:
		return
	var marker := "[-]" if _tuning_expanded else "[+]"
	_tuning_header.text = "TUNING & CALIBRATION   [TAB]   %s" % marker


func _build_input_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)

	# Input source row.
	var source_row := HBoxContainer.new()
	source_row.add_theme_constant_override("separation", 6)
	vbox.add_child(source_row)
	var source_title := _field_label("INPUT SOURCE")
	source_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source_row.add_child(source_title)

	_source_button = Button.new()
	_source_button.focus_mode = Control.FOCUS_NONE
	_source_button.add_theme_font_size_override("font_size", 12)
	_source_button.tooltip_text = "Switch between USB HID / gamepad and the keyboard + mouse fallback (F2)"
	_source_button.pressed.connect(_on_source_button_pressed)
	source_row.add_child(_source_button)

	_source_detail_label = UiStyle.mono_label("", 10, UiStyle.COL_MUTED)
	_source_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_source_detail_label)

	# Stick mode row.
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	vbox.add_child(mode_row)
	var mode_title := _field_label("STICK MODE")
	mode_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(mode_title)

	_stick_mode_button = Button.new()
	_stick_mode_button.focus_mode = Control.FOCUS_NONE
	_stick_mode_button.add_theme_font_size_override("font_size", 12)
	_stick_mode_button.custom_minimum_size = Vector2(86.0, 0.0)
	_stick_mode_button.tooltip_text = "Mode 2: throttle on left stick. Mode 1: throttle on right stick."
	_stick_mode_button.pressed.connect(_on_stick_mode_button_pressed)
	mode_row.add_child(_stick_mode_button)

	# Deadzone.
	var dz_row := HBoxContainer.new()
	dz_row.add_theme_constant_override("separation", 6)
	vbox.add_child(dz_row)
	var dz_title := _field_label("DEADZONE")
	dz_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dz_row.add_child(dz_title)
	_deadzone_value_label = UiStyle.mono_label("0.05", 12, UiStyle.COL_ACCENT_BRIGHT)
	dz_row.add_child(_deadzone_value_label)

	_deadzone_slider = HSlider.new()
	_deadzone_slider.min_value = 0.0
	_deadzone_slider.max_value = 0.25
	_deadzone_slider.step = 0.01
	_deadzone_slider.focus_mode = Control.FOCUS_NONE
	_deadzone_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deadzone_slider.tooltip_text = "Stick deadzone around center (rescaled so full deflection still reaches 100 %)."
	_deadzone_slider.value_changed.connect(_on_deadzone_slider_changed)
	vbox.add_child(_deadzone_slider)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 2.0)
	vbox.add_child(spacer)

	var calibrate_button := Button.new()
	calibrate_button.text = "CALIBRATE AXES   [C]"
	calibrate_button.custom_minimum_size = Vector2(0.0, 38.0)
	calibrate_button.focus_mode = Control.FOCUS_NONE
	calibrate_button.tooltip_text = "Open the interactive HID axis calibration wizard"
	UiStyle.apply_primary_button(calibrate_button)
	calibrate_button.pressed.connect(_on_calibrate_pressed)
	vbox.add_child(calibrate_button)

	var help := UiStyle.mono_label("USB HID / gamepad axes: deadzone, inversion, Mode 1/2 mapping and guided calibration. Without a radio, WASD + arrows + RMB mouse steering fly the quad.", 10, UiStyle.COL_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(help)

	return vbox


func _build_rates_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)

	# Rate type segmented toggle.
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	vbox.add_child(top_row)
	var title := _field_label("RATE CURVE")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(title)

	var group := ButtonGroup.new()
	group.allow_unpress = false
	var type_names: Array[String] = ["ACTUAL", "BETAFLIGHT"]
	for t in 2:
		var button := Button.new()
		button.text = type_names[t]
		button.button_group = group
		UiStyle.make_segment_button(button, 11)
		button.tooltip_text = "Betaflight Actual rates" if t == 0 else "Classic Betaflight rates"
		button.pressed.connect(_on_rate_type_pressed.bind(t))
		top_row.add_child(button)
		_rate_type_buttons.append(button)

	# Nine slider rows: Roll / Pitch / Yaw x three fields.
	for axis in 3:
		for field in 3:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			vbox.add_child(row)

			var name_label := UiStyle.make_label("", UiStyle.font_semi(), 13, UiStyle.COL_TEXT)
			name_label.custom_minimum_size = Vector2(102.0, 0.0)
			name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(name_label)

			var slider := HSlider.new()
			slider.focus_mode = Control.FOCUS_NONE
			slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			slider.custom_minimum_size = Vector2(110.0, 0.0)
			slider.value_changed.connect(_on_rate_slider_changed.bind(axis, field))
			row.add_child(slider)

			var value_label := UiStyle.mono_label("", 12, UiStyle.COL_ACCENT_BRIGHT)
			value_label.custom_minimum_size = Vector2(46.0, 0.0)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(value_label)

			_rate_rows.append({
				"axis": axis,
				"field": field,
				"name": name_label,
				"slider": slider,
				"value": value_label,
			})

	# Live curve preview.
	_rate_graph = RateCurveGraph.new()
	_rate_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_rate_graph)
	if quad != null and quad.rates != null:
		_rate_graph.set_rates(quad.rates)

	var bottom_row := HBoxContainer.new()
	vbox.add_child(bottom_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(spacer)
	var reset_button := Button.new()
	reset_button.text = "RESET RATE DEFAULTS"
	reset_button.tooltip_text = "Restore default values for the active rate curve"
	UiStyle.apply_small_button(reset_button, 10)
	reset_button.pressed.connect(_on_reset_rates_pressed)
	bottom_row.add_child(reset_button)

	return vbox


func _build_drone_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)

	vbox.add_child(_field_label("DRONE PRESET"))

	_preset_option = OptionButton.new()
	_preset_option.focus_mode = Control.FOCUS_NONE
	_preset_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_option.custom_minimum_size = Vector2(0.0, 34.0)
	_preset_option.add_theme_font_override("font", UiStyle.font_semi())
	_preset_option.add_theme_font_size_override("font_size", 15)
	for p in QuadPhysics.DRONE_PRESETS:
		_preset_option.add_item(str(p["name"]))
	_preset_option.item_selected.connect(_on_preset_selected)
	vbox.add_child(_preset_option)

	_preset_info_label = UiStyle.mono_label("", 11, UiStyle.COL_MUTED)
	_preset_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_preset_info_label)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 4.0)
	vbox.add_child(gap)

	var tilt_row := HBoxContainer.new()
	tilt_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tilt_row)
	var tilt_title := _field_label("CAMERA TILT")
	tilt_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tilt_row.add_child(tilt_title)
	_tilt_value_label = UiStyle.mono_label("25°", 13, UiStyle.COL_ACCENT_BRIGHT)
	tilt_row.add_child(_tilt_value_label)

	_tilt_slider = HSlider.new()
	_tilt_slider.min_value = 0.0
	_tilt_slider.max_value = 60.0
	_tilt_slider.step = 1.0
	_tilt_slider.focus_mode = Control.FOCUS_NONE
	_tilt_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tilt_slider.tooltip_text = "FPV camera uptilt in degrees (0-60). Affects the view, not flight physics."
	_tilt_slider.value_changed.connect(_on_tilt_slider_changed)
	vbox.add_child(_tilt_slider)

	var tilt_marks := HBoxContainer.new()
	vbox.add_child(tilt_marks)
	var m0 := UiStyle.mono_label("0° LEVEL", 10, UiStyle.COL_DIM)
	m0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tilt_marks.add_child(m0)
	var m1 := UiStyle.mono_label("30°", 10, UiStyle.COL_DIM)
	m1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tilt_marks.add_child(m1)
	var m2 := UiStyle.mono_label("60° RACE", 10, UiStyle.COL_DIM)
	m2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tilt_marks.add_child(m2)

	var hint := UiStyle.mono_label("Switching preset resets the drone to the launch pad and adjusts hover throttle for the keyboard fallback.", 10, UiStyle.COL_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	return vbox


func _field_label(text: String) -> Label:
	return UiStyle.ui_label(text, 14, UiStyle.COL_TEXT)


func _ignore_subtree(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_subtree(child)


# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_everything() -> void:
	_refresh_input_ui()
	_refresh_stick_mode_ui()
	_refresh_deadzone_ui()
	_refresh_rate_fields()
	_refresh_drone_ui()
	_refresh_onboarding_controls()


func _refresh_input_ui() -> void:
	if input_provider == null or _source_button == null:
		return
	var hw: bool = input_provider.is_using_hardware()
	if hw:
		_source_button.text = "USB HID"
		_source_detail_label.text = "Connected: %s" % input_provider.get_active_device_name()
		_source_label.text = "SRC  " + input_provider.get_effective_source_summary().to_upper()
	else:
		_source_button.text = "KEYBOARD + MOUSE"
		if input_provider.has_hardware():
			_source_detail_label.text = "Fallback selected · %d USB controller(s) available. Click to switch." % input_provider.get_connected_device_count()
		else:
			_source_detail_label.text = "No USB controller detected · keyboard + mouse fallback is active."
		_source_label.text = "SRC  KEYBOARD + MOUSE (FALLBACK)"
	_refresh_onboarding_controls()


func _refresh_stick_mode_ui() -> void:
	if input_provider == null or _stick_mode_button == null:
		return
	var mode: int = input_provider.stick_mode
	_stick_mode_button.text = "MODE %d" % mode
	_stick_mode_label.text = "MODE %d · ACRO" % mode
	if mode == InputProvider.StickMode.MODE_1:
		_stick_left.set_title("LEFT  PITCH/YAW")
		_stick_right.set_title("RIGHT  THR/ROLL")
	else:
		_stick_left.set_title("LEFT  THR/YAW")
		_stick_right.set_title("RIGHT  PITCH/ROLL")
	_refresh_onboarding_controls()


func _refresh_deadzone_ui() -> void:
	if input_provider == null or _deadzone_slider == null:
		return
	_deadzone_slider.set_value_no_signal(input_provider.deadzone)
	_deadzone_value_label.text = "%.2f" % input_provider.deadzone


func _refresh_rate_fields() -> void:
	if quad == null or quad.rates == null or _rate_rows.is_empty():
		return
	_refreshing_rates = true
	var rates: BetaflightRates = quad.rates
	var is_actual: bool = rates.rates_type == BetaflightRates.RatesType.ACTUAL
	_rate_type_buttons[0].set_pressed_no_signal(is_actual)
	_rate_type_buttons[1].set_pressed_no_signal(not is_actual)

	var axis_colors: Array[Color] = [UiStyle.COL_ROLL, UiStyle.COL_PITCH, UiStyle.COL_YAW]
	for row in _rate_rows:
		var axis: int = row["axis"]
		var field: int = row["field"]
		var name_label: Label = row["name"]
		var slider: HSlider = row["slider"]
		var value_label: Label = row["value"]

		var field_name: String = RATE_FIELDS_ACTUAL[field] if is_actual else RATE_FIELDS_BETAFLIGHT[field]
		name_label.text = "%s  %s" % [AXIS_DISPLAY_NAMES[axis], field_name]
		name_label.add_theme_color_override("font_color", axis_colors[axis])

		var min_value: float = 0.0
		var max_value: float = 1.0
		var step: float = 0.01
		var value: float = 0.0
		var decimals: int = 2

		if is_actual:
			match field:
				0:
					max_value = 20.0
					step = 0.1
					value = rates.actual_center_rate[axis]
					decimals = 1
				1:
					max_value = 200.0
					step = 1.0
					value = rates.actual_max_rate[axis]
					decimals = 0
				_:
					max_value = 1.0
					step = 0.01
					value = rates.actual_expo[axis]
					decimals = 2
		else:
			match field:
				0:
					max_value = 2.55
					step = 0.01
					value = rates.betaflight_rc_rate[axis]
					decimals = 2
				1:
					max_value = 1.0
					step = 0.01
					value = rates.betaflight_super_rate[axis]
					decimals = 2
				_:
					max_value = 1.0
					step = 0.01
					value = rates.betaflight_expo[axis]
					decimals = 2

		slider.min_value = min_value
		slider.max_value = max_value
		slider.step = step
		slider.set_value_no_signal(clampf(value, min_value, max_value))
		row["decimals"] = decimals
		value_label.text = _format_rate(value, decimals)

	_refreshing_rates = false
	if _rate_graph != null:
		_rate_graph.refresh()


func _refresh_drone_ui() -> void:
	if quad == null or _preset_option == null:
		return
	_preset_option.select(clampi(quad.preset_index, 0, _preset_option.item_count - 1))
	_tilt_slider.set_value_no_signal(clampf(quad.camera_tilt_deg, 0.0, 60.0))
	_tilt_value_label.text = "%d°" % roundi(quad.camera_tilt_deg)
	_refresh_preset_info()


func _refresh_preset_info() -> void:
	if quad == null or _preset_info_label == null:
		return
	var p: Dictionary = quad.get_preset_parameters()
	var line1: String = quad.get_preset_tagline().to_upper()
	var line2: String = "TWR %.2f · HOVER %d%% · %dS %d mAh" % [
		quad.get_thrust_to_weight(),
		roundi(quad.get_hover_throttle() * 100.0),
		quad.get_battery_cells(),
		roundi(quad.get_battery_capacity_mah()),
	]
	var line3: String = "SPOOL %.0f ms UP / %.0f ms DOWN · %dg AUW" % [
		float(p["spool_up"]) * 1000.0,
		float(p["spool_down"]) * 1000.0,
		roundi(float(p["mass"]) * 1000.0),
	]
	_preset_info_label.text = "%s\n%s\n%s" % [line1, line2, line3]


func _refresh_onboarding_controls() -> void:
	if _onboard_source_title == null or _onboard_controls_label == null or input_provider == null:
		return
	if input_provider.is_using_hardware():
		_onboard_source_title.text = "USB HID CONTROLLER · %s" % input_provider.get_active_device_name().to_upper()
		_onboard_controls_label.text = "Move the sticks on your radio or gamepad. If an axis is inverted or mapped differently, run the axis calibration wizard (C). Press F2 for the keyboard + mouse fallback."
		return

	var mode: int = input_provider.stick_mode
	_onboard_source_title.text = "KEYBOARD + MOUSE FALLBACK · MODE %d" % mode
	if mode == InputProvider.StickMode.MODE_1:
		_onboard_controls_label.text = "W / S  pitch     A / D  yaw\nARROWS  roll (left/right) + throttle (up/down)\nHold RIGHT MOUSE BUTTON + mouse to steer the right stick (roll / throttle)."
	else:
		_onboard_controls_label.text = "W / S  throttle     A / D  yaw\nARROWS  roll (left/right) + pitch (up/down)\nHold RIGHT MOUSE BUTTON + mouse to steer the right stick (roll / pitch)."


# ---------------------------------------------------------------------------
# Live updates
# ---------------------------------------------------------------------------

func _update_arm_ui() -> void:
	if _arm_label == null or quad == null:
		return
	if quad.is_armed():
		_arm_label.text = "ARMED"
		_arm_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
	else:
		_arm_label.text = "DISARMED"
		_arm_label.add_theme_color_override("font_color", UiStyle.COL_AMBER)


func _update_telemetry() -> void:
	var voltage: float = quad.battery_voltage
	var cells: int = maxi(1, quad.get_battery_cells())
	var per_cell: float = voltage / float(cells)

	_battery_value.text = "%.2fV" % voltage
	_battery_cell_label.text = "%dS · %.2fV/cell" % [cells, per_cell]
	var batt_color: Color = UiStyle.COL_GREEN
	if per_cell < 3.45:
		batt_color = UiStyle.COL_RED
	elif per_cell < 3.70:
		batt_color = UiStyle.COL_AMBER
	_battery_value.add_theme_color_override("font_color", batt_color)

	_speed_value.text = "%03d" % int(roundf(quad.get_speed_kmh()))


func _update_lap_ui() -> void:
	if arena == null or _lap_time_label == null:
		return
	var running: bool = bool(arena.is_lap_running())
	var laps: int = int(arena.get_laps_completed())
	var next_gate: int = int(arena.get_next_gate_number())
	var gate_count: int = int(arena.get_gate_count())
	var best: float = float(arena.get_best_lap_time())
	var last: float = float(arena.get_last_lap_time())

	_lap_best_label.text = "BEST " + (_format_time(best) if best > 0.0 else "--:--.---")
	_lap_last_label.text = "LAST " + (_format_time(last) if last > 0.0 else "--:--.---")

	if running:
		_lap_time_label.text = _format_time(float(arena.get_lap_time()))
		_lap_time_label.add_theme_color_override("font_color", UiStyle.COL_TEXT)
		_lap_state_label.text = "LAP %d · NEXT GATE %d / %d" % [laps + 1, next_gate, gate_count]
		_lap_state_label.add_theme_color_override("font_color", UiStyle.COL_ACCENT)
	elif laps > 0:
		_lap_time_label.text = _format_time(last)
		_lap_time_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
		_lap_state_label.text = "LAP COMPLETE · CROSS GATE 1 TO GO AGAIN"
		_lap_state_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
	else:
		_lap_time_label.text = "--:--.---"
		_lap_time_label.add_theme_color_override("font_color", UiStyle.COL_TEXT)
		_lap_state_label.text = "CROSS GATE 1 TO START · NEXT GATE 1 / %d" % gate_count
		_lap_state_label.add_theme_color_override("font_color", UiStyle.COL_ACCENT)


func _update_sticks() -> void:
	if input_provider == null or _stick_left == null:
		return
	_stick_left.set_value(input_provider.left_gimbal)
	_stick_right.set_value(input_provider.right_gimbal)
	_throttle_label.text = "%d%%" % roundi(input_provider.get_throttle_01() * 100.0)


static func _format_time(seconds: float) -> String:
	var total_ms: int = maxi(0, int(round(seconds * 1000.0)))
	var minutes: int = int(floor(float(total_ms) / 60000.0))
	var secs: int = int(floor(float(total_ms % 60000) / 1000.0))
	var millis: int = total_ms % 1000
	return "%02d:%02d.%03d" % [minutes, secs, millis]


static func _format_rate(value: float, decimals: int) -> String:
	match decimals:
		0:
			return "%.0f" % value
		1:
			return "%.1f" % value
		_:
			return "%.2f" % value


static func _with_component(vec: Vector3, axis: int, value: float) -> Vector3:
	var out: Vector3 = vec
	out[axis] = value
	return out


# ---------------------------------------------------------------------------
# Control handlers
# ---------------------------------------------------------------------------

func _on_tab_pressed(index: int) -> void:
	_show_tab(index)


func _show_tab(index: int) -> void:
	_current_tab = clampi(index, 0, _tab_panels.size() - 1)
	for i in _tab_panels.size():
		_tab_panels[i].visible = i == _current_tab
		_tuning_tab_buttons[i].set_pressed_no_signal(i == _current_tab)
	if _current_tab == TAB_RATES:
		_refresh_rate_fields()


func _on_source_button_pressed() -> void:
	if input_provider != null:
		input_provider.toggle_input_mode()


func _on_stick_mode_button_pressed() -> void:
	if input_provider != null:
		input_provider.toggle_stick_mode()


func _on_deadzone_slider_changed(value: float) -> void:
	if input_provider != null:
		input_provider.set_deadzone(value)


func _on_calibrate_pressed() -> void:
	if input_provider != null:
		input_provider.request_calibration()


func _on_rate_type_pressed(type: int) -> void:
	if quad == null or quad.rates == null:
		return
	quad.rates.rates_type = type
	_refresh_rate_fields()


func _on_rate_slider_changed(value: float, axis: int, field: int) -> void:
	if _refreshing_rates or quad == null or quad.rates == null:
		return
	var rates: BetaflightRates = quad.rates
	var decimals: int = 2
	if rates.rates_type == BetaflightRates.RatesType.ACTUAL:
		match field:
			0:
				rates.actual_center_rate = _with_component(rates.actual_center_rate, axis, value)
				decimals = 1
			1:
				rates.actual_max_rate = _with_component(rates.actual_max_rate, axis, value)
				decimals = 0
			_:
				rates.actual_expo = _with_component(rates.actual_expo, axis, value)
				decimals = 2
	else:
		match field:
			0:
				rates.betaflight_rc_rate = _with_component(rates.betaflight_rc_rate, axis, value)
			1:
				rates.betaflight_super_rate = _with_component(rates.betaflight_super_rate, axis, value)
			_:
				rates.betaflight_expo = _with_component(rates.betaflight_expo, axis, value)

	for row in _rate_rows:
		if int(row["axis"]) == axis and int(row["field"]) == field:
			row["decimals"] = decimals
			(row["value"] as Label).text = _format_rate(value, decimals)
			break
	if _rate_graph != null:
		_rate_graph.refresh()


func _on_reset_rates_pressed() -> void:
	if quad == null or quad.rates == null:
		return
	quad.rates.reset_current_profile()
	_refresh_rate_fields()


func _on_preset_selected(index: int) -> void:
	if quad == null:
		return
	drone_preset_changed.emit(index)
	# TestArena applies the preset synchronously before returning.
	_refresh_preset_info()


func _on_tilt_slider_changed(value: float) -> void:
	if quad == null:
		return
	var degrees: float = clampf(value, 0.0, 60.0)
	quad.set_camera_tilt(degrees)
	_tilt_value_label.text = "%d°" % roundi(degrees)


# ---------------------------------------------------------------------------
# InputProvider signal handlers
# ---------------------------------------------------------------------------

func _on_input_mode_changed(_effective_mode: int) -> void:
	_refresh_input_ui()


func _on_stick_mode_changed(_mode: int) -> void:
	_refresh_stick_mode_ui()


func _on_deadzone_changed(_value: float) -> void:
	_refresh_deadzone_ui()


func _on_hardware_changed(_connected_count: int) -> void:
	_refresh_input_ui()


func _on_calibration_requested() -> void:
	if _wizard != null:
		_wizard.open()


func _on_calibration_finished(applied: bool) -> void:
	if applied:
		_refresh_input_ui()
		show_toast("AXES CALIBRATED", UiStyle.COL_GREEN, 1.8)
