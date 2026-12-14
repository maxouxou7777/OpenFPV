class_name SettingsPanel
extends VBoxContainer
## Reusable, clean tabbed settings panel shared by the Main Menu overlay and
## the in-flight pause menu. Tabs: Input & Calibration, Rates, Drone Presets.
##
## The Input tab is a direct functional channel-mapping workflow:
##   * device dropdown (all connected USB controllers + keyboard fallback)
##   * Auto-detect Sticks (4 quick prompts, opens the guided overlay)
##   * Sticks rows:    Throttle, Roll, Pitch, Yaw
##   * Actions rows:   ARM, Reset / Respawn, Flip Over / Turtle Mode
##   * each row has a live calibrated bar, numeric value, Invert checkbox and
##     one Bind / Clear button listening for the next axis or button/switch
##   * Save / Discard buttons commit or revert the working draft mapping.

signal rates_changed
signal preset_changed(preset_index: int)
signal tilt_changed(degrees: float)

const TAB_INPUT := 0
const TAB_RATES := 1
const TAB_DRONE := 2
const TAB_AUDIO := 3
const TAB_GRAPHICS := 4

const AXIS_DISPLAY_NAMES: Array[String] = ["Roll", "Pitch", "Yaw"]
const RATE_FIELDS_ACTUAL: Array[String] = ["Center", "Max Rate", "Expo"]
const RATE_FIELDS_BETAFLIGHT: Array[String] = ["RC Rate", "Super Rate", "Expo"]

var input_provider: InputProvider = null
var rates: BetaflightRates = null
var preset_index: int = QuadPhysics.DronePreset.FREESTYLE_5
var camera_tilt_deg: float = 25.0

var _built: bool = false
var _connected_provider: InputProvider = null

var _tabs: Array[Button] = []
var _tab_pages: Array[Control] = []
var _current_tab: int = TAB_INPUT

# Input tab.
var _device_option: OptionButton
var _device_entries: Array[Dictionary] = []
var _refreshing_device: bool = false
var _auto_detect_button: Button
var _feedback_label: Label
var _feedback_message: String = ""
var _feedback_color: Color = UiStyle.COL_MUTED
var _channel_bars: Array[ProgressBar] = []
var _channel_value_labels: Array[Label] = []
var _channel_invert_checks: Array[CheckBox] = []
var _channel_bind_buttons: Array[Button] = []
var _channel_binding_labels: Array[Label] = []
var _refreshing_channels: bool = false
var _unsaved_label: Label
var _save_button: Button
var _discard_button: Button

# Rates tab.
var _rate_type_buttons: Array[Button] = []
var _rate_rows: Array[Dictionary] = []
var _rate_graph: RateCurveGraph
var _refreshing_rates: bool = false

# Drone tab.
var _preset_option: OptionButton
var _preset_info_label: Label
var _tilt_slider: HSlider
var _tilt_value_label: Label

# Audio tab.
var _master_volume_slider: HSlider
var _motor_volume_slider: HSlider
var _master_volume_value: Label
var _motor_volume_value: Label
var _mute_check: CheckBox
var _refreshing_audio: bool = false

# Graphics tab.
var _quality_option: OptionButton
var _window_mode_option: OptionButton
var _vsync_check: CheckBox
var _fps_limit_option: OptionButton
var _fov_slider: HSlider
var _fov_value_label: Label
var _graphics_tilt_slider: HSlider
var _graphics_tilt_value_label: Label
var _show_fps_check: CheckBox
var _show_frame_time_check: CheckBox
var _show_stick_overlay_check: CheckBox
var _graphics_summary_label: Label
var _refreshing_graphics: bool = false


# ---------------------------------------------------------------------------
# Setup / public API
# ---------------------------------------------------------------------------

func setup(provider: InputProvider, rates_obj: BetaflightRates, preset_idx: int, tilt_deg: float) -> void:
	input_provider = provider
	rates = rates_obj
	preset_index = clampi(preset_idx, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	camera_tilt_deg = clampf(tilt_deg, 0.0, 60.0)
	if not _built:
		_build()
		_built = true
	_connect_provider()
	refresh_all()


func refresh_all() -> void:
	if not _built:
		return
	_refresh_input_ui()
	_refresh_rate_fields()
	_refresh_drone_ui()
	_refresh_audio_ui()
	_refresh_graphics_ui()
	_show_tab(_current_tab)


func refresh_rates() -> void:
	_refresh_rate_fields()


func set_preset(preset_index_value: int) -> void:
	preset_index = clampi(preset_index_value, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	if not _built:
		return
	_preset_option.select(preset_index)
	_refresh_preset_info()


func set_camera_tilt(degrees: float) -> void:
	camera_tilt_deg = clampf(degrees, 0.0, 60.0)
	if not _built:
		return
	_tilt_slider.set_value_no_signal(camera_tilt_deg)
	_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)


func show_tab(index: int) -> void:
	_show_tab(index)


func _connect_provider() -> void:
	if input_provider == null or input_provider == _connected_provider:
		return
	_connected_provider = input_provider
	input_provider.input_mode_changed.connect(_on_input_mode_changed)
	input_provider.stick_mode_changed.connect(_on_stick_mode_changed)
	input_provider.deadzone_changed.connect(_on_deadzone_changed)
	input_provider.hardware_changed.connect(_on_hardware_changed)
	input_provider.calibration_state_changed.connect(_on_calibration_state_changed)
	input_provider.calibration_finished.connect(_on_calibration_finished)
	input_provider.channel_config_changed.connect(_on_channel_config_changed)
	input_provider.binding_state_changed.connect(_on_binding_state_changed)


func _process(_delta: float) -> void:
	if not _built or input_provider == null:
		return
	if not is_visible_in_tree():
		return
	if input_provider.binding_channel >= 0:
		input_provider.poll_binding()
	_update_live_channels()
	_update_feedback()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _build() -> void:
	add_theme_constant_override("separation", 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Tab bar.
	var tabs_row := HBoxContainer.new()
	tabs_row.name = "TabBar"
	tabs_row.add_theme_constant_override("separation", 8)
	add_child(tabs_row)
	var group := ButtonGroup.new()
	group.allow_unpress = false
	var tab_names: Array[String] = ["Input & Calibration", "Rates", "Drone Presets", "Audio", "Graphics"]
	for i in 5:
		var button := Button.new()
		button.name = "Tab%d" % i
		button.text = tab_names[i]
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0.0, 40.0)
		UiStyle.make_segment_button(button, 15)
		button.pressed.connect(_on_tab_pressed.bind(i))
		tabs_row.add_child(button)
		_tabs.append(button)

	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.16)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sep)

	# Pages.
	var holder := Control.new()
	holder.name = "Pages"
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(holder)

	var pages: Array[Control] = [
		_build_input_tab(),
		_build_rates_tab(),
		_build_drone_tab(),
		_build_audio_tab(),
		_build_graphics_tab(),
	]
	for page in pages:
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(page)
		_tab_pages.append(page)

	_show_tab(TAB_INPUT)


