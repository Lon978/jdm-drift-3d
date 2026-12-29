class_name JapaneseStreet
extends Node3D

# Builds the entire Japanese night street circuit showcasing all 6 pillars:
# 1. Instanciamento (MultiMeshInstance3D): guardrails, brick storefronts, towers, streetlamps, neon signs, vending machines, beams
# 2. Texturas PBR: brick, rust, scratches, wet asphalt (albedo + normal + roughness)
# 3. Reflexo Planar: wet asphalt shader bound to live mirrored SubViewport texture
# 4. Brilho Emissivo: Japanese Kanji/Katakana neon signs, lit windows, gantry, lamp heads
# 5. Luz Volumétrica: instanced volumetric streetlamp cones cutting through night mist
# 6. Correção de Cor: integrated with main WorldEnvironment ACES + Cinema LUT

var asphalt_material: ShaderMaterial

func build(track: TrackData, reflection_tex: Texture2D) -> void:
	_build_ground_apron()
	_build_wet_road_mesh(track, reflection_tex)
	_build_sidewalks(track)
	_build_instanced_guardrails(track)
	_build_instanced_streetlamps_and_beams(track)
	_build_instanced_brick_storefronts_and_towers(track)
	_build_instanced_neon_signs(track)
	_build_instanced_vending_and_bollards(track)
	_build_start_gantry(track)

func _is_clear_of_road(track: TrackData, pos: Vector3, min_dist: float) -> bool:
	var min_d2 := min_dist * min_dist
	for i in range(0, TrackData.SAMPLES, 2):
		var p := track.points[i]
		var dx := pos.x - p.x
		var dz := pos.z - p.z
		if (dx * dx + dz * dz) < min_d2:
			return false
	return true

# Dark outer ground skirt beneath sidewalks/buildings (Layer 2 so reflection camera only sees y>=0 sky/city)
func _build_ground_apron() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "CityGroundApron"
	mi.layers = 2
	var pm := PlaneMesh.new()
	pm.size = Vector2(900.0, 900.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.022, 0.032)
	mat.roughness = 0.85
	pm.material = mat
	mi.mesh = pm
	mi.position = Vector3(70.0, -0.06, 0.0)
	add_child(mi)

# PILLAR 3: Planar Mirror Wet Asphalt Road Strip at exact y = 0.0 (Layer 2!)
func _build_wet_road_mesh(track: TrackData, reflection_tex: Texture2D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var half_w := TrackData.ROAD_HALF_WIDTH + 0.35
	var n := TrackData.SAMPLES
	var tile_len := 14.0

	for i in n:
		var next_i := (i + 1) % n
		var p0 := track.points[i]
		var p1 := track.points[next_i]
		var r0 := track.rights[i]
		var r1 := track.rights[next_i]

		var v0 := track.dists[i] / tile_len
		var v1 := (track.dists[next_i] if next_i != 0 else track.total_length) / tile_len

		var l0 := p0 - r0 * half_w
		var ri0 := p0 + r0 * half_w
		var l1 := p1 - r1 * half_w
		var ri1 := p1 + r1 * half_w

		# Triangle 1
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.0, v0))
		st.add_vertex(l0)

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(1.0, v0))
		st.add_vertex(ri0)

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(1.0, v1))
		st.add_vertex(ri1)

		# Triangle 2
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.0, v0))
		st.add_vertex(l0)

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(1.0, v1))
		st.add_vertex(ri1)

		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.0, v1))
		st.add_vertex(l1)

	st.generate_tangents()
	var road_mesh := st.commit()

	var shader: Shader = load("res://shaders/planar_wet_asphalt.gdshader")
	asphalt_material = ShaderMaterial.new()
	asphalt_material.shader = shader
	asphalt_material.set_shader_parameter("albedo_tex", load("res://assets/textures/asphalt_albedo.png"))
	asphalt_material.set_shader_parameter("normal_tex", load("res://assets/textures/asphalt_normal.png"))
	asphalt_material.set_shader_parameter("roughness_tex", load("res://assets/textures/asphalt_roughness.png"))
	asphalt_material.set_shader_parameter("reflection_tex", reflection_tex)
	asphalt_material.set_shader_parameter("reflection_strength", 1.25)
	asphalt_material.set_shader_parameter("wetness", 0.90)
	asphalt_material.set_shader_parameter("distortion_strength", 0.016)

	var mi := MeshInstance3D.new()
	mi.name = "PlanarWetAsphalt"
	mi.mesh = road_mesh
	mi.material_override = asphalt_material
	# Layer 2 ONLY: visible to Main Camera, excluded from Reflection Camera so road never blocks its own mirror!
	mi.layers = 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# Raised sidewalks bordering both sides of the circuit
