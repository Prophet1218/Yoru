extends SceneTree
## Builds the city headless and prints its layout (for drawing a map).

func _initialize() -> void:
	var City = load("res://scripts/city.gd")
	var c = City.new()
	root.add_child(c)
	c.build()
	print("MAPDUMP_BEGIN")
	print("extent %f %f %f" % [City.EXTENT, City.PITCH, City.ROAD])
	for key in c._boxes:
		for xf: Transform3D in c._boxes[key]:
			var s := xf.basis.get_scale()
			var yaw := xf.basis.get_euler().y
			print("box %s %.2f %.2f %.2f %.2f %.2f %.2f %.3f" % [key, xf.origin.x, xf.origin.y, xf.origin.z, s.x, s.y, s.z, yaw])
	for key in c._planes:
		for xf: Transform3D in c._planes[key]:
			var s := xf.basis.get_scale()
			print("plane %s %.2f %.2f %.2f %.2f %.3f" % [key, xf.origin.x, xf.origin.z, s.x, s.z, xf.basis.get_euler().y])
	for l in c._lamps:
		print("lamp %.2f %.2f" % [l.position.x, l.position.z])
	for l in c._night_lights:
		var col: Color = l.light_color
		print("light %.2f %.2f %s" % [l.position.x, l.position.z, col.to_html(false)])
	for ch in c.get_children():
		if ch is Node3D and ch.has_method("set_headlights"):
			print("car %.2f %.2f %.3f" % [ch.position.x, ch.position.z, ch.rotation.y])
	print("spawn %.2f %.2f" % [c.spawn_position.x, c.spawn_position.z])
	print("MAPDUMP_END")
	quit()
