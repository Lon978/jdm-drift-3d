class_name Hud2D
extends CanvasLayer

# Soft Light Pastel Cartoon HUD + Multi-Car Mini-Map + Race Position / Lap Tracker
# + Mode Switcher (VS BOTS / LIVRE) + Podium Finish Card + Seamless Multitouch Controls

signal mode_toggle_requested()
signal race_restart_requested()

const COL_INK := Color("#3A334C")
const COL_CREAM := Color("#FFFBF5")
const COL_SHADOW := Color(0.23, 0.20, 0.30, 0.22)

var car: Car2D
var track: Track2D
var bots: Array[Car2D] = []
var vs_bots_mode: bool = true
var total_laps: int = 3

var _pads: Array[Dictionary] = []
var _finger_map: Dictionary = {}
var _pad_states: Dictionary = {
	"left": false,
	"right": false,
	"gas": false,
	"brake": false,
	"drift": false,
}

var _lbl_speed: Label
var _lbl_mode_tag: Label
var _lbl_total: Label
var _lbl_race_info: Label
var _lbl_drift_pts: Label
var _lbl_combo: Label
var _lbl_angle: Label
var _lbl_toast: Label
var _lbl_countdown: Label
var _btn_mode: Button
var _rpm_bar: ColorRect
var _minimap: _MiniMapControl
var _finish_overlay: Control
var _lbl_finish_rank: Label
var _lbl_finish_stats: Label
var _toast_timer: float = 0.0

func setup(target_car: Car2D, target_track: Track2D, rival_bots: Array[Car2D]) -> void:
	car = target_car
	track = target_track
	bots = rival_bots
	car.drift_event.connect(_show_toast)
	_build_ui()

func set_bots(rival_bots: Array[Car2D], is_vs_bots: bool) -> void:
	bots = rival_bots
	vs_bots_mode = is_vs_bots
	if _minimap:
		_minimap.bots = bots
	if _lbl_mode_tag:
		_lbl_mode_tag.text = "CORRIDA VS BOTS" if vs_bots_mode else "DRIFT LIVRE"
	if _btn_mode:
		_btn_mode.text = "LIVRE" if vs_bots_mode else "VS BOTS"

func show_countdown(text: String, accent: Color = Color("#FF6B9D")) -> void:
	if _lbl_countdown:
		_lbl_countdown.text = text
		_lbl_countdown.add_theme_color_override("font_color", accent)
		_lbl_countdown.visible = text != ""

func show_finish_card(rank: int, total_racers: int, drift_score: int, best_d: int) -> void:
	if _finish_overlay == null:
		return
	var rank_titles := ["1º LUGAR! CAMPEÃO!", "2º LUGAR! PÓDIO!", "3º LUGAR! PÓDIO!", "4º LUGAR! BOA TENTATIVA!"]
	var idx := clampi(rank - 1, 0, rank_titles.size() - 1)
	_lbl_finish_rank.text = rank_titles[idx]
	_lbl_finish_stats.text = "Posição: %dº / %d\nPontos de Drift: %d   •   Melhor Drift: %d" % [rank, total_racers, drift_score, best_d]
	_finish_overlay.visible = true

func hide_finish_card() -> void:
	if _finish_overlay:
		_finish_overlay.visible = false

func update_race_hud(rank: int, total_racers: int, lap: int) -> void:
	if _lbl_race_info == null:
		return
	if vs_bots_mode:
		_lbl_race_info.text = "POS %dº/%d  •  VOLTA %d/%d" % [rank, total_racers, mini(lap, total_laps), total_laps]
	else:
		_lbl_race_info.text = "BEST   %d" % (car.best_drift if car else 0)