func _build_sidewalks(track: TrackData) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var inner_off := TrackData.ROAD_HALF_WIDTH + 0.15
	var outer_off := TrackData.ROAD_HALF_WIDTH + 4.4
	var curb_h := 0.18
	var n := TrackData.SAMPLES

	for side: float in [-1.0, 1.0]:
		for i in n:
			var next_i := (i + 1) % n
			var p0 := track.points[i]
			var p1 := track.points[next_i]
			var r0 := track.rights[i] * side
			var r1 := track.rights[next_i] * side

			var v0 := track.dists[i] * 0.25
			var v1 := (track.dists[next_i] if next_i != 0 else track.total_length) * 0.25

			var a0 := p0 + r0 * inner_off + Vector3(0.0, curb_h, 0.0)
			var b0 := p0 + r0 * outer_off + Vector3(0.0, curb_h, 0.0)
			var a1 := p1 + r1 * inner_off + Vector3(0.0, curb_h, 0.0)
			var b1 := p1 + r1 * outer_off + Vector3(0.0, curb_h, 0.0)

			if side > 0.0:
				_quad(st, a0, b0, b1, a1, Vector3.UP, Vector2(0, v0), Vector2(1, v0), Vector2(1, v1), Vector2(0, v1))
			else:
				_quad(st, b0, a0, a1, b1, Vector3.UP, Vector2(0, v0), Vector2(1, v0), Vector2(1, v1), Vector2(0, v1))

	st.generate_tangents()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.30, 0.34)
	mat.albedo_texture = load("res://assets/textures/brick_albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load("res://assets/textures/brick_normal.png")
	mat.normal_scale = 0.55
	mat.roughness_texture = load("res://assets/textures/brick_roughness.png")
	mat.roughness = 0.85

	var mi := MeshInstance3D.new()
	mi.name = "Sidewalks"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = 1
	add_child(mi)

func _quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, nrm: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2) -> void:
	st.set_normal(nrm); st.set_uv(uv0); st.add_vertex(v0)
	st.set_normal(nrm); st.set_uv(uv1); st.add_vertex(v1)
	st.set_normal(nrm); st.set_uv(uv2); st.add_vertex(v2)
	st.set_normal(nrm); st.set_uv(uv0); st.add_vertex(v0)
	st.set_normal(nrm); st.set_uv(uv2); st.add_vertex(v2)
	st.set_normal(nrm); st.set_uv(uv3); st.add_vertex(v3)

# PILLAR 1 + 2: Instanced Rusty Corrugated Metal Guardrails around the entire circuit!
func _build_instanced_guardrails(track: TrackData) -> void:
	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_texture = load("res://assets/textures/rust_albedo.png")
	rust_mat.normal_enabled = true
	rust_mat.normal_texture = load("res://assets/textures/rust_normal.png")
	rust_mat.normal_scale = 1.15
	rust_mat.roughness_texture = load("res://assets/textures/rust_roughness.png")
	rust_mat.metallic = 0.65
	rust_mat.roughness = 1.0
	rust_mat.uv1_scale = Vector3(2.0, 1.0, 1.0)

	var rail_transforms: Array[Transform3D] = []
	var post_transforms: Array[Transform3D] = []
	var offset := TrackData.ROAD_HALF_WIDTH + 0.30
	var n := TrackData.SAMPLES

	for side: float in [-1.0, 1.0]:
		for i in range(0, n, 2):
			var next_i := (i + 2) % n
			var p0 := track.points[i] + track.rights[i] * (offset * side)
			var p1 := track.points[next_i] + track.rights[next_i] * (offset * side)
			var seg := p1 - p0
			var seg_len := seg.length()
			if seg_len < 0.05:
				continue
			var mid := (p0 + p1) * 0.5 + Vector3(0.0, 0.58, 0.0)
			var dir := seg.normalized()
			var yaw := atan2(-dir.x, -dir.z)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(1.0, 1.0, seg_len + 0.12))
			rail_transforms.append(Transform3D(basis, mid))

			var post_pos := p0 + Vector3(0.0, 0.44, 0.0)
			post_transforms.append(Transform3D(Basis(Vector3.UP, yaw), post_pos))

	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.14, 0.36, 1.0)
	rail_mesh.material = rust_mat
	_spawn_multimesh("InstancedGuardrails", rail_mesh, rail_transforms)

	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.14, 0.88, 0.14)
	post_mesh.material = rust_mat
	_spawn_multimesh("InstancedGuardrailPosts", post_mesh, post_transforms)

