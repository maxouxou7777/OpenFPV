class_name AxisCalibrationWizard
extends Control
## Interactive USB HID / gamepad axis calibration overlay.
##
## Works together with InputProvider's calibration state machine:
##   READY   -> instructions, live HID axis monitor, manual axis/invert mapping
##   CAPTURE -> 12 guided steps (positive, negative, center for each gimbal)
##
## For each step the user holds the stick in the requested position and clicks
## "Capture Position" (or presses Space/Enter). InputProvider auto-detects
## which HID axis moved, records raw endpoints and polarity, and finally applies
## the new calibration and saves it to disk.

var _input: InputProvider = null
var _built: bool = false
var _raw_values: PackedFloat32Array = PackedFloat32Array()

# Main nodes.
var _device_label: Label
var _intro_box: VBoxContainer
var _intro_error_label: Label
var _start_button: Button
var _capture_box: VBoxContainer
var _step_label: Label
var _gimbal_label: Label
var _progress_bar: ProgressBar
var _prompt_label: Label
var _error_label: Label
var _capture_button: Button
var _cancel_button: Button

# Live axis bars.
var _bars: Array[Dictionary] = []
var _fill_normal: StyleBoxFlat
var _fill_used: StyleBoxFlat
var _fill_active: StyleBoxFlat

# Manual mapping controls.
var _axis_options: Array[OptionButton] = []
var _invert_buttons: Array[Button] = []
var _defaults_button: Button
var _manual_note: Label


func setup(input_provider: InputProvider) -> void:
	_input = input_provider
	if _built:
		return
	_built = true
	_build_ui()
	if _input != null:
		_input.calibration_state_changed.connect(_on_calibration_state_changed)
		_input.calibration_finished.connect(_on_calibration_finished)
		_input.hardware_changed.connect(_on_hardware_changed)
		_input.gimbal_config_changed.connect(_refresh_manual_controls)


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

func open() -> void:
	if _input == null or _input.calibration_active:
		return
	visible = true
	_raw_values = _input.read_raw_axes_snapshot()
	_input.begin_calibration()
	_refresh_from_input()


func close() -> void:
	visible = false


func _on_calibration_state_changed() -> void:
	if visible:
		_refresh_from_input()


func _on_calibration_finished(_applied: bool) -> void:
	visible = false


func _on_hardware_changed(_count: int) -> void:
	if visible:
		_refresh_from_input()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _input == null:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_cancel_pressed()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			var is_confirm: bool = key_event.physical_keycode == KEY_SPACE or key_event.physical_keycode == KEY_ENTER \
				or key_event.keycode == KEY_SPACE or key_event.keycode == KEY_ENTER
			if is_confirm:
				if _input.calibration_stage == InputProvider.CalibrationStage.READY:
					_on_start_pressed()
				elif _input.calibration_stage == InputProvider.CalibrationStage.CAPTURE:
					_on_capture_pressed()
				get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not visible or _input == null:
		return
	_update_live_axes()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiStyle.get_theme()
	visible = false

	# Dimmed backdrop that absorbs input while calibration is open.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.008, 0.018, 0.035, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(940.0, 0.0)
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.032, 0.055, 0.09, 0.985), Color(0.35, 0.75, 0.95, 0.45), 1, 12, Vector4(22, 18, 22, 16), true))
	center.add_child(panel)

	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 10)
	panel.add_child(main)

	# ---- Header -------------------------------------------------------------
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", -2)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)
	title_box.add_child(UiStyle.ui_label("AXIS CALIBRATION", 27, UiStyle.COL_ACCENT_BRIGHT, true))
	title_box.add_child(UiStyle.mono_label("USB HID / GAMEPAD · AUTO-DETECT + MANUAL MAPPING", 11, UiStyle.COL_MUTED))

	_device_label = UiStyle.mono_label("NO CONTROLLER DETECTED", 12, UiStyle.COL_AMBER)
	_device_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_device_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_device_label)

	main.add_child(_make_separator())

	# ---- Body: guided calibration (left) + live monitor / mapping (right) ---
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(body)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.25
	left.custom_minimum_size = Vector2(520.0, 0.0)
	body.add_child(left)

	_build_intro_box(left)
	_build_capture_box(left)

	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(330.0, 0.0)
	body.add_child(right)

	_build_live_axis_box(right)
	right.add_child(_make_separator())
	_build_manual_mapping_box(right)

	# ---- Footer -------------------------------------------------------------
	main.add_child(_make_separator())
	var footer := UiStyle.mono_label("SPACE / ENTER  Capture      ESC  Cancel      Raw axis range -1.00 .. +1.00", 11, UiStyle.COL_DIM)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(footer)