func _build_input_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.name = "InputTab"
	vbox.add_theme_constant_override("separation", 6)

	# Device selector + global auto-detect action.
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	vbox.add_child(top_row)

	var device_title := UiStyle.ui_label("Device", 16, UiStyle.COL_TEXT)
	device_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	device_title.custom_minimum_size = Vector2(70.0, 0.0)
	top_row.add_child(device_title)

	_device_option = OptionButton.new()
	_device_option.name = "DeviceSelector"
	_device_option.focus_mode = Control.FOCUS_NONE
	_device_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_device_option.custom_minimum_size = Vector2(0.0, 38.0)
	_device_option.add_theme_font_override("font", UiStyle.font_semi())
	_device_option.add_theme_font_size_override("font_size", 16)
	_device_option.tooltip_text = "Choose which USB controller or the keyboard fallback drives the simulator."
	_device_option.item_selected.connect(_on_device_selected)
	top_row.add_child(_device_option)

	_auto_detect_button = Button.new()
	_auto_detect_button.name = "AutoDetectButton"
	_auto_detect_button.text = "Auto-detect Sticks"
	_auto_detect_button.custom_minimum_size = Vector2(210.0, 38.0)
	_auto_detect_button.tooltip_text = "Guided 4-step detection: move Throttle up, Roll right, Pitch forward, Yaw right."
	UiStyle.apply_primary_button(_auto_detect_button)
	_auto_detect_button.pressed.connect(_on_auto_detect_pressed)
	top_row.add_child(_auto_detect_button)

	_feedback_label = UiStyle.ui_label("", 14, UiStyle.COL_MUTED)
	_feedback_label.name = "FeedbackLabel"
	_feedback_label.custom_minimum_size = Vector2(0.0, 18.0)
	_feedback_label.clip_text = true
	vbox.add_child(_feedback_label)

	# Sticks group.
	var sticks_header := _make_group_header("Sticks")
	vbox.add_child(sticks_header)
	for ch in range(0, InputProvider.STICK_CHANNEL_COUNT):
		vbox.add_child(_build_channel_row(ch))

	# Switches / Actions group.
	var actions_header := _make_group_header("Switches / Actions")
	vbox.add_child(actions_header)
	for ch in range(InputProvider.STICK_CHANNEL_COUNT, InputProvider.CHANNEL_COUNT):
		vbox.add_child(_build_channel_row(ch))

	# Save / Discard footer.
	var footer_row := HBoxContainer.new()
	footer_row.add_theme_constant_override("separation", 10)
	vbox.add_child(footer_row)

	_unsaved_label = UiStyle.ui_label("No unsaved changes", 14, UiStyle.COL_DIM)
	_unsaved_label.name = "UnsavedLabel"
	_unsaved_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unsaved_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer_row.add_child(_unsaved_label)

	_discard_button = Button.new()
	_discard_button.name = "DiscardButton"
	_discard_button.text = "Discard"
	_discard_button.custom_minimum_size = Vector2(116.0, 38.0)
	_discard_button.tooltip_text = "Revert the mapping and inversions to the last saved configuration."
	UiStyle.apply_rect_button(_discard_button, 17)
	_discard_button.pressed.connect(_on_discard_pressed)
	footer_row.add_child(_discard_button)

	_save_button = Button.new()
	_save_button.name = "SaveButton"
	_save_button.text = "Save"
	_save_button.custom_minimum_size = Vector2(126.0, 38.0)
	_save_button.tooltip_text = "Commit the channel mapping and inversions."
	UiStyle.apply_primary_button(_save_button)
	_save_button.pressed.connect(_on_save_pressed)
	footer_row.add_child(_save_button)

	return vbox


func _make_group_header(text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(UiStyle.ui_label(text, 16, UiStyle.COL_ACCENT_BRIGHT, true))
	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.10)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sep)
	return box