func _build_ui() -> void:
	var root := Control.new()
	root.name = "PastelHudRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# TOP-LEFT: Multi-Car Mini-Map + Score/Race Card
	var left_hb := HBoxContainer.new()
	left_hb.position = Vector2(18, 16)
	left_hb.add_theme_constant_override("separation", 10)
	left_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(left_hb)

	var map_card := _make_cartoon_card(COL_CREAM, COL_INK, 16)
	map_card.custom_minimum_size = Vector2(106, 98)
	left_hb.add_child(map_card)

	_minimap = _MiniMapControl.new()
	_minimap.track = track
	_minimap.car = car
	_minimap.bots = bots
	_minimap.custom_minimum_size = Vector2(86, 80)
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_card.add_child(_minimap)

	var score_card := _make_cartoon_card(COL_CREAM, COL_INK, 16)
	score_card.custom_minimum_size = Vector2(238, 98)
	left_hb.add_child(score_card)

	var score_vb := VBoxContainer.new()
	score_vb.add_theme_constant_override("separation", 2)
	score_card.add_child(score_vb)

	_lbl_mode_tag = _make_label("CORRIDA VS BOTS", 13, Color("#E56B96"))
	score_vb.add_child(_lbl_mode_tag)
	_lbl_total = _make_label("DRIFT  0", 24, COL_INK)
	score_vb.add_child(_lbl_total)
	_lbl_race_info = _make_label("POS 1º/4  •  VOLTA 1/3", 15, Color("#5A6388"))
	score_vb.add_child(_lbl_race_info)

	# TOP-CENTER: Bouncy Drift Score, Combo, Angle & Toast
	var center_vb := VBoxContainer.new()
	center_vb.anchor_left = 0.5
	center_vb.anchor_right = 0.5
	center_vb.offset_left = -200
	center_vb.offset_right = 200
	center_vb.offset_top = 14
	center_vb.offset_bottom = 152
	center_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center_vb)

	_lbl_drift_pts = _make_outlined_label("", 38, Color("#FF6B9D"))
	_lbl_drift_pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_vb.add_child(_lbl_drift_pts)

	var sub_hb := HBoxContainer.new()
	sub_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_hb.add_theme_constant_override("separation", 16)
	center_vb.add_child(sub_hb)

	_lbl_combo = _make_outlined_label("", 22, Color("#FFB84D"))
	sub_hb.add_child(_lbl_combo)
	_lbl_angle = _make_outlined_label("", 22, Color("#57B8E8"))
	sub_hb.add_child(_lbl_angle)

	_lbl_toast = _make_outlined_label("", 24, Color("#FF7CA8"))
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_vb.add_child(_lbl_toast)

	# CENTER COUNTDOWN (3, 2, 1, VAI!)
	_lbl_countdown = _make_outlined_label("", 86, Color("#FF6B9D"))
	_lbl_countdown.anchor_left = 0.5
	_lbl_countdown.anchor_right = 0.5
	_lbl_countdown.anchor_top = 0.42
	_lbl_countdown.anchor_bottom = 0.42
	_lbl_countdown.offset_left = -220
	_lbl_countdown.offset_right = 220
	_lbl_countdown.offset_top = -55
	_lbl_countdown.offset_bottom = 55
	_lbl_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_countdown.visible = false
	root.add_child(_lbl_countdown)

	# TOP-RIGHT: Pastel Action Pills (MODO, COR, SOM, RESET)
	var btn_hb := HBoxContainer.new()
	btn_hb.anchor_left = 1.0
	btn_hb.anchor_right = 1.0
	btn_hb.offset_left = -384
	btn_hb.offset_right = -18
	btn_hb.offset_top = 16
	btn_hb.offset_bottom = 66
	btn_hb.add_theme_constant_override("separation", 8)
	btn_hb.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(btn_hb)

	_btn_mode = _add_pill_btn(btn_hb, "LIVRE", Color("#C9E9FF"), Vector2(96, 44), func():
		mode_toggle_requested.emit()
	)
	_add_pill_btn(btn_hb, "COR", Color("#FFD1E1"), Vector2(72, 44), func():
		if car:
			_show_toast(car.cycle_paint(), Color("#FF6B9D"))
	)
	_add_pill_btn(btn_hb, "SOM", Color("#FFE8A3"), Vector2(72, 44), func():
		if car:
			var m := car.toggle_mute()
			_show_toast("SOM: OFF" if m else "SOM: ON", Color("#F0A830"))
	)
	_add_pill_btn(btn_hb, "RESET", Color("#FFC9C9"), Vector2(80, 44), func():
		race_restart_requested.emit()
	)

	# BOTTOM-CENTER: Soft Cream Speedometer Card
	var speed_card := _make_cartoon_card(COL_CREAM, COL_INK, 18)
	speed_card.anchor_left = 0.5
	speed_card.anchor_right = 0.5
	speed_card.anchor_top = 1.0
	speed_card.anchor_bottom = 1.0
	speed_card.offset_left = -104
	speed_card.offset_right = 104
	speed_card.offset_top = -92
	speed_card.offset_bottom = -16
	root.add_child(speed_card)

	var sp_vb := VBoxContainer.new()
	sp_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	sp_vb.add_theme_constant_override("separation", 5)
	speed_card.add_child(sp_vb)

	_lbl_speed = _make_label("0 KM/H", 26, COL_INK)
	_lbl_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sp_vb.add_child(_lbl_speed)

	var rpm_bg := ColorRect.new()
	rpm_bg.custom_minimum_size = Vector2(176, 12)
	rpm_bg.color = Color("#ECE7F2")
	sp_vb.add_child(rpm_bg)

	_rpm_bar = ColorRect.new()
	_rpm_bar.color = Color("#8CE0B8")
	_rpm_bar.size = Vector2(12, 12)
	rpm_bg.add_child(_rpm_bar)

	# BOTTOM-LEFT: Multitouch Pastel Steering Pads
	var steer_hb := HBoxContainer.new()
	steer_hb.anchor_left = 0.0
	steer_hb.anchor_top = 1.0
	steer_hb.anchor_bottom = 1.0
	steer_hb.offset_left = 24
	steer_hb.offset_top = -152
	steer_hb.offset_bottom = -22
	steer_hb.offset_right = 310
	steer_hb.add_theme_constant_override("separation", 16)
	steer_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(steer_hb)

	_add_touch_pad(steer_hb, "left", "◀", Vector2(130, 124), Color("#CFEAFF"), Color("#9AD4FF"))
	_add_touch_pad(steer_hb, "right", "▶", Vector2(130, 124), Color("#CFEAFF"), Color("#9AD4FF"))

	# BOTTOM-RIGHT: Multitouch Pastel Pedals (RÉ, DRIFT, GAS)
	var pedal_hb := HBoxContainer.new()
	pedal_hb.anchor_left = 1.0
	pedal_hb.anchor_right = 1.0
	pedal_hb.anchor_top = 1.0
	pedal_hb.anchor_bottom = 1.0
	pedal_hb.offset_left = -392
	pedal_hb.offset_right = -24
	pedal_hb.offset_top = -164
	pedal_hb.offset_bottom = -22
	pedal_hb.add_theme_constant_override("separation", 14)
	pedal_hb.alignment = BoxContainer.ALIGNMENT_END
	pedal_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pedal_hb)

	_add_touch_pad(pedal_hb, "brake", "RÉ\nFREIO", Vector2(100, 114), Color("#FFD5CC"), Color("#FFA99A"))
	_add_touch_pad(pedal_hb, "drift", "DRIFT", Vector2(118, 132), Color("#FFC7DC"), Color("#FF94BC"))
	_add_touch_pad(pedal_hb, "gas", "GAS", Vector2(118, 138), Color("#C2F0D8"), Color("#87E0B5"))

	# RACE FINISH PODIUM OVERLAY
	_build_finish_overlay(root)