func _build_intro_box(parent: VBoxContainer) -> void:
	_intro_box = VBoxContainer.new()
	_intro_box.add_theme_constant_override("separation", 9)
	_intro_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_intro_box)

	_intro_box.add_child(UiStyle.mono_label("HOW IT WORKS", 12, UiStyle.COL_ACCENT))

	var steps := UiStyle.ui_label(
		"1   Center both sticks and click Start Calibration.\n"
		+ "2   For each gimbal axis, push the stick fully in the shown direction and click Capture. The moving HID axis is detected automatically.\n"
		+ "3   Push the opposite way, then release to center (or move a throttle stick to mid-travel) and capture once more.\n\n"
		+ "Each gimbal (left X, left Y, right X, right Y) gets 3 steps: 12 captures in total. New calibration is applied and saved immediately when the last step completes.",
		16, UiStyle.COL_TEXT)
	steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	steps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_intro_box.add_child(steps)

	var tip_panel := PanelContainer.new()
	tip_panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.10, 0.08, 0.035, 0.65), Color(1.0, 0.76, 0.28, 0.35), 1, 6, Vector4(10, 7, 10, 7)))
	var tip := UiStyle.mono_label("TIP  Radio throttle sticks do not self-center. For the throttle axis, move it to its middle position for the center capture.", 11, Color(1.0, 0.86, 0.55))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_panel.add_child(tip)
	_intro_box.add_child(tip_panel)

	_intro_error_label = UiStyle.mono_label("", 12, UiStyle.COL_RED)
	_intro_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro_box.add_child(_intro_error_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_intro_box.add_child(spacer)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_intro_box.add_child(buttons)

	_start_button = Button.new()
	_start_button.text = "START CALIBRATION   [SPACE]"
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.custom_minimum_size = Vector2(0.0, 42.0)
	UiStyle.apply_primary_button(_start_button)
	_start_button.pressed.connect(_on_start_pressed)
	buttons.add_child(_start_button)

	_cancel_button = Button.new()
	_cancel_button.text = "CLOSE   [ESC]"
	_cancel_button.custom_minimum_size = Vector2(130.0, 42.0)
	_cancel_button.focus_mode = Control.FOCUS_NONE
	_cancel_button.pressed.connect(_on_cancel_pressed)
	buttons.add_child(_cancel_button)


func _build_capture_box(parent: VBoxContainer) -> void:
	_capture_box = VBoxContainer.new()
	_capture_box.add_theme_constant_override("separation", 9)
	_capture_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_capture_box.visible = false
	parent.add_child(_capture_box)

	var progress_row := HBoxContainer.new()
	progress_row.add_theme_constant_override("separation", 10)
	_capture_box.add_child(progress_row)

	_step_label = UiStyle.mono_label("STEP 01 / 12", 14, UiStyle.COL_ACCENT)
	progress_row.add_child(_step_label)

	var stretch := Control.new()
	stretch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_row.add_child(stretch)

	_gimbal_label = UiStyle.mono_label("GIMBAL: LEFT X", 12, UiStyle.COL_MUTED)
	_gimbal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	progress_row.add_child(_gimbal_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.show_percentage = false
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.001
	_progress_bar.custom_minimum_size = Vector2(0.0, 8.0)
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.add_theme_stylebox_override("background", UiStyle.make_box(Color(0.04, 0.075, 0.11, 1.0), Color(0.25, 0.5, 0.7, 0.2), 1, 4, Vector4(0, 0, 0, 0)))
	_progress_bar.add_theme_stylebox_override("fill", UiStyle.make_box(Color(0.20, 0.78, 0.94, 1.0), Color(0, 0, 0, 0), 0, 4, Vector4(0, 0, 0, 0)))
	_capture_box.add_child(_progress_bar)

	var prompt_panel := PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.025, 0.07, 0.11, 0.85), Color(0.30, 0.72, 0.95, 0.30), 1, 8, Vector4(16, 14, 16, 14)))
	_capture_box.add_child(prompt_panel)

	var prompt_vbox := VBoxContainer.new()
	prompt_vbox.add_theme_constant_override("separation", 6)
	prompt_panel.add_child(prompt_vbox)
	prompt_vbox.add_child(UiStyle.mono_label("MOVE THE STICK, THEN CAPTURE", 11, UiStyle.COL_MUTED))
	_prompt_label = UiStyle.ui_label("", 23, UiStyle.COL_TEXT, true)
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.custom_minimum_size = Vector2(0.0, 66.0)
	prompt_vbox.add_child(_prompt_label)

	_error_label = UiStyle.mono_label("", 12, UiStyle.COL_RED)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.custom_minimum_size = Vector2(0.0, 34.0)
	_capture_box.add_child(_error_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_capture_box.add_child(spacer)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	_capture_box.add_child(buttons)

	_capture_button = Button.new()
	_capture_button.text = "CAPTURE POSITION   [SPACE]"
	_capture_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_button.custom_minimum_size = Vector2(0.0, 42.0)
	UiStyle.apply_primary_button(_capture_button)
	_capture_button.pressed.connect(_on_capture_pressed)
	buttons.add_child(_capture_button)

	var cancel_capture := Button.new()
	cancel_capture.text = "CANCEL   [ESC]"
	cancel_capture.custom_minimum_size = Vector2(130.0, 42.0)
	cancel_capture.focus_mode = Control.FOCUS_NONE
	cancel_capture.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_capture)