func _build_channel_row(channel: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "ChannelRow%d" % channel
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0.0, 38.0)

	# Channel name + endpoint pair.
	var name_box := VBoxContainer.new()
	name_box.add_theme_constant_override("separation", -5)
	name_box.custom_minimum_size = Vector2(214.0, 0.0)
	name_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(name_box)

	var name_label := UiStyle.ui_label(InputProvider.CHANNEL_NAMES[channel], 16, UiStyle.COL_TEXT, true)
	name_label.name = "ChannelName%d" % channel
	name_box.add_child(name_label)
	var endpoints := UiStyle.ui_label(InputProvider.CHANNEL_ENDPOINTS[channel], 12, UiStyle.COL_DIM)
	endpoints.name = "ChannelEndpoints%d" % channel
	name_box.add_child(endpoints)

	# Live calibrated response bar.
	var bar := ProgressBar.new()
	bar.name = "ChannelBar%d" % channel
	bar.show_percentage = false
	bar.step = 0.001
	if channel < InputProvider.STICK_CHANNEL_COUNT:
		bar.min_value = -1.0
		bar.max_value = 1.0
		bar.value = 0.0
	else:
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = 0.0
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size = Vector2(160.0, 18.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", UiStyle.make_box(Color(0.10, 0.125, 0.135, 1.0), Color(0.86, 0.91, 0.87, 0.18), 1, 3, Vector4(0, 0, 0, 0)))
	bar.add_theme_stylebox_override("fill", UiStyle.make_box(Color(0.55, 0.69, 0.58, 1.0), Color(0, 0, 0, 0), 0, 3, Vector4(0, 0, 0, 0)))
	row.add_child(bar)
	_channel_bars.append(bar)

	# Live numeric value.
	var value_label := UiStyle.ui_label("+0.00", 15, UiStyle.COL_ACCENT_BRIGHT, true)
	value_label.name = "ChannelValue%d" % channel
	value_label.custom_minimum_size = Vector2(58.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value_label)
	_channel_value_labels.append(value_label)

	# Invert checkbox.
	var invert_check := CheckBox.new()
	invert_check.name = "InvertCheck%d" % channel
	invert_check.text = "Invert"
	invert_check.focus_mode = Control.FOCUS_NONE
	invert_check.custom_minimum_size = Vector2(84.0, 0.0)
	invert_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	invert_check.tooltip_text = "Invert this channel's direction/endpoints (live preview, saved with Save)."
	invert_check.add_theme_font_override("font", UiStyle.font_semi())
	invert_check.add_theme_font_size_override("font_size", 14)
	invert_check.add_theme_color_override("font_color", UiStyle.COL_TEXT)
	invert_check.add_theme_color_override("font_hover_color", Color.WHITE)
	invert_check.add_theme_color_override("font_pressed_color", UiStyle.COL_ACCENT_BRIGHT)
	invert_check.toggled.connect(_on_invert_toggled.bind(channel))
	row.add_child(invert_check)
	_channel_invert_checks.append(invert_check)

	# Current binding source.
	var binding_label := UiStyle.ui_label("Unbound", 13, UiStyle.COL_DIM)
	binding_label.name = "BindingLabel%d" % channel
	binding_label.custom_minimum_size = Vector2(76.0, 0.0)
	binding_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	binding_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(binding_label)
	_channel_binding_labels.append(binding_label)

	# Single Bind / Clear button.
	var bind_button := Button.new()
	bind_button.name = "BindButton%d" % channel
	bind_button.text = "Bind"
	bind_button.custom_minimum_size = Vector2(100.0, 32.0)
	bind_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bind_button.tooltip_text = "Listen for the next moved axis or pressed button/switch; click again to cancel, or click Clear to unbind."
	UiStyle.apply_small_button(bind_button, 14)
	bind_button.pressed.connect(_on_bind_pressed.bind(channel))
	row.add_child(bind_button)
	_channel_bind_buttons.append(bind_button)

	return row


func _build_rates_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.name = "RatesTab"
	vbox.add_theme_constant_override("separation", 5)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)
	var title := UiStyle.ui_label("Rate curve", 17, UiStyle.COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(title)

	var group := ButtonGroup.new()
	group.allow_unpress = false
	var type_names: Array[String] = ["Actual", "Betaflight"]
	for t in 2:
		var button := Button.new()
		button.text = type_names[t]
		button.button_group = group
		button.custom_minimum_size = Vector2(140.0, 32.0)
		UiStyle.make_segment_button(button, 15)
		button.tooltip_text = "Betaflight Actual rates" if t == 0 else "Classic Betaflight rates"
		button.pressed.connect(_on_rate_type_pressed.bind(t))
		top_row.add_child(button)
		_rate_type_buttons.append(button)

	for axis in 3:
		for field in 3:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			vbox.add_child(row)

			var name_label := UiStyle.make_label("", UiStyle.font_semi(), 15, UiStyle.COL_TEXT)
			name_label.custom_minimum_size = Vector2(170.0, 0.0)
			name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(name_label)

			var slider := HSlider.new()
			slider.focus_mode = Control.FOCUS_NONE
			slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			slider.custom_minimum_size = Vector2(110.0, 22.0)
			slider.value_changed.connect(_on_rate_slider_changed.bind(axis, field))
			row.add_child(slider)

			var value_label := UiStyle.ui_label("", 15, UiStyle.COL_ACCENT_BRIGHT, true)
			value_label.custom_minimum_size = Vector2(58.0, 0.0)
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(value_label)

			_rate_rows.append({
				"axis": axis,
				"field": field,
				"name": name_label,
				"slider": slider,
				"value": value_label,
			})

	_rate_graph = RateCurveGraph.new()
	_rate_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(_rate_graph)

	var bottom_row := HBoxContainer.new()
	vbox.add_child(bottom_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(spacer)
	var reset_button := Button.new()
	reset_button.text = "Reset Defaults"
	reset_button.tooltip_text = "Restore default values for the active rate curve"
	UiStyle.apply_small_button(reset_button, 14)
	reset_button.pressed.connect(_on_reset_rates_pressed)
	bottom_row.add_child(reset_button)

	return vbox


func _build_drone_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.name = "DroneTab"
	vbox.add_theme_constant_override("separation", 10)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.075, 0.095, 0.105, 0.70), Color(0.86, 0.91, 0.87, 0.14), 1, 4, Vector4(18, 16, 18, 16)))
	vbox.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)

	rows.add_child(UiStyle.ui_label("Drone preset", 17, UiStyle.COL_TEXT))

	_preset_option = OptionButton.new()
	_preset_option.focus_mode = Control.FOCUS_NONE
	_preset_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_option.custom_minimum_size = Vector2(0.0, 40.0)
	_preset_option.add_theme_font_override("font", UiStyle.font_semi())
	_preset_option.add_theme_font_size_override("font_size", 17)
	for p in QuadPhysics.DRONE_PRESETS:
		_preset_option.add_item(str(p["name"]))
	_preset_option.item_selected.connect(_on_preset_selected)
	rows.add_child(_preset_option)

	_preset_info_label = UiStyle.ui_label("", 15, UiStyle.COL_MUTED)
	_preset_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_preset_info_label)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 4.0)
	rows.add_child(gap)

	var tilt_row := HBoxContainer.new()
	tilt_row.add_theme_constant_override("separation", 10)
	rows.add_child(tilt_row)
	var tilt_title := UiStyle.ui_label("Camera tilt", 17, UiStyle.COL_TEXT)
	tilt_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tilt_row.add_child(tilt_title)
	_tilt_value_label = UiStyle.ui_label("25°", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	tilt_row.add_child(_tilt_value_label)

	_tilt_slider = HSlider.new()
	_tilt_slider.min_value = 0.0
	_tilt_slider.max_value = 60.0
	_tilt_slider.step = 1.0
	_tilt_slider.focus_mode = Control.FOCUS_NONE
	_tilt_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tilt_slider.tooltip_text = "FPV camera uptilt in degrees (0-60). Affects the view, not flight physics."
	_tilt_slider.value_changed.connect(_on_tilt_slider_changed)
	rows.add_child(_tilt_slider)

	var tilt_marks := HBoxContainer.new()
	rows.add_child(tilt_marks)
	var m0 := UiStyle.ui_label("0° Level", 13, UiStyle.COL_DIM)
	m0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tilt_marks.add_child(m0)
	var m1 := UiStyle.ui_label("30°", 13, UiStyle.COL_DIM)
	m1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tilt_marks.add_child(m1)
	var m2 := UiStyle.ui_label("60° Race", 13, UiStyle.COL_DIM)
	m2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tilt_marks.add_child(m2)

	var hint := UiStyle.ui_label("Switching preset resets the drone to the launch pad and adjusts the keyboard fallback hover throttle.", 14, UiStyle.COL_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	return vbox


func _build_audio_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.name = "AudioTab"
	vbox.add_theme_constant_override("separation", 12)

	var intro := UiStyle.ui_label("Procedural motor and propeller audio reacts live to individual motor thrust and the active drone preset.", 16, UiStyle.COL_MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(intro)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.075, 0.095, 0.105, 0.70), Color(0.86, 0.91, 0.87, 0.14), 1, 4, Vector4(18, 16, 18, 16)))
	vbox.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	panel.add_child(rows)

	# Master volume.
	var master_head := HBoxContainer.new()
	rows.add_child(master_head)
	var master_title := UiStyle.ui_label("Master Volume", 17, UiStyle.COL_TEXT)
	master_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	master_head.add_child(master_title)
	_master_volume_value = UiStyle.ui_label("80%", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	master_head.add_child(_master_volume_value)

	_master_volume_slider = HSlider.new()
	_master_volume_slider.name = "MasterVolumeSlider"
	_master_volume_slider.min_value = 0.0
	_master_volume_slider.max_value = 1.0
	_master_volume_slider.step = 0.01
	_master_volume_slider.focus_mode = Control.FOCUS_NONE
	_master_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_master_volume_slider.tooltip_text = "Overall level of all simulator audio."
	_master_volume_slider.value_changed.connect(_on_master_volume_changed)
	rows.add_child(_master_volume_slider)

	# Motor volume.
	var motor_head := HBoxContainer.new()
	rows.add_child(motor_head)
	var motor_title := UiStyle.ui_label("Motor Volume", 17, UiStyle.COL_TEXT)
	motor_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	motor_head.add_child(motor_title)
	_motor_volume_value = UiStyle.ui_label("80%", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	motor_head.add_child(_motor_volume_value)

	_motor_volume_slider = HSlider.new()
	_motor_volume_slider.name = "MotorVolumeSlider"
	_motor_volume_slider.min_value = 0.0
	_motor_volume_slider.max_value = 1.0
	_motor_volume_slider.step = 0.01
	_motor_volume_slider.focus_mode = Control.FOCUS_NONE
	_motor_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_motor_volume_slider.tooltip_text = "Level of the synthesized motor and propeller mix."
	_motor_volume_slider.value_changed.connect(_on_motor_volume_changed)
	rows.add_child(_motor_volume_slider)

	# Mute toggle.
	_mute_check = CheckBox.new()
	_mute_check.name = "MuteAudioCheck"
	_mute_check.text = "Mute motor audio"
	_mute_check.focus_mode = Control.FOCUS_NONE
	_mute_check.custom_minimum_size = Vector2(0.0, 34.0)
	_mute_check.tooltip_text = "Silence the procedural motor and propeller audio."
	_mute_check.add_theme_font_override("font", UiStyle.font_semi())
	_mute_check.add_theme_font_size_override("font_size", 16)
	_mute_check.add_theme_color_override("font_color", UiStyle.COL_TEXT)
	_mute_check.add_theme_color_override("font_hover_color", Color.WHITE)
	_mute_check.add_theme_color_override("font_pressed_color", UiStyle.COL_ACCENT_BRIGHT)
	_mute_check.toggled.connect(_on_mute_toggled)
	rows.add_child(_mute_check)

	var hint := UiStyle.ui_label("Larger frames shift the fundamental lower with richer low-mid thump; smaller setups sound higher, crisper and spool quicker. Audio settings are saved immediately.", 14, UiStyle.COL_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	return vbox


func _build_graphics_tab() -> HBoxContainer:
	var root := HBoxContainer.new()
	root.name = "GraphicsTab"
	root.add_theme_constant_override("separation", 22)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	root.add_child(left)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	root.add_child(right)

	# ---- Quality & Display ------------------------------------------------
	left.add_child(UiStyle.ui_label("Quality & Display", 19, UiStyle.COL_ACCENT_BRIGHT, true))
	var display_card := _make_graphics_card()
	left.add_child(display_card)
	var display_rows := VBoxContainer.new()
	display_rows.add_theme_constant_override("separation", 8)
	display_card.add_child(display_rows)

	_quality_option = _make_graphics_option_row(display_rows, "Quality preset", "QualityOption")
	for q_name in FlightSettings.QUALITY_NAMES:
		_quality_option.add_item(q_name)
	_quality_option.item_selected.connect(_on_quality_selected)

	_window_mode_option = _make_graphics_option_row(display_rows, "Window mode", "WindowModeOption")
	for w_name in FlightSettings.WINDOW_MODE_NAMES:
		_window_mode_option.add_item(w_name)
	_window_mode_option.item_selected.connect(_on_window_mode_selected)

	_vsync_check = _make_graphics_check("V-Sync", "VSyncCheck")
	_vsync_check.tooltip_text = "Sync frame presentation to the display refresh rate (Off / On)."
	_vsync_check.toggled.connect(_on_vsync_toggled)
	display_rows.add_child(_vsync_check)

	_fps_limit_option = _make_graphics_option_row(display_rows, "FPS limit", "FpsLimitOption")
	for f_name in FlightSettings.FPS_LIMIT_NAMES:
		_fps_limit_option.add_item(f_name)
	_fps_limit_option.item_selected.connect(_on_fps_limit_selected)

	_graphics_summary_label = UiStyle.ui_label("", 14, UiStyle.COL_DIM)
	_graphics_summary_label.name = "GraphicsSummaryLabel"
	_graphics_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_graphics_summary_label)

	# ---- Camera & Visuals -------------------------------------------------
	left.add_child(UiStyle.ui_label("Camera & Visuals", 19, UiStyle.COL_ACCENT_BRIGHT, true))
	var camera_card := _make_graphics_card()
	left.add_child(camera_card)
	var camera_rows := VBoxContainer.new()
	camera_rows.add_theme_constant_override("separation", 8)
	camera_card.add_child(camera_rows)

	_fov_value_label = UiStyle.ui_label("100°", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	_fov_slider = _make_graphics_slider_row(camera_rows, "FPV Field of View", "FovSlider", _fov_value_label, FlightSettings.FOV_MIN_DEG, FlightSettings.FOV_MAX_DEG, 1.0)
	_fov_slider.value_changed.connect(_on_fov_changed)

	_graphics_tilt_value_label = UiStyle.ui_label("25°", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	_graphics_tilt_slider = _make_graphics_slider_row(camera_rows, "Camera Tilt", "GraphicsTiltSlider", _graphics_tilt_value_label, 0.0, 60.0, 1.0)
	_graphics_tilt_slider.value_changed.connect(_on_graphics_tilt_changed)

	# ---- OSD & Telemetry --------------------------------------------------
	right.add_child(UiStyle.ui_label("Performance & OSD Telemetry", 19, UiStyle.COL_ACCENT_BRIGHT, true))
	var osd_card := _make_graphics_card()
	right.add_child(osd_card)
	var osd_rows := VBoxContainer.new()
	osd_rows.add_theme_constant_override("separation", 8)
	osd_card.add_child(osd_rows)

	_show_fps_check = _make_graphics_check("Show FPS counter", "ShowFpsCheck")
	_show_fps_check.tooltip_text = "Display a minimal white FPS readout in the flight OSD."
	_show_fps_check.toggled.connect(_on_show_fps_toggled)
	osd_rows.add_child(_show_fps_check)

	_show_frame_time_check = _make_graphics_check("Show frame time / latency (ms)", "ShowFrameTimeCheck")
	_show_frame_time_check.tooltip_text = "Display smoothed frame time in milliseconds in the flight OSD."
	_show_frame_time_check.toggled.connect(_on_show_frame_time_toggled)
	osd_rows.add_child(_show_frame_time_check)

	_show_stick_overlay_check = _make_graphics_check("Show stick overlay in flight", "ShowStickOverlayCheck")
	_show_stick_overlay_check.tooltip_text = "Show or hide the compact white gimbal overlay in flight."
	_show_stick_overlay_check.toggled.connect(_on_show_stick_overlay_toggled)
	osd_rows.add_child(_show_stick_overlay_check)

	var osd_hint := UiStyle.ui_label("FPS and frame time appear as crisp white text with a dark outline in the top-right corner of the flight OSD. No panels or boxes are added.", 14, UiStyle.COL_DIM)
	osd_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(osd_hint)

	var persist_hint := UiStyle.ui_label("Display, quality, FOV and OSD toggles apply live and persist automatically. Camera Tilt stays synced with the Drone tab and flight settings.", 14, UiStyle.COL_DIM)
	persist_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(persist_hint)

	return root


func _make_graphics_card() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.075, 0.095, 0.105, 0.70), Color(0.86, 0.91, 0.87, 0.14), 1, 4, Vector4(18, 14, 18, 14)))
	return panel


func _make_graphics_option_row(parent: VBoxContainer, label_text: String, option_name: String) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var title := UiStyle.ui_label(label_text, 16, UiStyle.COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var option := OptionButton.new()
	option.name = option_name
	option.focus_mode = Control.FOCUS_NONE
	option.custom_minimum_size = Vector2(215.0, 34.0)
	option.add_theme_font_override("font", UiStyle.font_semi())
	option.add_theme_font_size_override("font_size", 16)
	row.add_child(option)
	return option


func _make_graphics_slider_row(parent: VBoxContainer, label_text: String, slider_name: String, value_label: Label, min_value: float, max_value: float, step: float) -> HSlider:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	parent.add_child(header)
	var title := UiStyle.ui_label(label_text, 16, UiStyle.COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(value_label)
	var slider := HSlider.new()
	slider.name = slider_name
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(0.0, 24.0)
	parent.add_child(slider)
	return slider


func _make_graphics_check(text: String, node_name: String) -> CheckBox:
	var check := CheckBox.new()
	check.name = node_name
	check.text = text
	check.focus_mode = Control.FOCUS_NONE
	check.custom_minimum_size = Vector2(0.0, 34.0)
	check.add_theme_font_override("font", UiStyle.font_semi())
	check.add_theme_font_size_override("font_size", 16)
	check.add_theme_color_override("font_color", UiStyle.COL_TEXT)
	check.add_theme_color_override("font_hover_color", Color.WHITE)
	check.add_theme_color_override("font_pressed_color", UiStyle.COL_ACCENT_BRIGHT)
	return check


# ---------------------------------------------------------------------------
# Input / channel refresh helpers
# ---------------------------------------------------------------------------

func _refresh_input_ui() -> void:
	if input_provider == null or _device_option == null:
		return
	_refresh_device_options()
	_refresh_channel_rows()
	_update_live_channels()
	_update_feedback()


func _refresh_device_options() -> void:
	if input_provider == null or _device_option == null:
		return
	_refreshing_device = true
	_device_entries = input_provider.get_device_entries()
	_device_option.clear()
	var selected_id: int = input_provider.get_selected_device_id()
	var selected_index: int = 0
	for i in _device_entries.size():
		var entry: Dictionary = _device_entries[i]
		_device_option.add_item(str(entry["name"]), i)
		if int(entry["id"]) == selected_id:
			selected_index = i
	if _device_entries.size() > 0:
		_device_option.select(selected_index)
	_refreshing_device = false
	if _auto_detect_button != null:
		_auto_detect_button.disabled = not input_provider.has_hardware()


func _refresh_channel_rows() -> void:
	if input_provider == null or _channel_bars.is_empty():
		return
	_refreshing_channels = true
	for ch in InputProvider.CHANNEL_COUNT:
		var cfg: InputProvider.ChannelConfig = input_provider.get_working_channel(ch)
		_channel_invert_checks[ch].set_pressed_no_signal(cfg != null and cfg.invert)
		_channel_bind_buttons[ch].text = _bind_button_text(ch)
		_channel_binding_labels[ch].text = _binding_text_for(ch)
	_refreshing_channels = false
	_update_live_channels()


func _update_live_channels() -> void:
	if input_provider == null or _channel_bars.is_empty():
		return
	for ch in InputProvider.CHANNEL_COUNT:
		var value: float = input_provider.get_channel_live_value(ch)
		if ch < InputProvider.STICK_CHANNEL_COUNT:
			_channel_bars[ch].value = clampf(value, -1.0, 1.0)
			_channel_value_labels[ch].text = "%+.2f" % value
		else:
			_channel_bars[ch].value = clampf(value, 0.0, 1.0)
			_channel_value_labels[ch].text = "%.2f" % value
		_channel_bind_buttons[ch].text = _bind_button_text(ch)
		_channel_binding_labels[ch].text = _binding_text_for(ch)
	if _unsaved_label != null:
		var dirty: bool = input_provider.has_unsaved_changes()
		_unsaved_label.text = "Unsaved changes" if dirty else "No unsaved changes"
		_unsaved_label.add_theme_color_override("font_color", UiStyle.COL_AMBER if dirty else UiStyle.COL_DIM)


func _update_feedback() -> void:
	if _feedback_label == null or input_provider == null:
		return
	if input_provider.binding_channel >= 0:
		var channel_name: String = InputProvider.CHANNEL_NAMES[input_provider.binding_channel]
		_feedback_label.text = "%s: move an axis or press a button / switch..." % channel_name
		_feedback_label.add_theme_color_override("font_color", UiStyle.COL_ACCENT_BRIGHT)
	elif not input_provider.binding_error.is_empty():
		_feedback_label.text = input_provider.binding_error
		_feedback_label.add_theme_color_override("font_color", UiStyle.COL_RED)
	else:
		_feedback_label.text = _feedback_message
		_feedback_label.add_theme_color_override("font_color", _feedback_color)


func _bind_button_text(channel: int) -> String:
	if input_provider == null:
		return "Bind"
	if input_provider.binding_channel == channel:
		return "Listening..."
	var cfg: InputProvider.ChannelConfig = input_provider.get_working_channel(channel)
	if cfg != null and cfg.is_bound():
		return "Clear"
	return "Bind"


func _binding_text_for(channel: int) -> String:
	if input_provider == null:
		return ""
	if input_provider.is_using_hardware():
		return input_provider.get_channel_binding_text(channel)
	# Fixed keyboard + mouse fallback bindings.
	match channel:
		InputProvider.Channel.THROTTLE:
			return "W / S"
		InputProvider.Channel.ROLL:
			return "Arrows X"
		InputProvider.Channel.PITCH:
			return "Arrows Y"
		InputProvider.Channel.YAW:
			return "A / D"
		InputProvider.Channel.ARM:
			return "Q"
		InputProvider.Channel.RESET:
			return "R"
		_:
			return "T"


func _set_feedback(text: String, color: Color = UiStyle.COL_MUTED) -> void:
	_feedback_message = text
	_feedback_color = color
	_update_feedback()


# ---------------------------------------------------------------------------
# Rates / Drone refresh helpers
# ---------------------------------------------------------------------------

func _refresh_rate_fields() -> void:
	if rates == null or _rate_rows.is_empty():
		return
	_refreshing_rates = true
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
		name_label.text = "%s  ·  %s" % [AXIS_DISPLAY_NAMES[axis], field_name]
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
		_rate_graph.set_rates(rates)
		_rate_graph.refresh()


func _refresh_drone_ui() -> void:
	if _preset_option == null:
		return
	_preset_option.select(clampi(preset_index, 0, _preset_option.item_count - 1))
	_tilt_slider.set_value_no_signal(clampf(camera_tilt_deg, 0.0, 60.0))
	_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)
	if _graphics_tilt_slider != null:
		_graphics_tilt_slider.set_value_no_signal(clampf(camera_tilt_deg, 0.0, 60.0))
		_graphics_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)
	_refresh_preset_info()


func _refresh_graphics_ui() -> void:
	if _quality_option == null:
		return
	_refreshing_graphics = true
	_quality_option.select(clampi(FlightSettings.quality_preset, 0, _quality_option.item_count - 1))
	_window_mode_option.select(clampi(FlightSettings.window_mode, 0, _window_mode_option.item_count - 1))
	_vsync_check.set_pressed_no_signal(FlightSettings.vsync_enabled)
	var fps_idx: int = FlightSettings.FPS_LIMIT_OPTIONS.find(int(FlightSettings.fps_limit))
	if fps_idx < 0:
		fps_idx = 0
	_fps_limit_option.select(fps_idx)
	_fov_slider.set_value_no_signal(clampf(FlightSettings.camera_fov_deg, FlightSettings.FOV_MIN_DEG, FlightSettings.FOV_MAX_DEG))
	_fov_value_label.text = "%d°" % roundi(FlightSettings.camera_fov_deg)
	_graphics_tilt_slider.set_value_no_signal(clampf(camera_tilt_deg, 0.0, 60.0))
	_graphics_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)
	if _tilt_slider != null:
		_tilt_slider.set_value_no_signal(clampf(camera_tilt_deg, 0.0, 60.0))
		_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)
	_show_fps_check.set_pressed_no_signal(FlightSettings.show_fps_counter)
	_show_frame_time_check.set_pressed_no_signal(FlightSettings.show_frame_time)
	_show_stick_overlay_check.set_pressed_no_signal(FlightSettings.show_stick_overlay)
	_refresh_graphics_summary()
	_refreshing_graphics = false


