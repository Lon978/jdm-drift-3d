class_name Track2D
extends Node2D

# Expanded Soft Light Pastel Cartoon Top-Down Japanese Circuit (~2.2x larger & wider!)
# Features wide sweeping corners, Daikoku hairpin, S-esses, pastel koi river & bridge,
# corner chevron signboards, Torii start/finish gate, 4-car starting grid, sakura groves,
# cozy Japanese shops with striped awnings, koi pond, and soft floating cloud shadows.

const ROAD_HALF_WIDTH := 152.0
const SAMPLES := 520

const COL_INK := Color("#3A334C")
const COL_GRASS := Color("#D6F0DD")
const COL_GRASS_LIGHT := Color("#E5F7E9")
const COL_GRASS_PATCH := Color("#C5E7CE")
const COL_ROAD := Color("#7C839F")
const COL_ROAD_BORDER := Color("#FFF9F0")
const COL_ROAD_CENTER := Color("#FFE699")
const COL_KERB_A := Color("#FF9AA8")
const COL_KERB_B := Color("#FFF8EE")
const COL_SHADOW := Color(0.24, 0.22, 0.36, 0.17)

var points: PackedVector2Array = PackedVector2Array()
var tangents: PackedVector2Array = PackedVector2Array()
var rights: PackedVector2Array = PackedVector2Array()
var curvatures: PackedFloat32Array = PackedFloat32Array()
var dists: PackedFloat32Array = PackedFloat32Array()
var total_length: float = 0.0

var _trees: Array[Dictionary] = []
var _buildings: Array[Dictionary] = []
var _vending: Array[Dictionary] = []
var _cones: Array[Vector2] = []
var _chevrons: Array[Dictionary] = []
var _river_points: PackedVector2Array = PackedVector2Array()
var _pond_pos: Vector2 = Vector2(960.0, 520.0)
var _anim_time: float = 0.0

func _init() -> void:
	_build_circuit()
	_build_river()
	_populate_scenery()

func _process(delta: float) -> void:
	_anim_time += delta
	queue_redraw()

