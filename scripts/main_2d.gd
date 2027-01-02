extends Node2D

# Main 2D Top-Down Soft Light Pastel Cartoon JDM Drift Scene
# Supports VS BOTS (3-lap race against 3 drifting JDM AI bots with countdown & podium)
# and LIVRE (chill solo drift sandbox) on the expanded Japanese pastel circuit.

const TOTAL_LAPS := 3
const BOT_SPECS := [
	{"name": "MOCHI", "paint": 1, "speed": 0.87, "lane": -48.0},
	{"name": "SODA", "paint": 2, "speed": 0.93, "lane": 46.0},
	{"name": "YUZU", "paint": 3, "speed": 0.98, "lane": 0.0},
]

var track: Track2D
var skid_layer: Node2D
var player_car: Car2D
var bots: Array[Car2D] = []
var all_cars: Array[Car2D] = []
var cam: Camera2D
var sakura_petals: CPUParticles2D
var hud: Hud2D

var vs_bots_mode: bool = true
var _countdown_timer: float = 0.0
var _race_elapsed: float = 0.0
var _race_finished: bool = false
var _cam_pos: Vector2 = Vector2.ZERO
var _cam_zoom: float = 0.86

func _ready() -> void:
	track = Track2D.new()
	track.name = "PastelTrack2D"
	add_child(track)

	skid_layer = Node2D.new()
	skid_layer.name = "SkidRibbonLayer"
	add_child(skid_layer)

	player_car = Car2D.new()
	player_car.name = "PlayerJdmCar"
	add_child(player_car)
	player_car.setup(track, skid_layer, false, 0, "VOCÊ")
	player_car.lap_completed.connect(_on_car_lap_completed)

	for spec in BOT_SPECS:
		var bot := Car2D.new()
		bot.name = "Bot_" + spec["name"]
		bot.bot_speed_mult = spec["speed"]
		bot.bot_lane_offset = spec["lane"]
		add_child(bot)
		bot.setup(track, skid_layer, true, spec["paint"], spec["name"])
		bot.lap_completed.connect(_on_car_lap_completed)
		bots.append(bot)

	all_cars = [player_car]
	for b in bots:
		all_cars.append(b)

	cam = Camera2D.new()
	cam.name = "PastelDriftCam"
	cam.zoom = Vector2(_cam_zoom, _cam_zoom)
	cam.enabled = true
	# The camera is positioned every rendered frame, so it must not be interpolated itself
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)

	_setup_floating_sakura_petals()

	hud = Hud2D.new()
	hud.name = "PastelHud2D"
	hud.total_laps = TOTAL_LAPS
	add_child(hud)
	hud.setup(player_car, track, bots)
	hud.mode_toggle_requested.connect(_toggle_mode)
	hud.race_restart_requested.connect(_start_session)

	_start_session()

func _toggle_mode() -> void:
	vs_bots_mode = not vs_bots_mode
	_start_session()

func _start_session() -> void:
	_race_finished = false
	_race_elapsed = 0.0
	hud.hide_finish_card()
	hud.set_bots(bots, vs_bots_mode)

	# Clear old skid ribbons
	for ch in skid_layer.get_children():
		ch.queue_free()

	if vs_bots_mode:
		# Player starts P4 (exciting overtakes!) or P1 — P4 feels super fun to pass bots in drift!
		player_car.reset_to_grid(3)
		for i in bots.size():
			bots[i].visible = true
			bots[i].process_mode = Node.PROCESS_MODE_INHERIT
			bots[i].reset_to_grid(i)
		_countdown_timer = 3.2
		for c in all_cars:
			c.race_frozen = true
	else:
		player_car.reset_to_grid(0)
		player_car.race_frozen = false
		for b in bots:
			b.visible = false
			b.process_mode = Node.PROCESS_MODE_DISABLED
		_countdown_timer = 0.0
		hud.show_countdown("")

	_cam_pos = player_car.global_position
	cam.position = _cam_pos

func _on_car_lap_completed(car_node: Car2D, new_lap: int) -> void:
	if not vs_bots_mode or _race_finished:
		return
	if car_node.laps_completed >= TOTAL_LAPS and not car_node.finished_race:
		car_node.finished_race = true
		car_node.finish_time = _race_elapsed
		if car_node == player_car:
			_race_finished = true
			var rank := _compute_player_rank()
			hud.show_finish_card(rank, all_cars.size(), player_car.total_score, player_car.best_drift)
	elif car_node == player_car:
		player_car.drift_event.emit("VOLTA %d / %d!" % [new_lap, TOTAL_LAPS], Color("#57B8E8"))

func _compute_player_rank() -> int:
	var rank := 1
	for b in bots:
		if b.visible and b.race_progress > player_car.race_progress:
			rank += 1
	return rank

