class_name JdmCar
extends Node3D

# 3D Japanese JDM Drift Car (Silvia S15 / Skyline R34 inspired coupe)
# Features PBR scratched metallic paint, glowing quad taillights, volumetric headlights,
# dynamic body roll/pitch, rotating/steering deep-dish wheels, exhaust flames, tire smoke,
# instanced wet skid marks, and tactile arcade-sim drift physics tuned for Android touch.

signal drift_event(text: String, accent: Color)

const MAX_SPEED := 46.0          # ~165 km/h
const REVERSE_MAX := 14.0
const ACCEL := 26.0
const BRAKE_DECEL := 34.0
const COAST_DECEL := 7.5
const WALL_LIMIT_MARGIN := 1.15  # Car half-width clearance from guardrail

const PAINT_PRESETS := [
	{"name": "MIDNIGHT PURPLE", "color": Color(0.24, 0.08, 0.42), "underglow": Color(0.95, 0.14, 0.72)},
	{"name": "BAYSIDE BLUE", "color": Color(0.05, 0.24, 0.72), "underglow": Color(0.0, 0.90, 1.0)},
	{"name": "CHAMPION WHITE", "color": Color(0.86, 0.88, 0.92), "underglow": Color(1.0, 0.20, 0.45)},
	{"name": "CRIMSON GT", "color": Color(0.68, 0.06, 0.10), "underglow": Color(1.0, 0.55, 0.08)},
	{"name": "TOUGE GOLD", "color": Color(0.82, 0.58, 0.08), "underglow": Color(0.10, 0.95, 0.65)},
]

# Input state (driven by multitouch HUD + keyboard)
var input_steer: float = 0.0
var input_gas: float = 0.0
var input_brake: float = 0.0
var input_drift: bool = false

# Public telemetry for HUD & Camera
var velocity: Vector3 = Vector3.ZERO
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

var _track: TrackData
var _track_idx: int = 0
var _drift_hold_timer: float = 0.0
var _drift_grace_timer: float = 0.0
var _wall_tap_cooldown: float = 0.0
var _wheel_spin: float = 0.0
var _visual_steer: float = 0.0
var _backfire_timer: float = 0.0
var _was_drifting: bool = false
var _skid_timer: float = 0.0

# Scene child references
var _body_pivot: Node3D
var _body_mat: StandardMaterial3D
var _tail_mat: StandardMaterial3D
var _underglow_mat: StandardMaterial3D
var _underglow_light: OmniLight3D
var _flame_left: MeshInstance3D
var _flame_right: MeshInstance3D
var _front_pivots: Array[Node3D] = []
var _wheel_meshes: Array[Node3D] = []
var _smoke_left: CPUParticles3D
var _smoke_right: CPUParticles3D
var _sparks: CPUParticles3D
var _skid_multimesh: MultiMeshInstance3D
var _skid_cursor: int = 0
const MAX_SKIDS := 260

var _engine_sfx: AudioStreamPlayer
var _tire_sfx: AudioStreamPlayer

func setup(track: TrackData, skid_parent: Node3D) -> void:
	_track = track
	_build_car_visuals()
	_build_skid_marks(skid_parent)
	_build_audio()
	reset_to_start()

func reset_to_start() -> void:
	if _track == null:
		return
	global_position = _track.get_start_position() + Vector3(0.0, 0.0, 0.0)
	heading = _track.get_start_heading()
	rotation = Vector3(0.0, heading, 0.0)
	velocity = Vector3.ZERO
	_track_idx = 0
	active_drift_score = 0.0
	combo_mult = 1.0
	_drift_hold_timer = 0.0
	_drift_grace_timer = 0.0
	is_drifting = false