# PILLAR 1 + 4 + 5: Instanced Streetlamps + Emissive Bulbs + Volumetric Light Cones!
func _build_instanced_streetlamps_and_beams(track: TrackData) -> void:
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_texture = load("res://assets/textures/rust_albedo.png")
	pole_mat.normal_enabled = true
	pole_mat.normal_texture = load("res://assets/textures/rust_normal.png")
	pole_mat.metallic = 0.72
	pole_mat.roughness = 0.52

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.vertex_color_use_as_albedo = true
	bulb_mat.albedo_color = Color.WHITE
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.86, 0.64)
	bulb_mat.emission_energy_multiplier = 5.0
	bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = load("res://shaders/volumetric_beam.gdshader")
	beam_mat.set_shader_parameter("beam_color", Color(1.0, 1.0, 1.0, 0.42))
	beam_mat.set_shader_parameter("intensity", 0.52)
	beam_mat.set_shader_parameter("edge_softness", 2.1)

	var pole_xforms: Array[Transform3D] = []
	var arm_xforms: Array[Transform3D] = []
	var bulb_xforms: Array[Transform3D] = []
	var bulb_colors: Array[Color] = []
	var beam_xforms: Array[Transform3D] = []
	var beam_colors: Array[Color] = []

	var n := TrackData.SAMPLES
	var lamp_off := TrackData.ROAD_HALF_WIDTH + 1.15
	var warm_amber := Color(1.0, 0.68, 0.24)
	var cool_cyan := Color(0.56, 0.90, 1.0)
	var neon_pink := Color(1.0, 0.34, 0.72)

	var idx_count := 0
	for i in range(0, n, 10):
		for side: float in [-1.0, 1.0]:
			var base := track.points[i] + track.rights[i] * (lamp_off * side)
			var inward := -track.rights[i] * side
			var yaw := atan2(-inward.x, -inward.z)
			var b := Basis(Vector3.UP, yaw)

			pole_xforms.append(Transform3D(b, base + Vector3(0.0, 4.1, 0.0)))
			arm_xforms.append(Transform3D(b, base + inward * 1.35 + Vector3(0.0, 8.05, 0.0)))

			var lamp_head := base + inward * 2.55 + Vector3(0.0, 7.90, 0.0)
			bulb_xforms.append(Transform3D(b, lamp_head))

			# Alternate Tokyo sodium amber, crisp cool cyan, and occasional Shibuya magenta
			var col := warm_amber
			if idx_count % 5 == 2:
				col = cool_cyan
			elif idx_count % 7 == 4:
				col = neon_pink
			bulb_colors.append(col)

			# Volumetric light cone descending 7.8m from lamp head toward wet asphalt
			var beam_pos := lamp_head - Vector3(0.0, 3.85, 0.0)
			beam_xforms.append(Transform3D(Basis(), beam_pos))
			beam_colors.append(col)

			# Add selective real OmniLight3D on every 4th lamp pair for crisp dynamic specular on the car
			if idx_count % 8 == 0:
				var ol := OmniLight3D.new()
				ol.position = lamp_head - Vector3(0.0, 0.6, 0.0)
				ol.light_color = col
				ol.light_energy = 5.5
				ol.omni_range = 24.0
				ol.omni_attenuation = 1.4
				add_child(ol)

			idx_count += 1

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.09
	pole_mesh.bottom_radius = 0.14
	pole_mesh.height = 8.2
	pole_mesh.radial_segments = 8
	pole_mesh.material = pole_mat
	_spawn_multimesh("InstancedLampPoles", pole_mesh, pole_xforms)

	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.14, 0.14, 2.8)
	arm_mesh.material = pole_mat
	_spawn_multimesh("InstancedLampArms", arm_mesh, arm_xforms)

	var bulb_mesh := BoxMesh.new()
	bulb_mesh.size = Vector3(0.55, 0.14, 0.95)
	bulb_mesh.material = bulb_mat
	_spawn_multimesh("InstancedLampBulbs", bulb_mesh, bulb_xforms, bulb_colors)

	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.35
	cone_mesh.bottom_radius = 4.6
	cone_mesh.height = 7.7
	cone_mesh.radial_segments = 16
	cone_mesh.cap_top = false
	cone_mesh.cap_bottom = false
	cone_mesh.material = beam_mat
	var beams_mm := _spawn_multimesh("InstancedVolumetricBeams", cone_mesh, beam_xforms, beam_colors)
	beams_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# PILLAR 1 + 2 + 4: Instanced Brick Storefronts (PBR Tijolo!) + Tall Illuminated Tokyo Towers
