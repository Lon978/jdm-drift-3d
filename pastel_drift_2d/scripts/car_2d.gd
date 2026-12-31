class_name Car2D
extends Node2D

# 2D Top-Down Soft Pastel Cartoon JDM Drift Car
# Crisp vector cartoon body with warm ink outlines, visible steering front wheels,
# GT wing, glowing coral brake lights, cute smoke puffs, dual Line2D tire ribbons,
# comic drift score popups, and tactile arcade drift physics tuned for Android touch.

signal drift_event(text: String, accent: Color)

const MAX_SPEED := 680.0
const REVERSE_MAX := 210.0
const ACCEL := 440.0
const BRAKE_DECEL := 560.0
const COAST_DECEL := 145.0
const CAR_MARGIN := 24.0

const COL_INK := Color("#3A334C")

const PAINT_PRESETS := [
	{"name": "SAKURA PINK", "body": Color("#FF9EC4"), "stripe": Color("#FFF5F9"), "ribbon": Color("#FF7CA8")},
	{"name": "MATCHA MINT", "body": Color("#8CE0B8"), "stripe": Color("#F2FFF8"), "ribbon": Color("#5AC896")},
	{"name": "SKY SODA", "body": Color("#8AD0FF"), "stripe": Color("#F2FAFF"), "ribbon": Color("#5AB0F0")},
	{"name": "BUTTER CREAM", "body": Color("#FFE082"), "stripe": Color("#FFFDF2"), "ribbon": Color("#F5B841")},
	{"name": "LAVENDER MILK", "body": Color("#C9A8FF"), "stripe": Color("#F9F5FF"), "ribbon": Color("#9F72F2")},
]

# Inputs from multitouch HUD + keyboard
var input_steer: float = 0.0
var input_gas: float = 0.0
var input_brake: float = 0.0
var input_drift: bool = false

# Telemetry
var velocity: Vector2 = Vector2.ZERO
var heading: float = 0.0
var speed_kmh: float = 0.0
var drift_angle_deg: float = 0.0
var is_drifting: bool = false
var active_drift_score: float = 0.0
var total_score: int = 0
var best_drift: int = 0
var combo_mult: float = 1.0
var paint_index: int = 0
var audio_muted: bool = false
var shake_amount: float = 0.0

var _track: Track2D
var _track_idx: int = 0
var _visual_steer: float = 0.0
var _drift_hold_timer: float = 0.0
var _drift_grace_timer: float = 0.0
var _wall_tap_cooldown: float = 0.0
var _backfire_timer: float = 0.0
var _was_drifting: bool = false

# Dual tire skid mark ribbon trails (managed on parent world layer beneath car)
var _skid_parent: Node2D
var _skid_left: Line2D
var _skid_right: Line2D
var _skid_segments: Array[Line2D] = []
const MAX_SKID_SEGMENTS := 28

# Fluffy cartoon smoke & exhaust sparkle particles
var _smoke_left: CPUParticles2D
var _smoke_right: CPUParticles2D
var _sparkles: CPUParticles2D

var _engine_sfx: AudioStreamPlayer
var _tire_sfx: AudioStreamPlayer

func setup(track: Track2D, skid_layer: Node2D) -> void:
	_track = track
	_skid_parent = skid_layer
	_build_particles()
	_build_audio()
	reset_to_start()

func reset_to_start() -> void:
	if _track == null:
		return
	global_position = _track.get_start_position()
	heading = _track.get_start_angle()
	rotation = heading
	velocity = Vector2.ZERO
	_track_idx = 0
	active_drift_score = 0.0
	combo_mult = 1.0
	_drift_hold_timer = 0.0
	_drift_grace_timer = 0.0
	is_drifting = false
	_end_skid_ribbons()
	queue_redraw()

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