func _refresh_graphics_summary() -> void:
	if _graphics_summary_label == null:
		return
	var p: Dictionary = FlightSettings.quality_profile()
	var msaa_names: Array[String] = ["Off", "2x", "4x", "8x"]
	var msaa_text: String = msaa_names[clampi(int(p["msaa_3d"]), 0, msaa_names.size() - 1)]
	var split_names: Array[String] = ["1 split", "2 splits", "4 splits", "4 splits"]
	var split_text: String = split_names[clampi(int(p["shadow_mode"]), 0, split_names.size() - 1)]
	var on_off := func(v: bool) -> String: return "On" if v else "Off"
	_graphics_summary_label.text = (
		"Render scale %d%%  ·  MSAA %s  ·  Shadows %d m / %s\nSSAO %s  ·  Glow %s  ·  SDFGI %s  ·  Volumetric Fog %s" % [
			roundi(float(p["render_scale"]) * 100.0),
			msaa_text,
			roundi(float(p["shadow_distance"])),
			split_text,
			on_off.call(bool(p["ssao_enabled"])),
			on_off.call(bool(p["glow_enabled"])),
			on_off.call(bool(p["sdfgi_enabled"])),
			on_off.call(bool(p["volumetric_fog_enabled"])),
		]
	)


func _refresh_audio_ui() -> void:
	if _master_volume_slider == null:
		return
	_refreshing_audio = true
	_master_volume_slider.set_value_no_signal(FlightSettings.master_volume)
	_motor_volume_slider.set_value_no_signal(FlightSettings.motor_volume)
	_master_volume_value.text = "%d%%" % roundi(FlightSettings.master_volume * 100.0)
	_motor_volume_value.text = "%d%%" % roundi(FlightSettings.motor_volume * 100.0)
	_mute_check.set_pressed_no_signal(FlightSettings.mute_audio)
	_refreshing_audio = false


