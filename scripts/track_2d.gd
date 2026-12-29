class_name Track2D
extends Node2D

# Soft Light Pastel Cartoon Top-Down Japanese Circuit
# Draws daylight sage hills, koi pond, lavender-slate asphalt with cream borders,
# peach-coral apex kerbs, cozy Japanese storefronts, sakura cherry trees, Torii gate,
# and slow-drifting soft cloud shadows.

const ROAD_HALF_WIDTH := 118.0
const SAMPLES := 320

const COL_INK := Color("#3A334C")
const COL_GRASS := Color("#D4EEDB")
const COL_GRASS_LIGHT := Color("#E2F5E6")
const COL_GRASS_PATCH := Color("#C3E4CC")
const COL_ROAD := Color("#7C829E")
const COL_ROAD_BORDER := Color("#FFF8EE")
const COL_ROAD_CENTER := Color("#FFE596")
const COL_KERB_A := Color("#FF9AA8")
const COL_KERB_B := Color("#FFF7EC")
const COL_SHADOW := Color(0.24, 0.22, 0.36, 0.18)

var points: PackedVector2Array = PackedVector2Array()
var tangents: PackedVector2Array = PackedVector2Array()
var rights: PackedVector2Array = PackedVector2Array()
var dists: PackedFloat32Array = PackedFloat32Array()
var total_length: float = 0.0

# Precomputed decorative cartoon props so _draw() is blazingly fast on mobile
var _trees: Array[Dictionary] = []
var _buildings: Array[Dictionary] = []
var _vending: Array[Dictionary] = []
var _cones: Array[Vector2] = []
var _pond_pos: Vector2 = Vector2(360.0, 260.0)
var _cloud_time: float = 0.0

func _init() -> void:
	_build_circuit()
	_populate_scenery()

func _process(delta: float) -> void:
	_cloud_time += delta
	# Gentle animation for koi ripples & soft drifting clouds
	queue_redraw()

func _build_circuit() -> void:
	# Playful flowing 2D Touge/City drift loop (wide sweeping corners + chicane + hairpin)
	var ctrl := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(0.0, -560.0),
		Vector2(290.0, -920.0),
		Vector2(860.0, -960.0),
		Vector2(1280.0, -640.0),
		Vector2(1240.0, -140.0),
		Vector2(840.0, 80.0),
		Vector2(980.0, 560.0),
		Vector2(1280.0, 940.0),
		Vector2(780.0, 1240.0),
		Vector2(190.0, 1120.0),
		Vector2(-70.0, 620.0),
	])

	var n := ctrl.size()
	points.resize(SAMPLES)
	for i in SAMPLES:
		var u := (float(i) / float(SAMPLES)) * float(n)
		var seg := int(floorf(u)) % n
		var t: float = u - floorf(u)
		points[i] = _catmull_rom(
			ctrl[(seg - 1 + n) % n],
			ctrl[seg],
			ctrl[(seg + 1) % n],
			ctrl[(seg + 2) % n],
			t
		)

	tangents.resize(SAMPLES)
	rights.resize(SAMPLES)
	dists.resize(SAMPLES)

	var acc := 0.0
	for i in SAMPLES:
		var p_prev := points[(i - 1 + SAMPLES) % SAMPLES]
		var p_next := points[(i + 1) % SAMPLES]
		var tan_v := (p_next - p_prev).normalized()
		tangents[i] = tan_v
		rights[i] = Vector2(-tan_v.y, tan_v.x)
		dists[i] = acc
		acc += points[i].distance_to(points[(i + 1) % SAMPLES])
	total_length = acc

func _catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)

func get_start_position() -> Vector2:
	return points[0]

func get_start_angle() -> float:
	return tangents[0].angle()

func is_clear_of_road(pos: Vector2, clearance: float) -> bool:
	var c2 := clearance * clearance
	for i in range(0, SAMPLES, 2):
		if pos.distance_squared_to(points[i]) < c2:
			return false
	return true