func _physics_process(delta: float) -> void:
	if _track == null:
		return

	_wall_tap_cooldown = maxf(0.0, _wall_tap_cooldown - delta)
	_backfire_timer = maxf(0.0, _backfire_timer - delta)
	shake_amount = lerpf(shake_amount, 0.0, clampf(delta * 10.0, 0.0, 1.0))

	# 1. Rotate car heading FIRST using current speed so existing momentum creates real drift slip!
	var prev_fwd := Vector2(cos(heading), sin(heading))
	var prev_fwd_speed := velocity.dot(prev_fwd)
	var speed := velocity.length()

	var drift_pressed := input_drift and (speed > 75.0 or input_gas > 0.05)
	var rev_sign := -1.0 if prev_fwd_speed < -15.0 else 1.0
	var speed_factor := clampf(speed / 120.0, 0.28 if (input_gas > 0.05 or input_drift) else 0.0, 1.0)

	var turn_rate := 2.85 if drift_pressed else 2.20
	heading += input_steer * turn_rate * speed_factor * rev_sign * delta

	# 2. Compute NEW basis AFTER rotation and project existing velocity onto it (true drift inertia!)
	var fwd := Vector2(cos(heading), sin(heading))
	var right := Vector2(-fwd.y, fwd.x)

	var fwd_speed := velocity.dot(fwd)
	var lat_speed := velocity.dot(right)

	# 3. Throttle / Auto-Power while holding DRIFT (so one right thumb on DRIFT powers through corners!)
	if input_gas > 0.05:
		var boost := 1.12 if (drift_pressed or is_drifting) else 1.0
		fwd_speed += ACCEL * boost * input_gas * delta
	elif input_drift:
		var target_drift_spd := MAX_SPEED * 0.78
		if fwd_speed < target_drift_spd:
			fwd_speed += ACCEL * 0.96 * delta
		else:
			fwd_speed = move_toward(fwd_speed, target_drift_spd, 80.0 * delta)
	elif input_brake > 0.05:
		if fwd_speed > 20.0:
			fwd_speed = maxf(0.0, fwd_speed - BRAKE_DECEL * input_brake * delta)
		else:
			fwd_speed -= ACCEL * 0.55 * input_brake * delta
	else:
		fwd_speed = move_toward(fwd_speed, 0.0, COAST_DECEL * delta)

	fwd_speed = clampf(fwd_speed, -REVERSE_MAX, MAX_SPEED)

	# 4. Smooth tail-kick on DRIFT + Steer and balanced lateral grip for controllable wide slides
	if drift_pressed and absf(input_steer) > 0.1:
		lat_speed -= input_steer * 145.0 * delta

	var grip := 1.65 if drift_pressed else (3.0 if is_drifting else 8.8)
	lat_speed = lerpf(lat_speed, 0.0, clampf(grip * delta, 0.0, 1.0))

	# Cap lateral slip so drifts stay bold (~48 deg max) without uncontrollable spinouts
	var max_lat := maxf(55.0, absf(fwd_speed) * 1.05)
	lat_speed = clampf(lat_speed, -max_lat, max_lat)

	velocity = fwd * fwd_speed + right * lat_speed
	global_position += velocity * delta

	# Smooth soft-cushion guardrail containment & anti-pin wall glide
	var frame := _track.get_closest_frame(global_position, _track_idx)
	_track_idx = frame["index"]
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
			# Gently steer nose back toward track direction if pointed steeply into the wall (prevents nose-pinning!)
			var nose_into_wall := fwd.dot(wall_normal)
			if nose_into_wall < -0.25:
				var desired_tan := track_tan if fwd.dot(track_tan) >= 0.0 else -track_tan
				heading = lerp_angle(heading, desired_tan.angle(), 0.22)
			shake_amount = clampf(impact / 30.0, 2.0, 10.0)
			if impact > 210.0 and active_drift_score > 100.0:
				active_drift_score = 0.0
				combo_mult = 1.0
				drift_event.emit("BONK!", Color("#FF7B89"))
			elif impact > 35.0 and is_drifting and _wall_tap_cooldown <= 0.0:
				active_drift_score += 250.0
				_wall_tap_cooldown = 1.6
				if _sparkles:
					_sparkles.emitting = true
				drift_event.emit("WALL KISS +250!", Color("#FF82B2"))

	# Telemetry & Drift Combo Scoring
	speed = velocity.length()
	speed_kmh = speed * 0.255 # Scales ~680 px/s -> ~173 km/h
	if speed > 45.0 and fwd_speed > 30.0:
		var cos_a := clampf(fwd.dot(velocity.normalized()), -1.0, 1.0)
		drift_angle_deg = rad_to_deg(acos(cos_a))
	else:
		drift_angle_deg = 0.0

	is_drifting = (speed > 105.0 and fwd_speed > 35.0 and (drift_angle_deg > 10.0 or (drift_pressed and absf(input_steer) > 0.1)))

	if is_drifting:
		if not _was_drifting:
			_backfire_timer = 0.20
			_start_skid_ribbons()
			if _sparkles:
				_sparkles.emitting = true
		_drift_hold_timer += delta
		_drift_grace_timer = 0.65
		combo_mult = clampf(1.0 + floorf(_drift_hold_timer / 2.0) * 0.5, 1.0, 5.0)
		active_drift_score += (drift_angle_deg * (speed * 0.065) * 0.42) * combo_mult * delta
		_append_skid_points()
	else:
		if _was_drifting:
			_end_skid_ribbons()
		if _drift_grace_timer > 0.0:
			_drift_grace_timer -= delta
			if _drift_grace_timer <= 0.0 and active_drift_score > 0.0:
				var banked := int(round(active_drift_score))
				total_score += banked
				if banked > best_drift:
					best_drift = banked
					drift_event.emit("NEW BEST +%d!" % banked, Color("#F5A623"))
				elif banked >= 350:
					drift_event.emit("SWEET DRIFT +%d" % banked, Color("#FF7CA8"))
				active_drift_score = 0.0
				combo_mult = 1.0
				_drift_hold_timer = 0.0

	_was_drifting = is_drifting
	rotation = heading
	_visual_steer = lerpf(_visual_steer, input_steer * 0.48, clampf(delta * 14.0, 0.0, 1.0))

	if _smoke_left:
		_smoke_left.emitting = is_drifting
	if _smoke_right:
		_smoke_right.emitting = is_drifting

	_update_audio()
	queue_redraw()