func cycle_paint() -> String:
	paint_index = (paint_index + 1) % PAINT_PRESETS.size()
	var preset: Dictionary = PAINT_PRESETS[paint_index]
	if _body_mat:
		_body_mat.albedo_color = preset["color"]
	if _underglow_mat:
		_underglow_mat.albedo_color = preset["underglow"]
		_underglow_mat.emission = preset["underglow"]
	if _underglow_light:
		_underglow_light.light_color = preset["underglow"]
	return preset["name"]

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

	# 1. Rotate heading FIRST so existing momentum creates real drift slip angle!
	var prev_fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	var prev_fwd_speed := velocity.dot(prev_fwd)
	var speed := velocity.length()

	var drift_pressed := input_drift and (speed > 5.5 or input_gas > 0.05)
	var reverse_sign := -1.0 if prev_fwd_speed < -0.5 else 1.0
	var speed_factor := clampf(speed / 9.5, 0.28 if (input_gas > 0.05 or input_drift) else 0.0, 1.0)

	var turn_rate := 2.75 if drift_pressed else 2.15
	heading += (-input_steer) * turn_rate * speed_factor * reverse_sign * delta

	# 2. Compute NEW basis AFTER yaw and project existing velocity onto it (true drift inertia!)
	var fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	var right := Vector3(cos(heading), 0.0, -sin(heading))

	var fwd_speed := velocity.dot(fwd)
	var lat_speed := velocity.dot(right)

	# 3. Throttle / Auto-Power while holding DRIFT so one right thumb powers through bends!
	if input_gas > 0.05:
		var boost := 1.12 if (drift_pressed or is_drifting) else 1.0
		fwd_speed += ACCEL * boost * input_gas * delta
	elif input_drift:
		var target_drift_spd := MAX_SPEED * 0.78
		if fwd_speed < target_drift_spd:
			fwd_speed += ACCEL * 0.95 * delta
		else:
			fwd_speed = move_toward(fwd_speed, target_drift_spd, 6.0 * delta)
	elif input_brake > 0.05:
		if fwd_speed > 1.5:
			fwd_speed = maxf(0.0, fwd_speed - BRAKE_DECEL * input_brake * delta)
		else:
			fwd_speed -= ACCEL * 0.55 * input_brake * delta
	else:
		fwd_speed = move_toward(fwd_speed, 0.0, COAST_DECEL * delta)

	fwd_speed = clampf(fwd_speed, -REVERSE_MAX, MAX_SPEED)

	# 4. Smooth tail-kick on DRIFT + Steer and balanced lateral grip for controllable wide slides
	if drift_pressed and absf(input_steer) > 0.1:
		lat_speed -= input_steer * 12.0 * delta

	var target_grip := 1.65 if drift_pressed else (2.9 if is_drifting else 8.2)
	lat_speed = lerpf(lat_speed, 0.0, clampf(target_grip * delta, 0.0, 1.0))

	var max_lat := maxf(4.5, absf(fwd_speed) * 1.05)
	lat_speed = clampf(lat_speed, -max_lat, max_lat)

	velocity = fwd * fwd_speed + right * lat_speed
	global_position += velocity * delta
	global_position.y = 0.0

	# Smooth guardrail containment & anti-pin wall glide
	var frame := _track.get_closest_frame(global_position, _track_idx)
	_track_idx = frame["index"]
	var max_offset := TrackData.ROAD_HALF_WIDTH - WALL_LIMIT_MARGIN
	var lat_off: float = frame["lateral"]

	if absf(lat_off) > max_offset:
		var side := signf(lat_off)
		var wall_normal: Vector3 = -frame["right"] * side
		var track_tan: Vector3 = frame["tangent"]
		global_position = frame["center"] + frame["right"] * (side * max_offset)
		var into_wall := velocity.dot(wall_normal)
		if into_wall < 0.0:
			var impact := absf(into_wall)
			velocity -= wall_normal * into_wall * 1.12
			velocity *= 0.92
			if fwd.dot(wall_normal) < -0.25:
				var desired_tan := track_tan if fwd.dot(track_tan) >= 0.0 else -track_tan
				var target_yaw := atan2(-desired_tan.x, -desired_tan.z)
				heading = lerp_angle(heading, target_yaw, 0.22)
			if _sparks:
				_sparks.emitting = true
			if impact > 11.5 and active_drift_score > 100.0:
				active_drift_score = 0.0
				combo_mult = 1.0
				drift_event.emit("CRASH!", Color(1.0, 0.25, 0.30))
			elif impact > 2.2 and is_drifting and _wall_tap_cooldown <= 0.0:
				active_drift_score += 250.0
				_wall_tap_cooldown = 1.6
				drift_event.emit("WALL TAP +250!", Color(0.0, 0.95, 1.0))

	# Telemetry & Drift Scoring
	speed = velocity.length()
	speed_kmh = speed * 3.6
	if speed > 3.0 and fwd_speed > 2.0:
		var vel_dir := velocity.normalized()
		var cos_a := clampf(fwd.dot(vel_dir), -1.0, 1.0)
		drift_angle_deg = rad_to_deg(acos(cos_a))
	else:
		drift_angle_deg = 0.0

	is_drifting = (speed > 7.5 and fwd_speed > 2.5 and (drift_angle_deg > 10.0 or (drift_pressed and absf(input_steer) > 0.1)))

	if is_drifting:
		if not _was_drifting:
			_backfire_timer = 0.22
		_drift_hold_timer += delta
		_drift_grace_timer = 0.65
		combo_mult = clampf(1.0 + floor(_drift_hold_timer / 2.2) * 0.5, 1.0, 5.0)
		active_drift_score += (drift_angle_deg * speed * 0.38) * combo_mult * delta
	else:
		if _drift_grace_timer > 0.0:
			_drift_grace_timer -= delta
			if _drift_grace_timer <= 0.0 and active_drift_score > 0.0:
				var banked := int(round(active_drift_score))
				total_score += banked
				if banked > best_drift:
					best_drift = banked
					drift_event.emit("NEW BEST +%d!" % banked, Color(1.0, 0.84, 0.22))
				elif banked >= 400:
					drift_event.emit("CLEAN DRIFT +%d" % banked, Color(1.0, 0.30, 0.78))
				active_drift_score = 0.0
				combo_mult = 1.0
				_drift_hold_timer = 0.0

	_was_drifting = is_drifting
	rotation = Vector3(0.0, heading, 0.0)

	_update_visuals(delta, fwd_speed, lat_speed)
	_update_audio(speed_kmh)

