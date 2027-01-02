class_name Car2D
extends Node2D

# 2D Top-Down Soft Pastel Cartoon JDM Drift Car (supports both Player & Rival AI Bots!)
# Features calmer, easier-to-control drift speed, authentic front-wheel counter-steer
# (visual + physical balance), fluffy cartoon smoke, pastel tire skid ribbons, and lap tracking.

signal drift_event(text: String, accent: Color)
signal lap_completed(car: Car2D, new_lap: int)

# Calmer, ultra-controllable speeds tuned for smooth, stylish mobile drifting
const MAX_SPEED := 495.0
const REVERSE_MAX := 175.0
const ACCEL := 345.0
const BRAKE_DECEL := 465.0
const COAST_DECEL := 115.0
const CAR_MARGIN := 26.0

const COL_INK := Color("#3A334C")

const PAINT_PRESETS := [
	{"name": "SAKURA PINK", "body": Color("#FF9EC4"), "stripe": Color("#FFF5F9"), "ribbon": Color("#FF7CA8")},
	{"name": "MATCHA MINT", "body": Color("#8CE0B8"), "stripe": Color("#F2FFF8"), "ribbon": Color("#5AC896")},
	{"name": "SKY SODA", "body": Color("#8AD0FF"), "stripe": Color("#F2FAFF"), "ribbon": Color("#5AB0F0")},
	{"name": "BUTTER CREAM", "body": Color("#FFE082"), "stripe": Color("#FFFDF2"), "ribbon": Color("#F5B841")},
	{"name": "LAVENDER MILK", "body": Color("#C9A8FF"), "stripe": Color("#F9F5FF"), "ribbon": Color("#9F72F2")},
]

# Racer identity & AI bot config
var is_bot: bool = false
var racer_name: String = "VOCÊ"
var bot_speed_mult: float = 0.90
var bot_lane_offset: float = 0.0
var race_frozen: bool = false

# Inputs (from multitouch HUD + keyboard, or AI controller)
var input_steer: float = 0.0
var input_gas: float = 0.0
var input_brake: float = 0.0
var input_drift: bool = false

# Telemetry & Race Progress
var velocity: Vector2 = Vector2.ZERO
var heading: float = 0.0
var speed_kmh: float = 0.0
var drift_angle_deg: float = 0.0
var signed_slip_rad: float = 0.0
var is_drifting: bool = false
var active_drift_score: float = 0.0
var total_score: int = 0
var best_drift: int = 0
var combo_mult: float = 1.0
var paint_index: int = 0
var audio_muted: bool = false
var shake_amount: float = 0.0

var current_lap: int = 1
var laps_completed: int = 0
var race_progress: float = 0.0
var finished_race: bool = false
var finish_time: float = 0.0

var _prev_pos: Vector2 = Vector2.ZERO # position one physics tick ago
var _track: Track2D
var _track_idx: int = 0
var _prev_track_idx: int = 0
var _passed_halfway: bool = false
var _visual_steer: float = 0.0
var _drift_hold_timer: float = 0.0
var _drift_grace_timer: float = 0.0
var _wall_tap_cooldown: float = 0.0
var _backfire_timer: float = 0.0
var _was_drifting: bool = false
var _bot_lane_timer: float = 0.0
var _bot_target_lane: float = 0.0

var _skid_parent: Node2D
var _skid_left: Line2D
var _skid_right: Line2D
var _skid_segments: Array[Line2D] = []
const MAX_SKID_SEGMENTS := 24
const MAX_SKID_POINTS := 64

var _smoke_left: CPUParticles2D
var _smoke_right: CPUParticles2D
var _sparkles: CPUParticles2D
var _name_tag: Label

var _engine_sfx: AudioStreamPlayer
var _tire_sfx: AudioStreamPlayer

func setup(track: Track2D, skid_layer: Node2D, bot_mode: bool = false, p_index: int = 0, label_name: String = "VOCÊ") -> void:
	_track = track
	_skid_parent = skid_layer
	is_bot = bot_mode
	paint_index = p_index % PAINT_PRESETS.size()
	racer_name = label_name
	_build_particles()
	if not is_bot:
		_build_audio()
	else:
		_build_bot_name_tag()
	reset_to_grid(0)

