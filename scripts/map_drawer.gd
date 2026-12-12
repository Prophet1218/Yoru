extends Node2D
## Draws the whole world once into a texture for the map and minimap.

const Districts := preload("res://scripts/districts.gd")

var roads: Array = []
var rects: Array = []
var polys: Array = []
var bounds := Rect2()
var px := 1.5
var terrain = null
var _island_tex: ImageTexture # kept alive: the map is drawn once into a viewport


func to_map(p: Vector2) -> Vector2:
	return (p - bounds.position) * px


func _island_texture() -> ImageTexture:
	var t = terrain
	var img := Image.create(t.nx, t.nz, false, Image.FORMAT_RGB8)
	for j in t.nz:
		for i in t.nx:
			var h: float = t._h(i, j)
			var col: Color
			if h < -0.3:
				col = Color(0.05, 0.12, 0.22).lerp(Color(0.03, 0.06, 0.14), clampf(-h / 20.0, 0.0, 1.0))
			elif h < 2.4 and h > 0.05:
				col = Color(0.36, 0.33, 0.24)
			elif h < 90.0:
				col = Color(0.09, 0.15, 0.08).lerp(Color(0.13, 0.15, 0.09), h / 90.0)
			elif h < 195.0:
				col = Color(0.2, 0.18, 0.15)
			else:
				col = Color(0.7, 0.72, 0.76)
			if h > 0.05:
				var shade: float = (t._h(i - 1, j - 1) - t._h(i + 1, j + 1)) * 0.025
				col = col.lightened(clampf(shade, 0.0, 0.4)).darkened(clampf(-shade, 0.0, 0.4))
			img.set_pixel(i, j, col)
	return ImageTexture.create_from_image(img)


func _draw() -> void:
	var size := bounds.size * px
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.11, 0.08))
	if terrain != null:
		var tb: Rect2 = terrain.bounds()
		if _island_tex == null:
			_island_tex = _island_texture()
		draw_texture_rect(_island_tex, Rect2(to_map(tb.position), tb.size * px), false)
	else:
		var wz := to_map(Vector2(0, Districts.SEAWALL_Z)).y
		draw_rect(Rect2(Vector2(0, wz), Vector2(size.x, size.y - wz)), Color(0.05, 0.1, 0.2))
	var city: Rect2 = Rect2(to_map(Vector2(-24, -24)), Vector2(408, 408) * px)
	draw_rect(city, Color(0.13, 0.13, 0.15))
	for rd in roads:
		var s: PackedVector3Array = rd[0]
		var w: float = rd[1]
		var pts := PackedVector2Array()
		for p in s:
			pts.append(to_map(Vector2(p.x, p.z)))
		if pts.size() >= 2:
			draw_polyline(pts, Color(0.32, 0.32, 0.37) if w < 15.0 else Color(0.5, 0.42, 0.25), maxf(w * px, 2.0), false)
	for pg in polys:
		var pts := PackedVector2Array()
		var ctr := Vector2.ZERO
		for q: Vector2 in pg:
			pts.append(to_map(q))
			ctr += to_map(q)
		if pts.size() < 3:
			continue
		ctr /= pts.size()
		for k in pts.size():
			var p1 := pts[k]
			var p2 := pts[(k + 1) % pts.size()]
			if absf((p1 - ctr).cross(p2 - ctr)) > 0.05:
				var pc := Color(0.32, 0.32, 0.37)
				draw_primitive(PackedVector2Array([ctr, p1, p2]), PackedColorArray([pc, pc, pc]), PackedVector2Array())
	for r in rects:
		var c: Vector2 = r[0]
		var sz: Vector2 = r[1]
		var yaw: float = r[2]
		var col: Color = r[3]
		var cs := cos(yaw)
		var sn := sin(yaw)
		var pts := PackedVector2Array()
		for o in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
			var lx: float = o.x * sz.x
			var lz: float = o.y * sz.y
			pts.append(to_map(c + Vector2(lx * cs + lz * sn, -lx * sn + lz * cs)))
		# draw as two triangles: tiny rects would fail Godot's triangulation
		if absf((pts[1] - pts[0]).cross(pts[3] - pts[0])) > 0.01:
			draw_primitive(PackedVector2Array([pts[0], pts[1], pts[2]]), PackedColorArray([col, col, col]), PackedVector2Array())
			draw_primitive(PackedVector2Array([pts[0], pts[2], pts[3]]), PackedColorArray([col, col, col]), PackedVector2Array())
