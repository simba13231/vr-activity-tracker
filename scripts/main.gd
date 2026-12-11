extends Node3D

## Simba VR Activity.
## One room, one panel. The session starts when the app opens.
## A on the right controller stops the session and shows the summary.
## Right thumbstick left/right changes body weight (used for the calorie guess).

const PANEL_DISTANCE := 1.5
const PANEL_SIZE := Vector2(1.2, 0.9)
const VIEW_SIZE := Vector2i(1024, 768)
const SETTINGS_PATH := "user://settings.json"
const DEFAULT_WEIGHT := 70.0
const MIN_WEIGHT := 30.0
const MAX_WEIGHT := 200.0
const TARGET_FPS := 72

var metrics: SessionMetrics
var running := true
var focused := true
var weight_kg := DEFAULT_WEIGHT

var _xr: XRInterface
var _origin: XROrigin3D
var _camera: XRCamera3D
var _left: XRController3D
var _right: XRController3D

var _viewport: SubViewport
var _label: Label
var _footer: Label
var _last_text := ""

var _a_down := false
var _stick_cool := 0.0
var _hud_timer := 0.0


func _ready() -> void:
	_setup_xr()
	_build_scene()
	_load_settings()
	metrics = SessionMetrics.new()
	metrics.weight_kg = weight_kg
	_update_panel()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		focused = false
		if metrics != null:
			metrics.drop_history()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		focused = true
		if metrics != null:
			metrics.drop_history()


# --- XR ---------------------------------------------------------------------

func _setup_xr() -> void:
	_xr = XRServer.find_interface("OpenXR")
	if _xr == null:
		push_warning("OpenXR not found. The panel will show, but nothing is tracked.")
		return
	if _xr.has_signal("session_begun"):
		_xr.session_begun.connect(_on_session_begun)
	if _xr.is_initialized():
		_on_session_begun()


func _on_session_begun() -> void:
	if _xr == null:
		return
	# Floor-relative space, so head height is real height above the floor.
	_xr.set_play_area_mode(XRInterface.XR_PLAY_AREA_STAGE)
	# Cheap and steady on a Quest 3S.
	if "display_refresh_rate" in _xr:
		_xr.set("display_refresh_rate", float(TARGET_FPS))
	Engine.max_fps = TARGET_FPS


# --- scene ------------------------------------------------------------------

func _build_scene() -> void:
	_origin = XROrigin3D.new()
	_origin.name = "XROrigin"
	add_child(_origin)

	_camera = XRCamera3D.new()
	_camera.name = "Camera"
	_origin.add_child(_camera)

	_left = XRController3D.new()
	_left.name = "LeftHand"
	_left.tracker = "left_hand"
	_origin.add_child(_left)

	_right = XRController3D.new()
	_right.name = "RightHand"
	_right.tracker = "right_hand"
	_origin.add_child(_right)

	_build_floor()
	_build_panel()


func _build_floor() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(24.0, 24.0)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = _grid_texture()
	material.uv1_scale = Vector3(24.0, 24.0, 1.0)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR

	var mesh := MeshInstance3D.new()
	mesh.name = "Floor"
	mesh.mesh = plane
	mesh.material_override = material
	add_child(mesh)


func _grid_texture() -> ImageTexture:
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.09, 0.11, 0.14))
	var line := Color(0.20, 0.24, 0.30)
	for i in size:
		image.set_pixel(i, 0, line)
		image.set_pixel(i, size - 1, line)
		image.set_pixel(0, i, line)
		image.set_pixel(size - 1, i, line)
	return ImageTexture.create_from_image(image)


func _build_panel() -> void:
	_viewport = SubViewport.new()
	_viewport.size = VIEW_SIZE
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)

	var background := ColorRect.new()
	background.color = Color(0.05, 0.06, 0.08)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewport.add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 20)
	_viewport.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 32)
	_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	box.add_child(_label)

	_footer = Label.new()
	_footer.add_theme_font_size_override("font_size", 19)
	_footer.add_theme_color_override("font_color", Color(0.62, 0.70, 0.82))
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_footer)

	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE

	var screen := StandardMaterial3D.new()
	screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	screen.albedo_texture = _viewport.get_texture()
	screen.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	screen.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mesh := MeshInstance3D.new()
	mesh.name = "Panel"
	mesh.mesh = quad
	mesh.material_override = screen
	mesh.position = Vector3(0.0, 1.45, -PANEL_DISTANCE)
	mesh.rotation_degrees = Vector3(-5.0, 0.0, 0.0)
	add_child(mesh)


# --- loop -------------------------------------------------------------------

func _process(delta: float) -> void:
	_poll_input(delta)

	if running and focused and _camera != null:
		metrics.update(
			delta,
			_camera.global_position,
			_left.global_position,
			_right.global_position,
			_left.get_has_tracking_data(),
			_right.get_has_tracking_data()
		)

	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_update_panel()