func _build_instanced_brick_storefronts_and_towers(track: TrackData) -> void:
	var brick_mat := StandardMaterial3D.new()
	brick_mat.albedo_texture = load("res://assets/textures/brick_albedo.png")
	brick_mat.normal_enabled = true
	brick_mat.normal_texture = load("res://assets/textures/brick_normal.png")
	brick_mat.normal_scale = 1.25
	brick_mat.roughness_texture = load("res://assets/textures/brick_roughness.png")
	brick_mat.roughness = 0.95
	brick_mat.uv1_triplanar = true
	brick_mat.uv1_world_triplanar = true
	brick_mat.uv1_scale = Vector3(0.28, 0.28, 0.28)
	brick_mat.vertex_color_use_as_albedo = true

	var tower_mat := StandardMaterial3D.new()
	tower_mat.albedo_texture = load("res://assets/textures/building_albedo.png")
	tower_mat.emission_enabled = true
	tower_mat.emission_texture = load("res://assets/textures/building_emissive.png")
	tower_mat.emission_energy_multiplier = 2.1
	tower_mat.roughness = 0.65
	tower_mat.metallic = 0.15
	tower_mat.uv1_triplanar = true
	tower_mat.uv1_scale = Vector3(0.10, 0.10, 0.10)
	tower_mat.vertex_color_use_as_albedo = true

	var brick_xforms: Array[Transform3D] = []
	var brick_cols: Array[Color] = []
	var tower_xforms: Array[Transform3D] = []
	var tower_cols: Array[Color] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = 1999

	var n := TrackData.SAMPLES
	for i in range(0, n, 6):
		for side: float in [-1.0, 1.0]:
			var tan_v := track.tangents[i]
			var right_v := track.rights[i]
			var yaw := atan2(-tan_v.x, -tan_v.z)

			# Brick alley garage / izakaya storefront right next to sidewalk
			var bw := rng.randf_range(7.0, 11.0)
			var bh := rng.randf_range(6.0, 11.5)
			var bd := rng.randf_range(7.5, 11.5)
			var bpos := track.points[i] + right_v * (side * (TrackData.ROAD_HALF_WIDTH + 4.4 + bw * 0.52))
			if _is_clear_of_road(track, bpos, TrackData.ROAD_HALF_WIDTH + 4.2 + bw * 0.44):
				var basis := Basis(Vector3.UP, yaw).scaled(Vector3(bw, bh, bd))
				brick_xforms.append(Transform3D(basis, Vector3(bpos.x, bh * 0.5, bpos.z)))
				var tint := rng.randf_range(0.75, 1.12)
				brick_cols.append(Color(tint, tint * 0.96, tint * 0.92))

			# Tall glowing Tokyo skyscraper rising right behind the storefront
			if i % 12 == 0:
				var tw := rng.randf_range(11.0, 18.0)
				var th := rng.randf_range(22.0, 56.0)
				var td := rng.randf_range(11.0, 18.0)
				var tpos := track.points[i] + right_v * (side * (TrackData.ROAD_HALF_WIDTH + 16.5 + tw * 0.5))
				if _is_clear_of_road(track, tpos, TrackData.ROAD_HALF_WIDTH + 11.5 + tw * 0.45):
					var tbasis := Basis(Vector3.UP, yaw).scaled(Vector3(tw, th, td))
					tower_xforms.append(Transform3D(tbasis, Vector3(tpos.x, th * 0.5, tpos.z)))
					tower_cols.append(Color(rng.randf_range(0.75, 1.0), rng.randf_range(0.80, 1.0), rng.randf_range(0.88, 1.05)))

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	unit_box.material = brick_mat
	_spawn_multimesh("InstancedBrickStorefronts", unit_box, brick_xforms, brick_cols)

	var tower_box := BoxMesh.new()
	tower_box.size = Vector3.ONE
	tower_box.material = tower_mat
	_spawn_multimesh("InstancedTokyoTowers", tower_box, tower_xforms, tower_cols)