func _physics_process(delta: float) -> void:
	if vs_bots_mode:
		if _countdown_timer > 0.0:
			_countdown_timer -= delta
			if _countdown_timer > 2.2:
				hud.show_countdown("3", Color("#FF6B9D"))
			elif _countdown_timer > 1.2:
				hud.show_countdown("2", Color("#FFB84D"))
			elif _countdown_timer > 0.2:
				hud.show_countdown("1", Color("#8CE0B8"))
			else:
				for c in all_cars:
					c.race_frozen = false
				hud.show_countdown("DRIFT!", Color("#57B8E8"))
			if _countdown_timer <= -0.6:
				hud.show_countdown("")
		else:
			if hud and _race_elapsed < 0.7:
				if _race_elapsed > 0.55:
					hud.show_countdown("")
			_race_elapsed += delta
			for b in bots:
				if b.visible:
					b.update_bot_ai(delta, player_car.race_progress)
			_resolve_car_collisions()

func _resolve_car_collisions() -> void:
	var min_dist := 44.0
	var min_d2 := min_dist * min_dist
	for i in all_cars.size():
		var a := all_cars[i]
		if not a.visible:
			continue
		for j in range(i + 1, all_cars.size()):
			var b := all_cars[j]
			if not b.visible:
				continue
			var diff := b.global_position - a.global_position
			var d2 := diff.length_squared()
			if d2 < min_d2 and d2 > 0.001:
				var d := sqrt(d2)
				var n := diff / d
				var overlap := (min_dist - d) * 0.52
				a.global_position -= n * overlap
				b.global_position += n * overlap

				var rel_vel := (b.velocity - a.velocity).dot(n)
				if rel_vel < 0.0:
					var impulse := -rel_vel * 0.65
					a.velocity -= n * impulse
					b.velocity += n * impulse
					a.trigger_bump_sparks()
					b.trigger_bump_sparks()
					if a == player_car or b == player_car:
						player_car.shake_amount = maxf(player_car.shake_amount, 4.5)

func _setup_floating_sakura_petals() -> void:
	sakura_petals = CPUParticles2D.new()
	sakura_petals.name = "FloatingSakuraPetals"
	sakura_petals.amount = 36
	sakura_petals.lifetime = 5.5
	sakura_petals.preprocess = 3.0
	sakura_petals.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	sakura_petals.emission_rect_extents = Vector2(780.0, 480.0)
	sakura_petals.direction = Vector2(0.85, 0.52)
	sakura_petals.spread = 22.0
	sakura_petals.initial_velocity_min = 38.0
	sakura_petals.initial_velocity_max = 75.0
	sakura_petals.angular_velocity_min = -95.0
	sakura_petals.angular_velocity_max = 95.0
	sakura_petals.gravity = Vector2(12.0, 18.0)
	sakura_petals.scale_amount_min = 0.7
	sakura_petals.scale_amount_max = 1.35
	sakura_petals.texture = _make_petal_texture()
	sakura_petals.z_index = 20
	sakura_petals.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(sakura_petals)

func _make_petal_texture() -> ImageTexture:
	var w := 14
	var h := 10
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var nx := (float(x) + 0.5 - w * 0.5) / (w * 0.45)
			var ny := (float(y) + 0.5 - h * 0.5) / (h * 0.45)
			var r2 := nx * nx + ny * ny
			if r2 <= 0.72:
				img.set_pixel(x, y, Color("#FFB7D1"))
			elif r2 <= 1.0:
				img.set_pixel(x, y, Color("#FFF0F6"))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _process(delta: float) -> void:
	if player_car == null or cam == null:
		return

	if hud:
		hud.update_race_hud(_compute_player_rank(), all_cars.size(), player_car.current_lap)

	# Smooth look-ahead camera tuned for the larger track & slower drift speed
	var look_ahead := player_car.velocity * 0.40
	# Follow the same in-between position the car is drawn at (smooth on 90/120 Hz screens)
	var target_pos: Vector2 = player_car.get_render_position() + look_ahead
	_cam_pos = _cam_pos.lerp(target_pos, clampf(delta * 6.0, 0.0, 1.0))

	var shake_vec := Vector2.ZERO
	if player_car.shake_amount > 0.2:
		shake_vec = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * player_car.shake_amount

	cam.position = _cam_pos + shake_vec

	var speed_t := clampf(player_car.speed_kmh / 140.0, 0.0, 1.0)
	var target_zoom := lerpf(0.90, 0.72, speed_t) - (0.04 if player_car.is_drifting else 0.0)
	_cam_zoom = lerpf(_cam_zoom, target_zoom, clampf(delta * 3.2, 0.0, 1.0))
	cam.zoom = Vector2(_cam_zoom, _cam_zoom)

	if sakura_petals:
		sakura_petals.global_position = _cam_pos
