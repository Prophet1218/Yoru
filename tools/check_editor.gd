extends SceneTree
## CI check of the map editor logic (no editor UI): draw a road onto another (junction),
## drag its end out again (the split road melts back), drop it back on the road, join
## two free road ends, undo/redo, paint terrain, build the live preview, bake.

func _initialize() -> void:
	var Ed = load("res://addons/yoru_map/map_editor.gd")
	var RoadNet = load("res://scripts/roadnet.gd")
	var Bake = load("res://scripts/world_bake.gd")
	var ed = Ed.new()
	root.add_child(ed)
	ed.reload()
	ed._heal_all() # tidy the map first (two straight road pieces become one)
	ed._refresh()
	var m: Dictionary = ed.m
	var roads0: int = m["roads"].size()
	var nodes0: int = m["nodes"].size()
	print("EDCHECK loaded roads=%d nodes=%d preview roads=%d junctions=%d" % [roads0, nodes0, ed._road_meshes.size(), ed._junction_meshes.size()])
	# a test road of its own in an empty place, so the checks don't depend on the map
	ed._push_undo()
	var rid0: int = RoadNet.next_id(m["roads"])
	m["roads"].append({"id": rid0, "name": "teszt", "type": "parti", "a": -1, "b": -1, "pts": [Vector2(3000, 0), Vector2(3300, 20), Vector2(3600, 0)]})
	ed._refresh()
	roads0 = m["roads"].size()
	nodes0 = m["nodes"].size()
	var mid := Vector2(3300, 20)
	var off := Vector2(0, 160)
	# 1. draw a mountain road ending on road 0 -> junction
	ed.road_type = "hegyi"
	ed._push_undo()
	ed._drawing.assign([mid + off, mid + off * 0.5 + Vector2(20, 0)])
	var nid: int = ed._junction_at({"kind": "road", "rid": rid0, "pos": mid})
	print("EDCHECK split node %d" % nid)
	ed._drawing.append(RoadNet.node_pos(m, nid))
	ed._finish(nid)
	m = ed.m
	var new_rid: int = m["roads"][m["roads"].size() - 1]["id"]
	print("EDCHECK draw onto road: roads %d->%d nodes %d->%d arms=%d" % [roads0, m["roads"].size(), nodes0, m["nodes"].size(), RoadNet.arms_of(m, nid).size()])
	# 2. drag the new road's end out of the junction -> the split road melts back
	ed._push_undo()
	ed._detach(new_rid, 1)
	ed._heal_all()
	ed._refresh()
	print("EDCHECK detach: roads=%d nodes=%d (expect %d/%d)" % [m["roads"].size(), m["nodes"].size(), roads0 + 1, nodes0])
	# 3. drop the free end back onto road 0 -> junction again
	var r: Dictionary = ed._road(new_rid)
	var msg: String = ed._attach_end(r, 1, {"kind": "road", "rid": rid0, "pos": mid + Vector2(10, 0)})
	ed._heal_all()
	ed._refresh()
	print("EDCHECK attach to road: '%s' roads=%d nodes=%d" % [msg, m["roads"].size(), m["nodes"].size()])
	# 4. two free road ends of the same type melt into one road
	ed._push_undo()
	var base := mid + off * 3.0
	var ra := {"id": RoadNet.next_id(m["roads"]), "name": "t1", "type": "parti", "a": -1, "b": -1, "pts": [base, base + Vector2(100, 0)]}
	m["roads"].append(ra)
	var rb := {"id": RoadNet.next_id(m["roads"]), "name": "t2", "type": "parti", "a": -1, "b": -1, "pts": [base + Vector2(110, 10), base + Vector2(220, 40)]}
	m["roads"].append(rb)
	var before: int = m["roads"].size()
	msg = ed._attach_end(ra, 1, {"kind": "end", "rid": rb["id"], "end": 0, "pos": base + Vector2(110, 10)})
	ed._refresh()
	print("EDCHECK join ends: '%s' roads %d->%d points=%d" % [msg, before, m["roads"].size(), (ed._road(ra["id"])["pts"] as Array).size()])
	# 5. undo / redo
	ed.undo()
	ed.undo()
	ed.undo()
	print("EDCHECK undo x3: roads=%d nodes=%d (expect %d/%d)" % [ed.m["roads"].size(), ed.m["nodes"].size(), roads0, nodes0])
	ed.redo()
	print("EDCHECK redo: roads=%d nodes=%d" % [ed.m["roads"].size(), ed.m["nodes"].size()])
	# 6. land/sea brush
	ed.set_tool("sea")
	var h0: float = ed.land_value(600, -1200)
	ed.brush_strength = 1.0
	ed._apply_brush(Vector3(600, 0, -1200))
	print("EDCHECK brush sea %.2f -> %.2f" % [h0, ed.land_value(600, -1200)])
	ed.undo()
	# 6b. a road drawn across another road gets a junction at the crossing
	var nodes_before: int = ed.m["nodes"].size()
	ed.road_type = "parti"
	ed._push_undo()
	ed._drawing.assign([mid + off * 0.6, mid - off * 0.6])
	ed._draw_start = []
	ed._finish(-1)
	print("EDCHECK draw across: nodes %d -> %d (crossing junction expected)" % [nodes_before, ed.m["nodes"].size()])
	ed.undo()
	print("EDCHECK preview roads=%d junctions=%d" % [ed._road_meshes.size(), ed._junction_meshes.size()])
	# 7. bake the edited map into a temp folder
	DirAccess.make_dir_recursive_absolute("user://bake_test")
	var res: Dictionary = Bake.bake(ed.m, "user://bake_test")
	print("EDCHECK bake ok=%s errors=%d %s" % [res["ok"], res["errors"], res["log"][res["log"].size() - 1]])
	quit()
