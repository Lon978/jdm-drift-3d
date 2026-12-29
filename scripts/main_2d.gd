extends Node2D

# Main 2D Top-Down Soft Light Pastel Cartoon JDM Drift Scene
# Features smooth look-ahead Camera2D, dynamic speed zoom, playful wall-tap shake,
# floating sakura cherry blossom petals, Track2D, SkidLayer, Car2D, and Hud2D.

var track: Track2D
var skid_layer: Node2D
var car: Car2D
var cam: Camera2D
var sakura_petals: CPUParticles2D
var hud: Hud2D

var _cam_pos: Vector2 = Vector2.ZERO
var _cam_zoom: float = 0.92

func _ready() -> void:
	track = Track2D.new()
	track.name = "PastelTrack2D"
	add_child(track)

	skid_layer = Node2D.new()
	skid_layer.name = "SkidRibbonLayer"
	add_child(skid_layer)

	car = Car2D.new()
	car.name = "PastelJdmCar"
	add_child(car)
	car.setup(track, skid_layer)

	_cam_pos = car.global_position

	cam = Camera2D.new()
	cam.name = "PastelDriftCam"
	cam.position = _cam_pos
	cam.zoom = Vector2(_cam_zoom, _cam_zoom)
	cam.enabled = true
	add_child(cam)

	_setup_floating_sakura_petals()

	hud = Hud2D.new()
	hud.name = "PastelHud2D"
	add_child(hud)
	hud.setup(car, track)

func _setup_floating_sakura_petals() -> void:
	sakura_petals = CPUParticles2D.new()
	sakura_petals.name = "FloatingSakuraPetals"
	sakura_petals.amount = 36
	sakura_petals.lifetime = 5.5
	sakura_petals.preprocess = 3.0
	sakura_petals.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	sakura_petals.emission_rect_extents = Vector2(720.0, 440.0)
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
	if car == null or cam == null:
		return

	# Look-ahead along car velocity so upcoming corners are always crystal clear on mobile
	var look_ahead := car.velocity * 0.34
	var target_pos := car.global_position + look_ahead
	_cam_pos = _cam_pos.lerp(target_pos, clampf(delta * 6.5, 0.0, 1.0))

	var shake_vec := Vector2.ZERO
	if car.shake_amount > 0.2:
		shake_vec = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * car.shake_amount

	cam.position = _cam_pos + shake_vec

	# Smoothly zoom slightly out at high speeds / big drifts to show off the pastel street & sakura trees
	var speed_t := clampf(car.speed_kmh / 165.0, 0.0, 1.0)
	var target_zoom := lerpf(0.96, 0.74, speed_t) - (0.04 if car.is_drifting else 0.0)
	_cam_zoom = lerpf(_cam_zoom, target_zoom, clampf(delta * 3.5, 0.0, 1.0))
	cam.zoom = Vector2(_cam_zoom, _cam_zoom)

	if sakura_petals:
		sakura_petals.global_position = _cam_pos