func _build_circuit() -> void:
	# Wide, flowing, 2.2x larger Japanese Touge/Sakura Boulevard circuit (16 control points)
	var ctrl := PackedVector2Array([
		Vector2(0.0, 320.0),       # Start/Finish Sakura Boulevard
		Vector2(0.0, -540.0),      # Long main straight north
		Vector2(180.0, -1380.0),   # Sweeping entry into North Bend
		Vector2(920.0, -1820.0),   # Wide North Touge apex
		Vector2(1900.0, -1720.0),  # River Bridge approach
		Vector2(2580.0, -1160.0),  # Fast downhill east sweep
		Vector2(2520.0, -340.0),   # Shibuya S-Esses entry
		Vector2(1760.0, -80.0),    # Left S-curve apex
		Vector2(1580.0, 560.0),    # Right S-curve transition
		Vector2(2360.0, 1020.0),   # Daikoku Hairpin approach
		Vector2(2620.0, 1740.0),   # Daikoku Wide Hairpin outer sweep
		Vector2(1880.0, 2180.0),   # Hairpin exit south straight
		Vector2(940.0, 2060.0),    # Matcha Park sweeper
		Vector2(240.0, 1720.0),    # Final double-apex entry
		Vector2(-180.0, 1180.0),   # Final bend back to Sakura Blvd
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
	curvatures.resize(SAMPLES)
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

	# Signed turn curvature for corner chevron boards & bot AI drift anticipation
	for i in SAMPLES:
		var t_prev := tangents[(i - 4 + SAMPLES) % SAMPLES]
		var t_next := tangents[(i + 4) % SAMPLES]
		curvatures[i] = t_prev.angle_to(t_next)

func _build_river() -> void:
	# Gentle pastel sky-blue river winding across the northeastern half under the bridge
	_river_points = PackedVector2Array([
		Vector2(1050.0, -2450.0),
		Vector2(1420.0, -1980.0),
		Vector2(1740.0, -1420.0),
		Vector2(2180.0, -960.0),
		Vector2(2960.0, -680.0),
		Vector2(3550.0, -420.0),
	])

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

# Returns staggered 2x2 starting grid positions right behind the start/finish line
func get_grid_slot(slot_idx: int) -> Dictionary:
	var back_steps := 4 + slot_idx * 4
	var idx := posmod(SAMPLES - back_steps, SAMPLES)
	var lat := -44.0 if (slot_idx % 2 == 0) else 44.0
	var pos := points[idx] + rights[idx] * lat
	return {
		"index": idx,
		"pos": pos,
		"angle": tangents[idx].angle(),
		"lateral": lat,
	}

func is_clear_of_road(pos: Vector2, clearance: float) -> bool:
	var c2 := clearance * clearance
	for i in range(0, SAMPLES, 2):
		if pos.distance_squared_to(points[i]) < c2:
			return false
	return true

func is_near_river(pos: Vector2, clearance: float) -> bool:
	var c2 := clearance * clearance
	for i in _river_points.size() - 1:
		var a := _river_points[i]
		var b := _river_points[i + 1]
		var ab := b - a
		var t := clampf((pos - a).dot(ab) / maxf(1.0, ab.length_squared()), 0.0, 1.0)
		if pos.distance_squared_to(a + ab * t) < c2:
			return true
	return false

func get_closest_frame(pos: Vector2, hint_idx: int = -1) -> Dictionary:
	var best_idx := 0
	var best_d2 := INF

	if hint_idx >= 0:
		for offset in range(-22, 23):
			var idx := posmod(hint_idx + offset, SAMPLES)
			var d2 := pos.distance_squared_to(points[idx])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = idx
		if best_d2 > 280000.0:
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
	rng.seed = 202612

	# Spacious scenic koi pond tucked inside the central park
	_pond_pos = Vector2(790.0, 820.0)

	# 1. Corner Direction Chevron Boards (>>>) on outside of every notable turn!
	for i in range(0, SAMPLES, 6):
		var c := curvatures[i]
		if absf(c) > 0.16:
			# Place on outside of bend: if turning right (c > 0), outside is LEFT (-1)
			var outside_side: float = -1.0 if c > 0.0 else 1.0
			var pos := points[i] + rights[i] * (outside_side * (ROAD_HALF_WIDTH + 30.0))
			if is_clear_of_road(pos, ROAD_HALF_WIDTH + 18.0):
				_chevrons.append({
					"pos": pos,
					"angle": tangents[i].angle(),
					"turn_sign": signf(c),
				})

	var roof_palette := [
		Color("#FFB7C5"), # Sakura pink
		Color("#FFE29A"), # Butter cream
		Color("#AEE2FF"), # Sky soda
		Color("#B5EAD7"), # Matcha mint
		Color("#FFCAB0"), # Soft peach
		Color("#D7C4FF"), # Soft lavender
	]
	var awning_palette := [
		Color("#FF8DA1"),
		Color("#7AC7E8"),
		Color("#8AD8B5"),
		Color("#FFB677"),
	]

	# 2. Cozy Pastel Japanese Shops, Ramen Houses & JDM Garages
	for i in range(0, SAMPLES, 13):
		for side: float in [-1.0, 1.0]:
			if rng.randf() > 0.58:
				continue
			var w := rng.randf_range(115.0, 185.0)
			var h := rng.randf_range(85.0, 130.0)
			var dist_out := ROAD_HALF_WIDTH + 84.0 + h * 0.55
			var pos := points[i] + rights[i] * (side * dist_out)
			if pos.distance_to(_pond_pos) < 280.0 or is_near_river(pos, 185.0):
				continue
			if not is_clear_of_road(pos, ROAD_HALF_WIDTH + maxf(w, h) * 0.58):
				continue
			var overlap := false
			for b in _buildings:
				if pos.distance_to(b["pos"]) < 195.0:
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

	# 3. Lush Sakura Cherry Blossom & Matcha Park Groves
	var tree_palette := [
		Color("#FFC2D6"),
		Color("#FFD6E5"),
		Color("#FFAAC9"),
		Color("#A6DFB9"),
		Color("#BBE8C7"),
	]
	for i in range(0, SAMPLES, 4):
		for side: float in [-1.0, 1.0]:
			if rng.randf() > 0.66:
				continue
			var r := rng.randf_range(38.0, 66.0)
			var dist_out := ROAD_HALF_WIDTH + rng.randf_range(58.0, 380.0)
			var pos := points[i] + rights[i] * (side * dist_out) + Vector2(rng.randf_range(-50, 50), rng.randf_range(-50, 50))
			if pos.distance_to(_pond_pos) < 225.0 or is_near_river(pos, 145.0):
				continue
			if not is_clear_of_road(pos, ROAD_HALF_WIDTH + r + 24.0):
				continue
			var hit_b := false
			for b in _buildings:
				if pos.distance_to(b["pos"]) < 125.0:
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

	# 4. Cute Japanese Vending Machines & Roadside Cones
	for i in range(0, SAMPLES, 20):
		var side: float = 1.0 if ((i / 20) % 2 == 0) else -1.0
		var pos := points[i] + rights[i] * (side * (ROAD_HALF_WIDTH + 34.0))
		if is_clear_of_road(pos, ROAD_HALF_WIDTH + 20.0) and not is_near_river(pos, 120.0):
			_vending.append({
				"pos": pos,
				"angle": tangents[i].angle(),
				"color": Color("#99DCFF") if ((i / 20) % 2 == 0) else Color("#FFA6B8"),
			})

	for i in range(0, SAMPLES, 11):
		for side: float in [-1.0, 1.0]:
			var pos := points[i] + rights[i] * (side * (ROAD_HALF_WIDTH + 16.0))
			if not is_near_river(pos, 95.0):
				_cones.append(pos)

func _draw() -> void:
	# 1. Soft Light Pastel Meadow Ground + Organic Hill Contours
	draw_rect(Rect2(-1600, -3000, 5600, 6200), COL_GRASS, true)
	draw_circle(Vector2(620, -780), 820.0, COL_GRASS_LIGHT)
	draw_circle(Vector2(1820, 1180), 760.0, COL_GRASS_PATCH)
	draw_circle(Vector2(-320, 720), 660.0, COL_GRASS_LIGHT)
	draw_circle(Vector2(2460, -720), 680.0, COL_GRASS_PATCH)
	draw_circle(Vector2(860, 1680), 540.0, COL_GRASS_LIGHT)

	# 2. Pastel Sky-Blue River (flows peacefully UNDER the bridge!)
	_draw_pastel_river()

	# 3. Scenic Animated Koi Pond
	_draw_koi_pond()

	# 4. Wide Flowing Road Surface + Coral/Cream Kerbs + Center Line
	_draw_road_surface()

	# 5. Starting Grid Boxes, Checkered Finish Strip & Coral Torii Gate
	_draw_start_finish_and_torii()

	# 6. Corner Direction Chevron Boards (>>>)
	_draw_corner_chevrons()

	# 7. Cute Roadside Cones & Vending Machines
	_draw_cones_and_vending()

	# 8. Cozy Japanese Pastel Buildings & Striped Awnings
	_draw_buildings()

	# 9. Fluffy Sakura & Matcha Trees
	_draw_trees()

	# 10. Slow-drifting Pastel Daylight Cloud Shadows
	_draw_soft_clouds()

func _draw_pastel_river() -> void:
	if _river_points.size() < 2:
		return
	draw_polyline(_river_points, COL_INK, 198.0, true)
	draw_polyline(_river_points, Color("#F3E9D6"), 186.0, true)
	draw_polyline(_river_points, COL_INK, 162.0, true)
	draw_polyline(_river_points, Color("#A9E2F3"), 152.0, true)
	draw_polyline(_river_points, Color("#C6F0FC"), 92.0, true)

	# Animated shimmering white river flow streaks
	var phase := fmod(_anim_time * 36.0, 90.0)
	for i in _river_points.size() - 1:
		var a := _river_points[i]
		var b := _river_points[i + 1]
		var dir := (b - a).normalized()
		var seg_len := a.distance_to(b)
		var d := phase
		while d < seg_len - 30.0:
			var p0 := a + dir * d
			var p1 := a + dir * (d + 32.0)
			draw_line(p0, p1, Color(1.0, 1.0, 1.0, 0.55), 5.0, true)
			d += 95.0

func _draw_koi_pond() -> void:
	var p := _pond_pos
	draw_circle(p + Vector2(8, 10), 182.0, COL_SHADOW)
	draw_circle(p, 182.0, COL_INK)
	draw_circle(p, 175.0, Color("#F4EBD9"))
	draw_circle(p, 158.0, COL_INK)
	draw_circle(p, 152.0, Color("#A9E2F3"))
	draw_circle(p + Vector2(-18, -14), 108.0, Color("#C4EEFA"))

	var r_wave := 28.0 + fmod(_anim_time * 20.0, 92.0)
	var r_alpha := clampf(1.0 - (r_wave - 28.0) / 92.0, 0.0, 1.0) * 0.48
	draw_arc(p + Vector2(22, -12), r_wave, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, r_alpha), 3.5, true)

	# Two cute swimming koi fish
	for k in 2:
		var ang := _anim_time * (0.52 if k == 0 else -0.44) + k * PI
		var koi_pos := p + Vector2(cos(ang) * (76.0 if k == 0 else 52.0), sin(ang) * (58.0 if k == 0 else 68.0))
		var koi_dir := Vector2(-sin(ang), cos(ang)).normalized() * (1.0 if k == 0 else -1.0)
		var kc := Color("#FF8A7A") if k == 0 else Color("#FFCC66")
		draw_circle(koi_pos, 11.0, kc)
		draw_circle(koi_pos - koi_dir * 11.0, 7.2, Color("#FFF7EE"))
		draw_circle(koi_pos - koi_dir * 19.0, 5.0, kc)

	for lp in [Vector2(-68, 44), Vector2(58, 66), Vector2(-48, -72), Vector2(74, -46)]:
		draw_circle(p + lp, 21.0, COL_INK)
		draw_circle(p + lp, 17.5, Color("#99DEB2"))
		draw_circle(p + lp + Vector2(5, -4), 5.0, Color("#FFC2D6"))

func _draw_road_surface() -> void:
	var closed := PackedVector2Array(points)
	closed.append(points[0])

	var shadow_pts := PackedVector2Array()
	shadow_pts.resize(closed.size())
	for i in closed.size():
		shadow_pts[i] = closed[i] + Vector2(12.0, 14.0)
	draw_polyline(shadow_pts, COL_SHADOW, ROAD_HALF_WIDTH * 2.0 + 40.0, true)

	draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 30.0, true)
	draw_polyline(closed, COL_ROAD_BORDER, ROAD_HALF_WIDTH * 2.0 + 20.0, true)
	draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 6.0, true)
	draw_polyline(closed, COL_ROAD, ROAD_HALF_WIDTH * 2.0, true)

	# Alternating Coral-Peach & Cream apex kerbs
	var kerb_off := ROAD_HALF_WIDTH - 6.5
	for i in range(0, SAMPLES, 2):
		var next_i := (i + 2) % SAMPLES
		var col := COL_KERB_A if ((i / 2) % 2 == 0) else COL_KERB_B
		for side: float in [-1.0, 1.0]:
			var a := points[i] + rights[i] * (side * kerb_off)
			var b := points[next_i] + rights[next_i] * (side * kerb_off)
			draw_line(a, b, col, 12.0, true)

	# Soft butter-yellow dashed centerline
	for i in range(0, SAMPLES, 4):
		var a := points[i]
		var b := points[(i + 2) % SAMPLES]
		draw_line(a, b, COL_ROAD_CENTER, 6.5, true)

