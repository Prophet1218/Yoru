extends SceneTree
## Builds the city headless and prints its layout (for drawing a map).

func _initialize() -> void:
	var City = load("res://scripts/city.gd")
	var c = City.new()
	root.add_child(c)
	var t0 := Time.get_ticks_msec()
	c.build()
	print("BUILD_MS %d nodes %d" % [Time.get_ticks_msec() - t0, c.get_child_count()])
	print("MAPDUMP_BEGIN")
	print("extent %f %f %f" % [City.EXTENT, City.SPACING, City.ROAD_W])
	for key in c._boxes:
		for xf: Transform3D in c._boxes[key]:
			var s := xf.basis.get_scale()
			print("box %s %.1f %.1f %.1f %.1f %.1f %.1f %.3f" % [key, xf.origin.x, xf.origin.y, xf.origin.z, s.x, s.y, s.z, xf.basis.get_euler().y])
	for key in c._spheres:
		for xf: Transform3D in c._spheres[key]:
			var s := xf.basis.get_scale()
			print("sph %s %.1f %.1f %.1f %.1f" % [key, xf.origin.x, xf.origin.z, s.x, s.z])
	for key in c._planes:
		for xf: Transform3D in c._planes[key]:
			var s := xf.basis.get_scale()
			print("plane %s %.1f %.1f %.2f %.2f %.3f" % [key, xf.origin.x, xf.origin.z, s.x, s.z, xf.basis.get_euler().y])
	for type in c._trees:
		for e in c._trees[type]:
			var xf: Transform3D = e[0]
			var col: Color = e[1]
			print("tree %s %.1f %.1f %.1f %s" % [type, xf.origin.x, xf.origin.z, xf.basis.get_scale().x, col.to_html(false)])
	for key in c._road_grid:
		for s: Vector4 in c._road_grid[key]:
			print("road %.1f %.1f %.1f" % [s.x, s.y, s.z])
	for mode in c._leds:
		for e in c._leds[mode]:
			var xf: Transform3D = e[0]
			print("led %d %.1f %.1f %.1f %.1f" % [mode, xf.origin.x, xf.origin.z, xf.basis.get_scale().x, xf.basis.get_euler().y])
	for l in c._lamps:
		print("lamp %.1f %.1f" % [l.position.x, l.position.z])
	for l in c._night_lights:
		var col: Color = l.light_color
		print("light %.1f %.1f %s" % [l.position.x, l.position.z, col.to_html(false)])
	for p in c.props:
		print("cone %.1f %.1f" % [p.position.x, p.position.z])
	for s in c.spectators:
		var v: Vector3 = s[0]
		print("spec %.1f %.1f" % [v.x, v.z])
	for ch in c.get_children():
		if ch is Node3D and ch.has_method("set_headlights"):
			print("car %.1f %.1f %.3f" % [ch.position.x, ch.position.z, ch.rotation.y])
	print("labels %d" % c._labels.size())
	var jn := 0
	for ch in c.get_children():
		if ch is MeshInstance3D and ch.material_override is ShaderMaterial:
			var sm: ShaderMaterial = ch.material_override
			if sm.get_shader_parameter("mode") == 3:
				jn += 1
				var ab: AABB = ch.get_aabb()
				var vc: int = ch.mesh.surface_get_array_len(0) if ch.mesh and ch.mesh.get_surface_count() > 0 else -1
				print("junction %.1f %.1f %.1f %.1f %.2f verts %d" % [ab.position.x, ab.position.z, ab.size.x, ab.size.z, ab.position.y, vc])
	print("junctions %d nodes %d" % [jn, c.nodes.size()])
	for pg in c.map_polys:
		var parts := PackedStringArray()
		for q: Vector2 in pg:
			parts.append("%.1f,%.1f" % [q.x, q.y])
		print("poly " + " ".join(parts))
	print("spawn %.1f %.1f" % [c.spawn_position.x, c.spawn_position.z])
	print("MAPDUMP_END")
	quit()
