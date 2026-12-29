extends Node3D

# Main Scene Bootstrap for JDM Drift 3D
# Wires all 6 pillars cleanly:
# 1. Instanciamento (JapaneseStreet MultiMeshInstance3D)
# 2. Texturas PBR (tijolo, ferrugem, riscos, asfalto molhado)
# 3. Reflexo Planar (SubViewport + mirrored ReflectionCamera -> wet asphalt shader)
# 4. Brilho Emissivo (HDR neon signs, windows, JDM lights + WorldEnvironment Glow)
# 5. Luz Volumétrica (streetlamp & headlight volumetric cones)
# 6. Correção de Cor (ACES Filmic Tonemap + Cinema Color Grading LUT + Vignette)

var track: TrackData
var car: JdmCar
var main_camera: DriftCamera
var reflection_viewport: SubViewport
var reflection_camera: Camera3D
var street: JapaneseStreet
var hud: HudControls
var rain_particles: CPUParticles3D

func _ready() -> void:
	track = TrackData.new()

	_setup_world_environment_and_lights()
	_setup_planar_reflection_rig()

	street = JapaneseStreet.new()
	street.name = "JapaneseStreet"
	add_child(street)
	street.build(track, reflection_viewport.get_texture())

	car = JdmCar.new()
	car.name = "JdmCar"
	add_child(car)
	car.setup(track, self)

	main_camera = DriftCamera.new()
	main_camera.name = "DriftCamera"
	main_camera.cull_mask = 3 # Layers 1 (world + car) & 2 (planar wet road)
	main_camera.near = 0.25
	main_camera.far = 360.0
	main_camera.current = true
	main_camera.target_car = car
	main_camera.reflection_viewport = reflection_viewport
	main_camera.reflection_camera = reflection_camera
	add_child(main_camera)

	_setup_night_rain()

	hud = HudControls.new()
	hud.name = "HudControls"
	add_child(hud)
	hud.setup(car, main_camera)

# PILLAR 4 + 6: HDR Emissive Glow + ACES Filmic Tonemapping + Cinema Color Grading LUT
func _setup_world_environment_and_lights() -> void:
	var we := WorldEnvironment.new()
	we.name = "CinemaWorldEnvironment"

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.012, 0.018, 0.055)
	sky_mat.sky_horizon_color = Color(0.11, 0.04, 0.16)
	sky_mat.ground_bottom_color = Color(0.01, 0.012, 0.025)
	sky_mat.ground_horizon_color = Color(0.05, 0.025, 0.08)
	sky_mat.sky_curve = 0.14
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.18, 0.24, 0.38)
	env.ambient_light_energy = 0.65

	# PILLAR 6: ACES Filmic Tonemap
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08
	env.tonemap_white = 6.0

	# PILLAR 4: HDR Emissive Bloom / Glow so neon signs & taillights radiate!
	env.glow_enabled = true
	env.glow_intensity = 0.85
	env.glow_strength = 1.15
	env.glow_bloom = 0.24
	env.glow_hdr_threshold = 0.92
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	# Atmospheric Tokyo midnight mist
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.07, 0.04, 0.12)
	env.fog_light_energy = 0.85
	env.fog_density = 0.0085

	# PILLAR 6: Cinema Color Grading (Contrast + Saturation + Teal/Amber Cinema LUT!)
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.03
	env.adjustment_contrast = 1.15
	env.adjustment_saturation = 1.20
	var lut_tex: Texture2D = load("res://assets/textures/cinema_lut.png")
	if lut_tex:
		env.adjustment_color_correction = lut_tex

	we.environment = env
	add_child(we)

	# Cool Tokyo moonlight DirectionalLight3D for crisp PBR brick/rust/scratch highlights
	var moon := DirectionalLight3D.new()
	moon.name = "TokyoMoonLight"
	moon.light_color = Color(0.58, 0.72, 1.0)
	moon.light_energy = 0.85
	moon.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	moon.shadow_enabled = false # Keeps 60 FPS locked on Android while planar mirror + volumetric beams shine
	add_child(moon)

# PILLAR 3: Dedicated Mirrored SubViewport for Real-Time Planar Reflection on Wet Asphalt!
func _setup_planar_reflection_rig() -> void:
	reflection_viewport = SubViewport.new()
	reflection_viewport.name = "PlanarReflectionViewport"
	reflection_viewport.size = Vector2i(640, 360)
	reflection_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	reflection_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	reflection_viewport.msaa_3d = Viewport.MSAA_DISABLED
	reflection_viewport.own_world_3d = false
	add_child(reflection_viewport)

	reflection_camera = Camera3D.new()
	reflection_camera.name = "PlanarReflectionCamera"
	# Layer 1 ONLY: excludes Layer 2 (wet asphalt & ground apron) so mirror sees everything above y=0 cleanly!
	reflection_camera.cull_mask = 1
	reflection_camera.near = 0.25
	reflection_camera.far = 280.0
	reflection_camera.current = true
	reflection_viewport.add_child(reflection_camera)

# Subtle falling Tokyo night rain streaks following the car
func _setup_night_rain() -> void:
	rain_particles = CPUParticles3D.new()
	rain_particles.name = "TokyoRain"
	rain_particles.layers = 1
	rain_particles.amount = 110
	rain_particles.lifetime = 0.65
	rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_particles.emission_box_extents = Vector3(16.0, 1.0, 18.0)
	rain_particles.direction = Vector3(0.0, -1.0, 0.0)
	rain_particles.spread = 4.0
	rain_particles.initial_velocity_min = 24.0
	rain_particles.initial_velocity_max = 32.0
	rain_particles.gravity = Vector3.ZERO

	var drop := BoxMesh.new()
	drop.size = Vector3(0.025, 0.72, 0.025)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.80, 1.0, 0.26)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = mat
	rain_particles.mesh = drop
	add_child(rain_particles)

func _process(_delta: float) -> void:
	if rain_particles and car:
		rain_particles.global_position = car.global_position + Vector3(0.0, 13.0, 0.0)
