extends SceneTree
## CI check of the map editor logic (no editor UI): load the map, draw roads that make
## new junctions, delete, undo, paint terrain, bake into a temp folder.

func _initialize() -> void:
	var Ed = load("res://addons/yoru_map/map_editor.gd")
	var RoadNet = load("res://scripts/roadnet.gd")
	var Bake = load("res://scripts/world_bake.gd")
	var ed = Ed.new()
	root.add_child(ed)
	ed.reload()
	var m: Dictionary = ed.m
	print("EDCHECK loaded roads=%d nodes=%d" % [m["roads"].size(), m["nodes"].size()])
	var roads0: int = m["roads"].size()
	var nodes0: int = m["nodes"].size()
	# a new mountain road from open ground onto the middle of an existing road
	var target: Dictionary = m["roads"][0]
	var s: PackedVector2Array = RoadNet.road_spline(m, 0)
	var mid := s[s.size() / 2]
	var off := (s[s.size() / 2 + 5] - s[s.size() / 2 - 5]).normalized().orthogonal() * 160.0
	ed.set_tool("draw")
	ed.road_type = "hegyi"
	ed._draw_click(mid + off)
	ed._draw_click(mid + off * 0.5 + Vector2(20, 0))
	ed._draw_click(mid)
	print("EDCHECK after draw roads=%d (+%d) nodes=%d (+%d)" % [m["roads"].size(), m["roads"].size() - roads0, m["nodes"].size(), m["nodes"].size() - nodes0])
	var nid: int = m["roads"][m["roads"].size() - 1]["b"]
	print("EDCHECK new road ends at junction %d with %d arms, radius %.1f" % [nid, RoadNet.arms_of(m, nid).size(), ed._radii.get(nid, -1.0)])
	ed.undo()
	print("EDCHECK after undo roads=%d nodes=%d" % [ed.m["roads"].size(), ed.m["nodes"].size()])
	ed.redo()
	print("EDCHECK after redo roads=%d nodes=%d" % [ed.m["roads"].size(), ed.m["nodes"].size()])
	# delete the junction again (two arms of the split road + new road = 3 arms: refused)
	ed.selection = {"kind": "node", "id": nid}
	ed.delete_selected()
	ed.selection = {"kind": "road", "road": ed.m["roads"].size() - 1}
	ed.delete_road()
	print("EDCHECK after delete road roads=%d nodes=%d" % [ed.m["roads"].size(), ed.m["nodes"].size()])
	ed.selection = {"kind": "node", "id": nid}
	ed.delete_selected()
	print("EDCHECK after merge roads=%d nodes=%d (back to %d/%d)" % [ed.m["roads"].size(), ed.m["nodes"].size(), roads0, nodes0])
	# terrain brush
	ed.set_tool("raise")
	var h0: float = ed.height(mid.x + 300, mid.y + 300)
	ed._apply_brush(Vector3(mid.x + 300, 0, mid.y + 300))
	print("EDCHECK brush raise %.2f -> %.2f" % [h0, ed.height(mid.x + 300, mid.y + 300)])
	ed.undo()
	# picking through a camera looking down
	var sv := SubViewport.new()
	sv.size = Vector2i(800, 600)
	root.add_child(sv)
	var cam := Camera3D.new()
	sv.add_child(cam)
	await process_frame
	cam.look_at_from_position(Vector3(mid.x, 900, mid.y + 300), Vector3(mid.x, ed.height(mid.x, mid.y), mid.y))
	cam.make_current()
	var hit: Vector3 = ed.ground_hit(cam, Vector2(400, 300))
	print("EDCHECK ground hit %s (aim %s) cam %s ray %s" % [hit, mid, cam.global_position, cam.project_ray_normal(Vector2(400, 300))])
	# the same ray computed by hand (independent of the viewport)
	var o := cam.global_position
	var dirv := (Vector3(mid.x, ed.height(mid.x, mid.y), mid.y) - o).normalized()
	var t := 0.0
	while t < 5000.0:
		var q := o + dirv * t
		if q.y <= maxf(ed.height(q.x, q.z), 0.0):
			break
		t += 2.0
	print("EDCHECK manual march hit %s" % (o + dirv * t))
	# bake the edited map into a temp folder
	DirAccess.make_dir_recursive_absolute("user://bake_test")
	var res: Dictionary = Bake.bake(ed.m, "user://bake_test")
	print("EDCHECK bake ok=%s errors=%d %s" % [res["ok"], res["errors"], res["log"][res["log"].size() - 1]])
	quit()