func reset_to_grid(slot_idx: int) -> void:
	if _track == null:
		return
	var gs := _track.get_grid_slot(slot_idx)
	global_position = gs["pos"]
	heading = gs["angle"]
	rotation = heading
	velocity = Vector2.ZERO
	_track_idx = gs["index"]
	_prev_track_idx = _track_idx
	_passed_halfway = false
	current_lap = 1
	laps_completed = 0
	race_progress = -float(Track2D.SAMPLES - _track_idx) / float(Track2D.SAMPLES)
	finished_race = false
	finish_time = 0.0
	active_drift_score = 0.0
	combo_mult = 1.0
	_drift_hold_timer = 0.0
	_drift_grace_timer = 0.0
	is_drifting = false
	_was_drifting = false
	_visual_steer = 0.0
	_bot_target_lane = bot_lane_offset
	_end_skid_ribbons()
	_prev_pos = global_position
	reset_physics_interpolation()
	queue_redraw()

# Where the car is on screen right now (between the last two physics ticks)
func get_render_position() -> Vector2:
	return _prev_pos.lerp(global_position, Engine.get_physics_interpolation_fraction())

func reset_to_start() -> void:
	reset_to_grid(0)

func cycle_paint() -> String:
	paint_index = (paint_index + 1) % PAINT_PRESETS.size()
	queue_redraw()
	return PAINT_PRESETS[paint_index]["name"]

func toggle_mute() -> bool:
	audio_muted = not audio_muted
	if _engine_sfx:
		_engine_sfx.stream_paused = audio_muted
	if _tire_sfx:
		_tire_sfx.stream_paused = audio_muted
	return audio_muted

func trigger_bump_sparks() -> void:
	if _sparkles:
		_sparkles.emitting = true

func update_bot_ai(delta: float, player_progress: float) -> void:
	if _track == null or not is_bot:
		return
	if race_frozen:
		input_gas = 0.0
		input_brake = 0.0
		input_steer = 0.0
		input_drift = false
		return

	_bot_lane_timer -= delta
	if _bot_lane_timer <= 0.0:
		_bot_lane_timer = randf_range(2.2, 4.5)
		_bot_target_lane = clampf(bot_lane_offset + randf_range(-28.0, 28.0), -82.0, 82.0)

	# Look ahead along track spline
	var look_idx := posmod(_track_idx + 11, Track2D.SAMPLES)
	var far_idx := posmod(_track_idx + 19, Track2D.SAMPLES)
	var target_pt := _track.points[look_idx] + _track.rights[look_idx] * _bot_target_lane
	var to_target := (target_pt - global_position).normalized()
	var desired_ang := to_target.angle()
	var angle_err := wrapf(desired_ang - heading, -PI, PI)

	input_steer = clampf(angle_err * 2.15, -1.0, 1.0)

	# Check upcoming corner sharpness -> Bots initiate stylish drifts on corners!
	var upcoming_curv := maxf(absf(_track.curvatures[look_idx]), absf(_track.curvatures[far_idx]))
	input_drift = (upcoming_curv > 0.13 and absf(angle_err) > 0.14 and velocity.length() > 195.0)

	# Subtle fair rubber-banding so battles stay fun & competitive
	var gap := player_progress - race_progress
	var rubber := clampf(1.0 + gap * 0.24, 0.86, 1.08)
	var target_speed := MAX_SPEED * bot_speed_mult * rubber
	if upcoming_curv > 0.28:
		target_speed *= 0.86

	var cur_spd := velocity.length()
	if cur_spd < target_speed:
		input_gas = 1.0
		input_brake = 0.0
	else:
		input_gas = 0.25
		input_brake = 0.0