func get_closest_frame(pos: Vector2, hint_idx: int = -1) -> Dictionary:
	var best_idx := 0
	var best_d2 := INF

	if hint_idx >= 0:
		for offset in range(-18, 19):
			var idx := posmod(hint_idx + offset, SAMPLES)
			var d2 := pos.distance_squared_to(points[idx])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = idx
		if best_d2 > 180000.0:
			hint_idx = -1

	if hint_idx < 0:
		for i in SAMPLES:
			var d2 := pos.distance_squared_to(points[i])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i

	var p := points[best_idx]
	var tan_v := tangents[best_idx]
	var right_v := rights[best_idx]
	var rel := pos - p
	var along := rel.dot(tan_v)
	var center := p + tan_v * along
	var lateral := (pos - center).dot(right_v)

	return {
		"index": best_idx,
		"center": center,
		"tangent": tan_v,
		"right": right_v,
		"lateral": lateral,
	}

func _populate_scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 202604

	# Pick a lovely clear spot for the pastel koi pond inside the track loop
	_pond_pos = Vector2(440.0, 290.0)

	var roof_palette := [
		Color("#FFB7C5"), # Sakura pink roof
		Color("#FFE29A"), # Butter cream roof
		Color("#AEE2FF"), # Sky pastel roof
		Color("#B5EAD7"), # Matcha mint roof
		Color("#FFCAB0"), # Soft peach roof
		Color("#D7C4FF"), # Soft lavender roof
	]
	var awning_palette := [
		Color("#FF8DA1"),
		Color("#7AC7E8"),
		Color("#8AD8B5"),
		Color("#FFB677"),
	]

	# Cozy pastel Japanese shops & garages along the track
	for i in range(0, SAMPLES, 11):
		for side: float in [-1.0, 1.0]:
			if rng.randf() > 0.62:
				continue
			var w := rng.randf_range(95.0, 155.0)
			var h := rng.randf_range(75.0, 115.0)
			var dist_out := ROAD_HALF_WIDTH + 68.0 + h * 0.55
			var pos := points[i] + rights[i] * (side * dist_out)
			if pos.distance_to(_pond_pos) < 230.0:
				continue
			if not is_clear_of_road(pos, ROAD_HALF_WIDTH + maxf(w, h) * 0.58):
				continue
			var overlap := false
			for b in _buildings:
				if pos.distance_to(b["pos"]) < 165.0:
					overlap = true
					break
			if overlap:
				continue
			_buildings.append({
				"pos": pos,
				"angle": tangents[i].angle(),
				"size": Vector2(w, h),
				"roof": roof_palette[rng.randi_range(0, roof_palette.size() - 1)],
				"awning": awning_palette[rng.randi_range(0, awning_palette.size() - 1)],
				"side": side,
			})

	# Fluffy Sakura Cherry Blossom & Matcha Park Trees
	var tree_palette := [
		Color("#FFC2D6"), # Sakura blossom
		Color("#FFD6E5"), # Pale sakura
		Color("#FFAAC9"), # Rose sakura
		Color("#A6DFB9"), # Soft matcha foliage
		Color("#BBE8C7"), # Mint foliage
	]
	for i in range(0, SAMPLES, 5):
		for side: float in [-1.0, 1.0]:
			if rng.randf() > 0.68:
				continue
			var r := rng.randf_range(34.0, 58.0)
			var dist_out := ROAD_HALF_WIDTH + rng.randf_range(46.0, 260.0)
			var pos := points[i] + rights[i] * (side * dist_out) + Vector2(rng.randf_range(-35, 35), rng.randf_range(-35, 35))
			if pos.distance_to(_pond_pos) < 175.0:
				continue
			if not is_clear_of_road(pos, ROAD_HALF_WIDTH + r + 16.0):
				continue
			var hit_b := false
			for b in _buildings:
				if pos.distance_to(b["pos"]) < 110.0:
					hit_b = true
					break
			if hit_b:
				continue
			_trees.append({
				"pos": pos,
				"radius": r,
				"color": tree_palette[rng.randi_range(0, tree_palette.size() - 1)],
				"seed": rng.randf() * TAU,
			})

	# Cute Japanese Vending Machines & Roadside Cones
	for i in range(0, SAMPLES, 18):
		var side: float = 1.0 if ((i / 18) % 2 == 0) else -1.0
		var pos := points[i] + rights[i] * (side * (ROAD_HALF_WIDTH + 30.0))
		if is_clear_of_road(pos, ROAD_HALF_WIDTH + 18.0):
			_vending.append({
				"pos": pos,
				"angle": tangents[i].angle(),
				"color": Color("#99DCFF") if ((i / 18) % 2 == 0) else Color("#FFA6B8"),
			})

	for i in range(0, SAMPLES, 9):
		for side: float in [-1.0, 1.0]:
			var pos := points[i] + rights[i] * (side * (ROAD_HALF_WIDTH + 14.0))
			_cones.append(pos)

