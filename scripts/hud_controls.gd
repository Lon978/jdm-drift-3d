class_name HudControls
extends CanvasLayer

# Ergonomic Android Multitouch Controls + JDM Neon Digital Telemetry HUD
# Tracks each finger index independently so you can steer + accelerate + drift simultaneously!

var car: JdmCar
var drift_cam: DriftCamera
var cinema_rect: ColorRect

# Multitouch pad definitions: { "name": String, "panel": PanelContainer }
var _pads: Array[Dictionary] = []
var _finger_map: Dictionary = {} # finger_index -> pad_name
var _pad_states: Dictionary = {
	"left": false,
	"right": false,
	"gas": false,
	"brake": false,
	"drift": false,
}

# HUD Labels
var _lbl_speed: Label
var _lbl_total: Label
var _lbl_best: Label
var _lbl_drift_pts: Label
var _lbl_combo: Label
var _lbl_angle: Label
var _lbl_toast: Label
var _rpm_bar: ColorRect
var _toast_timer: float = 0.0
var _cinema_drift_val: float = 0.0

func setup(target_car: JdmCar, target_cam: DriftCamera) -> void:
	car = target_car
	drift_cam = target_cam
	car.drift_event.connect(_show_toast)
	_build_cinema_overlay()
	_build_hud()

func _build_cinema_overlay() -> void:
	cinema_rect = ColorRect.new()
	cinema_rect.name = "CinemaVignette"
	cinema_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	cinema_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/cinema_overlay.gdshader")
	cinema_rect.material = mat
	add_child(cinema_rect)

