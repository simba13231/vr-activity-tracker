extends SceneTree

## Headless check of the session maths. Run with:
##   godot --headless --path . --script res://tests/test_metrics.gd
## Exit code 0 = all pass.

const Metrics = preload("res://scripts/session_metrics.gd")
const HZ := 72.0

var failures := 0


func _init() -> void:
	test_walking()
	test_standing_still()
	test_tracking_jump()
	test_squat()
	test_arm_raise()
	test_calories_and_score()
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("FAILURES: %d" % failures)
	quit(0 if failures == 0 else 1)


func check(name: String, ok: bool, detail: String) -> void:
	if ok:
		print("ok   %s (%s)" % [name, detail])
	else:
		failures += 1
		print("FAIL %s (%s)" % [name, detail])


func feed(m, seconds: float, head: Vector3, left: Vector3, right: Vector3) -> void:
	var steps := int(seconds * HZ)
	for i in steps:
		m.update(1.0 / HZ, head, left, right, true, true)


func test_walking() -> void:
	var m = Metrics.new()
	var left := Vector3(-0.2, 1.2, -0.4)
	var right := Vector3(0.2, 1.2, -0.4)
	var head := Vector3.ZERO
	head.y = 1.65
	feed(m, 1.0, head, left, right)  # settle
	var start: float = m.distance_m
	for i in 720:  # 10 s at 1 m/s along +x
		head.x += 1.0 / HZ
		m.update(1.0 / HZ, head, left, right, true, true)
	var walked: float = m.distance_m - start
	check("walk 10 m", absf(walked - 10.0) < 0.5, "distance %.2f" % walked)
	check("walk moving time", m.moving_time > 9.0 and m.moving_time < 12.0, "%.1f s" % m.moving_time)
	check("walk score > 0", m.score() > 0, "score %d" % m.score())


func test_standing_still() -> void:
	var m = Metrics.new()
	var head := Vector3(0, 1.65, 0)
	var left := Vector3(-0.2, 1.2, -0.4)
	var right := Vector3(0.2, 1.2, -0.4)
	for i in int(10.0 * HZ):
		# 1 mm of noise, which is normal tracking wobble
		head.x = 0.001 * sin(i * 0.7)
		m.update(1.0 / HZ, head, left, right, true, true)
	check("still distance", m.distance_m < 0.1, "distance %.3f m" % m.distance_m)
	check("still moving time", m.moving_time < 1.0, "%.2f s" % m.moving_time)
	check("still is standing", m.standing, "standing=%s" % m.standing)


func test_tracking_jump() -> void:
	var m = Metrics.new()
	var head := Vector3(0, 1.65, 0)
	var left := Vector3(-0.2, 1.2, -0.4)
	var right := Vector3(0.2, 1.2, -0.4)
	feed(m, 1.0, head, left, right)
	var before: float = m.distance_m
	head.x = 3.0  # a glitch of 3 m in one frame
	m.update(1.0 / HZ, head, left, right, true, true)
	check("jump ignored", m.distance_m - before < 0.01, "added %.3f m" % (m.distance_m - before))


func test_squat() -> void:
	var m = Metrics.new()
	var head := Vector3(0, 1.65, 0)
	var left := Vector3(-0.2, 1.2, -0.4)
	var right := Vector3(0.2, 1.2, -0.4)
	feed(m, 2.0, head, left, right)
	# down 30 cm over 1 s, up over 1 s
	for i in int(1.0 * HZ):
		head.y -= 0.30 / (1.0 * HZ)
		m.update(1.0 / HZ, head, left, right, true, true)
	for i in int(1.0 * HZ):
		head.y += 0.30 / (1.0 * HZ)
		m.update(1.0 / HZ, head, left, right, true, true)
	check("one squat", m.squats == 1, "squats %d" % m.squats)


func test_arm_raise() -> void:
	var m = Metrics.new()
	var head := Vector3(0, 1.65, 0)
	var left := Vector3(-0.2, 1.2, -0.4)
	var right := Vector3(0.2, 1.2, -0.4)
	feed(m, 1.0, head, left, right)
	var up := Vector3(0.2, 2.0, -0.4)
	for i in int(0.5 * HZ):
		right = right.lerp(up, 0.1)
		m.update(1.0 / HZ, head, left, right, true, true)
	var down := Vector3(0.2, 1.0, -0.4)
	for i in int(0.5 * HZ):
		right = right.lerp(down, 0.1)
		m.update(1.0 / HZ, head, left, right, true, true)
	check("one arm raise", m.arm_raises == 1, "raises %d" % m.arm_raises)


func test_calories_and_score() -> void:
	var m = Metrics.new()
	m.weight_kg = 70.0
	m.met_seconds = 60.0 * 6.0  # one minute at 6 MET
	var kcal := m.calories()
	# 6 * 3.5 * 70 / 200 = 7.35 kcal per minute
	check("calorie formula", absf(kcal - 7.35) < 0.05, "%.2f kcal" % kcal)

	var s = Metrics.new()
	s.session_time = 1800.0
	s.moving_time = 1800.0
	s.distance_m = 1000.0
	s.fast_time = 900.0
	check("score full", s.score() == 100, "score %d" % s.score())

	var z = Metrics.new()
	check("score empty", z.score() == 0, "score %d" % z.score())
