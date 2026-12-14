class_name FlightSettings
extends RefCounted
## Shared flight + audio + graphics settings persisted between runs and scenes.
## Input settings (device, channel mapping, calibration) are handled and
## persisted separately by InputProvider.
##
## Stored values:
##   * Betaflight rates (active curve + both rate profiles)
##   * Drone preset index and camera tilt
##   * Audio controls: master volume, motor volume and mute toggle
##   * Graphics & Display: quality preset, window mode, V-Sync, FPS limit,
##     FPV FOV, camera tilt and OSD telemetry toggles
##
## Saved to `user://openfpv_flight.cfg`. Defaults match the original project
## values so a fresh install behaves exactly as before.

const CONFIG_PATH := "user://openfpv_flight.cfg"

enum QualityPreset {
	LOW = 0,
	MEDIUM = 1,
	HIGH = 2,
}

enum WindowModeSetting {
	WINDOWED = 0,
	BORDERLESS_FULLSCREEN = 1,
	FULLSCREEN = 2,
}

const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High"]
const WINDOW_MODE_NAMES: Array[String] = ["Windowed", "Borderless Fullscreen", "Fullscreen"]
const FPS_LIMIT_OPTIONS: Array[int] = [0, 60, 120, 144, 240]
const FPS_LIMIT_NAMES: Array[String] = ["Uncapped", "60", "120", "144", "240"]

const FOV_MIN_DEG := 85.0
const FOV_MAX_DEG := 130.0

## Quality presets control render scale, MSAA 3D, directional shadow quality
## and environment effects (SSAO / glow / SDFGI / volumetric fog presence).
const QUALITY_PROFILES: Array[Dictionary] = [
	{
		"name": "Low",
		"render_scale": 0.75,
		"msaa_3d": 0,
		"shadow_atlas_size": 1024,
		"shadow_mode": 0,
		"shadow_distance": 65.0,
		"shadow_split_1": 0.10,
		"shadow_split_2": 0.30,
		"shadow_split_3": 0.60,
		"ssao_enabled": false,
		"ssao_intensity": 0.5,
		"glow_enabled": false,
		"sdfgi_enabled": false,
		"volumetric_fog_enabled": false,
		"fog_enabled": true,
		"fog_density": 0.0007,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_hdr_threshold": 1.2,
	},
	{
		"name": "Medium",
		"render_scale": 0.90,
		"msaa_3d": 1,
		"shadow_atlas_size": 2048,
		"shadow_mode": 1,
		"shadow_distance": 120.0,
		"shadow_split_1": 0.12,
		"shadow_split_2": 0.35,
		"shadow_split_3": 0.65,
		"ssao_enabled": true,
		"ssao_intensity": 0.55,
		"glow_enabled": false,
		"sdfgi_enabled": false,
		"volumetric_fog_enabled": false,
		"fog_enabled": true,
		"fog_density": 0.0011,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_hdr_threshold": 1.2,
	},
	{
		"name": "High",
		"render_scale": 1.0,
		"msaa_3d": 2,
		"shadow_atlas_size": 4096,
		"shadow_mode": 2,
		"shadow_distance": 180.0,
		"shadow_split_1": 0.08,
		"shadow_split_2": 0.22,
		"shadow_split_3": 0.5,
		"ssao_enabled": true,
		"ssao_intensity": 0.85,
		"glow_enabled": false,
		"sdfgi_enabled": false,
		"volumetric_fog_enabled": false,
		"fog_enabled": true,
		"fog_density": 0.0014,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_hdr_threshold": 1.2,
	},
]

static var rates: BetaflightRates = BetaflightRates.new()
static var preset_index: int = QuadPhysics.DronePreset.FREESTYLE_5
static var camera_tilt_deg: float = 25.0

static var master_volume: float = 0.80
static var motor_volume: float = 0.80
static var mute_audio: bool = false

static var quality_preset: int = QualityPreset.HIGH
static var window_mode: int = WindowModeSetting.WINDOWED
static var vsync_enabled: bool = true
static var fps_limit: int = 0
static var camera_fov_deg: float = 100.0
static var show_fps_counter: bool = false
static var show_frame_time: bool = false
static var show_stick_overlay: bool = true

static var _loaded: bool = false


static func _static_init() -> void:
	load_from_disk()


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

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

	quality_preset = clampi(int(cfg.get_value("graphics", "quality_preset", quality_preset)), 0, QUALITY_PROFILES.size() - 1)
	window_mode = clampi(int(cfg.get_value("graphics", "window_mode", window_mode)), 0, WINDOW_MODE_NAMES.size() - 1)
	vsync_enabled = bool(cfg.get_value("graphics", "vsync", vsync_enabled))
	var loaded_fps: int = int(cfg.get_value("graphics", "fps_limit", fps_limit))
	fps_limit = loaded_fps if FPS_LIMIT_OPTIONS.has(loaded_fps) else 0
	camera_fov_deg = clampf(float(cfg.get_value("graphics", "camera_fov_deg", camera_fov_deg)), FOV_MIN_DEG, FOV_MAX_DEG)
	show_fps_counter = bool(cfg.get_value("graphics", "show_fps_counter", show_fps_counter))
	show_frame_time = bool(cfg.get_value("graphics", "show_frame_time", show_frame_time))
	show_stick_overlay = bool(cfg.get_value("graphics", "show_stick_overlay", show_stick_overlay))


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

	cfg.set_value("graphics", "quality_preset", quality_preset)
	cfg.set_value("graphics", "window_mode", window_mode)
	cfg.set_value("graphics", "vsync", vsync_enabled)
	cfg.set_value("graphics", "fps_limit", fps_limit)
	cfg.set_value("graphics", "camera_fov_deg", clampf(camera_fov_deg, FOV_MIN_DEG, FOV_MAX_DEG))
	cfg.set_value("graphics", "show_fps_counter", show_fps_counter)
	cfg.set_value("graphics", "show_frame_time", show_frame_time)
	cfg.set_value("graphics", "show_stick_overlay", show_stick_overlay)

	var err: Error = cfg.save(CONFIG_PATH)
	if err != OK:
		push_warning("FlightSettings: could not save flight settings (%s)." % error_string(err))