func _draw() -> void:
	# 1. Soft Light Pastel Meadow Ground + Organic Hill Contours
	draw_rect(Rect2(-1200, -1800, 3600, 3800), COL_GRASS, true)
	draw_circle(Vector2(420, -450), 540.0, COL_GRASS_LIGHT)
	draw_circle(Vector2(880, 620), 460.0, COL_GRASS_PATCH)
	draw_circle(Vector2(-180, 380), 410.0, COL_GRASS_LIGHT)
	draw_circle(Vector2(1380, -280), 390.0, COL_GRASS_PATCH)

	# 2. Cute Pastel Koi Pond with Animated Water Ripples & Lily Pads
	_draw_koi_pond()

	# 3. Road Base: Soft Shadow -> Cream Cartoon Outline -> Asphalt -> Kerbs -> Center Dashes
	_draw_road_surface()

	# 4. Start / Finish Checkered Strip & Pastel Torii Arch
	_draw_start_finish_and_torii()

	# 5. Cute Roadside Cones & Vending Machines
	_draw_cones_and_vending()

	# 6. Cozy Japanese Pastel Buildings & Striped Awnings
	_draw_buildings()

	# 7. Fluffy Sakura & Matcha Trees (drawn with cartoon ink outlines & soft shadows)
	_draw_trees()

	# 8. Slow-drifting Pastel Cloud Shadows for Living Daylight Atmosphere
	_draw_soft_clouds()

func _draw_koi_pond() -> void:
	var p := _pond_pos
	# Cream pebble border + ink outline
	draw_circle(p + Vector2(6, 8), 144.0, COL_SHADOW)
	draw_circle(p, 144.0, COL_INK)
	draw_circle(p, 138.0, Color("#F4EBD9"))
	draw_circle(p, 124.0, COL_INK)
	draw_circle(p, 120.0, Color("#A9E2F3"))
	draw_circle(p + Vector2(-14, -12), 86.0, Color("#C4EEFA"))

	# Animated water ripple ring
	var r_wave := 24.0 + fmod(_cloud_time * 18.0, 72.0)
	var r_alpha := clampf(1.0 - (r_wave - 24.0) / 72.0, 0.0, 1.0) * 0.45
	draw_arc(p + Vector2(18, -10), r_wave, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, r_alpha), 3.0, true)

	# Cute swimming pastel coral koi fish
	var ang := _cloud_time * 0.55
	var koi_pos := p + Vector2(cos(ang) * 58.0, sin(ang) * 44.0)
	var koi_dir := Vector2(-sin(ang), cos(ang)).normalized()
	draw_circle(koi_pos, 10.0, Color("#FF8A7A"))
	draw_circle(koi_pos - koi_dir * 10.0, 6.5, Color("#FFF7EE"))
	draw_circle(koi_pos - koi_dir * 17.0, 4.5, Color("#FF8A7A"))

	# Pastel mint lily pads
	for lp in [Vector2(-52, 34), Vector2(46, 52), Vector2(-36, -58)]:
		draw_circle(p + lp, 18.0, COL_INK)
		draw_circle(p + lp, 15.0, Color("#99DEB2"))
		draw_circle(p + lp + Vector2(4, -3), 4.5, Color("#FFC2D6"))

