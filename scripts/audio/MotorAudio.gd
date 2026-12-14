class_name MotorAudio
extends AudioStreamPlayer
## Procedural motor + propeller audio synthesis for OpenFPV.
##
## Uses a Godot 4.8 AudioStreamGenerator and synthesizes four motor voices
## (one per physical motor), a low-mid body tone, filtered airflow/prop-wash
## noise and blade-slap modulation. It only reads telemetry from QuadPhysics,
## so the 240 Hz flight model, Betaflight rates and input system are untouched.
##
## Acoustic character comes from ACOUSTIC_PROFILES (one per drone preset):
##   * Tiny Whoop 65  -> high, crisp, quick spool, light body
##   * Cinewhoop 3"   -> mid-high, moderate body / ducted wash
##   * Freestyle 5"   -> balanced mid snarl with good low-mid punch
##   * Long Range 7"  -> low, heavy thump, darker filter, slower spool
##
## Mix controls (FlightSettings.master_volume / motor_volume / mute_audio)
## are read live every frame.

const MIX_RATE := 22050.0
const BUFFER_LENGTH := 0.14
const TWO_PI := TAU

## Clear, inspectable acoustic profile per drone size/preset.
## Keys:
##   name / frame_class      : human-readable identity
##   base_fundamental_hz     : idle/slow-spin fundamental in Hz
##   pitch_range_hz          : additional Hz at full motor output
##   lowpass_hz              : final one-pole low-pass cutoff (body darkness)
##   harmonic_balance        : Vector3(fundamental, upper harmonics, low-mid body)
##   blade_slap_amount       : 0..1 blade-slap / vortex pulse intensity
##   turbulence_amount       : 0..1 prop-wash / airflow noise amount
##   motor_gain              : motor mix level for this size
##   master_gain             : acoustic profile trim
##   spool_attack / release  : audio response time constants (seconds)
##   detune_hz               : per-motor pitch spread from motor differential
##   blade_mod_hz            : blade-slap modulation frequency relative to fundamental
const ACOUSTIC_PROFILES: Array[Dictionary] = [
	{
		"name": "Micro / Tiny Whoop",
		"frame_class": "micro",
		"base_fundamental_hz": 430.0,
		"pitch_range_hz": 1150.0,
		"lowpass_hz": 4800.0,
		"harmonic_balance": Vector3(0.55, 0.34, 0.12),
		"blade_slap_amount": 0.18,
		"turbulence_amount": 0.11,
		"motor_gain": 0.46,
		"master_gain": 0.78,
		"spool_attack": 0.032,
		"spool_release": 0.048,
		"detune_hz": 18.0,
		"blade_mod_hz": 0.52,
	},
	{
		"name": "Cinewhoop 3.5-inch",
		"frame_class": "cinewhoop_3_5",
		"base_fundamental_hz": 300.0,
		"pitch_range_hz": 680.0,
		"lowpass_hz": 3500.0,
		"harmonic_balance": Vector3(0.55, 0.27, 0.28),
		"blade_slap_amount": 0.29,
		"turbulence_amount": 0.19,
		"motor_gain": 0.54,
		"master_gain": 0.82,
		"spool_attack": 0.042,
		"spool_release": 0.062,
		"detune_hz": 14.0,
		"blade_mod_hz": 0.48,
	},
	{
		"name": "Freestyle 5-inch",
		"frame_class": "freestyle_5",
		"base_fundamental_hz": 165.0,
		"pitch_range_hz": 430.0,
		"lowpass_hz": 2300.0,
		"harmonic_balance": Vector3(0.56, 0.21, 0.48),
		"blade_slap_amount": 0.43,
		"turbulence_amount": 0.27,
		"motor_gain": 0.63,
		"master_gain": 0.86,
		"spool_attack": 0.055,
		"spool_release": 0.082,
		"detune_hz": 10.0,
		"blade_mod_hz": 0.43,
	},
	{
		"name": "Long Range 7-inch",
		"frame_class": "long_range_7",
		"base_fundamental_hz": 102.0,
		"pitch_range_hz": 265.0,
		"lowpass_hz": 1450.0,
		"harmonic_balance": Vector3(0.54, 0.14, 0.72),
		"blade_slap_amount": 0.53,
		"turbulence_amount": 0.32,
		"motor_gain": 0.70,
		"master_gain": 0.90,
		"spool_attack": 0.080,
		"spool_release": 0.120,
		"detune_hz": 6.0,
		"blade_mod_hz": 0.38,
	},
]