func _physics_process(delta: float) -> void:
	if _track == null:
		return
	_prev_pos = global_position

	if _name_tag:
		# Keep bot label upright right above the bot car
		_name_tag.rotation = -rotation
		_name_tag.position = Vector2(-38, -42).rotated(-rotation)

	if race_frozen:
		velocity = Vector2.ZERO
		speed_kmh = 0.0
		if not is_bot:
			_update_audio()
		return

	_wall_tap_cooldown = maxf(0.0, _wall_tap_cooldown - delta)
	_backfire_timer = maxf(0.0, _backfire_timer - delta)
	shake_amount = lerpf(shake_amount, 0.0, clampf(delta * 10.0, 0.0, 1.0))

	# 1. Rotate heading FIRST so momentum creates real drift slip angle!
	var prev_fwd := Vector2(cos(heading), sin(heading))
	var prev_right := Vector2(-prev_fwd.y, prev_fwd.x)
	var prev_fwd_speed := velocity.dot(prev_fwd)
	var prev_lat_speed := velocity.dot(prev_right)
	var speed := velocity.length()

	var drift_pressed := input_drift and (speed > 65.0 or input_gas > 0.05)
	var rev_sign := -1.0 if prev_fwd_speed < -15.0 else 1.0
	var speed_factor := clampf(speed / 95.0, 0.30 if (input_gas > 0.05 or input_drift) else 0.0, 1.0)

	# Counter-steer balance! When steering opposite to a live drift, smooth out yaw so holding long arcs feels effortless
	var counter_steering := is_drifting and (input_steer * prev_lat_speed > 18.0)
	var base_turn := 2.65 if drift_pressed else 2.15
	if counter_steering:
		base_turn *= 0.72

	heading += input_steer * base_turn * speed_factor * rev_sign * delta

	# 2. Compute NEW basis AFTER yaw and project existing velocity onto it (authentic drift inertia!)
	var fwd := Vector2(cos(heading), sin(heading))
	var right := Vector2(-fwd.y, fwd.x)

	var fwd_speed := velocity.dot(fwd)
	var lat_speed := velocity.dot(right)

	# 3. Calmer Throttle / Single-Thumb Auto-Drift Power
	var max_spd := MAX_SPEED * (bot_speed_mult if is_bot else 1.0)
	if input_gas > 0.05:
		var boost := 1.08 if (drift_pressed or is_drifting) else 1.0
		fwd_speed += ACCEL * boost * input_gas * delta
	elif input_drift:
		# Holding DRIFT alone keeps smooth, easy drift cruise speed (~74% top speed)
		var target_drift_spd := max_spd * 0.74
		if fwd_speed < target_drift_spd:
			fwd_speed += ACCEL * 0.92 * delta
		else:
			fwd_speed = move_toward(fwd_speed, target_drift_spd, 68.0 * delta)
	elif input_brake > 0.05:
		if fwd_speed > 20.0:
			fwd_speed = maxf(0.0, fwd_speed - BRAKE_DECEL * input_brake * delta)
		else:
			fwd_speed -= ACCEL * 0.55 * input_brake * delta
	else:
		fwd_speed = move_toward(fwd_speed, 0.0, COAST_DECEL * delta)

	fwd_speed = clampf(fwd_speed, -REVERSE_MAX, max_spd)

	# 4. Tail-kick & smooth lateral grip
	if drift_pressed and absf(input_steer) > 0.1 and not counter_steering:
		lat_speed -= input_steer * 125.0 * delta

	var grip := 1.55 if drift_pressed else (2.75 if is_drifting else 8.6)
	if counter_steering:
		grip = 1.25 # Counter-steering holds the drift angle gracefully through wide curves!
	lat_speed = lerpf(lat_speed, 0.0, clampf(grip * delta, 0.0, 1.0))

	var max_lat := maxf(48.0, absf(fwd_speed) * 0.98)
	lat_speed = clampf(lat_speed, -max_lat, max_lat)

	velocity = fwd * fwd_speed + right * lat_speed
	global_position += velocity * delta

	# 5. Track containment, anti-pin guardrail glide, and Lap Progress tracking
	var frame := _track.get_closest_frame(global_position, _track_idx)
	_prev_track_idx = _track_idx
	_track_idx = frame["index"]
	_update_lap_progress()

	var max_lat_off := Track2D.ROAD_HALF_WIDTH - CAR_MARGIN
	var lat_off: float = frame["lateral"]

	if absf(lat_off) > max_lat_off:
		var side := signf(lat_off)
		var wall_normal: Vector2 = -frame["right"] * side
		var track_tan: Vector2 = frame["tangent"]
		global_position = frame["center"] + frame["right"] * (side * max_lat_off)
		var into_wall := velocity.dot(wall_normal)
		if into_wall < 0.0:
			var impact := absf(into_wall)
			velocity -= wall_normal * into_wall * 1.12
			velocity *= 0.92
			if fwd.dot(wall_normal) < -0.25:
				var desired_tan := track_tan if fwd.dot(track_tan) >= 0.0 else -track_tan
				heading = lerp_angle(heading, desired_tan.angle(), 0.24)
			if not is_bot:
				shake_amount = clampf(impact / 28.0, 2.0, 9.0)
				if impact > 185.0 and active_drift_score > 100.0:
					active_drift_score = 0.0
					combo_mult = 1.0
					drift_event.emit("BONK!", Color("#FF7B89"))
				elif impact > 30.0 and is_drifting and _wall_tap_cooldown <= 0.0:
					active_drift_score += 250.0
					_wall_tap_cooldown = 1.6
					if _sparkles:
						_sparkles.emitting = true
					drift_event.emit("WALL KISS +250!", Color("#FF82B2"))

	# 6. Telemetry, Signed Slip Angle & Authentic Front-Wheel Counter-Steer!
	speed = velocity.length()
	speed_kmh = speed * 0.285
	var final_fwd_spd := velocity.dot(fwd)
	var final_lat_spd := velocity.dot(right)

	if speed > 40.0 and final_fwd_spd > 25.0:
		signed_slip_rad = atan2(final_lat_spd, maxf(40.0, final_fwd_spd))
		drift_angle_deg = absf(rad_to_deg(signed_slip_rad))
	else:
		signed_slip_rad = 0.0
		drift_angle_deg = 0.0

	is_drifting = (speed > 92.0 and final_fwd_spd > 30.0 and (drift_angle_deg > 9.5 or (drift_pressed and absf(input_steer) > 0.1)))

	# AUTHENTIC JDM FRONT-WHEEL COUNTER-STEER!
	# When drifting, front wheels automatically turn INTO the direction of travel (signed_slip_rad),
	# plus subtle driver steering input — visibly pointing opposite to the car's nose rotation!
	var target_wheel_angle: float
	if is_drifting or absf(signed_slip_rad) > 0.14:
		target_wheel_angle = clampf(signed_slip_rad * 0.95 + input_steer * 0.24, -0.68, 0.68)
	else:
		target_wheel_angle = clampf(input_steer * 0.50, -0.55, 0.55)
	_visual_steer = lerpf(_visual_steer, target_wheel_angle, clampf(delta * 16.0, 0.0, 1.0))

	# 7. Drift Scoring & Visual FX
	if is_drifting:
		if not _was_drifting:
			_backfire_timer = 0.20
			_start_skid_ribbons()
			if _sparkles:
				_sparkles.emitting = true
		_drift_hold_timer += delta
		_drift_grace_timer = 0.65
		combo_mult = clampf(1.0 + floorf(_drift_hold_timer / 2.0) * 0.5, 1.0, 5.0)
		active_drift_score += (drift_angle_deg * (speed * 0.085) * 0.44) * combo_mult * delta
		_append_skid_points()
	else:
		if _was_drifting:
			_end_skid_ribbons()
		if _drift_grace_timer > 0.0:
			_drift_grace_timer -= delta
			if _drift_grace_timer <= 0.0 and active_drift_score > 0.0:
				var banked := int(round(active_drift_score))
				total_score += banked
				if not is_bot:
					if banked > best_drift:
						best_drift = banked
						drift_event.emit("NEW BEST +%d!" % banked, Color("#F5A623"))
					elif banked >= 320:
						drift_event.emit("SWEET DRIFT +%d" % banked, Color("#FF7CA8"))
				active_drift_score = 0.0
				combo_mult = 1.0
				_drift_hold_timer = 0.0

	_was_drifting = is_drifting
	rotation = heading

	if _smoke_left:
		_smoke_left.emitting = is_drifting
	if _smoke_right:
		_smoke_right.emitting = is_drifting

	if not is_bot:
		_update_audio()
	queue_redraw()