func _draw_road_surface() -> void:
	var closed := PackedVector2Array(points)
	closed.append(points[0])

	# Soft drop shadow under road edge
	var shadow_pts := PackedVector2Array()
	shadow_pts.resize(closed.size())
	for i in closed.size():
		shadow_pts[i] = closed[i] + Vector2(10.0, 12.0)
	draw_polyline(shadow_pts, COL_SHADOW, ROAD_HALF_WIDTH * 2.0 + 36.0, true)

	# Outer cartoon ink outline
	draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 28.0, true)
	# Cream-white pastel sidewalk / shoulder border
	draw_polyline(closed, COL_ROAD_BORDER, ROAD_HALF_WIDTH * 2.0 + 18.0, true)
	# Inner ink outline around asphalt
	draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 6.0, true)
	# Main soft lavender-slate cartoon asphalt
	draw_polyline(closed, COL_ROAD, ROAD_HALF_WIDTH * 2.0, true)

	# Cute alternating Coral-Peach & Cream apex kerbs along both shoulders
	var kerb_off := ROAD_HALF_WIDTH - 6.0
	for i in range(0, SAMPLES, 2):
		var next_i := (i + 2) % SAMPLES
		var col := COL_KERB_A if ((i / 2) % 2 == 0) else COL_KERB_B
		for side: float in [-1.0, 1.0]:
			var a := points[i] + rights[i] * (side * kerb_off)
			var b := points[next_i] + rights[next_i] * (side * kerb_off)
			draw_line(a, b, col, 11.0, true)

	# Soft butter-yellow dashed centerline
	for i in range(0, SAMPLES, 4):
		var a := points[i]
		var b := points[(i + 2) % SAMPLES]
		draw_line(a, b, COL_ROAD_CENTER, 6.0, true)

