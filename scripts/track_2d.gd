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

# Performance: static art is drawn ONCE into its own CanvasItems (Godot caches the draw
# commands and culls off-screen ones). Only the small water layer redraws every frame.
const CHUNK_SIZE := 900.0
const TREE_TEX_SIZE := 192
const TREE_TEX_EXTENT := 1.14 # half-size of the baked texture, in tree radii

var _water: Node2D
var _clouds: Node2D
var _tree_sprites: Array[Sprite2D] = []

func _init() -> void:
	_build_circuit()
	_build_river()
	_populate_scenery()

func _ready() -> void:
	# Child order = paint order
	_add_layer(func(ci: Node2D): _draw_ground(ci))
	_water = _add_layer(func(ci: Node2D): _draw_water_anim(ci))
	_add_layer(func(ci: Node2D):
		_draw_road_surface(ci)
		_draw_start_finish_and_torii(ci)
	)
	_add_chunks(_chevrons, func(ch): return ch["pos"], _draw_chevron)
	_add_chunks(_cones, func(c): return c, _draw_cone)
	_add_chunks(_vending, func(v): return v["pos"], _draw_vending)
	_add_chunks(_buildings, func(b): return b["pos"], _draw_building)
	_build_tree_sprites()
	_clouds = _add_layer(func(ci: Node2D): _draw_soft_clouds(ci))

func _add_layer(painter: Callable) -> Node2D:
	var n := Node2D.new()
	n.draw.connect(func(): painter.call(n))
	add_child(n)
	return n

# Groups scenery by map cell so the renderer can skip whole groups that are off-screen
func _add_chunks(items: Array, pos_of: Callable, painter: Callable) -> void:
	var cells := {}
	for item in items:
		var p: Vector2 = pos_of.call(item)
		var key := Vector2i((p / CHUNK_SIZE).floor())
		if not cells.has(key):
			cells[key] = []
		cells[key].append(item)
	for key in cells:
		var list: Array = cells[key]
		_add_layer(func(ci: Node2D):
			for item in list:
				painter.call(ci, item)
			ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		)

func _process(delta: float) -> void:
	_anim_time += delta
	_water.queue_redraw()
	# Moving nodes is cheap: no redraw needed
	var t := fmod(_anim_time * 24.0, 5200.0)
	_clouds.position.x = t
	_clouds.get_child(0).position.x = -5200.0
	for i in _tree_sprites.size():
		var seed_v: float = _trees[i]["seed"]
		_tree_sprites[i].position = _trees[i]["pos"] + Vector2(sin(_anim_time * 1.3 + seed_v) * 2.8, cos(_anim_time * 1.0 + seed_v) * 2.0)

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

func _draw_ground(ci: Node2D) -> void:
	# Soft Light Pastel Meadow Ground + Organic Hill Contours, river and pond bases
	ci.draw_rect(Rect2(-1600, -3000, 5600, 6200), COL_GRASS, true)
	ci.draw_circle(Vector2(620, -780), 820.0, COL_GRASS_LIGHT)
	ci.draw_circle(Vector2(1820, 1180), 760.0, COL_GRASS_PATCH)
	ci.draw_circle(Vector2(-320, 720), 660.0, COL_GRASS_LIGHT)
	ci.draw_circle(Vector2(2460, -720), 680.0, COL_GRASS_PATCH)
	ci.draw_circle(Vector2(860, 1680), 540.0, COL_GRASS_LIGHT)

	ci.draw_polyline(_river_points, COL_INK, 198.0, true)
	ci.draw_polyline(_river_points, Color("#F3E9D6"), 186.0, true)
	ci.draw_polyline(_river_points, COL_INK, 162.0, true)
	ci.draw_polyline(_river_points, Color("#A9E2F3"), 152.0, true)
	ci.draw_polyline(_river_points, Color("#C6F0FC"), 92.0, true)

	var p := _pond_pos
	ci.draw_circle(p + Vector2(8, 10), 182.0, COL_SHADOW)
	ci.draw_circle(p, 182.0, COL_INK)
	ci.draw_circle(p, 175.0, Color("#F4EBD9"))
	ci.draw_circle(p, 158.0, COL_INK)
	ci.draw_circle(p, 152.0, Color("#A9E2F3"))
	ci.draw_circle(p + Vector2(-18, -14), 108.0, Color("#C4EEFA"))