func _update_lap_progress() -> void:
	var half := Track2D.SAMPLES / 2
	if _track_idx > half - 40 and _track_idx < half + 40:
		_passed_halfway = true

	# Detect crossing the Start/Finish line (wrapping from near SAMPLES-1 -> near 0)
	if _prev_track_idx > Track2D.SAMPLES - 60 and _track_idx < 60:
		if _passed_halfway:
			laps_completed += 1
			current_lap = laps_completed + 1
			_passed_halfway = false
			lap_completed.emit(self, current_lap)

	# Continuous progress for accurate 1st/2nd/3rd/4th standings (handles grid behind start line cleanly)
	if laps_completed == 0 and not _passed_halfway and _track_idx > Track2D.SAMPLES - 50:
		race_progress = -float(Track2D.SAMPLES - _track_idx) / float(Track2D.SAMPLES)
	else:
		race_progress = float(laps_completed) + float(_track_idx) / float(Track2D.SAMPLES)

func _start_skid_ribbons() -> void:
	if _skid_parent == null:
		return
	var col := Color(0.28, 0.25, 0.36, 0.34)
	if combo_mult >= 2.5 and not is_bot:
		var rc: Color = PAINT_PRESETS[paint_index]["ribbon"]
		col = Color(rc.r, rc.g, rc.b, 0.55)

	_skid_left = _make_ribbon(col)
	_skid_right = _make_ribbon(col)
	_skid_parent.add_child(_skid_left)
	_skid_parent.add_child(_skid_right)
	_skid_segments.append(_skid_left)
	_skid_segments.append(_skid_right)

	while _skid_segments.size() > MAX_SKID_SEGMENTS:
		var old: Line2D = _skid_segments.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _make_ribbon(col: Color) -> Line2D:
	var l := Line2D.new()
	l.width = 7.0
	l.default_color = col
	l.joint_mode = Line2D.LINE_JOINT_ROUND
	l.begin_cap_mode = Line2D.LINE_CAP_ROUND
	l.end_cap_mode = Line2D.LINE_CAP_ROUND
	return l

