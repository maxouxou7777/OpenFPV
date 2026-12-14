class_name MainMenu
extends Control
## Minimalist OpenFPV main menu: sage/slate gradient backdrop, bold title,
## three crisp rectangular buttons and a live 3D quad preview on the right.
## Settings opens a clean tabbed overlay (Input & Calibration, Rates, Drone
## Presets) and About lists project information and controls.

const FLIGHT_SCENE := "res://scenes/TestArena.tscn"

@onready var _background: ColorRect = $Background
@onready var _preview_container: SubViewportContainer = $PreviewContainer
@onready var _preview_viewport: SubViewport = $PreviewContainer/SubViewport
@onready var _preview: Node3D = $PreviewContainer/SubViewport/QuadPreview
@onready var _input_provider: InputProvider = $InputProvider

var _title_label: Label
var _fly_button: Button
var _settings_button: Button
var _about_button: Button

var _about_overlay: Control
var _settings_overlay: Control
var _settings_panel: SettingsPanel
var _wizard: AxisCalibrationWizard

var _ui_built: bool = false


func _ready() -> void:
	theme = UiStyle.get_theme()
	# The menu only needs InputProvider's persisted settings and calibration
	# helpers; disable live flight sampling/hotkeys while on the menu.
	_input_provider.set_process(false)
	_input_provider.set_process_input(false)
	_input_provider.set_process_unhandled_input(false)

	if _preview_viewport != null:
		_preview_viewport.transparent_bg = true
		_preview_viewport.own_world_3d = true

	_build_ui()
	_build_about_overlay()
	_build_settings_overlay()
	_create_wizard()
	FlightSettings.apply_graphics_settings(self)
	_ui_built = true


func _create_wizard() -> void:
	_wizard = AxisCalibrationWizard.new()
	_wizard.name = "AxisCalibrationWizard"
	add_child(_wizard)
	_wizard.setup(_input_provider)


# ---------------------------------------------------------------------------
# Main layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var left := VBoxContainer.new()
	left.name = "LeftContent"
	add_child(left)
	left.anchor_left = 0.0
	left.anchor_top = 0.0
	left.anchor_right = 0.5
	left.anchor_bottom = 1.0
	left.offset_left = 76.0
	left.offset_right = -20.0
	left.offset_top = 0.0
	left.offset_bottom = 0.0
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_title_label = Label.new()
	_title_label.name = "TitleLabel"
	_title_label.text = "OpenFPV"
	_title_label.add_theme_font_override("font", UiStyle.font_bold())
	_title_label.add_theme_font_size_override("font_size", 112)
	_title_label.add_theme_color_override("font_color", Color(0.98, 0.99, 0.97, 1.0))
	_title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.22))
	_title_label.add_theme_constant_override("shadow_offset_x", 0)
	_title_label.add_theme_constant_override("shadow_offset_y", 6)
	_title_label.add_theme_constant_override("shadow_outline_size", 2)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_title_label)

	var subtitle := UiStyle.make_label("Freestyle FPV Simulator", UiStyle.font_semi(), 22, Color(0.92, 0.96, 0.92, 0.82))
	subtitle.name = "SubtitleLabel"
	left.add_child(subtitle)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 46.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(gap)

	var buttons := VBoxContainer.new()
	buttons.name = "MenuButtons"
	buttons.add_theme_constant_override("separation", 14)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(buttons)

	_fly_button = _make_menu_button("Fly", "FlyButton")
	_fly_button.pressed.connect(_on_fly_pressed)
	buttons.add_child(_fly_button)

	_settings_button = _make_menu_button("Settings", "SettingsButton")
	_settings_button.pressed.connect(_on_settings_pressed)
	buttons.add_child(_settings_button)

	_about_button = _make_menu_button("About", "AboutButton")
	_about_button.pressed.connect(_on_about_pressed)
	buttons.add_child(_about_button)