## Optional explicit hook for setup from TestArena.
@export var quad_path: NodePath = NodePath("../Quad")

var quad: QuadPhysics = null

var _playback: AudioStreamGeneratorPlayback = null
var _profile_index: int = QuadPhysics.DronePreset.FREESTYLE_5
var _profile: Dictionary = ACOUSTIC_PROFILES[QuadPhysics.DronePreset.FREESTYLE_5]

# Smoothed synthesis state.
var _envelope: float = 0.0
var _smoothed_motor: float = 0.0
var _smoothed_maneuver: float = 0.0
var _smoothed_descent: float = 0.0
var _current_freq: float = 165.0
var _effective_gain: float = 0.0
var _is_active: bool = false

# Oscillator / filter state.
var _motor_phases: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _harm_phase: float = 0.0
var _body_phase: float = 0.0
var _slap_phase: float = 0.0
var _lp_left: float = 0.0
var _lp_right: float = 0.0
var _wash_lp: float = 0.0
var _noise_state: int = 0x1234567


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if quad == null:
		quad = get_node_or_null(quad_path) as QuadPhysics
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = BUFFER_LENGTH
	stream = generator
	# Headless test runs have no real audio device; keep the generator stream
	# assigned and state updates working without starting a dummy playback.
	if DisplayServer.get_name() != "headless":
		play()
		_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	if quad != null:
		apply_profile(quad.preset_index)


## Called by TestArena once all nodes are ready.
func setup(quad_node: QuadPhysics) -> void:
	quad = quad_node
	if quad != null:
		apply_profile(quad.preset_index)


func _exit_tree() -> void:
	stop()
	_playback = null
	stream = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_playback = null
		stream = null


static func acoustic_profile_for_preset(preset_index: int) -> Dictionary:
	return ACOUSTIC_PROFILES[clampi(preset_index, 0, ACOUSTIC_PROFILES.size() - 1)]


func apply_profile(preset_index: int) -> void:
	_profile_index = clampi(preset_index, 0, ACOUSTIC_PROFILES.size() - 1)
	_profile = ACOUSTIC_PROFILES[_profile_index]


func set_drone_preset(preset_index: int) -> void:
	apply_profile(preset_index)


func get_profile() -> Dictionary:
	return _profile


func get_profile_index() -> int:
	return _profile_index


func get_current_frequency_hz() -> float:
	return _current_freq


func get_audio_debug_state() -> Dictionary:
	return {
		"profile_index": _profile_index,
		"profile_name": str(_profile.get("name", "")),
		"envelope": _envelope,
		"smoothed_motor": _smoothed_motor,
		"current_frequency_hz": _current_freq,
		"effective_gain": _effective_gain,
		"active": _is_active,
		"muted": FlightSettings.mute_audio,
		"master_volume": FlightSettings.master_volume,
		"motor_volume": FlightSettings.motor_volume,
		"has_playback": _playback != null,
	}


