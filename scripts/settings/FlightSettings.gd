class_name FlightSettings
extends RefCounted
## Lightweight in-session settings shared between the Main Menu and the
## flight scene. Input settings (mode, deadzone, calibration) are persisted
## directly by InputProvider; these flight settings live in static storage so
## menu edits apply to the next flight without touching QuadPhysics defaults.

static var rates: BetaflightRates = BetaflightRates.new()
static var preset_index: int = QuadPhysics.DronePreset.FREESTYLE_5
static var camera_tilt_deg: float = 25.0


## Copies every rate-curve value from `src` into `dst`.
static func copy_rates(src: BetaflightRates, dst: BetaflightRates) -> void:
	if src == null or dst == null:
		return
	dst.rates_type = src.rates_type
	dst.actual_center_rate = src.actual_center_rate
	dst.actual_max_rate = src.actual_max_rate
	dst.actual_expo = src.actual_expo
	dst.betaflight_rc_rate = src.betaflight_rc_rate
	dst.betaflight_super_rate = src.betaflight_super_rate
	dst.betaflight_expo = src.betaflight_expo


## Stores the live quad's rates into the shared session settings.
static func sync_from_quad(quad: QuadPhysics) -> void:
	if quad == null:
		return
	if quad.rates != null:
		copy_rates(quad.rates, rates)
	preset_index = clampi(quad.preset_index, 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	camera_tilt_deg = clampf(quad.camera_tilt_deg, 0.0, 60.0)


## Applies the shared session settings to a freshly spawned flight quad.
static func apply_to_quad(quad: QuadPhysics) -> void:
	if quad == null:
		return
	if quad.rates == null:
		quad.rates = BetaflightRates.new()
	copy_rates(rates, quad.rates)
	quad.apply_drone_preset(preset_index)
	quad.set_camera_tilt(camera_tilt_deg)


## Hover throttle and thrust-to-weight for a preset dictionary (matches
## QuadPhysics without needing a physics body).
static func preset_stats(preset: Dictionary) -> Dictionary:
	var gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var mass: float = float(preset["mass"])
	var max_thrust_each: float = float(preset["max_thrust_each"])
	var weight: float = maxf(0.0001, mass * gravity)
	return {
		"hover_throttle": clampf(weight / maxf(0.0001, 4.0 * max_thrust_each), 0.0, 1.0),
		"twr": (4.0 * max_thrust_each) / weight,
	}