func _build_hud() -> void:
	var root := Control.new()
	root.name = "HudRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# TOP-LEFT: Score & Best Drift Panel
	var score_box := _make_glass_panel(Color(0.04, 0.06, 0.12, 0.72), Color(0.0, 0.90, 1.0, 0.65))
	score_box.position = Vector2(20, 16)
	score_box.custom_minimum_size = Vector2(240, 82)
	root.add_child(score_box)

	var score_vb := VBoxContainer.new()
	score_vb.add_theme_constant_override("separation", 2)
	score_box.add_child(score_vb)

	var title := _make_label("JDM DRIFT 3D // TOKYO", 13, Color(0.0, 0.92, 1.0))
	score_vb.add_child(title)
	_lbl_total = _make_label("SCORE  0", 24, Color.WHITE)
	score_vb.add_child(_lbl_total)
	_lbl_best = _make_label("BEST   0", 14, Color(1.0, 0.78, 0.25))
	score_vb.add_child(_lbl_best)

	# TOP-CENTER: Live Drift Multiplier & Angle Counter
	var center_vb := VBoxContainer.new()
	center_vb.anchor_left = 0.5
	center_vb.anchor_right = 0.5
	center_vb.offset_left = -180
	center_vb.offset_right = 180
	center_vb.offset_top = 14
	center_vb.offset_bottom = 140
	center_vb.alignment = BoxContainer.ALIGNMENT_BEGIN
	center_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center_vb)

	_lbl_drift_pts = _make_label("", 36, Color(1.0, 0.22, 0.76))
	_lbl_drift_pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_vb.add_child(_lbl_drift_pts)

	var sub_hb := HBoxContainer.new()
	sub_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_hb.add_theme_constant_override("separation", 18)
	center_vb.add_child(sub_hb)

	_lbl_combo = _make_label("", 20, Color(1.0, 0.85, 0.20))
	sub_hb.add_child(_lbl_combo)
	_lbl_angle = _make_label("", 20, Color(0.15, 0.96, 1.0))
	sub_hb.add_child(_lbl_angle)

	_lbl_toast = _make_label("", 22, Color(0.0, 0.96, 1.0))
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_vb.add_child(_lbl_toast)

	# TOP-RIGHT: Quick Action Buttons (CAM, COR, SOM, RESET)
	var btn_hb := HBoxContainer.new()
	btn_hb.anchor_left = 1.0
	btn_hb.anchor_right = 1.0
	btn_hb.offset_left = -356
	btn_hb.offset_right = -18
	btn_hb.offset_top = 16
	btn_hb.offset_bottom = 66
	btn_hb.add_theme_constant_override("separation", 8)
	btn_hb.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(btn_hb)

	_add_action_btn(btn_hb, "CAM", Color(0.0, 0.85, 1.0), func():
		if drift_cam:
			_show_toast("CAM: " + drift_cam.cycle_mode(), Color(0.0, 0.92, 1.0))
	)
	_add_action_btn(btn_hb, "COR", Color(1.0, 0.25, 0.78), func():
		if car:
			_show_toast(car.cycle_paint(), Color(1.0, 0.40, 0.85))
	)
	_add_action_btn(btn_hb, "SOM", Color(1.0, 0.78, 0.20), func():
		if car:
			var m := car.toggle_mute()
			_show_toast("SOM: OFF" if m else "SOM: ON", Color(1.0, 0.82, 0.25))
	)
	_add_action_btn(btn_hb, "RESET", Color(1.0, 0.35, 0.30), func():
		if car:
			car.reset_to_start()
			_show_toast("PISTA REINICIADA", Color(1.0, 0.45, 0.35))
	)

	# BOTTOM-CENTER: Digital JDM Speedometer & Neon RPM Bar
	var speed_panel := _make_glass_panel(Color(0.04, 0.06, 0.12, 0.72), Color(1.0, 0.20, 0.68, 0.65))
	speed_panel.anchor_left = 0.5
	speed_panel.anchor_right = 0.5
	speed_panel.anchor_top = 1.0
	speed_panel.anchor_bottom = 1.0
	speed_panel.offset_left = -105
	speed_panel.offset_right = 105
	speed_panel.offset_top = -94
	speed_panel.offset_bottom = -16
	root.add_child(speed_panel)

	var sp_vb := VBoxContainer.new()
	sp_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	sp_vb.add_theme_constant_override("separation", 4)
	speed_panel.add_child(sp_vb)

	_lbl_speed = _make_label("0 KM/H", 28, Color.WHITE)
	_lbl_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sp_vb.add_child(_lbl_speed)

	var rpm_bg := ColorRect.new()
	rpm_bg.custom_minimum_size = Vector2(180, 10)
	rpm_bg.color = Color(0.12, 0.14, 0.22, 0.9)
	sp_vb.add_child(rpm_bg)

	_rpm_bar = ColorRect.new()
	_rpm_bar.color = Color(0.0, 0.92, 1.0)
	_rpm_bar.size = Vector2(10, 10)
	rpm_bg.add_child(_rpm_bar)

	# BOTTOM-LEFT: Multitouch Steering Pads (LEFT / RIGHT)
	var steer_hb := HBoxContainer.new()
	steer_hb.anchor_left = 0.0
	steer_hb.anchor_top = 1.0
	steer_hb.anchor_bottom = 1.0
	steer_hb.offset_left = 24
	steer_hb.offset_top = -156
	steer_hb.offset_bottom = -24
	steer_hb.offset_right = 310
	steer_hb.add_theme_constant_override("separation", 18)
	steer_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(steer_hb)

	_add_touch_pad(steer_hb, "left", "◀", Vector2(132, 126), Color(0.0, 0.88, 1.0))
	_add_touch_pad(steer_hb, "right", "▶", Vector2(132, 126), Color(0.0, 0.88, 1.0))

	# BOTTOM-RIGHT: Multitouch Pedals (BRAKE, DRIFT, GAS)
	var pedal_hb := HBoxContainer.new()
	pedal_hb.anchor_left = 1.0
	pedal_hb.anchor_right = 1.0
	pedal_hb.anchor_top = 1.0
	pedal_hb.anchor_bottom = 1.0
	pedal_hb.offset_left = -392
	pedal_hb.offset_right = -24
	pedal_hb.offset_top = -168
	pedal_hb.offset_bottom = -24
	pedal_hb.add_theme_constant_override("separation", 14)
	pedal_hb.alignment = BoxContainer.ALIGNMENT_END
	pedal_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pedal_hb)

	_add_touch_pad(pedal_hb, "brake", "RÉ\nFREIO", Vector2(102, 118), Color(1.0, 0.25, 0.30))
	_add_touch_pad(pedal_hb, "drift", "DRIFT", Vector2(118, 134), Color(1.0, 0.16, 0.72))
	_add_touch_pad(pedal_hb, "gas", "GAS", Vector2(118, 140), Color(0.10, 0.96, 0.62))

func _add_touch_pad(parent: Control, pad_name: String, caption: String, min_sz: Vector2, accent: Color) -> void:
	var panel := _make_glass_panel(Color(0.05, 0.07, 0.14, 0.62), Color(accent.r, accent.g, accent.b, 0.85))
	panel.custom_minimum_size = min_sz
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)

	var lbl := _make_label(caption, 24 if caption.length() <= 5 else 18, Color.WHITE)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(lbl)

	_pads.append({"name": pad_name, "panel": panel, "accent": accent})

