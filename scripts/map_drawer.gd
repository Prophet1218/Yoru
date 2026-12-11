extends Node2D
## Draws the whole world once into a texture for the map and minimap.

const Districts := preload("res://scripts/districts.gd")

var roads: Array = []
var rects: Array = []
var bounds := Rect2()
var px := 1.5


func to_map(p: Vector2) -> Vector2:
	return (p - bounds.position) * px


func _draw() -> void:
	var size := bounds.size * px
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.07, 0.11, 0.08))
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
			draw_polyline(pts, Color(0.3, 0.3, 0.35), maxf(w * px, 2.0), false)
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
		draw_colored_polygon(pts, col)
