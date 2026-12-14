class_name AxisCalibrationWizard
extends Control
## Compact guided Auto-detect Sticks overlay.
##
## Four quick prompts (Throttle up, Roll right, Pitch forward, Yaw right).
## InputProvider detects the moving HID axis, direction/inversion and min/max
## range automatically. Edits land in the working channel mapping and are only
## committed when the user presses Save in SettingsPanel.

var _input: InputProvider = null
var _built: bool = false

var _device_label: Label
var _ready_box: VBoxContainer
var _ready_message: Label
var _ready_error: Label
var _capture_box: VBoxContainer
var _step_label: Label
var _progress_bar: ProgressBar
var _prompt_label: Label
var _hint_label: Label
var _capture_error: Label
var _cancel_button: Button


func setup(input_provider: InputProvider) -> void:
	_input = input_provider
	if _built:
		return
	_built = true
	_build_ui()
	if _input != null:
		_input.calibration_requested.connect(_on_calibration_requested)
		_input.calibration_state_changed.connect(_on_calibration_state_changed)
		_input.calibration_finished.connect(_on_calibration_finished)
		_input.hardware_changed.connect(_on_hardware_changed)
		_input.channel_config_changed.connect(_on_channel_config_changed)


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

func open() -> void:
	if _input == null or _input.calibration_active:
		return
	visible = true
	_input.begin_calibration()
	_refresh_from_input()


func close() -> void:
	visible = false


func _on_calibration_requested() -> void:
	open()


func _on_calibration_state_changed() -> void:
	if visible:
		_refresh_from_input()


func _on_calibration_finished(_applied: bool) -> void:
	visible = false


func _on_hardware_changed(_count: int) -> void:
	if visible:
		_refresh_from_input()