func _draw_start_finish_and_torii() -> void:
	# Painted 4-car starting grid brackets behind the finish line
	for slot in 4:
		var gs := get_grid_slot(slot)
		draw_set_transform(gs["pos"], gs["angle"], Vector2.ONE)
		draw_line(Vector2(34, -22), Vector2(34, 22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)
		draw_line(Vector2(34, -22), Vector2(14, -22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)
		draw_line(Vector2(34, 22), Vector2(14, 22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)

	# Checkered Start/Finish line
	draw_set_transform(points[0], tangents[0].angle(), Vector2.ONE)
	var sq := 22.0
	var rows := int((ROAD_HALF_WIDTH * 2.0 - 24.0) / sq)
	var start_y := -float(rows) * sq * 0.5
	for row in rows:
		for col_i in 2:
			var is_dark := (row + col_i) % 2 == 0
			var c := Color("#545873") if is_dark else Color("#FFF8EE")
			draw_rect(Rect2(-sq + col_i * sq, start_y + row * sq, sq, sq), c, true)
	draw_rect(Rect2(-sq, start_y, sq * 2.0, float(rows) * sq), COL_INK, false, 3.0)

	# Iconic Coral-Pastel Torii Gate overhead
	draw_set_transform(points[4], tangents[4].angle(), Vector2.ONE)
	var span := ROAD_HALF_WIDTH + 26.0
	draw_rect(Rect2(-14, -span + 16, 32, span * 2.0), COL_SHADOW, true)
	for py in [-span, span]:
		draw_circle(Vector2(0, py), 17.0, COL_INK)
		draw_circle(Vector2(0, py), 13.0, Color("#FF7F86"))
	draw_rect(Rect2(-16, -span - 18, 32, (span + 18) * 2.0), COL_INK, true)
	draw_rect(Rect2(-12, -span - 14, 24, (span + 14) * 2.0), Color("#FF848B"), true)
	draw_rect(Rect2(-6, -span + 12, 7, (span - 12) * 2.0), Color("#FFD2D6"), true)
	draw_rect(Rect2(-15, -28, 30, 56), COL_INK, true)
	draw_rect(Rect2(-10, -23, 20, 46), Color("#FFF8EE"), true)
	draw_circle(Vector2(0, 0), 7.0, Color("#FF848B"))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_corner_chevrons() -> void:
	for ch in _chevrons:
		draw_set_transform(ch["pos"], ch["angle"], Vector2.ONE)
		draw_rect(Rect2(-16, -12, 32, 24), COL_INK, true)
		draw_rect(Rect2(-13, -9, 26, 18), Color("#FFF7E0"), true)
		# Cute pastel coral chevron arrow pointing forward along the curve
		var pts := PackedVector2Array([
			Vector2(-6, -6),
			Vector2(5, 0),
			Vector2(-6, 6),
		])
		draw_polyline(pts, Color("#FF6B8B"), 4.5, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_cones_and_vending() -> void:
	for c in _cones:
		draw_circle(c + Vector2(3, 4), 8.5, COL_SHADOW)
		draw_circle(c, 9.0, COL_INK)
		draw_circle(c, 6.2, Color("#FFA87A"))
		draw_circle(c, 2.6, Color("#FFF8EE"))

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

		draw_rect(Rect2(-hw + 14, -hh + 16, sz.x, sz.y), COL_SHADOW, true)
		draw_rect(Rect2(-hw - 3, -hh - 3, sz.x + 6, sz.y + 6), COL_INK, true)
		draw_rect(Rect2(-hw, -hh, sz.x, sz.y), b["roof"], true)
		draw_rect(Rect2(-hw + 11, -hh + 11, sz.x - 22, sz.y - 22), Color(1.0, 1.0, 1.0, 0.25), true)
		draw_line(Vector2(-hw + 10, 0), Vector2(hw - 10, 0), Color(0.23, 0.20, 0.30, 0.26), 3.0, true)

		draw_rect(Rect2(hw - 30, -hh + 14, 20, 20), COL_INK, true)
		draw_rect(Rect2(hw - 27, -hh + 17, 14, 14), Color("#F7F2EB"), true)

		var aw_y := -hh - 13.0 if b["side"] > 0.0 else hh
		draw_rect(Rect2(-hw + 14, aw_y, sz.x - 28, 13), COL_INK, true)
		var stripes := 6
		var sw := (sz.x - 32.0) / float(stripes)
		for s in stripes:
			var sc: Color = b["awning"] if (s % 2 == 0) else Color("#FFF9F2")
			draw_rect(Rect2(-hw + 16 + s * sw, aw_y + 2, sw, 9), sc, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_trees() -> void:
	for tr in _trees:
		var pos: Vector2 = tr["pos"]
		var r: float = tr["radius"]
		var col: Color = tr["color"]
		var sway := Vector2(sin(_anim_time * 1.3 + tr["seed"]) * 2.8, cos(_anim_time * 1.0 + tr["seed"]) * 2.0)
		var cp := pos + sway

		draw_circle(pos + Vector2(11, 13), r * 0.96, COL_SHADOW)
		var puffs := [
			Vector2(-r * 0.35, -r * 0.20),
			Vector2(r * 0.35, -r * 0.18),
			Vector2(0.0, r * 0.32),
			Vector2(0.0, -r * 0.34),
		]
		for pf in puffs:
			draw_circle(cp + pf, r * 0.62 + 3.5, COL_INK)
		for pf in puffs:
			draw_circle(cp + pf, r * 0.62, col)
		draw_circle(cp + Vector2(-r * 0.22, -r * 0.24), r * 0.36, col.lightened(0.32))
		draw_circle(cp + Vector2(r * 0.18, r * 0.10), 4.2, Color("#FFF7FB"))
		draw_circle(cp + Vector2(-r * 0.10, r * 0.22), 3.4, Color("#FFF7FB"))

func _draw_soft_clouds() -> void:
	for i in 7:
		var cx := fmod(-1400.0 + _anim_time * (20.0 + i * 4.0) + i * 760.0, 5200.0) - 1400.0
		var cy := -1850.0 + i * 660.0
		var c := Color(1.0, 1.0, 1.0, 0.17)
		draw_circle(Vector2(cx, cy), 110.0, c)
		draw_circle(Vector2(cx + 76, cy + 14), 85.0, c)
		draw_circle(Vector2(cx - 72, cy + 20), 80.0, c)
