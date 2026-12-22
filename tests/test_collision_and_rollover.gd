extends SceneTree
## Automated CollisionGuard 3-zone barrier, movable targets, and rollover ramp verification.
## Run: godot --headless --fixed-fps 120 --path . --script res://tests/test_collision_and_rollover.gd

const Demo = preload("res://demo/main.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")

var _failed: int = 0
var _hits: Array[Drive.Guard.Impact] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
		push_error("[FAIL] " + label)


func _wait_ticks(count: int) -> void:
	for i: int in count:
		await physics_frame


func _run() -> void:
	var demo: Demo = preload("res://demo/main.tscn").instantiate()
	root.add_child(demo)
	demo.autopilot_active = true
	var car := demo.car
	car.impact_occurred.connect(func(hit: Drive.Guard.Impact) -> void: _hits.append(hit))

	# Use AWD (index 2) to reach high test impact speed quickly on the 120 m runway
	demo.select_profile(2)
	await _wait_ticks(12)

	# Lanes 0, 1, 2: 15 deg Scrape, 45 deg Oblique, 90 deg Frontal
	for lane: int in 3:
		await _test_barrier_lane(demo, car, lane)

	# Lane 3: Movable weighted targets
	demo.select_zone(4, 3)
	await _wait_ticks(12)
	var target := demo.track.targets[1]
	var target_home := target.position
	_hits.clear()
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	for tick: int in 750:
		await physics_frame
		if target.position.distance_to(target_home) > 1.2:
			break
	car.controls.throttle = 0.0
	_check(not _hits.is_empty() and _hits[0].zone == Drive.Guard.Zone.VEHICLE, "Movable target emits VEHICLE impact")
	_check(target.linear_velocity.length() > 2.0, "Weighted 1350 kg target displaced by real momentum")

	# Lane 4: Rollover ramp
	demo.select_zone(4, 4)
	await _wait_ticks(12)
	_check(target.position.distance_to(target_home) < 0.05, "Targets reset cleanly")
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	var max_y := 0.0
	var flipped := false
	for tick: int in 800:
		await physics_frame
		max_y = maxf(max_y, car.position.y)
		if car.basis.y.y < -0.70:
			flipped = true
			break
	car.controls.throttle = 0.0
	_check(flipped and max_y < 3.5, "One-sided trip ramp triggers bounded rollover (max_y=%.2f m)" % max_y)

	# Reset after rollover restores upright orientation & stops velocity
	demo.reset_now()
	await _wait_ticks(12)
	_check(car.basis.y.y > 0.99 and car.linear_velocity.length() < 0.1, "Reset from rollover restores upright pose")

	print("TEST_COLLISION_AND_ROLLOVER | Failures: %d" % _failed)
	quit(1 if _failed > 0 else 0)


func _test_barrier_lane(demo: Demo, car: Drive, lane: int) -> void:
	demo.select_zone(4, lane)
	await _wait_ticks(12)
	_hits.clear()
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	var pre_gear := 1
	for tick: int in 750:
		pre_gear = car.telemetry.gear
		await physics_frame
		if not _hits.is_empty():
			break
	car.controls.throttle = 0.0
	_check(not _hits.is_empty(), "Barrier hit triggered on lane %d" % lane)
	if _hits.is_empty():
		return
	var hit := _hits[0]
	var target_deg: int = Demo.Track.IMPACT_ANGLES[lane]
	var ratio := hit.speed_after / maxf(0.1, hit.speed_before)
	var after_gear := car.telemetry.gear
	_check(hit.speed_before > 24.0 and absf(hit.angle_deg - target_deg) < 1.5 and hit.zone == lane,
		"Lane %d angle/zone (got %.1f deg, zone %d)" % [lane, hit.angle_deg, hit.zone])
	if lane == 0:
		_check(ratio > 0.72 and ratio < 0.92 and not hit.hard, "15 deg scrape preserves momentum (ratio %.2f)" % ratio)
	elif lane == 1:
		_check(hit.hard and ratio >= 0.48 and ratio <= 0.72 and after_gear < pre_gear, "45 deg oblique loss & downshift (ratio %.2f, gear %d->%d)" % [ratio, pre_gear, after_gear])
		_check(car.telemetry.recovery_left > 1.8, "45 deg oblique arms recovery boost")
	else:
		_check(hit.hard and hit.speed_after < 0.8 and hit.delta_v.y <= 1.55, "90 deg frontal dead stop & vertical cap (after %.2f m/s)" % hit.speed_after)
		_check(after_gear < pre_gear and car.telemetry.recovery_left > 1.8, "90 deg frontal downshift & recovery")
	print("  Lane %d (%d deg) | %.0f -> %.0f km/h | gear %d->%d | hard=%s" % [
		lane, target_deg, hit.speed_before * 3.6, hit.speed_after * 3.6, pre_gear, after_gear, str(hit.hard)
	])
