extends SceneTree
## Headless unit tests for BetaflightRates.gd
## Run with:
##   godot --headless --path . --script res://tests/test_rates.gd


const RatesScript := preload("res://scripts/physics/BetaflightRates.gd")
const EPS := 0.001

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_actual_curve()
	_test_betaflight_curve()
	_test_instance_api()
	_test_monotonicity()

	print("")
	if _failures == 0:
		print("RATE TESTS PASSED (%d checks)" % _checks)
		quit(0)
	else:
		printerr("RATE TESTS FAILED: %d of %d checks failed" % [_failures, _checks])
		quit(1)


func _test_actual_curve() -> void:
	_approx("Actual zero", RatesScript.apply_actual_rates(0.0, 7.0, 67.0, 0.0), 0.0)
	_approx("Actual half stick", RatesScript.apply_actual_rates(0.5, 7.0, 67.0, 0.0), 185.0)
	_approx("Actual full stick", RatesScript.apply_actual_rates(1.0, 7.0, 67.0, 0.0), 670.0)
	_approx("Actual negative symmetry", RatesScript.apply_actual_rates(-0.5, 7.0, 67.0, 0.0), -185.0)
	# At full expo the 5th-power term dominates: 35 + 600 * 0.5^6.
	_approx("Actual full expo half", RatesScript.apply_actual_rates(0.5, 7.0, 67.0, 1.0), 44.375)
	_approx("Actual expo symmetry", RatesScript.apply_actual_rates(-0.5, 7.0, 67.0, 1.0), -44.375)
	# Per-axis values produce different center sensitivity.
	_approx("Actual custom center", RatesScript.apply_actual_rates(0.5, 10.0, 100.0, 0.0), 275.0)
	# Inputs outside [-1, 1] are clamped to the endpoints.
	_approx("Actual stick clamps high", RatesScript.apply_actual_rates(3.0, 7.0, 67.0, 0.0), 670.0)
	_approx("Actual stick clamps low", RatesScript.apply_actual_rates(-3.0, 7.0, 67.0, 0.0), -670.0)


func _test_betaflight_curve() -> void:
	_approx("Betaflight zero", RatesScript.apply_betaflight_rates(0.0, 1.0, 0.7, 0.0), 0.0)
	_approx("Betaflight half stick", RatesScript.apply_betaflight_rates(0.5, 1.0, 0.7, 0.0), 153.8461538)
	_approx("Betaflight full stick", RatesScript.apply_betaflight_rates(1.0, 1.0, 0.7, 0.0), 666.6666667)
	_approx("Betaflight negative symmetry", RatesScript.apply_betaflight_rates(-0.5, 1.0, 0.7, 0.0), -153.8461538)
	# Expo uses the un-expo'd stick magnitude for the super-rate factor.
	_approx("Betaflight expo", RatesScript.apply_betaflight_rates(0.5, 1.0, 0.7, 0.5), 86.5384615)
	# Above RC Rate 2.0 Betaflight adds 14.54 per unit above 2.0.
	# rcRate 2.5 -> 2.5 + 14.54 * 0.5 = 9.77; 200 * 9.77 = 1954 dps.
	_approx("Betaflight RC Rate increment", RatesScript.apply_betaflight_rates(1.0, 2.5, 0.0, 0.0), 1954.0)
	_approx("Betaflight stick clamps", RatesScript.apply_betaflight_rates(9.0, 1.0, 0.7, 0.0), 666.6666667)


func _test_instance_api() -> void:
	var rates = RatesScript.new()
	rates.rates_type = RatesScript.RatesType.ACTUAL
	_approx("Instance actual roll", rates.rate_for_axis(RatesScript.Axis.ROLL, 0.5), 185.0)
	_approx("Instance actual max", rates.get_max_rate_dps(RatesScript.Axis.PITCH), 670.0)

	rates.actual_center_rate = Vector3(8.0, 9.0, 10.0)
	rates.actual_max_rate = Vector3(80.0, 90.0, 100.0)
	var vector: Vector3 = rates.get_rates_dps(0.5, 0.5, 0.5)
	_approx("Instance per-axis roll", vector.x, 220.0)
	_approx("Instance per-axis pitch", vector.y, 247.5)
	_approx("Instance per-axis yaw", vector.z, 275.0)

	rates.rates_type = RatesScript.RatesType.BETAFLIGHT
	_approx("Instance betaflight max", rates.get_max_rate_dps(RatesScript.Axis.ROLL), 666.6666667)
	rates.reset_current_profile()
	_approx("Reset betaflight rc rate", rates.betaflight_rc_rate.x, 1.0)
	_approx("Reset betaflight super rate", rates.betaflight_super_rate.x, 0.7)


func _test_monotonicity() -> void:
	var rates = RatesScript.new()
	for profile in [RatesScript.RatesType.ACTUAL, RatesScript.RatesType.BETAFLIGHT]:
		rates.rates_type = profile
		for axis in RatesScript.AXIS_COUNT:
			var last: float = -INF
			var monotonic: bool = true
			for i in 21:
				var stick: float = -1.0 + float(i) / 10.0
				var value: float = rates.rate_for_axis(axis, stick)
				if value + EPS < last:
					monotonic = false
					break
				last = value
			_check("Monotonic curve profile=%d axis=%d" % [profile, axis], monotonic)


func _approx(label: String, actual: float, expected: float, tolerance: float = EPS) -> void:
	_checks += 1
	if absf(actual - expected) > tolerance:
		_failures += 1
		printerr("FAIL  %s: got %.6f expected %.6f" % [label, actual, expected])
	else:
		print("PASS  %s (%.4f)" % [label, actual])


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("PASS  %s" % label)
	else:
		_failures += 1
		printerr("FAIL  %s" % label)