func _add_action_btn(parent: Control, caption: String, accent: Color, cb: Callable) -> void:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size = Vector2(76, 44)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", Color.WHITE)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.16, 0.78)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	btn.add_theme_stylebox_override("normal", sb)
	var sb_p := sb.duplicate()
	sb_p.bg_color = Color(accent.r, accent.g, accent.b, 0.45)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.add_theme_stylebox_override("hover", sb)
	btn.pressed.connect(cb)
	parent.add_child(btn)

func _make_glass_panel(bg: Color, border: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	return p

func _make_label(txt: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _show_toast(msg: String, accent: Color) -> void:
	if _lbl_toast:
		_lbl_toast.text = msg
		_lbl_toast.add_theme_color_override("font_color", accent)
		_toast_timer = 1.65

# True Android Multitouch handling (supports dragging finger between left/right while holding Gas + Drift!)
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var ev := event as InputEventScreenTouch
		if ev.pressed:
			var hit := _hit_pad(ev.position)
			if hit != "":
				_finger_map[ev.index] = hit
			else:
				_finger_map.erase(ev.index)
		else:
			_finger_map.erase(ev.index)
		_rebuild_pad_states()
	elif event is InputEventScreenDrag:
		var ev := event as InputEventScreenDrag
		var hit := _hit_pad(ev.position)
		if hit != "":
			_finger_map[ev.index] = hit
		else:
			_finger_map.erase(ev.index)
		_rebuild_pad_states()

func _hit_pad(pos: Vector2) -> String:
	var best_name := ""
	var best_dist := INF
	for p in _pads:
		var ctrl: Control = p["panel"]
		var rect := ctrl.get_global_rect().grow(18.0)
		if rect.has_point(pos):
			var d := pos.distance_squared_to(rect.get_center())
			if d < best_dist:
				best_dist = d
				best_name = p["name"]
	return best_name

func _rebuild_pad_states() -> void:
	for k in _pad_states.keys():
		_pad_states[k] = false
	for pad_name in _finger_map.values():
		_pad_states[pad_name] = true

	# Highlight pressed pads visually
	for p in _pads:
		var active: bool = _pad_states[p["name"]]
		var ctrl: PanelContainer = p["panel"]
		var accent: Color = p["accent"]
		var sb := ctrl.get_theme_stylebox("panel") as StyleBoxFlat
		if sb:
			sb.bg_color = Color(accent.r, accent.g, accent.b, 0.42) if active else Color(0.05, 0.07, 0.14, 0.62)

func _process(delta: float) -> void:
	if car == null:
		return

	# Merge multitouch pads + keyboard inputs cleanly
	var steer := 0.0
	if _pad_states["left"] or Input.is_action_pressed("steer_left"):
		steer -= 1.0
	if _pad_states["right"] or Input.is_action_pressed("steer_right"):
		steer += 1.0

	car.input_steer = steer
	car.input_gas = 1.0 if (_pad_states["gas"] or Input.is_action_pressed("accelerate")) else 0.0
	car.input_brake = 1.0 if (_pad_states["brake"] or Input.is_action_pressed("brake")) else 0.0
	car.input_drift = _pad_states["drift"] or Input.is_action_pressed("drift")

	# Update digital telemetry
	var kmh := int(round(car.speed_kmh))
	_lbl_speed.text = "%d KM/H" % kmh
	_lbl_total.text = "SCORE  %d" % car.total_score
	_lbl_best.text = "BEST   %d" % car.best_drift

	if _rpm_bar:
		var fill := clampf(car.speed_kmh / 165.0, 0.04, 1.0)
		_rpm_bar.size.x = 180.0 * fill
		_rpm_bar.color = Color(1.0, 0.18, 0.65) if car.is_drifting else Color(0.0, 0.92, 1.0).lerp(Color(1.0, 0.45, 0.10), fill)

	if car.active_drift_score > 10.0:
		_lbl_drift_pts.text = "+%d" % int(round(car.active_drift_score))
		_lbl_combo.text = "x%.1f" % car.combo_mult
		_lbl_angle.text = "%d°" % int(round(car.drift_angle_deg))
	else:
		_lbl_drift_pts.text = ""
		_lbl_combo.text = ""
		_lbl_angle.text = ""

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _lbl_toast:
			_lbl_toast.text = ""

	# Drive subtle Cinema Vignette drift pulse
	if cinema_rect and cinema_rect.material is ShaderMaterial:
		var mat := cinema_rect.material as ShaderMaterial
		var target_di := clampf(car.drift_angle_deg / 42.0, 0.0, 1.0) if car.is_drifting else 0.0
		_cinema_drift_val = lerpf(_cinema_drift_val, target_di, clampf(delta * 6.0, 0.0, 1.0))
		mat.set_shader_parameter("drift_intensity", _cinema_drift_val)