func _refresh_preset_info() -> void:
	if _preset_info_label == null:
		return
	var idx: int = clampi(preset_index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	var p: Dictionary = QuadPhysics.DRONE_PRESETS[idx]
	var stats: Dictionary = FlightSettings.preset_stats(p)
	var infos: Array[String] = [
		str(p["tagline"]),
		"Thrust-to-weight %.2f  ·  Hover throttle %d%%  ·  %dS %d mAh" % [
			float(stats["twr"]),
			roundi(float(stats["hover_throttle"]) * 100.0),
			int(p["battery_cells"]),
			roundi(float(p["battery_capacity_mah"])),
		],
		"Motor spool %.0f ms up / %.0f ms down  ·  %d g AUW" % [
			float(p["spool_up"]) * 1000.0,
			float(p["spool_down"]) * 1000.0,
			roundi(float(p["mass"]) * 1000.0),
		],
	]
	_preset_info_label.text = "\n".join(infos)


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
	if _tab_pages.is_empty():
		return
	_current_tab = clampi(index, 0, _tab_pages.size() - 1)
	for i in _tab_pages.size():
		_tab_pages[i].visible = i == _current_tab
		_tabs[i].set_pressed_no_signal(i == _current_tab)
	if _current_tab == TAB_RATES:
		_refresh_rate_fields()
	elif _current_tab == TAB_INPUT:
		_update_live_channels()
	elif _current_tab == TAB_AUDIO:
		_refresh_audio_ui()
	elif _current_tab == TAB_GRAPHICS:
		_refresh_graphics_ui()


func _on_device_selected(index: int) -> void:
	if _refreshing_device or input_provider == null:
		return
	if index < 0 or index >= _device_entries.size():
		return
	var entry: Dictionary = _device_entries[index]
	input_provider.select_device(int(entry["id"]))
	_feedback_message = "Device selected: %s" % str(entry["name"])
	_feedback_color = UiStyle.COL_MUTED
	_refresh_input_ui()


func _on_auto_detect_pressed() -> void:
	if input_provider == null:
		return
	if not input_provider.has_hardware():
		_set_feedback("Connect and select a USB controller first.", UiStyle.COL_AMBER)
		return
	_set_feedback("")
	input_provider.request_calibration()


func _on_bind_pressed(channel: int) -> void:
	if input_provider == null:
		return
	if input_provider.binding_channel == channel:
		input_provider.cancel_bind()
		_set_feedback("")
		_update_live_channels()
		return
	var cfg: InputProvider.ChannelConfig = input_provider.get_working_channel(channel)
	if cfg != null and cfg.is_bound():
		input_provider.clear_channel(channel)
		_set_feedback("%s cleared." % InputProvider.CHANNEL_NAMES[channel], UiStyle.COL_MUTED)
		_update_live_channels()
		return
	_set_feedback("")
	if input_provider.start_bind(channel):
		input_provider.poll_binding()
	_update_live_channels()


func _on_invert_toggled(pressed: bool, channel: int) -> void:
	if _refreshing_channels or input_provider == null:
		return
	input_provider.set_channel_invert(channel, pressed)
	_update_live_channels()


func _on_save_pressed() -> void:
	if input_provider == null:
		return
	input_provider.save_changes()
	_set_feedback("Channel mapping saved.", UiStyle.COL_GREEN)
	_refresh_channel_rows()
	_update_live_channels()


func _on_discard_pressed() -> void:
	if input_provider == null:
		return
	input_provider.discard_changes()
	_set_feedback("Changes discarded.", UiStyle.COL_MUTED)
	_refresh_input_ui()


func _on_rate_type_pressed(type: int) -> void:
	if rates == null:
		return
	rates.rates_type = type
	_refresh_rate_fields()
	rates_changed.emit()


func _on_rate_slider_changed(value: float, axis: int, field: int) -> void:
	if _refreshing_rates or rates == null:
		return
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
	rates_changed.emit()


func _on_reset_rates_pressed() -> void:
	if rates == null:
		return
	rates.reset_current_profile()
	_refresh_rate_fields()
	rates_changed.emit()


func _on_preset_selected(index: int) -> void:
	preset_index = clampi(index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	_refresh_preset_info()
	preset_changed.emit(preset_index)


func _on_tilt_slider_changed(value: float) -> void:
	_set_camera_tilt(value)


func _on_graphics_tilt_changed(value: float) -> void:
	if _refreshing_graphics:
		return
	_set_camera_tilt(value)


func _set_camera_tilt(value: float) -> void:
	var clamped: float = clampf(value, 0.0, 60.0)
	camera_tilt_deg = clamped
	FlightSettings.camera_tilt_deg = clamped
	FlightSettings.save_to_disk()
	if _tilt_slider != null:
		_tilt_slider.set_value_no_signal(clamped)
		_tilt_value_label.text = "%d°" % roundi(clamped)
	if _graphics_tilt_slider != null:
		_graphics_tilt_slider.set_value_no_signal(clamped)
		_graphics_tilt_value_label.text = "%d°" % roundi(clamped)
	tilt_changed.emit(clamped)


# ---------------------------------------------------------------------------
# Graphics tab handlers
# ---------------------------------------------------------------------------

func _on_quality_selected(index: int) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_quality_preset(index)
	_refresh_graphics_summary()


func _on_window_mode_selected(index: int) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_window_mode(index)


func _on_vsync_toggled(pressed: bool) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_vsync(pressed)


func _on_fps_limit_selected(index: int) -> void:
	if _refreshing_graphics:
		return
	var limit: int = FlightSettings.FPS_LIMIT_OPTIONS[clampi(index, 0, FlightSettings.FPS_LIMIT_OPTIONS.size() - 1)]
	FlightSettings.update_fps_limit(limit)


func _on_fov_changed(value: float) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_camera_fov(value)
	_fov_value_label.text = "%d°" % roundi(FlightSettings.camera_fov_deg)


func _on_show_fps_toggled(pressed: bool) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_show_fps(pressed)


func _on_show_frame_time_toggled(pressed: bool) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_show_frame_time(pressed)


func _on_show_stick_overlay_toggled(pressed: bool) -> void:
	if _refreshing_graphics:
		return
	FlightSettings.update_show_stick_overlay(pressed)


func _on_master_volume_changed(value: float) -> void:
	if _refreshing_audio:
		return
	_master_volume_value.text = "%d%%" % roundi(clampf(value, 0.0, 1.0) * 100.0)
	FlightSettings.set_audio_settings(value, FlightSettings.motor_volume, FlightSettings.mute_audio)


func _on_motor_volume_changed(value: float) -> void:
	if _refreshing_audio:
		return
	_motor_volume_value.text = "%d%%" % roundi(clampf(value, 0.0, 1.0) * 100.0)
	FlightSettings.set_audio_settings(FlightSettings.master_volume, value, FlightSettings.mute_audio)


func _on_mute_toggled(pressed: bool) -> void:
	if _refreshing_audio:
		return
	FlightSettings.set_audio_settings(FlightSettings.master_volume, FlightSettings.motor_volume, pressed)


# ---------------------------------------------------------------------------
# InputProvider signal handlers
# ---------------------------------------------------------------------------

func _on_input_mode_changed(_effective_mode: int) -> void:
	_refresh_input_ui()


func _on_stick_mode_changed(_mode: int) -> void:
	_update_live_channels()


func _on_deadzone_changed(_value: float) -> void:
	_update_live_channels()


func _on_hardware_changed(_connected_count: int) -> void:
	_refresh_input_ui()


func _on_calibration_state_changed() -> void:
	_refresh_device_options()


func _on_calibration_finished(_applied: bool) -> void:
	_refresh_input_ui()


func _on_channel_config_changed() -> void:
	if not _built:
		return
	_refresh_channel_rows()


func _on_binding_state_changed() -> void:
	if not _built:
		return
	_refresh_channel_rows()