func _make_menu_button(text: String, node_name: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.custom_minimum_size = Vector2(330.0, 66.0)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UiStyle.apply_rect_button(button, 28)
	# Give the label a little extra breathing room inside the rectangle.
	for state_name in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb: StyleBox = button.get_theme_stylebox(state_name)
		if sb is StyleBoxFlat:
			var flat := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
			flat.content_margin_left = 26.0
			flat.content_margin_right = 26.0
			button.add_theme_stylebox_override(state_name, flat)
	return button


# ---------------------------------------------------------------------------
# About overlay
# ---------------------------------------------------------------------------

func _build_about_overlay() -> void:
	_about_overlay = Control.new()
	_about_overlay.name = "AboutOverlay"
	_about_overlay.visible = false
	_about_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_about_overlay)
	_about_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.045, 0.060, 0.065, 0.72)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_about_overlay.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_about_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.name = "AboutPanel"
	panel.custom_minimum_size = Vector2(800.0, 0.0)
	panel.add_theme_stylebox_override("panel", UiStyle.make_box(UiStyle.COL_BG_SOLID, UiStyle.COL_BORDER_STRONG, 1, 6, Vector4(34, 28, 34, 26), true))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := UiStyle.ui_label("About OpenFPV", 36, UiStyle.COL_TEXT, true)
	vbox.add_child(title)
	var subtitle := UiStyle.ui_label("A clean, open-source FPV drone simulator built with Godot 4.8.", 19, UiStyle.COL_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(subtitle)

	vbox.add_child(_make_separator())

	var body := UiStyle.ui_label(
		"Practice freestyle flight over a natural daytime field with no race timer and no gate clutter. "
		+ "The quad runs a 240 Hz Jolt physics model with four independently spooled motors, air-mode mixing, "
		+ "Betaflight Actual and classic rate curves, and a simulated LiPo pack. "
		+ "Four drone presets and an adjustable camera tilt let you change how the aircraft feels.",
		17, UiStyle.COL_TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(body)

	vbox.add_child(UiStyle.ui_label("Controls", 22, UiStyle.COL_ACCENT_BRIGHT, true))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)
	var controls: Array = [
		["Q", "Arm / disarm the quadcopter"],
		["R", "Reset to the launch pad"],
		["W A S D", "Left gimbal (throttle / yaw in Mode 2)"],
		["Arrow keys", "Right gimbal (pitch / roll in Mode 2)"],
		["Right mouse + move", "Steer the right stick in keyboard fallback"],
		["Q / R / T", "Arm / reset / flip over in keyboard fallback"],
		["H", "Show / hide the OSD"],
		["C", "Auto-detect Sticks"],
		["Tab", "Open settings during flight"],
		["Esc", "Pause menu / close overlays"],
	]
	for entry in controls:
		var key_label := UiStyle.ui_label(entry[0], 16, UiStyle.COL_ACCENT, true)
		key_label.custom_minimum_size = Vector2(190.0, 0.0)
		grid.add_child(key_label)
		var desc_label := UiStyle.ui_label(entry[1], 16, UiStyle.COL_TEXT)
		grid.add_child(desc_label)

	var tip := UiStyle.ui_label("No radio? The keyboard + mouse fallback is selected automatically. In Settings, choose a USB controller, bind the Throttle/Roll/Pitch/Yaw and switch rows (ARM, Reset, Turtle Mode), then press Save.", 15, UiStyle.COL_DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(tip)

	var buttons_row := HBoxContainer.new()
	vbox.add_child(buttons_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons_row.add_child(spacer)
	var close_button := Button.new()
	close_button.name = "AboutCloseButton"
	close_button.text = "Close"
	close_button.custom_minimum_size = Vector2(140.0, 44.0)
	UiStyle.apply_rect_button(close_button, 18)
	close_button.pressed.connect(_close_about)
	buttons_row.add_child(close_button)


# ---------------------------------------------------------------------------
# Settings overlay
# ---------------------------------------------------------------------------

func _build_settings_overlay() -> void:
	_settings_overlay = Control.new()
	_settings_overlay.name = "SettingsOverlay"
	_settings_overlay.visible = false
	_settings_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_settings_overlay)
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.045, 0.060, 0.065, 0.72)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_overlay.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_overlay.add_child(center)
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
	header.add_theme_constant_override("separation", 12)
	vbox.add_child(header)

	var title := UiStyle.ui_label("Settings", 34, UiStyle.COL_TEXT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var close_button := Button.new()
	close_button.name = "SettingsCloseButton"
	close_button.text = "Close"
	close_button.custom_minimum_size = Vector2(116.0, 40.0)
	UiStyle.apply_rect_button(close_button, 17)
	close_button.pressed.connect(_close_settings)
	header.add_child(close_button)

	vbox.add_child(_make_separator())

	_settings_panel = SettingsPanel.new()
	_settings_panel.name = "SettingsPanel"
	vbox.add_child(_settings_panel)
	_settings_panel.setup(
		_input_provider,
		FlightSettings.rates,
		FlightSettings.preset_index,
		FlightSettings.camera_tilt_deg
	)
	_settings_panel.rates_changed.connect(_on_settings_rates_changed)
	_settings_panel.preset_changed.connect(_on_settings_preset_changed)
	_settings_panel.tilt_changed.connect(_on_settings_tilt_changed)

	var footer := UiStyle.ui_label("Input channel changes are saved explicitly with Save.", 14, UiStyle.COL_DIM)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(footer)


func _make_separator() -> ColorRect:
	var sep := ColorRect.new()
	sep.color = Color(0.86, 0.91, 0.87, 0.16)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _on_fly_pressed() -> void:
	if _input_provider != null and _input_provider.calibration_active:
		_input_provider.cancel_calibration()
	get_tree().change_scene_to_file(FLIGHT_SCENE)


func _on_settings_pressed() -> void:
	_close_about()
	_settings_overlay.visible = true
	if _settings_panel != null:
		_settings_panel.refresh_all()
		_settings_panel.show_tab(SettingsPanel.TAB_INPUT)


func _on_about_pressed() -> void:
	_settings_overlay.visible = false
	_about_overlay.visible = true


func _close_about() -> void:
	if _about_overlay != null:
		_about_overlay.visible = false


func _close_settings() -> void:
	if _input_provider != null:
		if _input_provider.calibration_active:
			_input_provider.cancel_calibration()
		if _input_provider.binding_channel >= 0:
			_input_provider.cancel_bind()
		if _input_provider.has_unsaved_changes():
			_input_provider.discard_changes()
	if _settings_overlay != null:
		_settings_overlay.visible = false


func _on_settings_rates_changed() -> void:
	FlightSettings.save_to_disk()


func _on_settings_preset_changed(index: int) -> void:
	FlightSettings.preset_index = clampi(index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	FlightSettings.save_to_disk()


func _on_settings_tilt_changed(degrees: float) -> void:
	FlightSettings.camera_tilt_deg = clampf(degrees, 0.0, 60.0)
	FlightSettings.save_to_disk()


func _unhandled_input(event: InputEvent) -> void:
	if not _ui_built:
		return
	if _input_provider != null and _input_provider.calibration_active:
		return
	if event.is_action_pressed("ui_cancel"):
		if _about_overlay.visible:
			_close_about()
			get_viewport().set_input_as_handled()
		elif _settings_overlay.visible:
			_close_settings()
			get_viewport().set_input_as_handled()