# ---------------------------------------------------------------------------
# Settings update helpers (persist automatically)
# ---------------------------------------------------------------------------

static func set_audio_settings(new_master: float, new_motor: float, muted: bool) -> void:
	master_volume = clampf(new_master, 0.0, 1.0)
	motor_volume = clampf(new_motor, 0.0, 1.0)
	mute_audio = muted
	save_to_disk()


static func quality_profile(index: int = -1) -> Dictionary:
	var idx: int = quality_preset if index < 0 else index
	return QUALITY_PROFILES[clampi(idx, 0, QUALITY_PROFILES.size() - 1)]


static func update_quality_preset(index: int) -> void:
	quality_preset = clampi(index, 0, QUALITY_PROFILES.size() - 1)
	save_to_disk()
	apply_graphics_settings()


static func update_window_mode(mode: int) -> void:
	window_mode = clampi(mode, 0, WINDOW_MODE_NAMES.size() - 1)
	save_to_disk()
	apply_display_settings()


static func update_vsync(enabled: bool) -> void:
	vsync_enabled = enabled
	save_to_disk()
	apply_display_settings()


static func update_fps_limit(limit: int) -> void:
	fps_limit = limit if FPS_LIMIT_OPTIONS.has(limit) else 0
	save_to_disk()
	apply_display_settings()


static func update_camera_fov(degrees: float) -> void:
	camera_fov_deg = clampf(degrees, FOV_MIN_DEG, FOV_MAX_DEG)
	save_to_disk()
	apply_graphics_settings()


static func update_show_fps(enabled: bool) -> void:
	show_fps_counter = enabled
	save_to_disk()


static func update_show_frame_time(enabled: bool) -> void:
	show_frame_time = enabled
	save_to_disk()


static func update_show_stick_overlay(enabled: bool) -> void:
	show_stick_overlay = enabled
	save_to_disk()


# ---------------------------------------------------------------------------
# Live application (window/display, quality, FOV)
# ---------------------------------------------------------------------------

static func apply_display_settings() -> void:
	Engine.max_fps = maxi(0, fps_limit)
	match window_mode:
		WindowModeSetting.BORDERLESS_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		WindowModeSetting.FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED)


## Applies quality, environment, sun shadow, render scale and camera FOV live.
## Pass a scene root when calling right after scene construction; otherwise
## the current scene (or all root scenes in custom test trees) is updated.
static func apply_graphics_settings(scene_root: Node = null) -> void:
	apply_display_settings()

	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var profile: Dictionary = quality_profile()

	var root_viewport: Viewport = tree.root
	if root_viewport != null:
		root_viewport.scaling_3d_scale = float(profile["render_scale"])
		root_viewport.msaa_3d = clampi(int(profile["msaa_3d"]), 0, 3)
	RenderingServer.directional_shadow_atlas_set_size(int(profile["shadow_atlas_size"]), true)

	if scene_root != null:
		_apply_graphics_to_tree(scene_root)
	elif tree.current_scene != null:
		_apply_graphics_to_tree(tree.current_scene)
	else:
		for child in tree.root.get_children():
			_apply_graphics_to_tree(child)


static func _apply_graphics_to_tree(node: Node) -> void:
	if node is WorldEnvironment:
		var we := node as WorldEnvironment
		if we.name == "WorldEnvironment" and we.environment != null:
			_apply_environment_quality(we.environment)
	elif node is DirectionalLight3D:
		if node.name == "Sun":
			_apply_sun_quality(node as DirectionalLight3D)
	elif node is Camera3D:
		if node.name == "FPVCamera":
			(node as Camera3D).fov = camera_fov_deg
	for child in node.get_children():
		_apply_graphics_to_tree(child)


static func _apply_environment_quality(env: Environment) -> void:
	var p: Dictionary = quality_profile()
	env.ssao_enabled = bool(p["ssao_enabled"])
	if p.has("ssao_intensity"):
		env.ssao_intensity = float(p["ssao_intensity"])
	env.glow_enabled = bool(p["glow_enabled"])
	if env.glow_enabled:
		env.glow_intensity = float(p.get("glow_intensity", 0.10))
		env.glow_bloom = float(p.get("glow_bloom", 0.01))
		env.glow_hdr_threshold = float(p.get("glow_hdr_threshold", 1.15))
	env.sdfgi_enabled = bool(p["sdfgi_enabled"])
	env.volumetric_fog_enabled = bool(p["volumetric_fog_enabled"])
	if env.volumetric_fog_enabled and p.has("volumetric_fog_density"):
		env.volumetric_fog_density = float(p["volumetric_fog_density"])
	env.fog_enabled = bool(p["fog_enabled"])
	env.fog_density = float(p["fog_density"])


static func _apply_sun_quality(sun: DirectionalLight3D) -> void:
	var p: Dictionary = quality_profile()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = int(p["shadow_mode"])
	sun.directional_shadow_max_distance = float(p["shadow_distance"])
	sun.directional_shadow_split_1 = float(p["shadow_split_1"])
	sun.directional_shadow_split_2 = float(p["shadow_split_2"])
	sun.directional_shadow_split_3 = float(p["shadow_split_3"])


# ---------------------------------------------------------------------------
# Flight settings
# ---------------------------------------------------------------------------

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