# PILLAR 1 + 4: Instanced Emissive Japanese Neon Signboards (Kanji & Katakana!)
func _build_instanced_neon_signs(track: TrackData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026

	var buckets: Array = [[], [], [], []]
	var n := TrackData.SAMPLES

	for i in range(0, n, 5):
		for side: float in [-1.0, 1.0]:
			if rng.randf() > 0.72:
				continue
			var tan_v := track.tangents[i]
			var right_v := track.rights[i]
			var sign_pos := track.points[i] + right_v * (side * (TrackData.ROAD_HALF_WIDTH + rng.randf_range(3.2, 5.2)))
			var h_y := rng.randf_range(3.8, 10.5)
			var scale_s := rng.randf_range(0.85, 1.55)
			# Orient vertical signboard perpendicular to the road so oncoming driver sees it clearly!
			var yaw := atan2(-tan_v.x, -tan_v.z) + (0.0 if side > 0.0 else PI)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_s, scale_s, 1.0))
			var t := Transform3D(basis, Vector3(sign_pos.x, h_y, sign_pos.z))
			var b_idx := rng.randi_range(0, 3)
			buckets[b_idx].append(t)

	for s_idx in 4:
		var tex: Texture2D = load("res://assets/textures/neon_sign_%d.png" % s_idx)
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.emission_enabled = true
		mat.emission_texture = tex
		mat.emission_energy_multiplier = 3.4
		mat.roughness = 0.25
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var box := BoxMesh.new()
		box.size = Vector3(1.55, 4.65, 0.16)
		box.material = mat
		_spawn_multimesh("InstancedNeonSigns_%d" % s_idx, box, buckets[s_idx])

# PILLAR 1 + 4: Instanced Japanese Vending Machines & Roadside Reflective Bollards
func _build_instanced_vending_and_bollards(track: TrackData) -> void:
	var vm_xforms: Array[Transform3D] = []
	var vm_cols: Array[Color] = []
	var bol_xforms: Array[Transform3D] = []

	var n := TrackData.SAMPLES
	var palette := [
		Color(0.25, 0.88, 1.0),
		Color(1.0, 0.22, 0.34),
		Color(1.0, 0.78, 0.25),
		Color(0.92, 0.96, 1.0),
	]

	for i in range(0, n, 14):
		var side := 1.0 if ((i / 14) % 2 == 0) else -1.0
		var pos := track.points[i] + track.rights[i] * (side * (TrackData.ROAD_HALF_WIDTH + 2.85))
		var inward := -track.rights[i] * side
		var yaw := atan2(-inward.x, -inward.z)
		vm_xforms.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, 1.12, pos.z)))
		vm_cols.append(palette[(i / 14) % palette.size()])

	for i in range(0, n, 8):
		for side: float in [-1.0, 1.0]:
			var pos := track.points[i] + track.rights[i] * (side * (TrackData.ROAD_HALF_WIDTH + 0.05))
			bol_xforms.append(Transform3D(Basis(), Vector3(pos.x, 0.45, pos.z)))

	var vm_mat := StandardMaterial3D.new()
	vm_mat.vertex_color_use_as_albedo = true
	vm_mat.albedo_color = Color.WHITE
	vm_mat.emission_enabled = true
	vm_mat.emission = Color(0.85, 0.92, 1.0)
	vm_mat.emission_energy_multiplier = 2.4
	vm_mat.roughness = 0.3
	var vm_mesh := BoxMesh.new()
	vm_mesh.size = Vector3(1.15, 1.95, 0.75)
	vm_mesh.material = vm_mat
	_spawn_multimesh("InstancedVendingMachines", vm_mesh, vm_xforms, vm_cols)

	var bol_mat := StandardMaterial3D.new()
	bol_mat.albedo_color = Color(1.0, 0.36, 0.05)
	bol_mat.emission_enabled = true
	bol_mat.emission = Color(1.0, 0.32, 0.04)
	bol_mat.emission_energy_multiplier = 2.2
	var bol_mesh := CylinderMesh.new()
	bol_mesh.top_radius = 0.07
	bol_mesh.bottom_radius = 0.09
	bol_mesh.height = 0.72
	bol_mesh.radial_segments = 8
	bol_mesh.material = bol_mat
	_spawn_multimesh("InstancedRoadBollards", bol_mesh, bol_xforms)

