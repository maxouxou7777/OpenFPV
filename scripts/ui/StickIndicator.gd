class_name StickIndicator
extends Control
## Compact, minimal white gimbal overlay used by the flight HUD.
## Draws a thin crosshair and a white dot; no filled panels or neon colors.

var value: Vector2 = Vector2.ZERO
var title: String = ""

var _accent: Color = UiStyle.COL_OSD
var _title_font: Font
var _compact: bool = true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(88, 88)
	_title_font = UiStyle.font_semi()
	_accent = UiStyle.COL_OSD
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


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	custom_minimum_size = Vector2(88, 88) if compact else Vector2(132, 140)
	queue_redraw()


func _draw() -> void:
	if _title_font == null:
		_title_font = UiStyle.font_semi()

	var top: float = 16.0 if not title.is_empty() else 4.0
	var box := Rect2(3.0, top, size.x - 6.0, size.y - top - 3.0)
	var inner: Rect2 = box.grow(-10.0)
	if inner.size.x <= 4.0 or inner.size.y <= 4.0:
		return
	var center: Vector2 = inner.get_center()

	var shadow := Color(0.0, 0.0, 0.0, 0.55)
	var line_col := Color(0.97, 0.99, 0.96, 0.62)

	# Subtle circular boundary with dark shadow for readability outdoors.
	draw_arc(center, inner.size.x * 0.5, 0.0, TAU, 40, shadow, 3.0, true)
	draw_arc(center, inner.size.x * 0.5, 0.0, TAU, 40, Color(0.97, 0.99, 0.96, 0.42), 1.4, true)

	# Crosshair.
	draw_line(Vector2(center.x, inner.position.y), Vector2(center.x, inner.end.y), shadow, 2.6)
	draw_line(Vector2(inner.position.x, center.y), Vector2(inner.end.x, center.y), shadow, 2.6)
	draw_line(Vector2(center.x, inner.position.y), Vector2(center.x, inner.end.y), line_col, 1.2)
	draw_line(Vector2(inner.position.x, center.y), Vector2(inner.end.x, center.y), line_col, 1.2)
	draw_circle(center, 1.6, Color(0.97, 0.99, 0.96, 0.55))

	# Stick position dot.
	var dot_pos: Vector2 = center + Vector2(value.x, -value.y) * inner.size * 0.5
	draw_circle(dot_pos, 5.4, shadow)
	draw_circle(dot_pos, 4.2, _accent)

	if not title.is_empty() and _title_font != null:
		var font_size: int = 13
		var text_size: Vector2 = _title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline := Vector2((size.x - text_size.x) * 0.5, 12.5)
		draw_string(_title_font, baseline + Vector2(1.0, 1.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.0, 0.0, 0.0, 0.65))
		draw_string(_title_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.97, 0.99, 0.96, 0.86))
