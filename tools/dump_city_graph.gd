extends SceneTree
## One-off: prints the procedural city street graph (for moving it into world/map.json).

func _initialize() -> void:
	var City = load("res://scripts/city.gd")
	var c = City.new()
	root.add_child(c)
	c.build()
	for i in c.nodes.size():
		var p: Vector3 = c.nodes[i]
		print("CG node %d %.2f %.2f %d" % [i, p.x, p.z, c.node_edges[i].size()])
	for ij in City.EXITS:
		print("CG exit %d" % c._node_index[ij])
	for e in c.edges:
		var s: PackedVector3Array = e["s"]
		var m := s.size() / 2
		print("CG edge %d %d %.2f %.2f %.2f %.2f %.2f %.2f" % [e["a"], e["b"], s[0].x, s[0].z, s[m].x, s[m].z, s[s.size() - 1].x, s[s.size() - 1].z])
	print("CG spawn %.2f %.2f %.4f" % [c.spawn_position.x, c.spawn_position.z, c.spawn_heading])
	quit()