func _process(delta: float) -> void:
	if quad == null:
		quad = get_node_or_null(quad_path) as QuadPhysics
	if _playback == null and is_playing():
		_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	if quad == null:
		return

	if quad.preset_index != _profile_index:
		apply_profile(quad.preset_index)

	var paused: bool = get_tree() != null and get_tree().paused
	var telemetry: Dictionary = quad.get_audio_telemetry()
	var armed: bool = bool(telemetry["armed"]) and not paused
	var motors: PackedFloat32Array = telemetry["motors"]
	var velocity: Vector3 = telemetry["velocity"]
	var angular_velocity: Vector3 = telemetry["angular_velocity"]
	var basis: Basis = telemetry["basis"]
	var local_omega: Vector3 = basis.inverse() * angular_velocity

	var avg_motor: float = 0.0
	for i in mini(4, motors.size()):
		avg_motor += motors[i]
	avg_motor /= 4.0

	var master: float = clampf(FlightSettings.master_volume, 0.0, 1.0)
	var motor_vol: float = clampf(FlightSettings.motor_volume, 0.0, 1.0)
	var muted: bool = FlightSettings.mute_audio
	var volumes_ok: bool = not muted and master > 0.0001 and motor_vol > 0.0001

	var attack: float = float(_profile["spool_attack"])
	var release: float = float(_profile["spool_release"])
	var env_target: float = 1.0 if (armed and volumes_ok) else 0.0
	var env_tau: float = attack if env_target > _envelope else (release * 1.35)
	var env_k: float = 1.0 - exp(-delta / maxf(0.005, env_tau))
	_envelope = lerpf(_envelope, env_target, env_k)
	if env_target <= 0.0 and _envelope < 0.002:
		_envelope = 0.0
	if env_target > 0.995 and _envelope > 0.995:
		_envelope = 1.0

	# Smooth motor state slightly to match the profile's perceived spool.
	var motor_target: float = clampf(avg_motor, 0.0, 1.0) if armed else 0.0
	var motor_tau: float = attack if motor_target > _smoothed_motor else release
	var motor_k: float = 1.0 - exp(-delta / maxf(0.008, motor_tau))
	_smoothed_motor = lerpf(_smoothed_motor, motor_target, motor_k)

	# Flight-state energy: fast descent and sharp maneuvers drive slap/wash.
	var descent: float = clampf(-velocity.y / 8.0, 0.0, 1.0) if armed else 0.0
	var maneuver: float = clampf(local_omega.length() / 5.0, 0.0, 1.0) if armed else 0.0
	var flight_k: float = 1.0 - exp(-delta / 0.09)
	_smoothed_descent = lerpf(_smoothed_descent, descent, flight_k)
	_smoothed_maneuver = lerpf(_smoothed_maneuver, maneuver, flight_k)

	var base_freq: float = float(_profile["base_fundamental_hz"])
	var pitch_range: float = float(_profile["pitch_range_hz"])
	_current_freq = base_freq + pitch_range * pow(maxf(0.0, _smoothed_motor), 0.78)
	_effective_gain = float(_profile["motor_gain"]) * float(_profile["master_gain"]) * master * motor_vol * (0.0 if muted else 1.0)
	_is_active = _envelope > 0.002 and _effective_gain > 0.0001
	_fill_frames(delta, armed, motors, avg_motor, local_omega)


# ---------------------------------------------------------------------------
# Synthesis
# ---------------------------------------------------------------------------

