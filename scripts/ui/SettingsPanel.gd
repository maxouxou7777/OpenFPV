class_name SettingsPanel
extends VBoxContainer
## Reusable, clean tabbed settings panel shared by the Main Menu overlay and
## the in-flight pause menu. Tabs: Input & Calibration, Rates, Drone Presets.
##
## It edits an InputProvider, a BetaflightRates instance and a drone preset /
## camera tilt pair, emitting signals so the host can apply/save changes.

signal rates_changed
signal preset_changed(preset_index: int)
signal tilt_changed(degrees: float)

const TAB_INPUT := 0
const TAB_RATES := 1
const TAB_DRONE := 2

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
var _source_button: Button
var _source_detail_label: Label
var _source_summary_label: Label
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
var _preset_info_label: Label
var _tilt_slider: HSlider
var _tilt_value_label: Label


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
	_refresh_stick_mode_ui()
	_refresh_deadzone_ui()
	_refresh_rate_fields()
	_refresh_drone_ui()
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
	input_provider.calibration_finished.connect(_on_calibration_finished)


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
	var tab_names: Array[String] = ["Input & Calibration", "Rates", "Drone Presets"]
	for i in 3:
		var button := Button.new()
		button.name = "Tab%d" % i
		button.text = tab_names[i]
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0.0, 40.0)
		UiStyle.make_segment_button(button, 16)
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

	var pages: Array[VBoxContainer] = [
		_build_input_tab(),
		_build_rates_tab(),
		_build_drone_tab(),
	]
	for page in pages:
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(page)
		_tab_pages.append(page)

	_show_tab(TAB_INPUT)


func _build_input_tab() -> VBoxContainer:
	var vbox := VBoxContainer.new()
	vbox.name = "InputTab"
	vbox.add_theme_constant_override("separation", 10)

	var intro := UiStyle.ui_label("Configure your radio, gamepad or the built-in keyboard + mouse fallback.", 16, UiStyle.COL_MUTED)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(intro)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(Color(0.075, 0.095, 0.105, 0.70), Color(0.86, 0.91, 0.87, 0.14), 1, 4, Vector4(18, 16, 18, 16)))
	vbox.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)

	# Input source.
	var source_row := HBoxContainer.new()
	source_row.add_theme_constant_override("separation", 12)
	rows.add_child(source_row)
	var source_title := UiStyle.ui_label("Input source", 17, UiStyle.COL_TEXT)
	source_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source_row.add_child(source_title)
	_source_button = Button.new()
	_source_button.custom_minimum_size = Vector2(230.0, 34.0)
	_source_button.tooltip_text = "Switch between USB HID / gamepad and the keyboard + mouse fallback (F2)"
	_source_button.pressed.connect(_on_source_button_pressed)
	source_row.add_child(_source_button)

	_source_detail_label = UiStyle.ui_label("", 14, UiStyle.COL_MUTED)
	_source_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_source_detail_label)

	# Stick mode.
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 12)
	rows.add_child(mode_row)
	var mode_title := UiStyle.ui_label("Stick mode", 17, UiStyle.COL_TEXT)
	mode_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(mode_title)
	_stick_mode_button = Button.new()
	_stick_mode_button.custom_minimum_size = Vector2(230.0, 34.0)
	_stick_mode_button.tooltip_text = "Mode 2: throttle on left stick. Mode 1: throttle on right stick."
	_stick_mode_button.pressed.connect(_on_stick_mode_button_pressed)
	mode_row.add_child(_stick_mode_button)

	# Deadzone.
	var dz_head := HBoxContainer.new()
	rows.add_child(dz_head)
	var dz_title := UiStyle.ui_label("Stick deadzone", 17, UiStyle.COL_TEXT)
	dz_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dz_head.add_child(dz_title)
	_deadzone_value_label = UiStyle.ui_label("0.05", 16, UiStyle.COL_ACCENT_BRIGHT, true)
	dz_head.add_child(_deadzone_value_label)

	_deadzone_slider = HSlider.new()
	_deadzone_slider.min_value = 0.0
	_deadzone_slider.max_value = 0.25
	_deadzone_slider.step = 0.01
	_deadzone_slider.focus_mode = Control.FOCUS_NONE
	_deadzone_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deadzone_slider.tooltip_text = "Stick deadzone around center (full deflection still reaches 100%)."
	_deadzone_slider.value_changed.connect(_on_deadzone_slider_changed)
	rows.add_child(_deadzone_slider)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 2.0)
	rows.add_child(spacer)

	var calibrate_button := Button.new()
	calibrate_button.text = "Calibrate Axes..."
	calibrate_button.custom_minimum_size = Vector2(0.0, 42.0)
	calibrate_button.tooltip_text = "Open the guided HID axis calibration wizard"
	UiStyle.apply_primary_button(calibrate_button)
	calibrate_button.pressed.connect(_on_calibrate_pressed)
	rows.add_child(calibrate_button)

	_source_summary_label = UiStyle.ui_label("", 15, UiStyle.COL_MUTED)
	_source_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_source_summary_label)

	return vbox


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


# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_input_ui() -> void:
	if input_provider == null or _source_button == null:
		return
	var hw: bool = input_provider.is_using_hardware()
	if hw:
		_source_button.text = "USB HID"
		_source_detail_label.text = "Connected: %s" % input_provider.get_active_device_name()
		_source_summary_label.text = "Active source: %s" % input_provider.get_effective_source_summary()
	else:
		_source_button.text = "Keyboard + Mouse"
		if input_provider.has_hardware():
			_source_detail_label.text = "Fallback selected · %d USB controller(s) available. Click to switch." % input_provider.get_connected_device_count()
		else:
			_source_detail_label.text = "No USB controller detected · keyboard + mouse fallback is active."
		_source_summary_label.text = "Keyboard fallback: WASD moves the left gimbal, arrow keys move the right gimbal, hold right mouse button to steer the right stick."


func _refresh_stick_mode_ui() -> void:
	if input_provider == null or _stick_mode_button == null:
		return
	var mode: int = input_provider.stick_mode
	_stick_mode_button.text = "Mode %d" % mode


func _refresh_deadzone_ui() -> void:
	if input_provider == null or _deadzone_slider == null:
		return
	_deadzone_slider.set_value_no_signal(input_provider.deadzone)
	_deadzone_value_label.text = "%.2f" % input_provider.deadzone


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
	_refresh_preset_info()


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
	camera_tilt_deg = clampf(value, 0.0, 60.0)
	_tilt_value_label.text = "%d°" % roundi(camera_tilt_deg)
	tilt_changed.emit(camera_tilt_deg)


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


func _on_calibration_finished(_applied: bool) -> void:
	_refresh_input_ui()
