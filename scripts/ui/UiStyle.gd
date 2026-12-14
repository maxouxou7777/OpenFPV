class_name UiStyle
extends RefCounted
## Shared clean, matte visual language for the Main Menu, Settings overlay,
## calibration wizard and OSD. Built in code; fonts are bundled OFL fonts.

# Palette --------------------------------------------------------------------
# Matte dark-slate panels, soft sage accents and crisp off-white text.
const COL_BG := Color(0.095, 0.120, 0.132, 0.94)
const COL_BG_SOLID := Color(0.115, 0.140, 0.150, 0.985)
const COL_PANEL_HOVER := Color(0.155, 0.185, 0.190, 0.98)
const COL_BORDER := Color(0.86, 0.91, 0.87, 0.24)
const COL_BORDER_STRONG := Color(0.93, 0.96, 0.93, 0.46)
const COL_TEXT := Color(0.95, 0.97, 0.94, 1.0)
const COL_MUTED := Color(0.72, 0.80, 0.75, 1.0)
const COL_DIM := Color(0.52, 0.60, 0.56, 1.0)
const COL_ACCENT := Color(0.64, 0.77, 0.67, 1.0)
const COL_ACCENT_BRIGHT := Color(0.84, 0.93, 0.86, 1.0)
const COL_GREEN := Color(0.71, 0.87, 0.72, 1.0)
const COL_AMBER := Color(0.93, 0.80, 0.54, 1.0)
const COL_RED := Color(0.93, 0.55, 0.50, 1.0)
const COL_MAGENTA := Color(0.86, 0.66, 0.78, 1.0)
const COL_ROLL := Color(0.63, 0.82, 0.89, 1.0)
const COL_PITCH := Color(0.93, 0.80, 0.54, 1.0)
const COL_YAW := Color(0.88, 0.68, 0.76, 1.0)
const COL_OSD := Color(0.98, 0.99, 0.96, 1.0)
const COL_OSD_OUTLINE := Color(0.02, 0.03, 0.03, 0.92)

const FONT_MEDIUM_PATH := "res://assets/fonts/Rajdhani-Medium.ttf"
const FONT_SEMIBOLD_PATH := "res://assets/fonts/Rajdhani-SemiBold.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/Rajdhani-Bold.ttf"
const FONT_MONO_PATH := "res://assets/fonts/ShareTechMono-Regular.ttf"

static var _fonts: Dictionary = {}
static var _theme: Theme = null


# Fonts ----------------------------------------------------------------------

static func _get_font(key: String, path: String) -> Font:
	if not _fonts.has(key):
		var f: Font = null
		if ResourceLoader.exists(path):
			f = load(path) as Font
		if f == null:
			f = ThemeDB.fallback_font
		_fonts[key] = f
	return _fonts[key]


static func font_medium() -> Font:
	return _get_font("medium", FONT_MEDIUM_PATH)


static func font_semi() -> Font:
	return _get_font("semi", FONT_SEMIBOLD_PATH)


static func font_bold() -> Font:
	return _get_font("bold", FONT_BOLD_PATH)


static func font_mono() -> Font:
	return _get_font("mono", FONT_MONO_PATH)


# Style boxes ----------------------------------------------------------------

## pad order = left, top, right, bottom.
static func make_box(bg: Color, border: Color, border_width: int = 1, radius: int = 4, pad: Vector4 = Vector4(10, 5, 10, 5), shadow: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_right = pad.z
	sb.content_margin_bottom = pad.w
	sb.anti_aliasing = true
	if shadow:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.34)
		sb.shadow_size = 14
		sb.shadow_offset = Vector2(0, 5)
	return sb


static func hud_panel_box(pad: Vector4 = Vector4(14, 10, 14, 10), alpha: float = 0.94, radius: int = 6, shadow: bool = true) -> StyleBoxFlat:
	var bg := Color(COL_BG.r, COL_BG.g, COL_BG.b, alpha)
	return make_box(bg, COL_BORDER, 1, radius, pad, shadow)


static func popup_panel_box() -> StyleBoxFlat:
	return make_box(COL_BG_SOLID, COL_BORDER_STRONG, 1, 4, Vector4(6, 6, 6, 6), true)


## Clean dark matte rectangular button with a crisp white border.
static func apply_rect_button(button: Button, font_size: int = 20) -> void:
	var pad := Vector4(20, 12, 20, 12)
	var normal := make_box(Color(0.095, 0.120, 0.132, 0.94), Color(0.97, 0.98, 0.96, 0.95), 2, 2, pad)
	var hover := make_box(Color(0.165, 0.200, 0.205, 0.98), Color(1.0, 1.0, 1.0, 1.0), 2, 2, pad)
	var pressed := make_box(Color(0.070, 0.090, 0.100, 0.98), Color(0.84, 0.93, 0.86, 1.0), 2, 2, pad)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("disabled", make_box(Color(0.08, 0.10, 0.11, 0.7), Color(0.6, 0.65, 0.62, 0.4), 2, 2, pad))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_override("font", font_semi())
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", Color(0.97, 0.98, 0.96))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", COL_ACCENT_BRIGHT)
	button.add_theme_color_override("font_focus_color", Color(0.97, 0.98, 0.96))
	button.add_theme_color_override("font_disabled_color", COL_DIM)
	button.focus_mode = Control.FOCUS_NONE