func _append_skid_points() -> void:
	if _skid_left == null or _skid_right == null:
		_start_skid_ribbons()
	var wl := to_global(Vector2(-18.0, -13.5))
	var wr := to_global(Vector2(-18.0, 13.5))
	if _skid_left.get_point_count() == 0 or _skid_left.get_point_position(_skid_left.get_point_count() - 1).distance_to(wl) > 6.5:
		_skid_left.add_point(wl)
		_skid_right.add_point(wr)
		# A very long ribbon is rebuilt on every new point: continue on a fresh one
		if _skid_left.get_point_count() >= MAX_SKID_POINTS:
			_start_skid_ribbons()
			_skid_left.add_point(wl)
			_skid_right.add_point(wr)

func _end_skid_ribbons() -> void:
	_skid_left = null
	_skid_right = null

func _draw() -> void:
	var preset: Dictionary = PAINT_PRESETS[paint_index]
	var body_col: Color = preset["body"]
	var stripe_col: Color = preset["stripe"]

	# 1. Soft offset cartoon drop shadow
	var sh := Vector2(6.5, 8.5).rotated(-rotation)
	_draw_rounded_box(Rect2(-29 + sh.x, -16 + sh.y, 58, 32), Color(0.24, 0.22, 0.36, 0.23))

	# 2. Prominent Counter-Steering Front Wheels (with crisp rim accent so counter-steer pops visually!)
	for wy in [-16.8, 16.8]:
		draw_set_transform(Vector2(15.5, wy), _visual_steer, Vector2.ONE)
		draw_rect(Rect2(-8.0, -4.2, 16.0, 8.4), COL_INK, true)
		# Bright outer rim glint so wheel angle is crystal clear on mobile
		var rim_y := -2.8 if wy < 0.0 else 1.2
		draw_rect(Rect2(-4.5, rim_y, 9.0, 1.8), Color("#FFE596"), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Rear wheels
	for wy in [-16.5, 16.5]:
		draw_rect(Rect2(-22.5, wy - 4.0, 15.0, 8.0), COL_INK, true)
		var rim_y := -2.6 if wy < 0.0 else 1.0
		draw_rect(Rect2(-19.5, wy + rim_y, 9.0, 1.6), Color("#FFE596"), true)

	# 3. Exhaust cute backfire pop
	if _backfire_timer > 0.0:
		for ey in [-8.0, 8.0]:
			draw_circle(Vector2(-32.5, ey), 6.5, COL_INK)
			draw_circle(Vector2(-32.5, ey), 4.5, Color("#FFE27A"))
			draw_circle(Vector2(-35.5, ey), 3.0, Color("#FF94B4"))

	# 4. Main Cartoon JDM Body
	_draw_rounded_box(Rect2(-29, -15.5, 58, 31), COL_INK)
	_draw_rounded_box(Rect2(-26, -12.5, 52, 25), body_col)
	draw_rect(Rect2(-24, -4.5, 48, 9.0), stripe_col, true)
	draw_rect(Rect2(10, -10.0, 12, 3.2), Color(1.0, 1.0, 1.0, 0.55), true)

	# 5. Windshield & Cabin Roof
	draw_rect(Rect2(-13, -10.2, 22, 20.4), COL_INK, true)
	draw_rect(Rect2(-10.5, -8.2, 17, 16.4), Color("#6B77A8"), true)
	draw_rect(Rect2(-6.5, -7.2, 9.5, 14.4), body_col.lightened(0.14), true)
	draw_rect(Rect2(-6.5, -7.2, 9.5, 14.4), COL_INK, false, 2.0)
	draw_line(Vector2(4.5, -6.2), Vector2(4.5, 3.2), Color(1.0, 1.0, 1.0, 0.65), 2.2, true)

	# 6. Iconic JDM GT Rear Wing Spoiler
	draw_rect(Rect2(-28.5, -16.5, 7.5, 33.0), COL_INK, true)
	draw_rect(Rect2(-26.5, -14.5, 3.8, 29.0), body_col.darkened(0.15), true)

	# 7. Headlights & Coral-Red Braking/Drift Taillights
	for hy in [-8.8, 8.8]:
		draw_circle(Vector2(24.5, hy), 3.6, COL_INK)
		draw_circle(Vector2(24.5, hy), 2.4, Color("#FFF9D6"))

	var braking := (input_brake > 0.1 or input_drift or is_drifting)
	var tail_col := Color("#FF4D6D") if braking else Color("#FF8FA3")
	for ty in [-9.2, 9.2]:
		if braking:
			draw_circle(Vector2(-26.0, ty), 7.2, Color(1.0, 0.35, 0.50, 0.35))
		draw_circle(Vector2(-25.5, ty), 3.2, COL_INK)
		draw_circle(Vector2(-25.5, ty), 2.1, tail_col)

func _draw_rounded_box(r: Rect2, col: Color) -> void:
	var rad := 7.0
	draw_rect(Rect2(r.position.x + rad, r.position.y, r.size.x - rad * 2.0, r.size.y), col, true)
	draw_rect(Rect2(r.position.x, r.position.y + rad, r.size.x, r.size.y - rad * 2.0), col, true)
	draw_circle(Vector2(r.position.x + rad, r.position.y + rad), rad, col)
	draw_circle(Vector2(r.end.x - rad, r.position.y + rad), rad, col)
	draw_circle(Vector2(r.position.x + rad, r.end.y - rad), rad, col)
	draw_circle(Vector2(r.end.x - rad, r.end.y - rad), rad, col)

func _build_bot_name_tag() -> void:
	_name_tag = Label.new()
	_name_tag.text = racer_name
	_name_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_tag.custom_minimum_size = Vector2(76, 22)
	_name_tag.add_theme_font_size_override("font_size", 13)
	_name_tag.add_theme_color_override("font_color", Color("#FFFBF5"))
	_name_tag.add_theme_color_override("font_outline_color", COL_INK)
	_name_tag.add_theme_constant_override("outline_size", 5)
	_name_tag.z_index = 15
	add_child(_name_tag)

func _build_particles() -> void:
	var puff_tex := _make_cartoon_puff_texture()
	_smoke_left = _create_smoke_2d(Vector2(-22.0, -13.5), puff_tex)
	_smoke_right = _create_smoke_2d(Vector2(-22.0, 13.5), puff_tex)
	add_child(_smoke_left)
	add_child(_smoke_right)

	_sparkles = CPUParticles2D.new()
	_sparkles.emitting = false
	_sparkles.one_shot = true
	_sparkles.amount = 10
	_sparkles.lifetime = 0.45
	_sparkles.explosiveness = 0.85
	_sparkles.direction = Vector2(-1.0, 0.0)
	_sparkles.spread = 80.0
	_sparkles.initial_velocity_min = 80.0
	_sparkles.initial_velocity_max = 165.0
	_sparkles.gravity = Vector2.ZERO
	_sparkles.scale_amount_min = 0.45
	_sparkles.scale_amount_max = 0.9
	_sparkles.texture = _make_sparkle_texture()
	_sparkles.position = Vector2(-20.0, 0.0)
	add_child(_sparkles)

func _create_smoke_2d(pos: Vector2, tex: Texture2D) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = pos
	p.emitting = false
	p.amount = 18 if is_bot else 24
	p.lifetime = 0.62
	p.local_coords = false
	p.direction = Vector2(-1.0, 0.0)
	p.spread = 38.0
	p.initial_velocity_min = 32.0
	p.initial_velocity_max = 82.0
	p.gravity = Vector2.ZERO
	p.scale_amount_min = 0.45
	p.scale_amount_max = 1.25
	p.texture = tex
	p.color = Color(1.0, 0.98, 0.96, 0.78)
	return p

func _make_cartoon_puff_texture() -> ImageTexture:
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var center := Vector2(sz * 0.5, sz * 0.5)
	for y in sz:
		for x in sz:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center)
			if d <= 12.0:
				img.set_pixel(x, y, Color(1.0, 0.99, 0.97, 0.92))
			elif d <= 14.5:
				img.set_pixel(x, y, Color(0.23, 0.20, 0.30, 0.45))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _make_sparkle_texture() -> ImageTexture:
	var sz := 24
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := sz * 0.5
	for y in sz:
		for x in sz:
			var dx := absf(x + 0.5 - c)
			var dy := absf(y + 0.5 - c)
			if (dx + dy) < 9.0 and (dx < 3.5 or dy < 3.5):
				img.set_pixel(x, y, Color("#FFE27A"))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _build_audio() -> void:
	var eng_stream := load("res://assets/audio/engine_loop.wav")
	if eng_stream is AudioStreamWAV:
		eng_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		eng_stream.loop_begin = 0
		eng_stream.loop_end = roundi(eng_stream.get_length() * eng_stream.mix_rate)
		_engine_sfx = AudioStreamPlayer.new()
		_engine_sfx.stream = eng_stream
		_engine_sfx.volume_db = -17.0
		add_child(_engine_sfx)
		if is_inside_tree():
			_engine_sfx.play()

	var tire_stream := load("res://assets/audio/tire_drift.wav")
	if tire_stream is AudioStreamWAV:
		tire_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		tire_stream.loop_begin = 0
		tire_stream.loop_end = roundi(tire_stream.get_length() * tire_stream.mix_rate)
		_tire_sfx = AudioStreamPlayer.new()
		_tire_sfx.stream = tire_stream
		_tire_sfx.volume_db = -55.0
		add_child(_tire_sfx)
		if is_inside_tree():
			_tire_sfx.play()

func _update_audio() -> void:
	if audio_muted:
		return
	if _engine_sfx and _engine_sfx.playing:
		var norm := clampf(speed_kmh / 145.0, 0.0, 1.0)
		var gear_rpm := fmod(norm * 4.0, 1.0)
		var pitch := lerpf(0.76, 1.98, clampf(0.30 * norm + 0.70 * gear_rpm, 0.0, 1.0))
		if is_drifting:
			pitch += 0.14
		_engine_sfx.pitch_scale = lerpf(_engine_sfx.pitch_scale, pitch, 0.18)
		_engine_sfx.volume_db = lerpf(-18.0, -10.5, clampf(input_gas * 0.6 + norm * 0.4, 0.0, 1.0))

	if _tire_sfx and _tire_sfx.playing:
		var target_db := -13.0 if is_drifting else -54.0
		_tire_sfx.volume_db = lerpf(_tire_sfx.volume_db, target_db, 0.22)
		_tire_sfx.pitch_scale = lerpf(0.90, 1.24, clampf(drift_angle_deg / 42.0, 0.0, 1.0))