func _start_skid_ribbons() -> void:
	if _skid_parent == null:
		return
	var col := Color(0.28, 0.25, 0.36, 0.38)
	if combo_mult >= 2.5:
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
	l.width = 7.5
	l.default_color = col
	l.joint_mode = Line2D.LINE_JOINT_ROUND
	l.begin_cap_mode = Line2D.LINE_CAP_ROUND
	l.end_cap_mode = Line2D.LINE_CAP_ROUND
	l.antialiased = true
	return l

func _append_skid_points() -> void:
	if _skid_left == null or _skid_right == null:
		_start_skid_ribbons()
	var wl := to_global(Vector2(-18.0, -13.0))
	var wr := to_global(Vector2(-18.0, 13.0))
	if _skid_left.get_point_count() == 0 or _skid_left.get_point_position(_skid_left.get_point_count() - 1).distance_to(wl) > 6.0:
		_skid_left.add_point(wl)
		_skid_right.add_point(wr)

func _end_skid_ribbons() -> void:
	_skid_left = null
	_skid_right = null

func _draw() -> void:
	var preset: Dictionary = PAINT_PRESETS[paint_index]
	var body_col: Color = preset["body"]
	var stripe_col: Color = preset["stripe"]

	# 1. Soft offset cartoon drop shadow (rotated counter to car heading so light comes from top-left!)
	var sh := Vector2(6.0, 8.0).rotated(-rotation)
	_draw_rounded_box(Rect2(-28 + sh.x, -15 + sh.y, 56, 30), Color(0.24, 0.22, 0.36, 0.24))

	# 2. Cute visible front wheels turning when steering!
	for wy in [-15.5, 15.5]:
		draw_set_transform(Vector2(15.0, wy), _visual_steer, Vector2.ONE)
		draw_rect(Rect2(-6.5, -3.5, 13.0, 7.0), COL_INK, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Rear wheels tucked cleanly
	for wy in [-15.5, 15.5]:
		draw_rect(Rect2(-21.5, wy - 3.5, 13.0, 7.0), COL_INK, true)

	# 3. Exhaust cute backfire star pop!
	if _backfire_timer > 0.0:
		for ey in [-8.0, 8.0]:
			draw_circle(Vector2(-32.0, ey), 6.5, COL_INK)
			draw_circle(Vector2(-32.0, ey), 4.5, Color("#FFE27A"))
			draw_circle(Vector2(-35.0, ey), 3.0, Color("#FF94B4"))

	# 4. Main Cartoon JDM Body (thick dark-plum ink outline + soft pastel fill)
	_draw_rounded_box(Rect2(-29, -16, 58, 32), COL_INK)
	_draw_rounded_box(Rect2(-26, -13, 52, 26), body_col)

	# Cute racing stripe + bright glossy hood reflection
	draw_rect(Rect2(-24, -4.5, 48, 9.0), stripe_col, true)
	draw_rect(Rect2(10, -10.5, 12, 3.5), Color(1.0, 1.0, 1.0, 0.55), true)

	# 5. Cute Front Windshield & Rear Window (soft sky-indigo tint + white shine)
	draw_rect(Rect2(-13, -10.5, 22, 21), COL_INK, true)
	draw_rect(Rect2(-10.5, -8.5, 17, 17), Color("#6B77A8"), true)
	# Roof center panel matching body
	draw_rect(Rect2(-6.5, -7.5, 9.5, 15), body_col.lightened(0.14), true)
	draw_rect(Rect2(-6.5, -7.5, 9.5, 15), COL_INK, false, 2.0)
	# Windshield cartoon gloss highlight line
	draw_line(Vector2(4.5, -6.5), Vector2(4.5, 3.5), Color(1.0, 1.0, 1.0, 0.65), 2.2, true)

	# 6. Iconic JDM GT Rear Wing Spoiler!
	draw_rect(Rect2(-28.5, -16.5, 7.5, 33.0), COL_INK, true)
	draw_rect(Rect2(-26.5, -14.5, 3.8, 29.0), body_col.darkened(0.15), true)

	# 7. Headlights (warm cream glow) & Coral-Red Braking/Drift Taillights
	for hy in [-9.0, 9.0]:
		draw_circle(Vector2(24.5, hy), 3.6, COL_INK)
		draw_circle(Vector2(24.5, hy), 2.4, Color("#FFF9D6"))

	var braking := (input_brake > 0.1 or input_drift or is_drifting)
	var tail_col := Color("#FF4D6D") if braking else Color("#FF8FA3")
	for ty in [-9.5, 9.5]:
		if braking:
			draw_circle(Vector2(-26.0, ty), 7.0, Color(1.0, 0.35, 0.50, 0.35))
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

func _build_particles() -> void:
	# Soft fluffy round cream-white cartoon smoke puffs
	var puff_tex := _make_cartoon_puff_texture()
	_smoke_left = _create_smoke_2d(Vector2(-22.0, -13.0), puff_tex)
	_smoke_right = _create_smoke_2d(Vector2(-22.0, 13.0), puff_tex)
	add_child(_smoke_left)
	add_child(_smoke_right)

	# Cute pastel star sparkles on drift start / wall kiss
	_sparkles = CPUParticles2D.new()
	_sparkles.emitting = false
	_sparkles.one_shot = true
	_sparkles.amount = 10
	_sparkles.lifetime = 0.45
	_sparkles.explosiveness = 0.85
	_sparkles.direction = Vector2(-1.0, 0.0)
	_sparkles.spread = 70.0
	_sparkles.initial_velocity_min = 90.0
	_sparkles.initial_velocity_max = 180.0
	_sparkles.gravity = Vector2.ZERO
	_sparkles.scale_amount_min = 0.45
	_sparkles.scale_amount_max = 0.9
	_sparkles.texture = _make_sparkle_texture()
	_sparkles.position = Vector2(-24.0, 0.0)
	add_child(_sparkles)

func _create_smoke_2d(pos: Vector2, tex: Texture2D) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = pos
	p.emitting = false
	p.amount = 22
	p.lifetime = 0.62
	p.local_coords = false
	p.direction = Vector2(-1.0, 0.0)
	p.spread = 38.0
	p.initial_velocity_min = 35.0
	p.initial_velocity_max = 90.0
	p.gravity = Vector2.ZERO
	p.scale_amount_min = 0.45
	p.scale_amount_max = 1.25
	p.texture = tex
	p.color = Color(1.0, 0.98, 0.96, 0.82)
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
		eng_stream.loop_end = eng_stream.data.size() / 2
		_engine_sfx = AudioStreamPlayer.new()
		_engine_sfx.stream = eng_stream
		_engine_sfx.volume_db = -17.0
		add_child(_engine_sfx)
		_engine_sfx.play()

	var tire_stream := load("res://assets/audio/tire_drift.wav")
	if tire_stream is AudioStreamWAV:
		tire_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		tire_stream.loop_begin = 0
		tire_stream.loop_end = tire_stream.data.size() / 2
		_tire_sfx = AudioStreamPlayer.new()
		_tire_sfx.stream = tire_stream
		_tire_sfx.volume_db = -55.0
		add_child(_tire_sfx)
		_tire_sfx.play()

func _update_audio() -> void:
	if audio_muted:
		return
	if _engine_sfx and _engine_sfx.playing:
		var norm := clampf(speed_kmh / 170.0, 0.0, 1.0)
		var gear_rpm := fmod(norm * 4.2, 1.0)
		var pitch := lerpf(0.80, 2.10, clampf(0.28 * norm + 0.72 * gear_rpm, 0.0, 1.0))
		if is_drifting:
			pitch += 0.14
		_engine_sfx.pitch_scale = lerpf(_engine_sfx.pitch_scale, pitch, 0.18)
		_engine_sfx.volume_db = lerpf(-18.0, -10.0, clampf(input_gas * 0.6 + norm * 0.4, 0.0, 1.0))

	if _tire_sfx and _tire_sfx.playing:
		var target_db := -13.0 if is_drifting else -54.0
		_tire_sfx.volume_db = lerpf(_tire_sfx.volume_db, target_db, 0.22)
		_tire_sfx.pitch_scale = lerpf(0.92, 1.25, clampf(drift_angle_deg / 45.0, 0.0, 1.0))