func _on_channel_config_changed() -> void:
	if visible:
		_refresh_from_input()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _input == null:
		return
	if event.is_action_pressed("ui_cancel"):
		_on_cancel_pressed()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible or _input == null:
		return
	if _input.calibration_active:
		_input.poll_auto_detect(delta)
		_refresh_from_input()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiStyle.get_theme()
	visible = false

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.045, 0.060, 0.065, 0.72)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.name = "AutoDetectPanel"
	panel.custom_minimum_size = Vector2(600.0, 0.0)
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(UiStyle.COL_BG_SOLID, UiStyle.COL_BORDER_STRONG, 1, 6, Vector4(28, 24, 28, 24), true))
	center.add_child(panel)

	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 14)
	panel.add_child(main)

	# Header.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", -2)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)
	title_box.add_child(UiStyle.ui_label("Auto-detect Sticks", 30, UiStyle.COL_TEXT, true))
	title_box.add_child(UiStyle.ui_label("Move each control in the prompted direction.", 15, UiStyle.COL_MUTED))

	_device_label = UiStyle.ui_label("No controller detected", 15, UiStyle.COL_AMBER)
	_device_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_device_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_device_label)

	main.add_child(_make_separator())

	# Ready / no-controller state.
	_ready_box = VBoxContainer.new()
	_ready_box.name = "ReadyBox"
	_ready_box.add_theme_constant_override("separation", 12)
	main.add_child(_ready_box)

	_ready_message = UiStyle.ui_label(
		"Connect a USB radio or gamepad and select it in Settings. Then start Auto-detect Sticks again.",
		18, UiStyle.COL_TEXT)
	_ready_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_box.add_child(_ready_message)

	_ready_error = UiStyle.ui_label("", 15, UiStyle.COL_RED)
	_ready_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_box.add_child(_ready_error)

	var ready_buttons := HBoxContainer.new()
	_ready_box.add_child(ready_buttons)
	var ready_spacer := Control.new()
	ready_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ready_buttons.add_child(ready_spacer)
	_cancel_button = Button.new()
	_cancel_button.name = "CancelButton"
	_cancel_button.text = "Close   [Esc]"
	_cancel_button.custom_minimum_size = Vector2(150.0, 42.0)
	UiStyle.apply_rect_button(_cancel_button, 17)
	_cancel_button.pressed.connect(_on_cancel_pressed)
	ready_buttons.add_child(_cancel_button)

	# Capture / guided prompt state.
	_capture_box = VBoxContainer.new()
	_capture_box.name = "CaptureBox"
	_capture_box.add_theme_constant_override("separation", 12)
	_capture_box.visible = false
	main.add_child(_capture_box)

	var progress_row := HBoxContainer.new()
	progress_row.add_theme_constant_override("separation", 10)
	_capture_box.add_child(progress_row)

	_step_label = UiStyle.ui_label("Step 1 of 4", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	_step_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_row.add_child(_step_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.name = "ProgressBar"
	_progress_bar.show_percentage = false
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.001
	_progress_bar.custom_minimum_size = Vector2(0.0, 8.0)
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.add_theme_stylebox_override("background", UiStyle.make_box(Color(0.10, 0.125, 0.135, 1.0), Color(0.86, 0.91, 0.87, 0.18), 1, 4, Vector4(0, 0, 0, 0)))
	_progress_bar.add_theme_stylebox_override("fill", UiStyle.make_box(UiStyle.COL_ACCENT, Color(0, 0, 0, 0), 0, 4, Vector4(0, 0, 0, 0)))
	_capture_box.add_child(_progress_bar)

	var prompt_panel := PanelContainer.new()
	prompt_panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.075, 0.095, 0.105, 0.85), Color(0.86, 0.91, 0.87, 0.20), 1, 4, Vector4(22, 20, 22, 20)))
	_capture_box.add_child(prompt_panel)

	var prompt_vbox := VBoxContainer.new()
	prompt_vbox.add_theme_constant_override("separation", 8)
	prompt_panel.add_child(prompt_vbox)

	_prompt_label = UiStyle.ui_label("", 32, UiStyle.COL_TEXT, true)
	_prompt_label.name = "PromptLabel"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_label.custom_minimum_size = Vector2(0.0, 52.0)
	prompt_vbox.add_child(_prompt_label)

	_hint_label = UiStyle.ui_label("Hold the control at its endpoint for a moment.", 15, UiStyle.COL_MUTED)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_vbox.add_child(_hint_label)

	_capture_error = UiStyle.ui_label("", 15, UiStyle.COL_RED)
	_capture_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_capture_box.add_child(_capture_error)

	var buttons := HBoxContainer.new()
	_capture_box.add_child(buttons)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	var cancel_capture := Button.new()
	cancel_capture.name = "CancelButton"
	cancel_capture.text = "Cancel   [Esc]"
	cancel_capture.custom_minimum_size = Vector2(150.0, 42.0)
	cancel_capture.focus_mode = Control.FOCUS_NONE
	cancel_capture.pressed.connect(_on_cancel_pressed)
	buttons.add_child(cancel_capture)


func _make_separator() -> ColorRect:
	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.16)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_from_input() -> void:
	if _input == null or not _built:
		return

	if _input.has_hardware():
		_device_label.text = "Connected · " + _input.get_active_device_name()
		_device_label.add_theme_color_override("font_color", UiStyle.COL_GREEN)
	else:
		_device_label.text = "No controller detected"
		_device_label.add_theme_color_override("font_color", UiStyle.COL_AMBER)

	var capturing: bool = _input.calibration_active and _input.calibration_stage == InputProvider.CalibrationStage.CAPTURE
	_ready_box.visible = not capturing
	_capture_box.visible = capturing

	if capturing:
		_step_label.text = "Step %d of %d" % [_input.get_calibration_step_number(), InputProvider.AUTO_DETECT_STEP_COUNT]
		_progress_bar.value = float(_input.calibration_step + 1) / float(InputProvider.AUTO_DETECT_STEP_COUNT)
		_prompt_label.text = _input.calibration_prompt
		_capture_error.text = _input.calibration_error
		_capture_error.visible = not _input.calibration_error.is_empty()
	else:
		_ready_message.text = _input.calibration_prompt if not _input.calibration_prompt.is_empty() else "Connect a USB radio or gamepad to auto-detect sticks."
		_ready_error.text = _input.calibration_error
		_ready_error.visible = not _input.calibration_error.is_empty()


# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_cancel_pressed() -> void:
	if _input == null:
		visible = false
		return
	if _input.calibration_active:
		_input.cancel_calibration()
	else:
		visible = false
