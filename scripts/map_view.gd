extends Control
## Minimap in the corner and a full-screen map (toggle with M or the TÉRKÉP button).

const MapDrawer := preload("res://scripts/map_drawer.gd")

const BOUNDS := Rect2(-320.0, -180.0, 1160.0, 800.0) # fallback without the island
var PX := 1.5
var bounds := BOUNDS
const MINI := 210.0
const MINI_RANGE := 170.0 # metres shown across the minimap

var open := false
var _vp: SubViewport
var _tex: Texture2D
var _player := Vector3.ZERO
var _heading := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(city) -> void:
	if city.terrain != null:
		bounds = city.terrain.bounds()
		PX = 0.6
	_vp = SubViewport.new()
	_vp.size = Vector2i(int(bounds.size.x * PX), int(bounds.size.y * PX))
	_vp.disable_3d = true
	_vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_vp)
	var d := MapDrawer.new()
	d.roads = city.map_roads
	d.rects = city.map_rects
	d.polys = city.map_polys
	d.bounds = bounds
	d.px = PX
	d.terrain = city.terrain
	_vp.add_child(d)
	_tex = _vp.get_texture()


func _input(event: InputEvent) -> void:
	if open and event is InputEventScreenTouch and event.pressed:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	open = not open
	queue_redraw()


func update_player(p: Vector3, heading: float) -> void:
	_player = p
	_heading = heading
	queue_redraw()


func _to_tex(p: Vector3) -> Vector2:
	return (Vector2(p.x, p.z) - bounds.position) * PX


func _arrow(at: Vector2, scale: float, col: Color) -> void:
	var f := Vector2(-sin(_heading), -cos(_heading))
	var r := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([at + f * 9.0 * scale, at - f * 6.0 * scale + r * 6.0 * scale, at - f * 3.0 * scale, at - f * 6.0 * scale - r * 6.0 * scale])
	draw_colored_polygon(pts, col)
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.8), 1.5)


func _draw() -> void:
	if _tex == null:
		return
	if open:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.03, 0.8))
		var ts := Vector2(_tex.get_width(), _tex.get_height())
		var k := minf((size.x - 80.0) / ts.x, (size.y - 80.0) / ts.y)
		var dest := Rect2((size - ts * k) * 0.5, ts * k)
		draw_texture_rect(_tex, dest, false)
		draw_rect(dest, Color(1, 1, 1, 0.4), false, 2.0)
		_arrow(dest.position + _to_tex(_player) * k, 1.6, Color(0.3, 0.75, 1.0))
		var font := ThemeDB.fallback_font
		draw_string(font, dest.position + Vector2(0, -12), "TÉRKÉP  (M / koppints a bezáráshoz)", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.85))
		draw_string(font, dest.position + Vector2(0, dest.size.y + 22), "Autó: \"Nissan GTR\" – David Sirera (CC BY 4.0)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.55))
		return
	# Minimap (north up)
	var rect := Rect2(Vector2(size.x - MINI - 28.0, 92.0), Vector2(MINI, MINI))
	var span := MINI_RANGE * PX
	var c := _to_tex(_player)
	var src := Rect2(c - Vector2(span, span) * 0.5, Vector2(span, span))
	draw_rect(rect.grow(3.0), Color(0, 0, 0, 0.55))
	draw_texture_rect_region(_tex, rect, src, Color(1, 1, 1, 0.92))
	draw_rect(rect, Color(1, 1, 1, 0.35), false, 2.0)
	_arrow(rect.get_center(), 1.0, Color(0.3, 0.75, 1.0))