# Theme ----------------------------------------------------------------------

static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font_medium()
	t.default_font_size = 15

	# -- Labels -----
	t.set_color("font_color", "Label", COL_TEXT)
	t.set_font("font", "Label", font_medium())
	t.set_font_size("font_size", "Label", 15)

	# -- Buttons / OptionButton -----
	var btn_pad := Vector4(12, 6, 12, 6)
	var btn_normal := make_box(Color(0.115, 0.140, 0.150, 0.95), Color(0.86, 0.91, 0.87, 0.28), 1, 4, btn_pad)
	var btn_hover := make_box(Color(0.165, 0.200, 0.205, 0.98), Color(0.86, 0.91, 0.87, 0.66), 1, 4, btn_pad)
	var btn_pressed := make_box(Color(0.24, 0.31, 0.27, 0.98), COL_ACCENT_BRIGHT, 1, 4, btn_pad)
	var btn_disabled := make_box(Color(0.08, 0.10, 0.11, 0.65), Color(0.4, 0.45, 0.42, 0.22), 1, 4, btn_pad)
	var empty := StyleBoxEmpty.new()

	for type_name in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type_name, btn_normal)
		t.set_stylebox("hover", type_name, btn_hover)
		t.set_stylebox("pressed", type_name, btn_pressed)
		t.set_stylebox("hover_pressed", type_name, btn_pressed)
		t.set_stylebox("disabled", type_name, btn_disabled)
		t.set_stylebox("focus", type_name, empty)
		t.set_font("font", type_name, font_semi())
		t.set_font_size("font_size", type_name, 15)
		t.set_color("font_color", type_name, COL_TEXT)
		t.set_color("font_hover_color", type_name, Color.WHITE)
		t.set_color("font_pressed_color", type_name, COL_ACCENT_BRIGHT)
		t.set_color("font_hover_pressed_color", type_name, Color.WHITE)
		t.set_color("font_focus_color", type_name, COL_TEXT)
		t.set_color("font_disabled_color", type_name, COL_DIM)

	# -- PopupMenu (OptionButton dropdowns) -----
	t.set_stylebox("panel", "PopupMenu", popup_panel_box())
	t.set_stylebox("hover", "PopupMenu", make_box(Color(0.20, 0.26, 0.23, 0.98), COL_ACCENT, 1, 3, Vector4(6, 4, 6, 4)))
	t.set_font("font", "PopupMenu", font_semi())
	t.set_font_size("font_size", "PopupMenu", 15)
	t.set_color("font_color", "PopupMenu", COL_TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", COL_DIM)
	t.set_constant("v_separation", "PopupMenu", 6)

	# -- HSlider -----
	var slider_bg := StyleBoxFlat.new()
	slider_bg.bg_color = Color(0.20, 0.25, 0.24, 1.0)
	slider_bg.set_corner_radius_all(3)
	slider_bg.content_margin_top = 3.0
	slider_bg.content_margin_bottom = 3.0
	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = Color(0.55, 0.68, 0.58, 1.0)
	slider_fill.set_corner_radius_all(3)
	slider_fill.content_margin_top = 3.0
	slider_fill.content_margin_bottom = 3.0
	var slider_fill_hi := StyleBoxFlat.new()
	slider_fill_hi.bg_color = COL_ACCENT_BRIGHT
	slider_fill_hi.set_corner_radius_all(3)
	slider_fill_hi.content_margin_top = 3.0
	slider_fill_hi.content_margin_bottom = 3.0
	t.set_stylebox("slider", "HSlider", slider_bg)
	t.set_stylebox("grabber_area", "HSlider", slider_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", slider_fill_hi)
	t.set_icon("grabber", "HSlider", _make_grabber_icon(COL_ACCENT_BRIGHT, 14))
	t.set_icon("grabber_highlight", "HSlider", _make_grabber_icon(Color.WHITE, 16))
	t.set_icon("grabber_disabled", "HSlider", _make_grabber_icon(COL_DIM, 14))
	t.set_constant("center_grabber", "HSlider", 0)

	# -- ScrollBar -----
	var scroll_bg := StyleBoxFlat.new()
	scroll_bg.bg_color = Color(0.09, 0.11, 0.12, 0.6)
	scroll_bg.set_corner_radius_all(3)
	var scroll_grab := StyleBoxFlat.new()
	scroll_grab.bg_color = Color(0.45, 0.56, 0.48, 0.8)
	scroll_grab.set_corner_radius_all(3)
	t.set_stylebox("scroll", "VScrollBar", scroll_bg)
	t.set_stylebox("grabber", "VScrollBar", scroll_grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", scroll_grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", scroll_grab)

	_theme = t
	return _theme


static func _make_grabber_icon(fill: Color, diameter: int) -> ImageTexture:
	var d: int = maxi(8, diameter)
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var c := Vector2((d - 1) * 0.5, (d - 1) * 0.5)
	var r_out: float = d * 0.5
	var r_ring: float = d * 0.5 - 1.5
	var r_in: float = d * 0.5 - 3.5
	for y in d:
		for x in d:
			var dist: float = Vector2(x, y).distance_to(c)
			var a_out: float = clampf(r_out - dist, 0.0, 1.0)
			var a_ring: float = clampf(r_ring - dist, 0.0, 1.0)
			var a_in: float = clampf(r_in - dist, 0.0, 1.0)
			var col := Color(0.04, 0.06, 0.06, a_out)
			if a_ring > 0.0:
				col = Color(0.94, 0.96, 0.93, a_ring)
			if a_in > 0.0:
				col = Color(fill.r, fill.g, fill.b, a_in)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


# Widget helpers -------------------------------------------------------------

static func make_label(text: String, font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func mono_label(text: String, size: int, color: Color) -> Label:
	return make_label(text, font_mono(), size, color)


static func ui_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	return make_label(text, font_bold() if bold else font_semi(), size, color)


## White OSD text with a crisp dark outline so it reads on any background
## without any panel or box behind it.
static func make_osd_label(text: String, size: int, font: Font = null) -> Label:
	var l := make_label(text, font if font != null else font_mono(), size, COL_OSD)
	l.add_theme_color_override("font_outline_color", COL_OSD_OUTLINE)
	l.add_theme_constant_override("outline_size", maxi(4, int(round(size * 0.28))))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Styles a button as a compact, keyboard-focus-free primary action.
static func apply_primary_button(button: Button) -> void:
	var pad := Vector4(14, 8, 14, 8)
	button.add_theme_stylebox_override("normal", make_box(Color(0.29, 0.39, 0.32, 0.96), Color(0.84, 0.93, 0.86, 0.72), 1, 4, pad))
	button.add_theme_stylebox_override("hover", make_box(Color(0.36, 0.48, 0.39, 1.0), COL_ACCENT_BRIGHT, 1, 4, pad))
	button.add_theme_stylebox_override("pressed", make_box(Color(0.22, 0.30, 0.25, 1.0), COL_ACCENT, 1, 4, pad))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_override("font", font_semi())
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", Color(0.96, 0.98, 0.95))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", COL_ACCENT_BRIGHT)
	button.focus_mode = Control.FOCUS_NONE


## Styles a toggle button used in segmented controls (tabs, rate type, ...).
static func make_segment_button(button: Button, font_size: int = 14) -> void:
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	var pad := Vector4(10, 6, 10, 6)
	var normal := make_box(Color(0.10, 0.125, 0.135, 0.92), Color(0.86, 0.91, 0.87, 0.22), 1, 4, pad)
	var hover := make_box(Color(0.16, 0.195, 0.20, 0.96), Color(0.86, 0.91, 0.87, 0.58), 1, 4, pad)
	var pressed := make_box(Color(0.27, 0.36, 0.30, 0.98), COL_ACCENT_BRIGHT, 1, 4, pad)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_override("font", font_semi())
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", COL_MUTED)
	button.add_theme_color_override("font_hover_color", COL_TEXT)
	button.add_theme_color_override("font_pressed_color", COL_ACCENT_BRIGHT)
	button.add_theme_color_override("font_hover_pressed_color", Color.WHITE)


## Styles a subtle text button ("Reset", small actions).
static func apply_small_button(button: Button, font_size: int = 12) -> void:
	var pad := Vector4(10, 4, 10, 4)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("normal", make_box(Color(0.10, 0.125, 0.135, 0.72), Color(0.86, 0.91, 0.87, 0.24), 1, 4, pad))
	button.add_theme_stylebox_override("hover", make_box(Color(0.16, 0.195, 0.20, 0.95), COL_ACCENT, 1, 4, pad))
	button.add_theme_stylebox_override("pressed", make_box(Color(0.24, 0.32, 0.27, 0.96), COL_ACCENT, 1, 4, pad))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_override("font", font_semi())
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", COL_MUTED)
	button.add_theme_color_override("font_hover_color", COL_ACCENT_BRIGHT)
	button.add_theme_color_override("font_pressed_color", COL_ACCENT_BRIGHT)


## Styles the collapsible Tuning header.
static func apply_header_button(button: Button) -> void:
	var pad := Vector4(12, 8, 12, 8)
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_stylebox_override("normal", make_box(Color(0.11, 0.14, 0.15, 0.95), COL_BORDER, 1, 5, pad))
	button.add_theme_stylebox_override("hover", make_box(Color(0.16, 0.20, 0.21, 0.98), COL_ACCENT, 1, 5, pad))
	button.add_theme_stylebox_override("pressed", make_box(Color(0.14, 0.18, 0.19, 0.98), COL_ACCENT, 1, 5, pad))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_font_override("font", font_bold())
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", COL_ACCENT_BRIGHT)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", COL_ACCENT_BRIGHT)
