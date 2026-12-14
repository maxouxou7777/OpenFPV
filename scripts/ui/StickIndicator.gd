class_name StickIndicator
extends Control
## Compact top-down gimbal visual used by the OSD stick dock.
## Draws a gridded square with a glowing dot at the current stick position.

var value: Vector2 = Vector2.ZERO
var title: String = "STICK"

var _accent: Color = UiStyle.COL_ACCENT
var _title_font: Font
var _bg_style: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(132, 134)
	_title_font = UiStyle.font_mono()
	_bg_style = UiStyle.make_box(Color(0.015, 0.035, 0.06, 0.82), Color(0.30, 0.62, 0.88, 0.22), 1, 8, Vector4.ZERO, false)
	resized.connect(queue_redraw)


func set_value(new_value: Vector2) -> void:
	var clamped: Vector2 = new_value.clamp(Vector2(-1.0, -1.0), Vector2(1.0, 1.0))
	if clamped.distance_squared_to(value) > 0.000001:
		value = clamped
		queue_redraw()


func set_title(new_title: String) -> void:
	if title == new_title:
		return
	title = new_title
	queue_redraw()


func set_accent(color: Color) -> void:
	if _accent == color:
		return
	_accent = color
	queue_redraw()


func _draw() -> void:
	if _title_font == null:
		_title_font = UiStyle.font_mono()
	if _bg_style == null:
		return

	var box := Rect2(2.0, 18.0, size.x - 4.0, size.y - 20.0)
	draw_style_box(_bg_style, box)

	# Safe margin keeps the dot fully inside the frame at full deflection.
	var inner: Rect2 = box.grow(-12.0)
	var center: Vector2 = inner.get_center()

	# Subtle quarter grid + brighter center axes.
	var grid_color := Color(0.45, 0.70, 0.92, 0.09)
	for i in range(1, 4):
		if i == 2:
			continue
		var t: float = float(i) / 4.0
		var gx: float = lerpf(inner.position.x, inner.end.x, t)
		var gy: float = lerpf(inner.position.y, inner.end.y, t)
		draw_line(Vector2(gx, inner.position.y), Vector2(gx, inner.end.y), grid_color, 1.0)
		draw_line(Vector2(inner.position.x, gy), Vector2(inner.end.x, gy), grid_color, 1.0)

	var axis_color := Color(0.50, 0.78, 1.0, 0.28)
	draw_line(Vector2(center.x, inner.position.y), Vector2(center.x, inner.end.y), axis_color, 1.0)
	draw_line(Vector2(inner.position.x, center.y), Vector2(inner.end.x, center.y), axis_color, 1.0)
	draw_circle(center, 2.5, Color(0.50, 0.78, 1.0, 0.35))

	# Corner ticks for a precise instrument feel.
	var tick_color := Color(0.45, 0.75, 1.0, 0.40)
	var tick_len: float = 6.0
	for corner in [inner.position, Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), inner.end]:
		var sx: float = 1.0 if corner.x <= center.x else -1.0
		var sy: float = 1.0 if corner.y <= center.y else -1.0
		draw_line(corner, corner + Vector2(tick_len * sx, 0.0), tick_color, 1.5)
		draw_line(corner, corner + Vector2(0.0, tick_len * sy), tick_color, 1.5)

	# Stick dot with soft glow.
	var dot_pos: Vector2 = center + Vector2(value.x, -value.y) * inner.size * 0.5
	draw_circle(dot_pos, 12.0, Color(_accent.r, _accent.g, _accent.b, 0.10))
	draw_circle(dot_pos, 8.5, Color(_accent.r, _accent.g, _accent.b, 0.20))
	draw_circle(dot_pos, 5.5, Color(_accent.r, _accent.g, _accent.b, 0.95))
	draw_circle(dot_pos, 2.4, Color(0.97, 0.99, 1.0, 1.0))

	# Title above the box.
	if _title_font != null:
		var font_size: int = 11
		var text_size: Vector2 = _title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline := Vector2((size.x - text_size.x) * 0.5, 12.5)
		draw_string(_title_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.64, 0.78, 0.90, 1.0))
