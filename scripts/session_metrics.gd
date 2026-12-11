class_name SessionMetrics
extends RefCounted

## The maths of one session. No 3D nodes here, so it can be tested on its own.
##
## Everything is an estimate from head and hand position only.
## Inputs are in metres, in the floor-relative VR space.

# --- filters ---------------------------------------------------------------
const JITTER_M := 0.002        # smaller moves than 2 mm are tracking noise
const JUMP_M := 0.5            # a jump bigger than 50 cm in one frame is a glitch
const SMOOTH_TIME := 0.15      # seconds; smooths speed so one bad frame is ignored
const HEAD_MOVE_SPEED := 0.15  # m/s; above this he counts as moving
const HAND_MOVE_SPEED := 0.4   # m/s

# --- effort bands (MET: 1 MET = sitting still) -----------------------------
const MET_STILL := 1.3
const MET_LIGHT := 2.5
const MET_MODERATE := 4.0
const MET_VIGOROUS := 6.0

# --- posture and reps ------------------------------------------------------
const SIT_DROP := 0.25     # head 25 cm below his standing height = sitting
const SIT_HOLD := 2.0      # ...for 2 seconds
const STAND_GAP := 0.15    # within 15 cm of standing height = standing
const CROUCH_DROP := 0.15  # head 15 cm down = a crouch/squat
const CROUCH_MIN := 0.25
const CROUCH_MAX := 4.0    # longer than 4 s down means he sat, not a rep
const RAISE_ABOVE := -0.05 # hand level with the head or higher = arm up
const RAISE_BELOW := 0.45  # hand 45 cm below the head = arm down again
const STEP_LENGTH := 0.65  # metres per step, used only to guess step count

var weight_kg := 70.0

var session_time := 0.0
var moving_time := 0.0
var fast_time := 0.0     # seconds at moderate effort or harder
var stand_time := 0.0
var sit_time := 0.0
var distance_m := 0.0    # flat head travel
var met_seconds := 0.0   # sum of effort x seconds
var squats := 0
var arm_raises := 0

var moving := false
var standing := true
var head_speed := 0.0    # flat head speed, smoothed
var hand_speed := 0.0    # faster of the two hands, smoothed

var _prev_head := Vector3.ZERO
var _prev_left := Vector3.ZERO
var _prev_right := Vector3.ZERO
var _has_prev := false

var _hand_speed_left := 0.0
var _hand_speed_right := 0.0
var _baseline := 0.0
var _sit_timer := 0.0
var _crouch_timer := 0.0
var _crouch_active := false

var _left_up := false
var _right_up := false
var _left_up_time := 0.0
var _right_up_time := 0.0


