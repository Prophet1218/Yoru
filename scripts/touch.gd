extends Control
## Multi-touch on-screen controls (steer, gas, brake, handbrake, reset).

signal reset_pressed
signal map_pressed
signal mode_pressed

var LABELS := {"gas": "GÁZ", "brake": "FÉK", "hand": "KÉZIFÉK", "reset": "ÚJRA", "map": "TÉRKÉP", "mode": "FIZIKA: YORU"}

var steer := 0.0
var gas := 0.0
var brake := 0.0
var handbrake := false

var _touches := {}
var _rects := {}
var _sb_off: StyleBoxFlat
var _sb_on: StyleBoxFlat


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sb_off = _style(0.10, 0.35)
	_sb_on = _style(0.30, 0.75)
	resized.connect(_layout)
	_layout()


func _style(fill: float, border: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, fill)
	sb.border_color = Color(1, 1, 1, border)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(26)
	sb.anti_aliasing = true
	return sb


func _layout() -> void:
	var s := size
	var m := 28.0
	var b := 150.0
	_rects = {
		"left": Rect2(m, s.y - m - b, b, b),
		"right": Rect2(m * 1.6 + b, s.y - m - b, b, b),
		"gas": Rect2(s.x - m - 140.0, s.y - m - 230.0, 140.0, 230.0),
		"brake": Rect2(s.x - m * 2.0 - 290.0, s.y - m - 130.0, 150.0, 130.0),
		"hand": Rect2(s.x - m * 2.0 - 290.0, s.y - m - 246.0, 150.0, 100.0),
		"reset": Rect2(s.x - m - 84.0, m, 84.0, 52.0),
		"map": Rect2(s.x - m - 84.0 - 12.0 - 110.0, m, 110.0, 52.0),
		"mode": Rect2(s.x - m - 84.0 - 24.0 - 110.0 - 170.0, m, 170.0, 52.0),
	}
	queue_redraw()


func _hit(pos: Vector2) -> String:
	for key in _rects:
		var r: Rect2 = _rects[key]
		if r.grow(10.0).has_point(pos):
			return key
	return ""


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var e := make_input_local(event) as InputEventScreenTouch
		if e.pressed:
			var btn := _hit(e.position)
			if btn != "":
				_touches[e.index] = btn
				if btn == "reset":
					reset_pressed.emit()
				elif btn == "map":
					map_pressed.emit()
				elif btn == "mode":
					mode_pressed.emit()
				get_viewport().set_input_as_handled()
		else:
			_touches.erase(e.index)
		_refresh()
	elif event is InputEventScreenDrag:
		var d := make_input_local(event) as InputEventScreenDrag
		if _touches.has(d.index):
			var btn := _hit(d.position)
			if btn != "" and btn != "reset" and btn != "map" and btn != "mode":
				_touches[d.index] = btn
			_refresh()


func _is_down(key: String) -> bool:
	return _touches.values().has(key)


func _refresh() -> void:
	steer = (1.0 if _is_down("right") else 0.0) - (1.0 if _is_down("left") else 0.0)
	gas = 1.0 if _is_down("gas") else 0.0
	brake = 1.0 if _is_down("brake") else 0.0
	handbrake = _is_down("hand")
	queue_redraw()


func release_all() -> void:
	_touches.clear()
	_refresh()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for key in _rects:
		var r: Rect2 = _rects[key]
		var on := _is_down(key)
		draw_style_box(_sb_on if on else _sb_off, r)
		var c := r.get_center()
		var col := Color(1, 1, 1, 0.95 if on else 0.7)
		if key == "left":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-24, 0), c + Vector2(16, -26), c + Vector2(16, 26)]), col)
		elif key == "right":
			draw_colored_polygon(PackedVector2Array([c + Vector2(24, 0), c + Vector2(-16, -26), c + Vector2(-16, 26)]), col)
		else:
			var txt: String = LABELS[key]
			var fs := 15 if (key == "reset" or key == "map" or key == "mode") else 21
			var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func set_mode_label(classic: bool) -> void:
	LABELS["mode"] = "FIZIKA: KLASSZIKUS" if classic else "FIZIKA: YORU"
	queue_redraw()