func _draw_start_finish_and_torii() -> void:
	var p := points[0]
	var r := rights[0]
	var t := tangents[0]
	var ang := t.angle()

	# Checkered pastel start line across road
	draw_set_transform(p, ang, Vector2.ONE)
	var sq := 19.0
	var rows := int((ROAD_HALF_WIDTH * 2.0 - 20.0) / sq)
	var start_y := -float(rows) * sq * 0.5
	for row in rows:
		for col_i in 2:
			var is_dark := (row + col_i) % 2 == 0
			var c := Color("#545873") if is_dark else Color("#FFF8EE")
			draw_rect(Rect2(-sq + col_i * sq, start_y + row * sq, sq, sq), c, true)
	draw_rect(Rect2(-sq, start_y, sq * 2.0, float(rows) * sq), COL_INK, false, 3.0)

	# Cute Pastel Vermilion-Coral Japanese Torii Overhead Gate slightly ahead of start!
	draw_set_transform(points[4], tangents[4].angle(), Vector2.ONE)
	var span := ROAD_HALF_WIDTH + 22.0
	# Soft shadow
	draw_rect(Rect2(-12, -span + 14, 28, span * 2.0), COL_SHADOW, true)
	# Pillars
	for py in [-span, span]:
		draw_circle(Vector2(0, py), 15.0, COL_INK)
		draw_circle(Vector2(0, py), 11.5, Color("#FF7F86"))
	# Top Torii beam (Kasagi)
	draw_rect(Rect2(-14, -span - 16, 28, (span + 16) * 2.0), COL_INK, true)
	draw_rect(Rect2(-10, -span - 12, 20, (span + 12) * 2.0), Color("#FF848B"), true)
	# Cream highlight stripe along beam
	draw_rect(Rect2(-5, -span + 10, 6, (span - 10) * 2.0), Color("#FFD0D4"), true)
	# Center plaque
	draw_rect(Rect2(-13, -24, 26, 48), COL_INK, true)
	draw_rect(Rect2(-9, -20, 18, 40), Color("#FFF7EC"), true)
	draw_circle(Vector2(0, 0), 6.0, Color("#FF848B"))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_cones_and_vending() -> void:
	for c in _cones:
		draw_circle(c + Vector2(3, 4), 8.0, COL_SHADOW)
		draw_circle(c, 8.5, COL_INK)
		draw_circle(c, 6.0, Color("#FFA87A"))
		draw_circle(c, 2.5, Color("#FFF8EE"))

	for vm in _vending:
		draw_set_transform(vm["pos"], vm["angle"], Vector2.ONE)
		draw_rect(Rect2(-13 + 5, -9 + 6, 26, 18), COL_SHADOW, true)
		draw_rect(Rect2(-14, -10, 28, 20), COL_INK, true)
		draw_rect(Rect2(-11, -7, 22, 14), vm["color"], true)
		draw_rect(Rect2(-8, -4, 10, 8), Color("#FFFBF5"), true)
		draw_rect(Rect2(4, -4, 4, 8), Color("#FFE596"), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_buildings() -> void:
	for b in _buildings:
		var sz: Vector2 = b["size"]
		var hw := sz.x * 0.5
		var hh := sz.y * 0.5
		draw_set_transform(b["pos"], b["angle"], Vector2.ONE)

		# Cartoon offset drop shadow
		draw_rect(Rect2(-hw + 12, -hh + 14, sz.x, sz.y), COL_SHADOW, true)

		# Main inked roof
		draw_rect(Rect2(-hw - 3, -hh - 3, sz.x + 6, sz.y + 6), COL_INK, true)
		draw_rect(Rect2(-hw, -hh, sz.x, sz.y), b["roof"], true)

		# Soft lighter ridge & skylight detail
		draw_rect(Rect2(-hw + 10, -hh + 10, sz.x - 20, sz.y - 20), Color(1.0, 1.0, 1.0, 0.25), true)
		draw_line(Vector2(-hw + 8, 0), Vector2(hw - 8, 0), Color(0.23, 0.20, 0.30, 0.28), 3.0, true)

		# Cute AC rooftop box
		draw_rect(Rect2(hw - 28, -hh + 12, 18, 18), COL_INK, true)
		draw_rect(Rect2(hw - 25, -hh + 15, 12, 12), Color("#F7F2EB"), true)

		# Striped Japanese shopfront awning facing the street
		var aw_y := -hh - 12.0 if b["side"] > 0.0 else hh
		draw_rect(Rect2(-hw + 12, aw_y, sz.x - 24, 12), COL_INK, true)
		var stripes := 6
		var sw := (sz.x - 28.0) / float(stripes)
		for s in stripes:
			var sc: Color = b["awning"] if (s % 2 == 0) else Color("#FFF9F2")
			draw_rect(Rect2(-hw + 14 + s * sw, aw_y + 2, sw, 8), sc, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_trees() -> void:
	for tr in _trees:
		var pos: Vector2 = tr["pos"]
		var r: float = tr["radius"]
		var col: Color = tr["color"]
		var sway := Vector2(sin(_cloud_time * 1.4 + tr["seed"]) * 2.5, cos(_cloud_time * 1.1 + tr["seed"]) * 1.8)
		var cp := pos + sway

		# Soft shadow
		draw_circle(pos + Vector2(10, 12), r * 0.96, COL_SHADOW)

		# Fluffy multi-puff cartoon canopy with ink outline
		var puffs := [
			Vector2(-r * 0.35, -r * 0.20),
			Vector2(r * 0.35, -r * 0.18),
			Vector2(0.0, r * 0.32),
			Vector2(0.0, -r * 0.34),
		]
		# Ink layer
		for pf in puffs:
			draw_circle(cp + pf, r * 0.62 + 3.5, COL_INK)
		# Main pastel canopy fill
		for pf in puffs:
			draw_circle(cp + pf, r * 0.62, col)
		# Bright top-left cartoon highlight puff
		draw_circle(cp + Vector2(-r * 0.22, -r * 0.24), r * 0.36, col.lightened(0.32))
		# Cute blossom dots
		draw_circle(cp + Vector2(r * 0.18, r * 0.10), 4.0, Color("#FFF7FB"))
		draw_circle(cp + Vector2(-r * 0.10, r * 0.22), 3.2, Color("#FFF7FB"))

func _draw_soft_clouds() -> void:
	# Gentle translucent white daydream clouds floating lazily high above the map
	for i in 5:
		var cx := fmod(-900.0 + _cloud_time * (22.0 + i * 5.0) + i * 680.0, 3200.0) - 900.0
		var cy := -850.0 + i * 520.0
		var c := Color(1.0, 1.0, 1.0, 0.18)
		draw_circle(Vector2(cx, cy), 95.0, c)
		draw_circle(Vector2(cx + 68, cy + 12), 75.0, c)
		draw_circle(Vector2(cx - 64, cy + 18), 70.0, c)