func _draw_water_anim(ci: Node2D) -> void:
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
			ci.draw_line(p0, p1, Color(1.0, 1.0, 1.0, 0.55), 5.0)
			d += 95.0

	var p := _pond_pos
	var r_wave := 28.0 + fmod(_anim_time * 20.0, 92.0)
	var r_alpha := clampf(1.0 - (r_wave - 28.0) / 92.0, 0.0, 1.0) * 0.48
	ci.draw_arc(p + Vector2(22, -12), r_wave, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, r_alpha), 3.5)

	# Two cute swimming koi fish
	for k in 2:
		var ang := _anim_time * (0.52 if k == 0 else -0.44) + k * PI
		var koi_pos := p + Vector2(cos(ang) * (76.0 if k == 0 else 52.0), sin(ang) * (58.0 if k == 0 else 68.0))
		var koi_dir := Vector2(-sin(ang), cos(ang)).normalized() * (1.0 if k == 0 else -1.0)
		var kc := Color("#FF8A7A") if k == 0 else Color("#FFCC66")
		ci.draw_circle(koi_pos, 11.0, kc)
		ci.draw_circle(koi_pos - koi_dir * 11.0, 7.2, Color("#FFF7EE"))
		ci.draw_circle(koi_pos - koi_dir * 19.0, 5.0, kc)

	for lp in [Vector2(-68, 44), Vector2(58, 66), Vector2(-48, -72), Vector2(74, -46)]:
		ci.draw_circle(p + lp, 21.0, COL_INK)
		ci.draw_circle(p + lp, 17.5, Color("#99DEB2"))
		ci.draw_circle(p + lp + Vector2(5, -4), 5.0, Color("#FFC2D6"))

func _draw_road_surface(ci: Node2D) -> void:
	var closed := PackedVector2Array(points)
	closed.append(points[0])

	var shadow_pts := PackedVector2Array()
	shadow_pts.resize(closed.size())
	for i in closed.size():
		shadow_pts[i] = closed[i] + Vector2(12.0, 14.0)
	ci.draw_polyline(shadow_pts, COL_SHADOW, ROAD_HALF_WIDTH * 2.0 + 40.0, true)

	ci.draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 30.0, true)
	ci.draw_polyline(closed, COL_ROAD_BORDER, ROAD_HALF_WIDTH * 2.0 + 20.0, true)
	ci.draw_polyline(closed, COL_INK, ROAD_HALF_WIDTH * 2.0 + 6.0, true)
	ci.draw_polyline(closed, COL_ROAD, ROAD_HALF_WIDTH * 2.0, true)

	# Alternating Coral-Peach & Cream apex kerbs
	var kerb_off := ROAD_HALF_WIDTH - 6.5
	for i in range(0, SAMPLES, 2):
		var next_i := (i + 2) % SAMPLES
		var col := COL_KERB_A if ((i / 2) % 2 == 0) else COL_KERB_B
		for side: float in [-1.0, 1.0]:
			var a := points[i] + rights[i] * (side * kerb_off)
			var b := points[next_i] + rights[next_i] * (side * kerb_off)
			ci.draw_line(a, b, col, 12.0)

	# Soft butter-yellow dashed centerline
	for i in range(0, SAMPLES, 4):
		var a := points[i]
		var b := points[(i + 2) % SAMPLES]
		ci.draw_line(a, b, COL_ROAD_CENTER, 6.5)

