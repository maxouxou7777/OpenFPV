class_name BetaflightRates
extends RefCounted
## Betaflight rate-curve implementation.
##
## Converts normalized stick inputs in [-1, 1] into angular-velocity setpoints
## in degrees per second for roll, pitch and yaw. Both curves implemented here
## mirror the formulas in Betaflight's `src/main/fc/rc.c`:
##
##   * ACTUAL      -> applyActualRates()
##   * BETAFLIGHT  -> applyBetaflightRates()
##
## Both profiles are stored independently, so switching the active curve in the
## Tuning panel never destroys the settings of the other curve.

enum RatesType {
	ACTUAL = 0,
	BETAFLIGHT = 1,
}

enum Axis {
	ROLL = 0,
	PITCH = 1,
	YAW = 2,
}

const AXIS_COUNT := 3

## Betaflight's default per-axis setpoint limit. The raw curves themselves are
## left unclamped (matching the configurator read-outs); consumers can use this
## constant if they want to reproduce the firmware's final rate limiting.
const DEFAULT_RATE_LIMIT_DPS := 1998.0

## Increment applied to RC Rate above 2.0 in Betaflight rates (rc.c).
const RC_RATE_INCREMENTAL := 14.54

# ---------------------------------------------------------------------------
# Active curve and per-curve settings.
# Values are the numbers shown in Betaflight Configurator.
# ---------------------------------------------------------------------------

var rates_type: int = RatesType.ACTUAL

# Betaflight "Actual" rates:
#   center rate * 10 = center sensitivity in deg/s
#   max rate    * 10 = full-stick rate in deg/s
#   expo             = 0.0 .. 1.0
var actual_center_rate: Vector3 = Vector3(7.0, 7.0, 7.0)
var actual_max_rate: Vector3 = Vector3(67.0, 67.0, 67.0)
var actual_expo: Vector3 = Vector3.ZERO

# Classic "Betaflight" rates:
#   rc rate     = 0.00 .. 2.55 (200 dps per 1.0, with the > 2.0 increment)
#   super rate  = 0.00 .. 1.00 (exponential-ish full-stick boost)
#   expo        = 0.0 .. 1.0
var betaflight_rc_rate: Vector3 = Vector3(1.0, 1.0, 1.0)
var betaflight_super_rate: Vector3 = Vector3(0.7, 0.7, 0.7)
var betaflight_expo: Vector3 = Vector3.ZERO


# ---------------------------------------------------------------------------
# Pure formulas
# ---------------------------------------------------------------------------

## Betaflight "Actual" rates. Returns target angular velocity in deg/s.
##
## C reference (applyActualRates):
##   expof = |x| * (x^5 * expo + x * (1 - expo))
##   centerSensitivity = rcRate * 10
##   stickMovement     = max(0, maxRate * 10 - centerSensitivity)
##   rate              = x * centerSensitivity + stickMovement * expof
##
## `center_rate` and `max_rate` are the configurator values (e.g. 7.0 / 67.0).
static func apply_actual_rates(stick: float, center_rate: float, max_rate: float, expo: float) -> float:
	var x: float = clampf(stick, -1.0, 1.0)
	if is_zero_approx(x):
		return 0.0

	var e: float = clampf(expo, 0.0, 1.0)
	var ax: float = absf(x)
	var x2: float = x * ax                               # sign(x) * |x|^2
	var x6: float = x * ax * ax * ax * ax * ax           # sign(x) * |x|^6
	# |x| * (sign(x)|x|^5 * expo + x * (1 - expo))
	var shaped: float = x6 * e + x2 * (1.0 - e)

	var center_sensitivity: float = maxf(0.0, center_rate) * 10.0
	var stick_movement: float = maxf(0.0, maxf(0.0, max_rate) * 10.0 - center_sensitivity)
	return x * center_sensitivity + stick_movement * shaped