func _update_visuals(delta: float, fwd_speed: float, lat_speed: float) -> void:
	# Dynamic JDM body roll & pitch suspension feel
	if _body_pivot:
		var target_roll := clampf(-lat_speed * 0.016 - input_steer * 0.035, -0.14, 0.14)
		var target_pitch := clampf((input_gas * 0.032) - (input_brake * 0.045), -0.06, 0.05)
		_body_pivot.rotation.z = lerpf(_body_pivot.rotation.z, target_roll, delta * 9.0)
		_body_pivot.rotation.x = lerpf(_body_pivot.rotation.x, target_pitch, delta * 9.0)

	# Front wheel steering angle (includes counter-steer visuals during drift)
	_visual_steer = lerpf(_visual_steer, -input_steer * 0.48, delta * 12.0)
	for pivot in _front_pivots:
		pivot.rotation.y = _visual_steer

	# Spin all 4 wheels
	_wheel_spin -= (fwd_speed / 0.34) * delta
	for w in _wheel_meshes:
		w.rotation.x = _wheel_spin

	# Taillight brake/drift flare (HDR emissive glow!)
	if _tail_mat:
		var flare := 6.5 if (input_brake > 0.1 or input_drift or is_drifting) else 2.8
		_tail_mat.emission_energy_multiplier = lerpf(_tail_mat.emission_energy_multiplier, flare, delta * 14.0)

	# Exhaust backfire flame pop
	var show_flame := _backfire_timer > 0.0
	if _flame_left:
		_flame_left.visible = show_flame
		if show_flame:
			var s := randf_range(0.75, 1.35)
			_flame_left.scale = Vector3(s, s, randf_range(0.8, 1.5))
	if _flame_right:
		_flame_right.visible = show_flame
		if show_flame:
			var s := randf_range(0.75, 1.35)
			_flame_right.scale = Vector3(s, s, randf_range(0.8, 1.5))

	# Rear tire drift smoke
	if _smoke_left:
		_smoke_left.emitting = is_drifting
	if _smoke_right:
		_smoke_right.emitting = is_drifting

	# Lay instanced wet rubber skid marks when drifting
	if is_drifting and _skid_multimesh:
		_skid_timer += delta
		if _skid_timer >= 0.035:
			_skid_timer = 0.0
			_stamp_skid(Vector3(-0.82, 0.025, 1.38))
			_stamp_skid(Vector3(0.82, 0.025, 1.38))

