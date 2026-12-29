class_name TrackData
extends RefCounted

# Closed Japanese Touge/Wangan night street circuit (flat y=0 for razor-sharp planar reflection)
# Provides smooth Catmull-Rom spline sampling and fast closest-point queries for wall sliding & instancing.

const ROAD_HALF_WIDTH := 8.8 # 17.6m wide wet street — generous space for huge drift angles!
const SAMPLES := 360

var points: PackedVector3Array = PackedVector3Array()
var tangents: PackedVector3Array = PackedVector3Array()
var rights: PackedVector3Array = PackedVector3Array()
var dists: PackedFloat32Array = PackedFloat32Array()
var total_length: float = 0.0

func _init() -> void:
	_build_circuit()

func _build_circuit() -> void:
	# Sweeping Japanese street loop: long neon main straight, fast chicane, wide hairpin, S-esses, Daikoku sweep
	var ctrl := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -78.0),
		Vector3(24.0, 0.0, -142.0),
		Vector3(88.0, 0.0, -162.0),
		Vector3(148.0, 0.0, -124.0),
		Vector3(156.0, 0.0, -56.0),
		Vector3(106.0, 0.0, -18.0),
		Vector3(122.0, 0.0, 48.0),
		Vector3(166.0, 0.0, 108.0),
		Vector3(114.0, 0.0, 162.0),
		Vector3(36.0, 0.0, 148.0),
		Vector3(-4.0, 0.0, 88.0),
	])

	var n := ctrl.size()
	points.resize(SAMPLES)
	for i in SAMPLES:
		var u := (float(i) / float(SAMPLES)) * float(n)
		var seg := int(floorf(u)) % n
		var t: float = u - floorf(u)
		var p0 := ctrl[(seg - 1 + n) % n]
		var p1 := ctrl[seg]
		var p2 := ctrl[(seg + 1) % n]
		var p3 := ctrl[(seg + 2) % n]
		points[i] = _catmull_rom(p0, p1, p2, p3, t)

	tangents.resize(SAMPLES)
	rights.resize(SAMPLES)
	dists.resize(SAMPLES)

	var acc := 0.0
	for i in SAMPLES:
		var prev_p := points[(i - 1 + SAMPLES) % SAMPLES]
		var next_p := points[(i + 1) % SAMPLES]
		var tan_v := (next_p - prev_p).normalized()
		tangents[i] = tan_v
		# Right vector on XZ plane (Up x -Forward = Forward x Up)
		rights[i] = Vector3(-tan_v.z, 0.0, tan_v.x).normalized()
		dists[i] = acc
		acc += points[i].distance_to(points[(i + 1) % SAMPLES])
	total_length = acc

func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)

func get_start_position() -> Vector3:
	return points[0]

func get_start_heading() -> float:
	var fwd := tangents[0]
	return atan2(-fwd.x, -fwd.z)

# Returns dictionary with closest point, tangent, right, signed lateral offset, and sample index
func get_closest_frame(world_pos: Vector3, hint_idx: int = -1) -> Dictionary:
	var best_idx := 0
	var best_d2 := INF
	var flat_pos := Vector3(world_pos.x, 0.0, world_pos.z)

	if hint_idx >= 0:
		# Fast local window search around previous index first
		for offset in range(-20, 21):
			var idx := posmod(hint_idx + offset, SAMPLES)
			var d2 := flat_pos.distance_squared_to(points[idx])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = idx
		# Fallback full search if far from hint
		if best_d2 > 900.0:
			hint_idx = -1

	if hint_idx < 0:
		for i in SAMPLES:
			var d2 := flat_pos.distance_squared_to(points[i])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i

	var p_curr := points[best_idx]
	var tan_v := tangents[best_idx]
	var right_v := rights[best_idx]
	var rel := flat_pos - p_curr
	# Project onto tangent for smooth sub-segment center
	var along := rel.dot(tan_v)
	var center := p_curr + tan_v * along
	var lateral := (flat_pos - center).dot(right_v)

	return {
		"index": best_idx,
		"center": center,
		"tangent": tan_v,
		"right": right_v,
		"lateral": lateral,
	}