func update(delta: float, head: Vector3, left: Vector3, right: Vector3,
		left_tracked: bool, right_tracked: bool) -> void:
	delta = clampf(delta, 0.0, 0.1)
	session_time += delta

	if not _has_prev:
		_prev_head = head
		_prev_left = left
		_prev_right = right
		_baseline = head.y
		_has_prev = true
		return

	var alpha := clampf(delta / SMOOTH_TIME, 0.0, 1.0)

	# --- head, flat plane only (a turn of the head must not count as travel)
	var flat := Vector2(head.x - _prev_head.x, head.z - _prev_head.z).length()
	var vertical := absf(head.y - _prev_head.y)
	if flat >= JUMP_M:
		head_speed = lerpf(head_speed, 0.0, 0.5)  # tracking glitch, ignore
	else:
		var instant := 0.0
		if flat > JITTER_M:
			instant = flat / delta
		head_speed = lerpf(head_speed, instant, alpha)
		if head_speed > 0.10:
			distance_m += flat

	# --- hands
	var max_hand := 0.0
	if left_tracked:
		var dl := (left - _prev_left).length()
		if dl < JUMP_M and dl > JITTER_M:
			_hand_speed_left = lerpf(_hand_speed_left, dl / delta, alpha)
		elif dl < JITTER_M:
			_hand_speed_left = lerpf(_hand_speed_left, 0.0, alpha)
		_prev_left = left
		max_hand = maxf(max_hand, _hand_speed_left)
	else:
		_hand_speed_left = lerpf(_hand_speed_left, 0.0, 0.2)

	if right_tracked:
		var dr := (right - _prev_right).length()
		if dr < JUMP_M and dr > JITTER_M:
			_hand_speed_right = lerpf(_hand_speed_right, dr / delta, alpha)
		elif dr < JITTER_M:
			_hand_speed_right = lerpf(_hand_speed_right, 0.0, alpha)
		_prev_right = right
		max_hand = maxf(max_hand, _hand_speed_right)
	else:
		_hand_speed_right = lerpf(_hand_speed_right, 0.0, 0.2)
	hand_speed = max_hand

	# --- effort. Vertical head speed counts half, so squats earn something.
	var effort_speed := head_speed
	var up_down := vertical / delta
	if vertical > 0.02 and up_down * 0.5 > effort_speed:
		effort_speed = up_down * 0.5

	var met := MET_STILL
	if effort_speed > 1.0 or max_hand > 1.5:
		met = MET_VIGOROUS
	elif effort_speed > 0.5 or max_hand > 0.8:
		met = MET_MODERATE
	elif effort_speed > HEAD_MOVE_SPEED or max_hand > HAND_MOVE_SPEED:
		met = MET_LIGHT
	met_seconds += met * delta
	if met >= MET_MODERATE:
		fast_time += delta

	moving = effort_speed > HEAD_MOVE_SPEED or max_hand > HAND_MOVE_SPEED
	if moving:
		moving_time += delta

	# --- posture: standing height is the highest the head has been
	if head.y > _baseline:
		_baseline = head.y

	if session_time > 1.0:
		var drop := _baseline - head.y

		if drop > CROUCH_DROP:
			_crouch_active = true
			_crouch_timer += delta
		elif _crouch_active:
			if _crouch_timer >= CROUCH_MIN and _crouch_timer <= CROUCH_MAX:
				squats += 1
			_crouch_active = false
			_crouch_timer = 0.0

		if drop > SIT_DROP:
			_sit_timer += delta
		else:
			_sit_timer = 0.0

		if _sit_timer >= SIT_HOLD:
			standing = false
		elif drop < STAND_GAP:
			standing = true

		if standing:
			stand_time += delta
		else:
			sit_time += delta
	else:
		stand_time += delta

	# --- arm raises: hand above the head, then back down below the chest
	if left_tracked:
		var hl := left.y - head.y
		if not _left_up and hl > RAISE_ABOVE:
			_left_up = true
			_left_up_time = 0.0
		elif _left_up:
			_left_up_time += delta
			if hl < -RAISE_BELOW and _left_up_time > 0.2:
				arm_raises += 1
				_left_up = false
	if right_tracked:
		var hr := right.y - head.y
		if not _right_up and hr > RAISE_ABOVE:
			_right_up = true
			_right_up_time = 0.0
		elif _right_up:
			_right_up_time += delta
			if hr < -RAISE_BELOW and _right_up_time > 0.2:
				arm_raises += 1
				_right_up = false

	_prev_head = head


## Forget the last position. Use after a pause, so a jump is not counted.
func drop_history() -> void:
	_has_prev = false
	_sit_timer = 0.0
	_crouch_active = false
	_crouch_timer = 0.0


## Calories. MET x 3.5 x weight / 200 = kcal per minute. Estimate only.
func calories() -> float:
	return met_seconds * 3.5 * weight_kg / 200.0 / 60.0


func steps_guess() -> int:
	return int(distance_m / STEP_LENGTH)


func moving_share() -> float:
	if session_time < 0.5:
		return 0.0
	return clampf(moving_time / session_time, 0.0, 1.0)


func score() -> int:
	var a := clampf(moving_time / (30.0 * 60.0), 0.0, 1.0) * 50.0
	var b := clampf(distance_m / 1000.0, 0.0, 1.0) * 30.0
	var c := clampf((fast_time / maxf(session_time, 1.0)) / 0.5, 0.0, 1.0) * 20.0
	return int(round(a + b + c))
