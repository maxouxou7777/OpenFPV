class_name FlightSettings
extends RefCounted
## Shared flight + audio settings persisted between runs and scenes.
## Input settings (device, channel mapping, calibration) are handled and
## persisted separately by InputProvider.
##
## Stored values:
##   * Betaflight rates (active curve + both rate profiles)
##   * Drone preset index and camera tilt
##   * Audio controls: master volume, motor volume and mute toggle
##
## Saved to `user://openfpv_flight.cfg`. Defaults match the original project
## values so a fresh install behaves exactly as before.

const CONFIG_PATH := "user://openfpv_flight.cfg"

static var rates: BetaflightRates = BetaflightRates.new()
static var preset_index: int = QuadPhysics.DronePreset.FREESTYLE_5
static var camera_tilt_deg: float = 25.0

static var master_volume: float = 0.80
static var motor_volume: float = 0.80
static var mute_audio: bool = false

static var _loaded: bool = false


static func _static_init() -> void:
	load_from_disk()


## Loads persisted settings once per process. Missing/old files keep defaults.
static func load_from_disk() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return

	if rates == null:
		rates = BetaflightRates.new()
	rates.rates_type = clampi(int(cfg.get_value("rates", "type", rates.rates_type)), 0, 1)
	rates.actual_center_rate = cfg.get_value("rates", "actual_center", rates.actual_center_rate)
	rates.actual_max_rate = cfg.get_value("rates", "actual_max", rates.actual_max_rate)
	rates.actual_expo = cfg.get_value("rates", "actual_expo", rates.actual_expo)
	rates.betaflight_rc_rate = cfg.get_value("rates", "bf_rc_rate", rates.betaflight_rc_rate)
	rates.betaflight_super_rate = cfg.get_value("rates", "bf_super_rate", rates.betaflight_super_rate)
	rates.betaflight_expo = cfg.get_value("rates", "bf_expo", rates.betaflight_expo)

	preset_index = clampi(int(cfg.get_value("flight", "preset_index", preset_index)), 0, QuadPhysics.DRONE_PRESETS.size() - 1)
	camera_tilt_deg = clampf(float(cfg.get_value("flight", "camera_tilt_deg", camera_tilt_deg)), 0.0, 60.0)

	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	motor_volume = clampf(float(cfg.get_value("audio", "motor_volume", motor_volume)), 0.0, 1.0)
	mute_audio = bool(cfg.get_value("audio", "mute", mute_audio))


static func save_to_disk() -> void:
	if rates == null:
		rates = BetaflightRates.new()
	var cfg := ConfigFile.new()
	cfg.set_value("rates", "type", rates.rates_type)
	cfg.set_value("rates", "actual_center", rates.actual_center_rate)
	cfg.set_value("rates", "actual_max", rates.actual_max_rate)
	cfg.set_value("rates", "actual_expo", rates.actual_expo)
	cfg.set_value("rates", "bf_rc_rate", rates.betaflight_rc_rate)
	cfg.set_value("rates", "bf_super_rate", rates.betaflight_super_rate)
	cfg.set_value("rates", "bf_expo", rates.betaflight_expo)

	cfg.set_value("flight", "preset_index", preset_index)
	cfg.set_value("flight", "camera_tilt_deg", camera_tilt_deg)

	cfg.set_value("audio", "master_volume", clampf(master_volume, 0.0, 1.0))
	cfg.set_value("audio", "motor_volume", clampf(motor_volume, 0.0, 1.0))
	cfg.set_value("audio", "mute", mute_audio)

	var err: Error = cfg.save(CONFIG_PATH)
	if err != OK:
		push_warning("FlightSettings: could not save flight settings (%s)." % error_string(err))


static func set_audio_settings(new_master: float, new_motor: float, muted: bool) -> void:
	master_volume = clampf(new_master, 0.0, 1.0)
	motor_volume = clampf(new_motor, 0.0, 1.0)
	mute_audio = muted
	save_to_disk()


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
