class_name RateCurveGraph
extends Control
## Live preview of the active Betaflight rate curves for roll, pitch and yaw.

var rates: BetaflightRates

var _bg_style: StyleBoxFlat
var _mono: Font
var _axis_colors: Array[Color] = [UiStyle.COL_ROLL, UiStyle.COL_PITCH, UiStyle.COL_YAW]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, 94)
	_bg_style = UiStyle.make_box(Color(0.012, 0.028, 0.048, 0.80), Color(0.28, 0.55, 0.78, 0.22), 1, 6, Vector4.ZERO, false)
	_mono = UiStyle.font_mono()
	resized.connect(queue_redraw)


func set_rates(new_rates: BetaflightRates) -> void:
	rates = new_rates
	queue_redraw()


func refresh() -> void:
	queue_redraw()


func _draw() -> void:
	if _bg_style == null:
		return
	var full := Rect2(Vector2.ZERO, size)
	draw_style_box(_bg_style, full)

	if rates == null or size.x < 32.0 or size.y < 24.0:
		return

	var plot := Rect2(10.0, 12.0, size.x - 20.0, size.y - 22.0)
	var center_y: float = plot.position.y + plot.size.y * 0.5

	# Scale symmetric around zero; round the maximum to a clean 100 dps step.
	var max_rates: Vector3 = rates.get_max_rates_dps()
	var peak: float = maxf(max_rates.x, maxf(max_rates.y, max_rates.z))
	peak = maxf(100.0, ceilf(peak / 100.0) * 100.0)

	# Horizontal grid: -peak, -peak/2, 0, +peak/2, +peak.
	for i in range(5):
		var t: float = float(i) / 4.0
		var y: float = lerpf(plot.end.y, plot.position.y, t)
		var col := Color(0.40, 0.65, 0.88, 0.26 if i == 2 else 0.10)
		var width: float = 1.4 if i == 2 else 1.0
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), col, width)

	# Vertical grid: -1, -0.5, 0, +0.5, +1.
	for i in range(5):
		var t: float = float(i) / 4.0
		var x: float = lerpf(plot.position.x, plot.end.x, t)
		var col := Color(0.40, 0.65, 0.88, 0.22 if i == 2 else 0.09)
		var width: float = 1.3 if i == 2 else 1.0
		draw_line(Vector2(x, plot.position.y), Vector2(x, plot.end.y), col, width)

	# Sample and draw the three axes.
	var samples: int = 65
	for axis in BetaflightRates.AXIS_COUNT:
		var pts := PackedVector2Array()
		pts.resize(samples)
		for i in samples:
			var stick: float = -1.0 + 2.0 * float(i) / float(samples - 1)
			var dps: float = rates.rate_for_axis(axis, stick)
			var px: float = lerpf(plot.position.x, plot.end.x, float(i) / float(samples - 1))
			var py: float = center_y - clampf(dps / peak, -1.05, 1.05) * (plot.size.y * 0.5)
			pts[i] = Vector2(px, py)
		var color: Color = _axis_colors[axis]
		draw_polyline(pts, color, 2.1, true)

	# Corner captions.
	if _mono != null:
		var label_size: int = 10
		var top_text := "OUTPUT DPS"
		draw_string(_mono, Vector2(plot.position.x, 10.5), top_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.56, 0.70, 0.84, 0.9))
		var peak_text := "±%d" % int(peak)
		var tw: float = _mono.get_string_size(peak_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
		draw_string(_mono, Vector2(plot.end.x - tw, 10.5), peak_text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Color(0.72, 0.86, 0.96, 0.95))
