extends Control
## Speed, gear, RPM bar, score and drift combo display.

const Fx := preload("res://scripts/fx.gd")
const PINK := Color(1.0, 0.32, 0.78)
const CYAN := Color(0.4, 0.95, 1.0)
const RED := Color(1.0, 0.25, 0.25)

var _score: Label
var _best: Label
var _drift_title: Label
var _drift_points: Label
var _popup: Label
var _speed: Label
var _unit: Label
var _clock: Label
var _fps: Label
var _stats := false
var _rpm := 0.0
var _drift_alpha := 0.0
var _popup_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score = _label(24, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	_best = _label(16, Color(0.75, 0.75, 0.9), HORIZONTAL_ALIGNMENT_LEFT)
	_drift_title = _label(26, PINK, HORIZONTAL_ALIGNMENT_CENTER)
	_drift_points = _label(46, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_popup = _label(30, CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	_speed = _label(58, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_unit = _label(16, Color(0.8, 0.8, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
	_clock = _label(18, Color(0.9, 0.9, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	_fps = _label(13, Color(0.6, 0.6, 0.75), HORIZONTAL_ALIGNMENT_LEFT)
	_popup.modulate.a = 0.0
	resized.connect(_layout)
	_layout()


func _label(font_size: int, color: Color, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font_size = font_size
	ls.font_color = color
	ls.outline_size = 8
	ls.outline_color = Color(0.02, 0.0, 0.06, 0.7)
	l.label_settings = ls
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


func _layout() -> void:
	var w := size.x
	var h := size.y
	_score.position = Vector2(28, 18)
	_score.size = Vector2(500, 34)
	_best.position = Vector2(28, 50)
	_best.size = Vector2(500, 24)
	_drift_title.position = Vector2(0, 18)
	_drift_title.size = Vector2(w, 34)
	_drift_points.position = Vector2(0, 48)
	_drift_points.size = Vector2(w, 60)
	_popup.size = Vector2(w, 40)
	_speed.position = Vector2(0, h - 132)
	_speed.size = Vector2(w, 70)
	_unit.position = Vector2(0, h - 66)
	_unit.size = Vector2(w, 22)
	_clock.position = Vector2(w - 528, 310)
	_clock.size = Vector2(500, 28)
	_fps.position = Vector2(28, 76)
	_fps.size = Vector2(420, 20 if not _stats else 120)


func update_from(car, drift, best: int, delta: float, atmo = null) -> void:
	if atmo:
		_clock.text = "%s   %s" % [atmo.weather_text(), atmo.clock_text()]
	if _stats:
		_fps.text = "%d FPS  ·  képkocka %.1f ms\nfizika %.1f ms\nrajzolás: %d hívás, %d objektum\n%dk háromszög  ·  %d node" % [
			Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT)]
	else:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_speed.text = str(int(car.speed * 3.6))
	var g: String = "R" if car.gear < 0 else str(car.gear)
	_unit.text = "%s   ·   km/h" % g
	_rpm = car.rpm_fraction()
	_score.text = "PONT  " + Fx.fmt(drift.total)
	_best.text = "REKORD  " + Fx.fmt(best)

	if drift.current > 0.0:
		_drift_alpha = minf(_drift_alpha + delta * 6.0, 1.0)
		_drift_title.text = "DRIFT  ×%d   %d°" % [drift.multiplier, int(drift.angle)]
		_drift_points.text = Fx.fmt(int(drift.current))
	else:
		_drift_alpha = maxf(_drift_alpha - delta * 3.0, 0.0)
	_drift_title.modulate.a = _drift_alpha
	_drift_points.modulate.a = _drift_alpha

	if _popup_t > 0.0:
		_popup_t -= delta
		_popup.modulate.a = clampf(_popup_t / 0.6, 0.0, 1.0)
		_popup.position = Vector2(0, 112 - (1.8 - _popup_t) * 14.0)
	queue_redraw()


func show_banked(points: int) -> void:
	_show_popup("+" + Fx.fmt(points), CYAN)


func show_failed(points: int) -> void:
	_show_popup("ÜTKÖZÉS   −" + Fx.fmt(points), RED)


func _show_popup(text: String, color: Color) -> void:
	_popup.text = text
	_popup.label_settings.font_color = color
	_popup_t = 1.8
	_popup.modulate.a = 1.0


func _draw() -> void:
	# Segmented RPM bar under the speedometer
	var segs := 24
	var bw := 300.0
	var seg_w := bw / segs
	var x0 := (size.x - bw) * 0.5
	var y := size.y - 38.0
	var lit := int(round(_rpm * segs))
	for i in segs:
		var col := Color(1, 1, 1, 0.14)
		if i < lit:
			var f := float(i) / segs
			col = CYAN if f < 0.7 else (PINK if f < 0.88 else RED)
		draw_rect(Rect2(x0 + i * seg_w + 1.0, y, seg_w - 2.0, 10.0), col)


## Tap the FPS counter (or press F3) for frame-time and draw statistics.
func _input(event: InputEvent) -> void:
	var toggle := false
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		toggle = true
	elif event is InputEventScreenTouch and event.pressed:
		var r := Rect2(_fps.global_position - Vector2(16, 30), Vector2(230, 64))
		toggle = r.has_point(event.position)
	if toggle:
		_stats = not _stats
		_fps.size = Vector2(420, 120 if _stats else 20)