func _build_live_axis_box(parent: VBoxContainer) -> void:
	var heading := HBoxContainer.new()
	parent.add_child(heading)
	var title := UiStyle.mono_label("LIVE HID AXES", 12, UiStyle.COL_ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	heading.add_child(UiStyle.mono_label("8 AXES · -1..+1", 10, UiStyle.COL_DIM))

	_fill_normal = UiStyle.make_box(Color(0.20, 0.72, 0.88, 0.95), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO)
	_fill_used = UiStyle.make_box(Color(0.20, 0.45, 0.58, 0.75), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO)
	_fill_active = UiStyle.make_box(Color(1.0, 0.72, 0.28, 1.0), Color(0, 0, 0, 0), 0, 4, Vector4.ZERO)

	var bg := UiStyle.make_box(Color(0.018, 0.036, 0.06, 0.9), Color(0.25, 0.5, 0.7, 0.18), 1, 4, Vector4.ZERO)

	for a in InputProvider.AXIS_COUNT:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		parent.add_child(row)

		var name_label := UiStyle.mono_label("AXIS %d" % a, 12, UiStyle.COL_MUTED)
		name_label.custom_minimum_size = Vector2(62.0, 0.0)
		row.add_child(name_label)

		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.min_value = -1.0
		bar.max_value = 1.0
		bar.step = 0.001
		bar.value = 0.0
		bar.custom_minimum_size = Vector2(150.0, 14.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", bg)
		bar.add_theme_stylebox_override("fill", _fill_normal)
		row.add_child(bar)

		var value_label := UiStyle.mono_label("+0.00", 12, UiStyle.COL_TEXT)
		value_label.custom_minimum_size = Vector2(50.0, 0.0)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value_label)

		_bars.append({"axis": a, "name": name_label, "bar": bar, "value": value_label})


func _build_manual_mapping_box(parent: VBoxContainer) -> void:
	var heading := UiStyle.mono_label("MANUAL MAPPING", 12, UiStyle.COL_ACCENT)
	parent.add_child(heading)
	_manual_note = UiStyle.mono_label("Axis and inversion can be edited before capture starts. Calibration overwrites them.", 10, UiStyle.COL_DIM)
	_manual_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(_manual_note)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	parent.add_child(grid)

	grid.add_child(UiStyle.mono_label("GIMBAL", 10, UiStyle.COL_DIM))
	grid.add_child(UiStyle.mono_label("HID AXIS", 10, UiStyle.COL_DIM))
	grid.add_child(UiStyle.mono_label("INVERT", 10, UiStyle.COL_DIM))
	grid.add_child(UiStyle.mono_label("", 10, UiStyle.COL_DIM))

	for g in InputProvider.GIMBAL_COUNT:
		var name_label := UiStyle.mono_label(InputProvider.GIMBAL_NAMES[g], 12, UiStyle.COL_TEXT)
		name_label.custom_minimum_size = Vector2(70.0, 0.0)
		grid.add_child(name_label)

		var option := OptionButton.new()
		option.focus_mode = Control.FOCUS_NONE
		option.custom_minimum_size = Vector2(92.0, 28.0)
		option.add_theme_font_override("font", UiStyle.font_mono())
		option.add_theme_font_size_override("font_size", 12)
		for a in InputProvider.AXIS_COUNT:
			option.add_item("AXIS %d" % a, a)
		option.item_selected.connect(_on_axis_option_selected.bind(g))
		grid.add_child(option)
		_axis_options.append(option)

		var inv := Button.new()
		inv.text = "INVERT"
		inv.custom_minimum_size = Vector2(82.0, 28.0)
		UiStyle.make_segment_button(inv, 11)
		inv.tooltip_text = "Invert this gimbal axis"
		inv.toggled.connect(_on_invert_toggled.bind(g))
		grid.add_child(inv)
		_invert_buttons.append(inv)

		grid.add_child(UiStyle.mono_label("", 11, UiStyle.COL_DIM))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(spacer)

	_defaults_button = Button.new()
	_defaults_button.text = "RESTORE GAMEPAD DEFAULTS"
	_defaults_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiStyle.apply_small_button(_defaults_button, 11)
	_defaults_button.pressed.connect(_on_defaults_pressed)
	parent.add_child(_defaults_button)


func _make_separator() -> ColorRect:
	var sep := ColorRect.new()
	sep.color = Color(0.35, 0.72, 0.95, 0.18)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_start_pressed() -> void:
	if _input == null:
		return
	_input.start_calibration()


func _on_capture_pressed() -> void:
	if _input == null:
		return
	if _input.calibration_stage == InputProvider.CalibrationStage.CAPTURE:
		_input.capture_calibration_step()


func _on_cancel_pressed() -> void:
	if _input == null:
		visible = false
		return
	if _input.calibration_active:
		_input.cancel_calibration()
	else:
		visible = false


func _on_axis_option_selected(index: int, gimbal: int) -> void:
	if _input == null:
		return
	_input.set_gimbal_axis(gimbal, index)


func _on_invert_toggled(pressed: bool, gimbal: int) -> void:
	if _input == null:
		return
	_input.set_gimbal_inverted(gimbal, pressed)


func _on_defaults_pressed() -> void:
	if _input == null:
		return
	_input.restore_default_mapping()
	_refresh_manual_controls()


# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_from_input() -> void:
	if _input == null or not _built:
		return

	var hw: bool = _input.has_hardware()
	if hw:
		_device_label.text = "CONNECTED · " + _input.get_active_device_name().to_upper()
		_device_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
	else:
		_device_label.text = "NO CONTROLLER DETECTED"
		_device_label.add_theme_color_override("font_color", UiStyle.COL_AMBER)

	var stage: int = _input.calibration_stage
	var capturing: bool = _input.calibration_active and stage == InputProvider.CalibrationStage.CAPTURE
	var ready: bool = _input.calibration_active and stage == InputProvider.CalibrationStage.READY

	_intro_box.visible = not capturing
	_capture_box.visible = capturing

	_start_button.disabled = not hw
	_intro_error_label.text = _input.calibration_error if not capturing else ""
	_intro_error_label.visible = not _input.calibration_error.is_empty() and not capturing

	if capturing:
		_step_label.text = "STEP %02d / %02d" % [_input.get_calibration_step_number(), InputProvider.TOTAL_CALIBRATION_STEPS]
		if _input.calibration_current_gimbal >= 0:
			_gimbal_label.text = "GIMBAL: %s" % InputProvider.GIMBAL_NAMES[_input.calibration_current_gimbal]
		else:
			_gimbal_label.text = ""
		_progress_bar.value = float(_input.calibration_step + 1) / float(InputProvider.TOTAL_CALIBRATION_STEPS)
		_prompt_label.text = _input.calibration_prompt
		_error_label.text = _input.calibration_error
		_error_label.visible = not _input.calibration_error.is_empty()
	elif ready:
		_intro_error_label.text = _input.calibration_error
		_intro_error_label.visible = not _input.calibration_error.is_empty()

	# Manual mapping can be used until capture begins; a running calibration
	# owns the configuration so it is locked during CAPTURE.
	var manual_enabled: bool = not capturing
	for g in InputProvider.GIMBAL_COUNT:
		_axis_options[g].disabled = not manual_enabled
		_invert_buttons[g].disabled = not manual_enabled
	_defaults_button.disabled = not manual_enabled
	_manual_note.text = "Locked while capturing. Cancel to edit." if capturing else "Axis and inversion can be edited before capture starts. Calibration overwrites them."

	_refresh_manual_controls()
	_update_live_axes()


func _refresh_manual_controls() -> void:
	if _input == null or not _built:
		return
	for g in InputProvider.GIMBAL_COUNT:
		_axis_options[g].select(_input.get_gimbal_axis(g))
		_invert_buttons[g].set_pressed_no_signal(_input.is_gimbal_inverted(g))


func _update_live_axes() -> void:
	if _input == null:
		return
	if _raw_values.size() != InputProvider.AXIS_COUNT:
		_raw_values.resize(InputProvider.AXIS_COUNT)
	if _input.has_hardware():
		_raw_values = _input.read_raw_axes_snapshot()
	else:
		_raw_values.fill(0.0)

	var capturing: bool = _input.calibration_active and _input.calibration_stage == InputProvider.CalibrationStage.CAPTURE
	var current_axis: int = _input.calibration_detected_axis if capturing else -1

	for entry in _bars:
		var a: int = entry["axis"]
		var raw: float = clampf(_raw_values[a], -1.0, 1.0)
		var bar: ProgressBar = entry["bar"]
		var label: Label = entry["value"]
		var name_label: Label = entry["name"]
		bar.value = raw
		label.text = "%+.2f" % raw

		var assigned: bool = capturing and _input.calibration_assigned_axes.has(a)
		var is_current: bool = a == current_axis
		if is_current:
			name_label.text = "AXIS %d *" % a
			name_label.add_theme_color_override("font_color", UiStyle.COL_AMBER)
			label.add_theme_color_override("font_color", UiStyle.COL_AMBER)
			bar.add_theme_stylebox_override("fill", _fill_active)
		elif assigned:
			name_label.text = "AXIS %d" % a
			name_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
			label.add_theme_color_override("font_color", UiStyle.COL_MUTED)
			bar.add_theme_stylebox_override("fill", _fill_used)
		else:
			name_label.text = "AXIS %d" % a
			name_label.add_theme_color_override("font_color", UiStyle.COL_MUTED)
			label.add_theme_color_override("font_color", UiStyle.COL_TEXT if absf(raw) > 0.15 else UiStyle.COL_MUTED)
			bar.add_theme_stylebox_override("fill", _fill_normal)