func _stamp_skid(local_wheel_pos: Vector3) -> void:
	var mm := _skid_multimesh.multimesh
	var wp := to_global(local_wheel_pos)
	wp.y = 0.022
	var vel_yaw := atan2(-velocity.x, -velocity.z) if velocity.length_squared() > 1.0 else heading
	var basis := Basis(Vector3.UP, vel_yaw)
	mm.set_instance_transform(_skid_cursor, Transform3D(basis, wp))
	_skid_cursor = (_skid_cursor + 1) % MAX_SKIDS

func _update_audio(kmh: float) -> void:
	if audio_muted:
		return
	if _engine_sfx and _engine_sfx.playing:
		# Simulate 5-gear RPM sawtooth pitch curve
		var norm := clampf(kmh / 165.0, 0.0, 1.0)
		var gear_rpm := fmod(norm * 4.4, 1.0)
		var pitch := lerpf(0.72, 2.25, clampf(0.25 * norm + 0.75 * gear_rpm, 0.0, 1.0))
		if is_drifting:
			pitch += 0.16
		_engine_sfx.pitch_scale = lerpf(_engine_sfx.pitch_scale, pitch, 0.18)
		_engine_sfx.volume_db = lerpf(-16.0, -7.0, clampf(input_gas * 0.6 + norm * 0.4, 0.0, 1.0))

	if _tire_sfx and _tire_sfx.playing:
		var target_db := -10.5 if is_drifting else -52.0
		_tire_sfx.volume_db = lerpf(_tire_sfx.volume_db, target_db, 0.22)
		_tire_sfx.pitch_scale = lerpf(0.88, 1.24, clampf(drift_angle_deg / 45.0, 0.0, 1.0))

func _build_audio() -> void:
	var eng_stream := load("res://assets/audio/engine_loop.wav")
	if eng_stream is AudioStreamWAV:
		eng_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		eng_stream.loop_begin = 0
		eng_stream.loop_end = eng_stream.data.size() / 2
		_engine_sfx = AudioStreamPlayer.new()
		_engine_sfx.stream = eng_stream
		_engine_sfx.volume_db = -14.0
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

func _build_skid_marks(skid_parent: Node3D) -> void:
	_skid_multimesh = MultiMeshInstance3D.new()
	_skid_multimesh.name = "DriftSkidMarks"
	# Put on Layer 1 so skids also appear cleanly
	_skid_multimesh.layers = 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = MAX_SKIDS
	var q := PlaneMesh.new()
	q.size = Vector2(0.32, 1.15)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.02, 0.025, 0.72)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.65
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	q.material = mat
	mm.mesh = q
	var hidden := Transform3D(Basis(), Vector3(0.0, -50.0, 0.0))
	for i in MAX_SKIDS:
		mm.set_instance_transform(i, hidden)
	_skid_multimesh.multimesh = mm
	skid_parent.add_child(_skid_multimesh)

