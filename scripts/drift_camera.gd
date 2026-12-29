class_name DriftCamera
extends Camera3D

# Cinematic JDM Chase Camera with 3 angles + pixel-exact Planar Reflection Camera Sync.

const MODES := [
	{"name": "DRIFT CHASE", "dist": 6.8, "height": 2.35, "look_ahead": 4.2, "look_h": 0.95, "fov": 66.0},
	{"name": "LOW CINEMA", "dist": 5.3, "height": 1.48, "look_ahead": 5.5, "look_h": 0.85, "fov": 72.0},
	{"name": "WIDE ARCADE", "dist": 9.2, "height": 3.55, "look_ahead": 3.6, "look_h": 0.80, "fov": 64.0},
]

var target_car: JdmCar
var reflection_viewport: SubViewport
var reflection_camera: Camera3D
var mode_index: int = 0

var _smooth_dir: Vector3 = Vector3.FORWARD
var _smooth_pos: Vector3 = Vector3(0.0, 2.5, 8.0)
var _smooth_look: Vector3 = Vector3.ZERO
var _initialized: bool = false

func cycle_mode() -> String:
	mode_index = (mode_index + 1) % MODES.size()
	return MODES[mode_index]["name"]

func _process(delta: float) -> void:
	if target_car == null:
		return

	var cfg: Dictionary = MODES[mode_index]
	var car_pos := target_car.global_position
	var car_fwd := Vector3(-sin(target_car.heading), 0.0, -cos(target_car.heading))

	# Blend car facing direction with velocity direction during drift so you see the apex AND the car sliding sideways!
	var desired_dir := car_fwd
	if target_car.velocity.length() > 4.0:
		var vel_dir := target_car.velocity.normalized()
		desired_dir = car_fwd.lerp(vel_dir, 0.58 if target_car.is_drifting else 0.35).normalized()

	var dist: float = cfg["dist"]
	var height: float = cfg["height"]
	var look_ahead: float = cfg["look_ahead"]
	var look_h: float = cfg["look_h"]

	if not _initialized:
		_smooth_dir = desired_dir
		_smooth_pos = car_pos - _smooth_dir * dist + Vector3(0.0, height, 0.0)
		_smooth_look = car_pos + _smooth_dir * look_ahead + Vector3(0.0, look_h, 0.0)
		_initialized = true
	else:
		_smooth_dir = _smooth_dir.slerp(desired_dir, clampf(delta * 5.2, 0.0, 1.0)).normalized()
		var target_pos: Vector3 = car_pos - _smooth_dir * dist + Vector3(0.0, height, 0.0)
		var target_look: Vector3 = car_pos + _smooth_dir * look_ahead + Vector3(0.0, look_h, 0.0)
		_smooth_pos = _smooth_pos.lerp(target_pos, clampf(delta * 8.5, 0.0, 1.0))
		_smooth_look = _smooth_look.lerp(target_look, clampf(delta * 11.0, 0.0, 1.0))

	# Dynamic cinematic FOV boost with speed & drift
	var speed_t := clampf(target_car.speed_kmh / 165.0, 0.0, 1.0)
	var target_fov: float = cfg["fov"] + speed_t * 13.0 + (3.5 if target_car.is_drifting else 0.0)
	fov = lerpf(fov, target_fov, clampf(delta * 5.0, 0.0, 1.0))

	look_at_from_position(_smooth_pos, _smooth_look, Vector3.UP)

	# Sync Planar Reflection SubViewport & Mirrored Camera across y = 0.0 road plane!
	_sync_planar_reflection()

func _sync_planar_reflection() -> void:
	if reflection_camera == null or reflection_viewport == null:
		return

	# Keep reflection viewport at exact 50% of main viewport aspect ratio (zero stretch on any Android phone!)
	var main_vp := get_viewport()
	if main_vp:
		var vs := main_vp.get_visible_rect().size
		var rw := maxi(256, int(vs.x * 0.5))
		var rh := maxi(144, int(vs.y * 0.5))
		if reflection_viewport.size.x != rw or reflection_viewport.size.y != rh:
			reflection_viewport.size = Vector2i(rw, rh)

	reflection_camera.fov = fov
	reflection_camera.near = near
	reflection_camera.far = far

	# Exact vertical mirror across y = 0.0 plane
	var p := global_position
	var look_pt := p - global_transform.basis.z * 25.0
	var mirrored_pos := Vector3(p.x, -p.y, p.z)
	var mirrored_look := Vector3(look_pt.x, -look_pt.y, look_pt.z)
	reflection_camera.look_at_from_position(mirrored_pos, mirrored_look, Vector3.UP)