# Dramatic Japanese Wangan Neon Overhead Gantry Arch at Start/Finish line
func _build_start_gantry(track: TrackData) -> void:
	var p := track.points[4]
	var r := track.rights[4]
	var tan_v := track.tangents[4]
	var yaw := atan2(-tan_v.x, -tan_v.z)

	var gantry := Node3D.new()
	gantry.name = "StartNeonGantry"
	gantry.position = p
	gantry.rotation = Vector3(0.0, yaw, 0.0)
	add_child(gantry)

	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_texture = load("res://assets/textures/rust_albedo.png")
	rust_mat.normal_enabled = true
	rust_mat.normal_texture = load("res://assets/textures/rust_normal.png")
	rust_mat.metallic = 0.75
	rust_mat.roughness = 0.48

	var neon_pink := StandardMaterial3D.new()
	neon_pink.albedo_color = Color(1.0, 0.25, 0.75)
	neon_pink.emission_enabled = true
	neon_pink.emission = Color(1.0, 0.14, 0.65)
	neon_pink.emission_energy_multiplier = 4.8

	var neon_cyan := StandardMaterial3D.new()
	neon_cyan.albedo_color = Color(0.2, 0.95, 1.0)
	neon_cyan.emission_enabled = true
	neon_cyan.emission = Color(0.05, 0.88, 1.0)
	neon_cyan.emission_energy_multiplier = 4.8

	var span := (TrackData.ROAD_HALF_WIDTH + 1.4) * 2.0
	for sx in [-span * 0.5, span * 0.5]:
		_add_box(gantry, Vector3(0.55, 8.8, 0.55), Vector3(sx, 4.4, 0.0), rust_mat)
		_add_box(gantry, Vector3(0.18, 7.6, 0.18), Vector3(sx - signf(sx) * 0.34, 4.2, 0.0), neon_cyan)

	# Overhead beam + glowing double neon strips (reflects like magic in wet asphalt!)
	_add_box(gantry, Vector3(span + 0.8, 1.25, 0.75), Vector3(0.0, 8.5, 0.0), rust_mat)
	_add_box(gantry, Vector3(span - 0.6, 0.22, 0.86), Vector3(0.0, 9.05, 0.0), neon_pink)
	_add_box(gantry, Vector3(span - 0.6, 0.22, 0.86), Vector3(0.0, 7.95, 0.0), neon_cyan)

	# Two hero overhead volumetric spotlights
	var beam_mat := ShaderMaterial.new()
	beam_mat.shader = load("res://shaders/volumetric_beam.gdshader")
	beam_mat.set_shader_parameter("beam_color", Color(1.0, 0.25, 0.72, 0.55))
	beam_mat.set_shader_parameter("intensity", 0.68)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.45
	cone.bottom_radius = 4.8
	cone.height = 7.8
	cone.radial_segments = 16
	cone.cap_top = false
	cone.cap_bottom = false
	for sx in [-4.2, 4.2]:
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = beam_mat
		mi.position = Vector3(sx, 4.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gantry.add_child(mi)

func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)

func _spawn_multimesh(node_name: String, mesh: Mesh, xforms: Array, colors: Array = []) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.layers = 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colors.size() == xforms.size() and colors.size() > 0
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	mmi.multimesh = mm
	add_child(mmi)
	return mmi