func _build_car_visuals() -> void:
	_body_pivot = Node3D.new()
	_body_pivot.name = "BodyPivot"
	add_child(_body_pivot)

	# PBR Scratched Metallic JDM Paint Material (Pillar 2: Texturas PBR - Riscos!)
	var scratch_norm: Texture2D = load("res://assets/textures/scratches_normal.png")
	var scratch_rough: Texture2D = load("res://assets/textures/scratches_roughness.png")
	var rust_alb: Texture2D = load("res://assets/textures/rust_albedo.png")
	var rust_norm: Texture2D = load("res://assets/textures/rust_normal.png")

	var preset: Dictionary = PAINT_PRESETS[paint_index]
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = preset["color"]
	_body_mat.metallic = 0.80
	_body_mat.roughness = 0.95
	_body_mat.roughness_texture = scratch_rough
	_body_mat.normal_enabled = true
	_body_mat.normal_texture = scratch_norm
	_body_mat.normal_scale = 0.42
	_body_mat.clearcoat_enabled = true
	_body_mat.clearcoat = 0.92
	_body_mat.clearcoat_roughness = 0.10
	_body_mat.uv1_scale = Vector3(2.2, 2.2, 2.2)

	var carbon_mat := StandardMaterial3D.new()
	carbon_mat.albedo_color = Color(0.06, 0.065, 0.075)
	carbon_mat.metallic = 0.35
	carbon_mat.roughness = 0.32
	carbon_mat.normal_enabled = true
	carbon_mat.normal_texture = scratch_norm
	carbon_mat.normal_scale = 0.25

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.03, 0.05, 0.09)
	glass_mat.metallic = 0.92
	glass_mat.roughness = 0.06

	var chrome_mat := StandardMaterial3D.new()
	chrome_mat.albedo_color = Color(0.75, 0.78, 0.84)
	chrome_mat.metallic = 0.95
	chrome_mat.roughness = 0.16

	# Weathered exhaust pipe material using rust PBR
	var exhaust_mat := StandardMaterial3D.new()
	exhaust_mat.albedo_texture = rust_alb
	exhaust_mat.normal_enabled = true
	exhaust_mat.normal_texture = rust_norm
	exhaust_mat.metallic = 0.75
	exhaust_mat.roughness = 0.42

	# Lower body & widebody chassis
	_add_box(_body_pivot, Vector3(1.94, 0.46, 4.38), Vector3(0.0, 0.46, 0.0), _body_mat)
	# Sculpted low hood & front nose slope
	_add_box(_body_pivot, Vector3(1.86, 0.24, 1.55), Vector3(0.0, 0.72, -1.28), _body_mat, Vector3(-0.07, 0.0, 0.0))
	# Widebody fender flares (4 corners)
	for sx in [-0.96, 0.96]:
		_add_box(_body_pivot, Vector3(0.18, 0.34, 1.05), Vector3(sx, 0.46, -1.32), _body_mat)
		_add_box(_body_pivot, Vector3(0.22, 0.38, 1.15), Vector3(sx, 0.48, 1.32), _body_mat)
	# Rear deck / trunk
	_add_box(_body_pivot, Vector3(1.88, 0.26, 1.05), Vector3(0.0, 0.76, 1.56), _body_mat)

	# Cabin greenhouse (dark glass + roof)
	_add_box(_body_pivot, Vector3(1.56, 0.42, 1.72), Vector3(0.0, 0.94, 0.16), glass_mat)
	_add_box(_body_pivot, Vector3(1.50, 0.08, 1.44), Vector3(0.0, 1.15, 0.18), _body_mat)
	# Sloped front windshield & rear fastback glass
	_add_box(_body_pivot, Vector3(1.52, 0.06, 0.82), Vector3(0.0, 0.95, -0.78), glass_mat, Vector3(0.55, 0.0, 0.0))
	_add_box(_body_pivot, Vector3(1.52, 0.06, 0.86), Vector3(0.0, 0.97, 1.06), glass_mat, Vector3(-0.46, 0.0, 0.0))

	# Front splitter, side skirts, rear diffuser & front intercooler
	_add_box(_body_pivot, Vector3(2.04, 0.07, 0.52), Vector3(0.0, 0.20, -2.06), carbon_mat)
	_add_box(_body_pivot, Vector3(2.04, 0.08, 2.35), Vector3(0.0, 0.21, 0.0), carbon_mat)
	_add_box(_body_pivot, Vector3(1.90, 0.16, 0.36), Vector3(0.0, 0.24, 2.12), carbon_mat)
	_add_box(_body_pivot, Vector3(1.02, 0.24, 0.12), Vector3(0.0, 0.34, -2.18), chrome_mat)

	# Iconic GT Carbon Wing Spoiler
	_add_box(_body_pivot, Vector3(0.06, 0.38, 0.22), Vector3(-0.58, 1.04, 1.88), carbon_mat, Vector3(-0.18, 0.0, 0.0))
	_add_box(_body_pivot, Vector3(0.06, 0.38, 0.22), Vector3(0.58, 1.04, 1.88), carbon_mat, Vector3(-0.18, 0.0, 0.0))
	_add_box(_body_pivot, Vector3(1.96, 0.06, 0.34), Vector3(0.0, 1.24, 1.96), carbon_mat, Vector3(0.10, 0.0, 0.0))
	_add_box(_body_pivot, Vector3(0.04, 0.24, 0.38), Vector3(-0.98, 1.24, 1.96), _body_mat)
	_add_box(_body_pivot, Vector3(0.04, 0.24, 0.38), Vector3(0.98, 1.24, 1.96), _body_mat)

	# Dual angled JDM Exhaust Mufflers + Backfire Flames
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(0.45, 0.82, 1.0)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(0.25, 0.72, 1.0)
	flame_mat.emission_energy_multiplier = 7.0
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	for i in 2:
		var ex_x := -0.52 if i == 0 else 0.52
		var pipe := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.065
		cyl.bottom_radius = 0.075
		cyl.height = 0.42
		pipe.mesh = cyl
		pipe.material_override = exhaust_mat
		pipe.position = Vector3(ex_x, 0.24, 2.24)
		pipe.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		_body_pivot.add_child(pipe)

		var flame := MeshInstance3D.new()
		var fcone := CylinderMesh.new()
		fcone.top_radius = 0.01
		fcone.bottom_radius = 0.09
		fcone.height = 0.62
		flame.mesh = fcone
		flame.material_override = flame_mat
		flame.position = Vector3(ex_x, 0.24, 2.68)
		flame.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		flame.visible = false
		_body_pivot.add_child(flame)
		if i == 0:
			_flame_left = flame
		else:
			_flame_right = flame

	# EMISSIVE HEADLIGHTS + VOLUMETRIC HEADLIGHT BEAMS (Pillars 4 & 5!)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.92, 0.98, 1.0)
	head_mat.emission_enabled = true
	head_mat.emission = Color(0.82, 0.95, 1.0)
	head_mat.emission_energy_multiplier = 5.5

	var beam_shader: Shader = load("res://shaders/volumetric_beam.gdshader")
	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = beam_shader
	beam_mat.set_shader_parameter("beam_color", Color(0.75, 0.92, 1.0, 0.42))
	beam_mat.set_shader_parameter("intensity", 0.58)
	beam_mat.set_shader_parameter("edge_softness", 2.3)

	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.16
	beam_mesh.bottom_radius = 2.35
	beam_mesh.height = 17.5
	beam_mesh.radial_segments = 18
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false

	for sx in [-0.66, 0.66]:
		_add_box(_body_pivot, Vector3(0.42, 0.13, 0.08), Vector3(sx, 0.58, -2.18), head_mat)
		# Volumetric light cone projecting forward into the night air
		var cone := MeshInstance3D.new()
		cone.mesh = beam_mesh
		cone.material_override = beam_mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.position = Vector3(sx, 0.48, -2.2 - 8.75)
		cone.rotation = Vector3(-PI * 0.5 - 0.04, 0.0, 0.0)
		_body_pivot.add_child(cone)

	# Forward SpotLight3D illuminating wet asphalt & guardrails ahead
	var spot := SpotLight3D.new()
	spot.light_color = Color(0.86, 0.95, 1.0)
	spot.light_energy = 7.5
	spot.spot_range = 38.0
	spot.spot_angle = 36.0
	spot.spot_attenuation = 1.4
	spot.position = Vector3(0.0, 0.72, -2.15)
	spot.rotation = Vector3(-0.08, 0.0, 0.0)
	_body_pivot.add_child(spot)

	# ICONIC QUAD ROUND SKYLINE/GT-R EMISSIVE TAILLIGHTS (Pillar 4!)
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(1.0, 0.08, 0.16)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1.0, 0.06, 0.14)
	_tail_mat.emission_energy_multiplier = 3.0

	var tail_cyl := CylinderMesh.new()
	tail_cyl.top_radius = 0.095
	tail_cyl.bottom_radius = 0.095
	tail_cyl.height = 0.06
	tail_cyl.radial_segments = 16
	for tx in [-0.74, -0.50, 0.50, 0.74]:
		var tl := MeshInstance3D.new()
		tl.mesh = tail_cyl
		tl.material_override = _tail_mat
		tl.position = Vector3(tx, 0.62, 2.20)
		tl.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		_body_pivot.add_child(tl)

	# Glowing Underglow Neon Strip + OmniLight reflecting in the wet road!
	_underglow_mat = StandardMaterial3D.new()
	_underglow_mat.albedo_color = preset["underglow"]
	_underglow_mat.emission_enabled = true
	_underglow_mat.emission = preset["underglow"]
	_underglow_mat.emission_energy_multiplier = 4.2
	_add_box(_body_pivot, Vector3(1.62, 0.04, 3.30), Vector3(0.0, 0.14, 0.0), _underglow_mat)

	_underglow_light = OmniLight3D.new()
	_underglow_light.light_color = preset["underglow"]
	_underglow_light.light_energy = 2.6
	_underglow_light.omni_range = 6.5
	_underglow_light.position = Vector3(0.0, 0.30, 0.0)
	_body_pivot.add_child(_underglow_light)

	# 4 Deep-Dish JDM Wheels (TE37 Bronze-Gold)
	var tire_mat := StandardMaterial3D.new()
	tire_mat.albedo_color = Color(0.04, 0.04, 0.045)
	tire_mat.roughness = 0.82
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.84, 0.66, 0.28)
	rim_mat.metallic = 0.92
	rim_mat.roughness = 0.20

	var wheel_coords := [
		{"pos": Vector3(-0.96, 0.34, -1.32), "front": true},
		{"pos": Vector3(0.96, 0.34, -1.32), "front": true},
		{"pos": Vector3(-0.98, 0.35, 1.32), "front": false},
		{"pos": Vector3(0.98, 0.35, 1.32), "front": false},
	]
	for wc in wheel_coords:
		var pivot := Node3D.new()
		pivot.position = wc["pos"]
		add_child(pivot)
		if wc["front"]:
			_front_pivots.append(pivot)

		var spin_node := Node3D.new()
		pivot.add_child(spin_node)
		_wheel_meshes.append(spin_node)

		var tire := MeshInstance3D.new()
		var tmesh := CylinderMesh.new()
		tmesh.top_radius = 0.34
		tmesh.bottom_radius = 0.34
		tmesh.height = 0.28
		tmesh.radial_segments = 20
		tire.mesh = tmesh
		tire.material_override = tire_mat
		tire.rotation = Vector3(0.0, 0.0, PI * 0.5)
		spin_node.add_child(tire)

		var rim := MeshInstance3D.new()
		var rmesh := CylinderMesh.new()
		rmesh.top_radius = 0.22
		rmesh.bottom_radius = 0.22
		rmesh.height = 0.30
		rmesh.radial_segments = 12
		rim.mesh = rmesh
		rim.material_override = rim_mat
		rim.rotation = Vector3(0.0, 0.0, PI * 0.5)
		spin_node.add_child(rim)

	# Rear Tire Drift Smoke Emitters (CPUParticles3D — universal on mobile GPUs!)
	_smoke_left = _create_smoke_emitter(Vector3(-0.94, 0.16, 1.48))
	_smoke_right = _create_smoke_emitter(Vector3(0.94, 0.16, 1.48))
	add_child(_smoke_left)
	add_child(_smoke_right)

	# Wall-tap metallic sparks emitter
	_sparks = CPUParticles3D.new()
	_sparks.emitting = false
	_sparks.one_shot = true
	_sparks.amount = 18
	_sparks.lifetime = 0.42
	_sparks.explosiveness = 0.85
	_sparks.direction = Vector3(0.0, 0.6, 1.0)
	_sparks.spread = 45.0
	_sparks.initial_velocity_min = 6.0
	_sparks.initial_velocity_max = 14.0
	_sparks.gravity = Vector3(0.0, -14.0, 0.0)
	var sp_mesh := BoxMesh.new()
	sp_mesh.size = Vector3(0.06, 0.06, 0.24)
	var sp_mat := StandardMaterial3D.new()
	sp_mat.albedo_color = Color(1.0, 0.78, 0.22)
	sp_mat.emission_enabled = true
	sp_mat.emission = Color(1.0, 0.62, 0.12)
	sp_mat.emission_energy_multiplier = 6.0
	sp_mesh.material = sp_mat
	_sparks.mesh = sp_mesh
	_sparks.position = Vector3(0.0, 0.45, 0.0)
	add_child(_sparks)

func _create_smoke_emitter(pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.emitting = false
	p.amount = 28
	p.lifetime = 0.85
	p.local_coords = false
	p.direction = Vector3(0.0, 0.45, 1.0)
	p.spread = 32.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0.0, 1.8, 0.0)
	p.scale_amount_min = 0.45
	p.scale_amount_max = 1.65

	var mesh := SphereMesh.new()
	mesh.radius = 0.42
	mesh.height = 0.84
	mesh.radial_segments = 8
	mesh.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.88, 0.96, 0.34)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	mat.emission_enabled = true
	mat.emission = Color(0.18, 0.22, 0.32)
	mat.emission_energy_multiplier = 0.45
	mesh.material = mat
	p.mesh = mesh
	return p

func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