func _build_finish_overlay(root: Control) -> void:
	_finish_overlay = CenterContainer.new()
	_finish_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_finish_overlay.visible = false
	root.add_child(_finish_overlay)

	var card := _make_cartoon_card(COL_CREAM, COL_INK, 26)
	card.custom_minimum_size = Vector2(460, 240)
	_finish_overlay.add_child(card)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	card.add_child(vb)

	_lbl_finish_rank = _make_outlined_label("1º LUGAR! CAMPEÃO!", 34, Color("#FF6B9D"))
	_lbl_finish_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_lbl_finish_rank)

	_lbl_finish_stats = _make_label("", 18, COL_INK)
	_lbl_finish_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_lbl_finish_stats)

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)
	vb.add_child(hb)

	_add_pill_btn(hb, "CORRER DE NOVO", Color("#C2F0D8"), Vector2(190, 52), func():
		race_restart_requested.emit()
	)
	_add_pill_btn(hb, "MODO LIVRE", Color("#CFEAFF"), Vector2(150, 52), func():
		mode_toggle_requested.emit()
	)

func _add_touch_pad(parent: Control, pad_name: String, caption: String, min_sz: Vector2, base_col: Color, active_col: Color) -> void:
	var panel := _make_cartoon_card(Color(base_col.r, base_col.g, base_col.b, 0.90), COL_INK, 24)
	panel.custom_minimum_size = min_sz
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)

	var lbl := _make_label(caption, 26 if caption.length() <= 5 else 18, COL_INK)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(lbl)

	_pads.append({"name": pad_name, "panel": panel, "base": base_col, "active": active_col})