## Classic Betaflight rates. Returns target angular velocity in deg/s.
##
## C reference (applyBetaflightRates):
##   shaped  = x * |x|^3 * expo + x * (1 - expo)
##   rcRate  = rc_rate; if rcRate > 2.0: rcRate += 14.54 * (rcRate - 2.0)
##   rate    = 200 * rcRate * shaped
##   if superRate > 0: rate /= clamp(1 - |x| * superRate, 0.01, 1.0)
##
## Note that the super-rate factor uses the un-expo'd stick magnitude, exactly
## as the firmware does (`rcCommandfAbs` is captured before the expo shaping).
static func apply_betaflight_rates(stick: float, rc_rate: float, super_rate: float, expo: float) -> float:
	var x: float = clampf(stick, -1.0, 1.0)
	if is_zero_approx(x):
		return 0.0

	var ax: float = absf(x)
	var e: float = clampf(expo, 0.0, 1.0)

	var shaped: float = x
	if e > 0.0:
		shaped = x * ax * ax * ax * e + x * (1.0 - e)  # x * |x|^3 * e + x * (1 - e)

	var rate: float = maxf(0.0, rc_rate)
	if rate > 2.0:
		rate += RC_RATE_INCREMENTAL * (rate - 2.0)

	var angle_rate: float = 200.0 * rate * shaped

	var sr: float = clampf(super_rate, 0.0, 1.0)
	if sr > 0.0:
		var super_factor: float = 1.0 / clampf(1.0 - ax * sr, 0.01, 1.0)
		angle_rate *= super_factor

	return angle_rate


# ---------------------------------------------------------------------------
# Instance API (active profile)
# ---------------------------------------------------------------------------

## Returns the target angular velocity in deg/s for one axis (Axis.ROLL/PITCH/YAW).
func rate_for_axis(axis: int, stick: float) -> float:
	var a: int = clampi(axis, 0, AXIS_COUNT - 1)
	if rates_type == RatesType.ACTUAL:
		return apply_actual_rates(stick, actual_center_rate[a], actual_max_rate[a], actual_expo[a])
	return apply_betaflight_rates(stick, betaflight_rc_rate[a], betaflight_super_rate[a], betaflight_expo[a])


## Convenience wrapper returning (roll, pitch, yaw) setpoints in deg/s.
func get_rates_dps(roll_stick: float, pitch_stick: float, yaw_stick: float) -> Vector3:
	return Vector3(
		rate_for_axis(Axis.ROLL, roll_stick),
		rate_for_axis(Axis.PITCH, pitch_stick),
		rate_for_axis(Axis.YAW, yaw_stick)
	)


## Maximum full-stick rate of one axis on the active curve, in deg/s.
func get_max_rate_dps(axis: int) -> float:
	return absf(rate_for_axis(axis, 1.0))


func get_max_rates_dps() -> Vector3:
	return Vector3(get_max_rate_dps(Axis.ROLL), get_max_rate_dps(Axis.PITCH), get_max_rate_dps(Axis.YAW))


## Samples one axis from -1..1 for graph widgets. Symmetric curves are returned
## as-is so the preview always reflects the real calculation.
func sample_axis(axis: int, point_count: int = 65) -> PackedFloat32Array:
	var points := PackedFloat32Array()
	points.resize(maxi(2, point_count))
	for i in points.size():
		var t: float = float(i) / float(points.size() - 1)
		points[i] = rate_for_axis(axis, t * 2.0 - 1.0)
	return points


## Restores factory defaults for the currently selected curve only.
func reset_current_profile() -> void:
	if rates_type == RatesType.ACTUAL:
		actual_center_rate = Vector3(7.0, 7.0, 7.0)
		actual_max_rate = Vector3(67.0, 67.0, 67.0)
		actual_expo = Vector3.ZERO
	else:
		betaflight_rc_rate = Vector3(1.0, 1.0, 1.0)
		betaflight_super_rate = Vector3(0.7, 0.7, 0.7)
		betaflight_expo = Vector3.ZERO