func _draw_start_finish_and_torii(ci: Node2D) -> void:
	# Painted 4-car starting grid brackets behind the finish line
	for slot in 4:
		var gs := get_grid_slot(slot)
		ci.draw_set_transform(gs["pos"], gs["angle"], Vector2.ONE)
		ci.draw_line(Vector2(34, -22), Vector2(34, 22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)
		ci.draw_line(Vector2(34, -22), Vector2(14, -22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)
		ci.draw_line(Vector2(34, 22), Vector2(14, 22), Color(1.0, 0.98, 0.94, 0.72), 4.0, true)

	# Checkered Start/Finish line
	ci.draw_set_transform(points[0], tangents[0].angle(), Vector2.ONE)
	var sq := 22.0
	var rows := int((ROAD_HALF_WIDTH * 2.0 - 24.0) / sq)
	var start_y := -float(rows) * sq * 0.5
	for row in rows:
		for col_i in 2:
			var is_dark := (row + col_i) % 2 == 0
			var c := Color("#545873") if is_dark else Color("#FFF8EE")
			ci.draw_rect(Rect2(-sq + col_i * sq, start_y + row * sq, sq, sq), c, true)
	ci.draw_rect(Rect2(-sq, start_y, sq * 2.0, float(rows) * sq), COL_INK, false, 3.0)

	# Iconic Coral-Pastel Torii Gate overhead
	ci.draw_set_transform(points[4], tangents[4].angle(), Vector2.ONE)
	var span := ROAD_HALF_WIDTH + 26.0
	ci.draw_rect(Rect2(-14, -span + 16, 32, span * 2.0), COL_SHADOW, true)
	for py in [-span, span]:
		ci.draw_circle(Vector2(0, py), 17.0, COL_INK)
		ci.draw_circle(Vector2(0, py), 13.0, Color("#FF7F86"))
	ci.draw_rect(Rect2(-16, -span - 18, 32, (span + 18) * 2.0), COL_INK, true)
	ci.draw_rect(Rect2(-12, -span - 14, 24, (span + 14) * 2.0), Color("#FF848B"), true)
	ci.draw_rect(Rect2(-6, -span + 12, 7, (span - 12) * 2.0), Color("#FFD2D6"), true)
	ci.draw_rect(Rect2(-15, -28, 30, 56), COL_INK, true)
	ci.draw_rect(Rect2(-10, -23, 20, 46), Color("#FFF8EE"), true)
	ci.draw_circle(Vector2(0, 0), 7.0, Color("#FF848B"))

	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_chevron(ci: Node2D, ch: Dictionary) -> void:
	ci.draw_set_transform(ch["pos"], ch["angle"], Vector2.ONE)
	ci.draw_rect(Rect2(-16, -12, 32, 24), COL_INK, true)
	ci.draw_rect(Rect2(-13, -9, 26, 18), Color("#FFF7E0"), true)
	# Cute pastel coral chevron arrow pointing forward along the curve
	var pts := PackedVector2Array([
		Vector2(-6, -6),
		Vector2(5, 0),
		Vector2(-6, 6),
	])
	ci.draw_polyline(pts, Color("#FF6B8B"), 4.5, true)

func _draw_cone(ci: Node2D, c: Vector2) -> void:
	ci.draw_circle(c + Vector2(3, 4), 8.5, COL_SHADOW)
	ci.draw_circle(c, 9.0, COL_INK)
	ci.draw_circle(c, 6.2, Color("#FFA87A"))
	ci.draw_circle(c, 2.6, Color("#FFF8EE"))

func _draw_vending(ci: Node2D, vm: Dictionary) -> void:
	ci.draw_set_transform(vm["pos"], vm["angle"], Vector2.ONE)
	ci.draw_rect(Rect2(-13 + 5, -9 + 6, 26, 18), COL_SHADOW, true)
	ci.draw_rect(Rect2(-14, -10, 28, 20), COL_INK, true)
	ci.draw_rect(Rect2(-11, -7, 22, 14), vm["color"], true)
	ci.draw_rect(Rect2(-8, -4, 10, 8), Color("#FFFBF5"), true)
	ci.draw_rect(Rect2(4, -4, 4, 8), Color("#FFE596"), true)

func _draw_building(ci: Node2D, b: Dictionary) -> void:
	var sz: Vector2 = b["size"]
	var hw := sz.x * 0.5
	var hh := sz.y * 0.5
	ci.draw_set_transform(b["pos"], b["angle"], Vector2.ONE)

	ci.draw_rect(Rect2(-hw + 14, -hh + 16, sz.x, sz.y), COL_SHADOW, true)
	ci.draw_rect(Rect2(-hw - 3, -hh - 3, sz.x + 6, sz.y + 6), COL_INK, true)
	ci.draw_rect(Rect2(-hw, -hh, sz.x, sz.y), b["roof"], true)
	ci.draw_rect(Rect2(-hw + 11, -hh + 11, sz.x - 22, sz.y - 22), Color(1.0, 1.0, 1.0, 0.25), true)
	ci.draw_line(Vector2(-hw + 10, 0), Vector2(hw - 10, 0), Color(0.23, 0.20, 0.30, 0.26), 3.0, true)

	ci.draw_rect(Rect2(hw - 30, -hh + 14, 20, 20), COL_INK, true)
	ci.draw_rect(Rect2(hw - 27, -hh + 17, 14, 14), Color("#F7F2EB"), true)

	var aw_y := -hh - 13.0 if b["side"] > 0.0 else hh
	ci.draw_rect(Rect2(-hw + 14, aw_y, sz.x - 28, 13), COL_INK, true)
	var stripes := 6
	var sw := (sz.x - 32.0) / float(stripes)
	for s in stripes:
		var sc: Color = b["awning"] if (s % 2 == 0) else Color("#FFF9F2")
		ci.draw_rect(Rect2(-hw + 16 + s * sw, aw_y + 2, sw, 9), sc, true)

# Each tree colour is baked once into a texture; all trees of a colour then batch together
# instead of costing a dozen circle draw calls each.
func _build_tree_sprites() -> void:
	var textures := {}
	for tr in _trees:
		var col: Color = tr["color"]
		if not textures.has(col):
			textures[col] = _bake_tree_texture(col)
	var layer := Node2D.new()
	add_child(layer)
	var shadow := _bake_disc_texture()
	for tr in _trees:
		var r: float = tr["radius"]
		var sh := Sprite2D.new()
		sh.texture = shadow
		sh.position = tr["pos"] + Vector2(11, 13)
		sh.scale = Vector2.ONE * (r * 0.96 * 2.0 / 64.0)
		sh.modulate = COL_SHADOW
		layer.add_child(sh)
	for tr in _trees:
		var sp := Sprite2D.new()
		sp.texture = textures[tr["color"]]
		sp.position = tr["pos"]
		sp.scale = Vector2.ONE * (float(tr["radius"]) * 2.0 * TREE_TEX_EXTENT / float(TREE_TEX_SIZE))
		layer.add_child(sp)
		_tree_sprites.append(sp)

func _bake_disc_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(32, 32))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(32.0 - d, 0.0, 1.0)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _bake_tree_texture(col: Color) -> ImageTexture:
	var r := float(TREE_TEX_SIZE) * 0.5 / TREE_TEX_EXTENT
	var c := Vector2.ONE * float(TREE_TEX_SIZE) * 0.5
	var puffs := [
		Vector2(-r * 0.35, -r * 0.20),
		Vector2(r * 0.35, -r * 0.18),
		Vector2(0.0, r * 0.32),
		Vector2(0.0, -r * 0.34),
	]
	var discs: Array = [] # [center, radius, colour], painted in order
	for pf in puffs:
		discs.append([c + pf, r * 0.62 + 4.5, COL_INK])
	for pf in puffs:
		discs.append([c + pf, r * 0.62, col])
	discs.append([c + Vector2(-r * 0.22, -r * 0.24), r * 0.36, col.lightened(0.32)])
	discs.append([c + Vector2(r * 0.18, r * 0.10), 5.5, Color("#FFF7FB")])
	discs.append([c + Vector2(-r * 0.10, r * 0.22), 4.4, Color("#FFF7FB")])

	var img := Image.create(TREE_TEX_SIZE, TREE_TEX_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(COL_INK.r, COL_INK.g, COL_INK.b, 0.0))
	for disc in discs:
		var center: Vector2 = disc[0]
		var rad: float = disc[1]
		var dc: Color = disc[2]
		for y in range(maxi(0, int(center.y - rad - 1.0)), mini(TREE_TEX_SIZE, int(center.y + rad + 2.0))):
			for x in range(maxi(0, int(center.x - rad - 1.0)), mini(TREE_TEX_SIZE, int(center.x + rad + 2.0))):
				var cover := clampf(rad + 0.5 - Vector2(x + 0.5, y + 0.5).distance_to(center), 0.0, 1.0)
				if cover > 0.0:
					img.set_pixel(x, y, img.get_pixel(x, y).blend(Color(dc.r, dc.g, dc.b, cover)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Drawn twice, one map-width apart, so the sliding layer wraps seamlessly
func _draw_soft_clouds(ci: Node2D) -> void:
	var twin := Node2D.new()
	twin.draw.connect(func(): _paint_clouds(twin))
	ci.add_child(twin)
	_paint_clouds(ci)

func _paint_clouds(ci: Node2D) -> void:
	for i in 7:
		var cx := -1400.0 + fmod(i * 760.0, 5200.0)
		var cy := -1850.0 + i * 660.0
		var c := Color(1.0, 1.0, 1.0, 0.17)
		ci.draw_circle(Vector2(cx, cy), 110.0, c)
		ci.draw_circle(Vector2(cx + 76, cy + 14), 85.0, c)
		ci.draw_circle(Vector2(cx - 72, cy + 20), 80.0, c)