func _add_pill_btn(parent: Control, caption: String, bg: Color, min_sz: Vector2, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", COL_INK)
	btn.add_theme_color_override("font_pressed_color", COL_INK)
	btn.add_theme_color_override("font_hover_color", COL_INK)
	var sb := _make_stylebox(bg, COL_INK, 14)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	var sb_p := _make_stylebox(bg.darkened(0.12), COL_INK, 14)
	sb_p.shadow_size = 0
	sb_p.shadow_offset = Vector2.ZERO
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.pressed.connect(cb)
	parent.add_child(btn)
	return btn

func _make_cartoon_card(bg: Color, border: Color, radius: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _make_stylebox(bg, border, radius))
	return p

func _make_stylebox(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = COL_SHADOW
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _make_label(txt: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _make_outlined_label(txt: String, sz: int, col: Color) -> Label:
	var l := _make_label(txt, sz, col)
	l.add_theme_color_override("font_outline_color", COL_INK)
	l.add_theme_constant_override("outline_size", 7)
	return l

func _show_toast(msg: String, accent: Color) -> void:
	if _lbl_toast:
		_lbl_toast.text = msg
		_lbl_toast.add_theme_color_override("font_color", accent)
		_toast_timer = 1.6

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

	for p in _pads:
		var active: bool = _pad_states[p["name"]]
		var ctrl: PanelContainer = p["panel"]
		var sb := ctrl.get_theme_stylebox("panel") as StyleBoxFlat
		if sb:
			var col: Color = p["active"] if active else p["base"]
			sb.bg_color = Color(col.r, col.g, col.b, 0.96 if active else 0.88)
			sb.shadow_offset = Vector2(0, 1) if active else Vector2(0, 4)

func _process(delta: float) -> void:
	if car == null:
		return

	var steer := 0.0
	if _pad_states["left"] or Input.is_action_pressed("steer_left"):
		steer -= 1.0
	if _pad_states["right"] or Input.is_action_pressed("steer_right"):
		steer += 1.0

	car.input_steer = steer
	car.input_gas = 1.0 if (_pad_states["gas"] or Input.is_action_pressed("accelerate")) else 0.0
	car.input_brake = 1.0 if (_pad_states["brake"] or Input.is_action_pressed("brake")) else 0.0
	car.input_drift = _pad_states["drift"] or Input.is_action_pressed("drift")

	_lbl_speed.text = "%d KM/H" % int(round(car.speed_kmh))
	_lbl_total.text = "DRIFT  %d" % car.total_score

	if _rpm_bar:
		var fill := clampf(car.speed_kmh / 145.0, 0.05, 1.0)
		_rpm_bar.size.x = 176.0 * fill
		_rpm_bar.color = Color("#FF82B2") if car.is_drifting else Color("#8CE0B8").lerp(Color("#FFB677"), fill)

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

	if _minimap:
		_minimap.queue_redraw()


class _MiniMapControl extends Control:
	var track: Track2D
	var car: Car2D
	var bots: Array[Car2D] = []

	func _draw() -> void:
		if track == null or track.points.is_empty():
			return
		var min_v := Vector2(INF, INF)
		var max_v := Vector2(-INF, -INF)
		for p in track.points:
			min_v.x = minf(min_v.x, p.x)
			min_v.y = minf(min_v.y, p.y)
			max_v.x = maxf(max_v.x, p.x)
			max_v.y = maxf(max_v.y, p.y)

		var span := max_v - min_v
		var pad := 8.0
		var usable := size - Vector2(pad * 2.0, pad * 2.0)
		var s := minf(usable.x / maxf(1.0, span.x), usable.y / maxf(1.0, span.y))
		var offset := (size - span * s) * 0.5 - min_v * s

		var pts := PackedVector2Array()
		pts.resize(track.points.size() + 1)
		for i in track.points.size():
			pts[i] = track.points[i] * s + offset
		pts[track.points.size()] = pts[0]

		draw_polyline(pts, Color("#3A334C"), 6.0, true)
		draw_polyline(pts, Color("#B9C0DA"), 3.2, true)

		# Draw rival bots on minimap
		for b in bots:
			if is_instance_valid(b) and b.visible:
				var bp := b.global_position * s + offset
				var bc: Color = Car2D.PAINT_PRESETS[b.paint_index]["body"]
				draw_circle(bp, 4.5, Color("#3A334C"))
				draw_circle(bp, 3.0, bc)

		# Draw player dot slightly larger on top
		if car:
			var cp := car.global_position * s + offset
			draw_circle(cp, 6.0, Color("#3A334C"))
			draw_circle(cp, 4.2, Color("#FF5C93"))