func _poll_input(delta: float) -> void:
	var a_pressed := false
	for controller in [_left, _right]:
		if controller != null and controller.get_has_tracking_data():
			if controller.is_button_pressed("ax_button"):
				a_pressed = true
	if a_pressed and not _a_down:
		_on_a_pressed()
	_a_down = a_pressed

	var stick := Vector2.ZERO
	if _right != null and _right.get_has_tracking_data():
		stick = _right.get_vector2("primary")
	if absf(stick.x) > 0.6:
		_stick_cool -= delta
		if _stick_cool <= 0.0:
			_stick_cool = 0.2
			_change_weight(1.0 if stick.x > 0.0 else -1.0)
	else:
		_stick_cool = 0.0


func _on_a_pressed() -> void:
	if running:
		running = false
		_hud_timer = 1.0  # redraw the panel now
	else:
		_start_session()


func _start_session() -> void:
	metrics = SessionMetrics.new()
	metrics.weight_kg = weight_kg
	running = true
	_last_text = ""
	_hud_timer = 1.0


func _change_weight(step: float) -> void:
	weight_kg = clampf(weight_kg + step, MIN_WEIGHT, MAX_WEIGHT)
	if metrics != null:
		metrics.weight_kg = weight_kg
	_save_settings()
	_hud_timer = 1.0


# --- panel text -------------------------------------------------------------

func _update_panel() -> void:
	var text := _summary_text() if not running else _session_text()
	if text == _last_text:
		return
	_last_text = text
	_label.text = text
	if _footer != null:
		_footer.text = _footer_text()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _session_text() -> String:
	var m := metrics
	var lines := PackedStringArray()
	lines.append("SIMBA VR ACTIVITY")
	lines.append("")
	lines.append("Session time   %s" % _clock(m.session_time))
	lines.append("Moving time    %s  (%d%%)" % [_clock(m.moving_time), int(m.moving_share() * 100.0)])
	lines.append("Standing %s   Sitting %s  (rough)" % [_clock(m.stand_time), _clock(m.sit_time)])
	lines.append("Distance       %d m   (head movement, flat)" % int(m.distance_m))
	lines.append("Steps          ~%d    (guessed from distance)" % m.steps_guess())
	lines.append("Squats %d    Arm raises %d" % [m.squats, m.arm_raises])
	lines.append("Calories       about %d kcal  (rough)" % int(round(m.calories())))
	lines.append("Score          %d / 100" % m.score())
	lines.append("")
	lines.append("Body weight:  [ %d kg ]" % int(weight_kg))
	lines.append("Right thumbstick left/right changes it.")
	lines.append("")
	lines.append("A = stop and see the summary")
	return "\n".join(lines)


func _summary_text() -> String:
	var m := metrics
	var lines := PackedStringArray()
	lines.append("SESSION DONE")
	lines.append("")
	lines.append("Total time     %s" % _clock(m.session_time))
	lines.append("Moving time    %s  (%d%%)" % [_clock(m.moving_time), int(m.moving_share() * 100.0)])
	lines.append("Standing %s   Sitting %s" % [_clock(m.stand_time), _clock(m.sit_time)])
	lines.append("Distance       %d m" % int(m.distance_m))
	lines.append("Steps          ~%d" % m.steps_guess())
	lines.append("Squats %d    Arm raises %d" % [m.squats, m.arm_raises])
	lines.append("Calories       about %d kcal" % int(round(m.calories())))
	lines.append("Score          %d / 100" % m.score())
	lines.append("")
	lines.append("A = start a new session")
	return "\n".join(lines)


func _footer_text() -> String:
	if not running:
		return ("How these numbers work: distance is how far your head moved in your room, flat only. "
			+ "Steps = distance / 0.65 m, a guess. Calories = effort (MET) x 3.5 x weight in kg / 200, "
			+ "per minute, off by about 40%. Score = 50 points for 30 min moving, 30 for 1000 m, "
			+ "20 for half the session at a fast pace.")
	return ("Calories = effort (MET) x 3.5 x weight in kg / 200, per minute. Estimate, off by about 40%. "
		+ "Steps are guessed from distance. Sitting is guessed from head height.")


# --- helpers ----------------------------------------------------------------

func _clock(seconds: float) -> String:
	var total := int(seconds)
	return "%d:%02d" % [total / 60, total % 60]


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if file == null:
		return
	var data = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(data) == TYPE_DICTIONARY and data.has("weight_kg"):
		weight_kg = clampf(float(data["weight_kg"]), MIN_WEIGHT, MAX_WEIGHT)


func _save_settings() -> void:
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({"weight_kg": weight_kg}))
	file.close()