func _fill_frames(delta: float, armed: bool, motors: PackedFloat32Array, avg_motor: float, local_omega: Vector3) -> void:
	if _playback == null:
		return
	var frames: int = _playback.get_frames_available()
	if frames <= 0:
		return

	# When completely silent, push zeros and keep CPU usage negligible.
	if not _is_active:
		var zero := Vector2.ZERO
		for i in frames:
			_playback.push_frame(zero)
		return

	var sr: float = MIX_RATE
	var two_pi_over_sr: float = TWO_PI / sr
	var profile: Dictionary = _profile
	var hb: Vector3 = profile["harmonic_balance"]
	var lowpass_hz: float = float(profile["lowpass_hz"])
	var lp_coeff: float = clampf(1.0 - exp(-TWO_PI * lowpass_hz / sr), 0.001, 0.99)
	var wash_lp_coeff: float = clampf(1.0 - exp(-TWO_PI * (260.0 + 420.0 * _smoothed_motor) / sr), 0.001, 0.95)

	# Per-motor frequencies and amplitudes from individual motor outputs.
	var m0: float = motors[0] if motors.size() > 0 else 0.0
	var m1: float = motors[1] if motors.size() > 1 else 0.0
	var m2: float = motors[2] if motors.size() > 2 else 0.0
	var m3: float = motors[3] if motors.size() > 3 else 0.0
	var detune: float = float(profile["detune_hz"])

	# Motor order: FR, FL, RL, RR.
	var motor_vals: Array[float] = [m0, m1, m2, m3]
	# Subtle direction-dependent pitch spread during yaw/roll/pitch inputs.
	var roll_diff: float = ((m0 + m3) - (m1 + m2)) * 0.25
	var pitch_diff: float = ((m0 + m1) - (m2 + m3)) * 0.25
	var yaw_diff: float = ((m0 + m2) - (m1 + m3)) * 0.25
	var diff_freq_shift: float = _current_freq * (roll_diff * 0.055 + pitch_diff * 0.040 + yaw_diff * 0.085)

	var increments: Array[float] = []
	var motor_gains: Array[float] = []
	var motor_left: Array[float] = []
	var motor_right: Array[float] = []
	var direction_bias: Array[float] = [-1.0, 1.0, 1.0, -1.0]
	for i in 4:
		var mv: float = clampf(motor_vals[i], 0.0, 1.0)
		var f_i: float = _current_freq + (mv - avg_motor) * detune * 3.2 + diff_freq_shift * 0.08 * direction_bias[i]
		f_i = clampf(f_i, 35.0, 5200.0)
		increments.append(f_i * two_pi_over_sr)
		# Idle motors still contribute a quiet hum once armed.
		motor_gains.append(0.16 + 0.84 * pow(mv, 0.72))
		# Subtle stereo placement: FR/RL right-biased, FL/RR left-biased.
		var left_w: float = 0.56 if i == 1 or i == 2 else 0.36
		var right_w: float = 0.56 if i == 0 or i == 3 else 0.36
		motor_left.append(left_w)
		motor_right.append(right_w)

	var harm_inc: float = _current_freq * two_pi_over_sr
	var body_inc: float = _current_freq * 0.5 * two_pi_over_sr
	var blade_mod_hz: float = float(profile["blade_mod_hz"])
	var slap_inc: float = _current_freq * blade_mod_hz * two_pi_over_sr

	var motor_level: float = clampf(0.16 + 0.84 * pow(_smoothed_motor, 0.72), 0.0, 1.0)
	var harmonic_upper: float = hb.y * (0.75 + 0.25 * _smoothed_maneuver)
	var low_mid: float = hb.z
	var fundamental: float = hb.x

	var descent: float = _smoothed_descent
	var maneuver: float = _smoothed_maneuver
	var flight_load: float = clampf(0.32 + 0.68 * maxf(descent, maneuver * 0.85), 0.0, 1.0)
	var slap_amp: float = float(profile["blade_slap_amount"]) * flight_load
	var turb_amp: float = float(profile["turbulence_amount"]) * (0.28 + 0.72 * _smoothed_motor) * (0.55 + 0.55 * maneuver + 0.45 * descent)

	var envelope: float = _envelope
	var gain: float = _effective_gain * envelope * motor_level
	var lp_l: float = _lp_left
	var lp_r: float = _lp_right
	var wash: float = _wash_lp
	var noise_state: int = _noise_state
	var phase0: float = _motor_phases[0]
	var phase1: float = _motor_phases[1]
	var phase2: float = _motor_phases[2]
	var phase3: float = _motor_phases[3]
	var hphase: float = _harm_phase
	var bphase: float = _body_phase
	var sphase: float = _slap_phase
	var inc0: float = increments[0]
	var inc1: float = increments[1]
	var inc2: float = increments[2]
	var inc3: float = increments[3]
	var g0: float = motor_gains[0]
	var g1: float = motor_gains[1]
	var g2: float = motor_gains[2]
	var g3: float = motor_gains[3]
	var l0: float = motor_left[0]
	var l1: float = motor_left[1]
	var l2: float = motor_left[2]
	var l3: float = motor_left[3]
	var r0: float = motor_right[0]
	var r1: float = motor_right[1]
	var r2: float = motor_right[2]
	var r3: float = motor_right[3]

	for i in frames:
		# Per-motor fundamentals (4 spinners).
		var s0: float = sin(phase0) * g0
		var s1: float = sin(phase1) * g1
		var s2: float = sin(phase2) * g2
		var s3: float = sin(phase3) * g3
		phase0 += inc0
		phase1 += inc1
		phase2 += inc2
		phase3 += inc3

		var fund_left: float = s0 * l0 + s1 * l1 + s2 * l2 + s3 * l3
		var fund_right: float = s0 * r0 + s1 * r1 + s2 * r2 + s3 * r3

		# Shared harmonic partials + low-mid body/subharmonic.
		var sh: float = sin(hphase)
		var sh2: float = sin(hphase * 2.0)
		var sh3: float = sin(hphase * 3.0)
		hphase += harm_inc
		if hphase > TWO_PI:
			hphase -= TWO_PI
		var body: float = sin(bphase)
		bphase += body_inc
		if bphase > TWO_PI:
			bphase -= TWO_PI

		# Blade-slap pulse: sharper positive half-wave plus falling/maneuver load.
		var slap_wave: float = sin(sphase)
		var slap_pulse: float = slap_wave * absf(slap_wave)
		sphase += slap_inc
		if sphase > TWO_PI:
			sphase -= TWO_PI

		# Lightweight white noise (xorshift/LGC) for prop wash and blade noise.
		noise_state = (noise_state * 1103515245 + 12345) & 0x7fffffff
		var white: float = float(noise_state) / 1073741824.0 - 1.0
		wash += (white - wash) * wash_lp_coeff
		var high_noise: float = white - wash

		var tone_l: float = (fund_left * 0.25) * fundamental + (sh + sh2 * 0.45 + sh3 * 0.22) * harmonic_upper * 0.22 + body * low_mid * 0.26
		var tone_r: float = (fund_right * 0.25) * fundamental + (sh * 0.94 + sh2 * 0.40 + sh3 * 0.18) * harmonic_upper * 0.22 + body * low_mid * 0.26

		# Subtle amplitude ripple from blade passing.
		var ripple: float = 1.0 + slap_pulse * slap_amp * 0.16
		tone_l *= ripple
		tone_r *= ripple

		var wash_sig: float = wash * turb_amp * 0.55 + high_noise * slap_amp * (0.10 + 0.28 * maxf(slap_pulse, 0.0)) * (0.45 + 0.55 * _smoothed_motor)
		var raw_l: float = tone_l + wash_sig + high_noise * slap_amp * 0.05
		var raw_r: float = tone_r + wash_sig * 0.92 - high_noise * slap_amp * 0.05

		# Final one-pole low-pass gives each frame size its dark/heavy vs crisp tone.
		lp_l += (raw_l - lp_l) * lp_coeff
		lp_r += (raw_r - lp_r) * lp_coeff

		var out_l: float = tanh(lp_l * gain * 1.65) * 0.72
		var out_r: float = tanh(lp_r * gain * 1.65) * 0.72
		_playback.push_frame(Vector2(out_l, out_r))

	_motor_phases[0] = phase0
	_motor_phases[1] = phase1
	_motor_phases[2] = phase2
	_motor_phases[3] = phase3
	_harm_phase = hphase
	_body_phase = bphase
	_slap_phase = sphase
	_lp_left = lp_l
	_lp_right = lp_r
	_wash_lp = wash
	_noise_state = noise_state
