@tool
extends Node3D
## Yoru map editor (open editor/terkepszerkeszto.tscn in Godot). Shows the island from
## world/map.json and edits it with the tools of the "Yoru térkép" dock:
## terrain brushes, drawing roads, junctions, moving and deleting points.
## The plugin (plugin.gd) forwards the 3D viewport's mouse and keys here.

const RoadNet := preload("res://scripts/roadnet.gd")
const WorldBake := preload("res://scripts/world_bake.gd")

signal changed(status: String)

const CHUNK := 32
const PICK_PX := 16.0
const ROAD_COLORS := {
	"autopalya": Color(1.0, 0.72, 0.25),
	"hegyi": Color(0.78, 0.55, 1.0),
	"parti": Color(0.3, 0.9, 0.85),
}

var m: Dictionary = {}
var tool := "select"
var road_type := "autopalya"
var brush_radius := 80.0
var brush_strength := 0.5
var selection: Dictionary = {}
var dirty := false

var _chunks: Array[MeshInstance3D] = []
var _overlay: MeshInstance3D
var _overlay_mesh: ImmediateMesh
var _overlay_mat: StandardMaterial3D
var _undo: Array = []
var _redo: Array = []
var _drawing: Array[Vector2] = []
var _draw_start: Array = []
var _mouse_world := Vector3.INF
var _dragging := false
var _drag_moved := false
var _brush_last := Vector3.INF
var _flatten_h := 0.0
var _cam_pos := Vector3(0, 1500, 0)
var _splines: Array = []
var _radii := {}


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	reload()


func reload() -> void:
	for ch in get_children():
		ch.queue_free()
	_chunks.clear()
	m = RoadNet.load_map()
	if m.is_empty():
		changed.emit("Nem található a world/map.json.")
		return
	_build_terrain()
	_build_sea()
	_overlay_mesh = ImmediateMesh.new()
	_overlay = MeshInstance3D.new()
	_overlay.mesh = _overlay_mesh
	_overlay_mat = StandardMaterial3D.new()
	_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_mat.vertex_color_use_as_albedo = true
	_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_mat.no_depth_test = true
	_overlay_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_overlay_mat.render_priority = 10
	add_child(_overlay)
	_undo.clear()
	_redo.clear()
	selection = {}
	dirty = false
	_refresh_roads()
	changed.emit("Betöltve: %d út, %d kereszteződés." % [m["roads"].size(), m["nodes"].size()])


# ---------------------------------------------------------------------------
# Terrain preview (16 m painted grid, hill-shaded vertex colours)

func height(x: float, z: float) -> float:
	if m.is_empty():
		return 0.0
	return WorldBake._sample(m["h"], m["nx"], m["nz"], m["x0"], m["z0"], m["step"], x, z)


func _build_terrain() -> void:
	var nx: int = m["nx"]
	var nz: int = m["nz"]
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	for cz in range(0, nz - 1, CHUNK):
		for cx in range(0, nx - 1, CHUNK):
			var mi := MeshInstance3D.new()
			mi.material_override = mat
			mi.set_meta("cx", cx)
			mi.set_meta("cz", cz)
			add_child(mi)
			_chunks.append(mi)
			_build_chunk(mi)


func _build_chunk(mi: MeshInstance3D) -> void:
	var nx: int = m["nx"]
	var nz: int = m["nz"]
	var x0: float = m["x0"]
	var z0: float = m["z0"]
	var st: float = m["step"]
	var h: PackedFloat32Array = m["h"]
	var cx: int = mi.get_meta("cx")
	var cz: int = mi.get_meta("cz")
	var ex := mini(cx + CHUNK, nx - 1)
	var ez := mini(cz + CHUNK, nz - 1)
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var w := ex - cx + 1
	for iz in range(cz, ez + 1):
		for ix in range(cx, ex + 1):
			var y := h[iz * nx + ix]
			verts.append(Vector3(x0 + ix * st, maxf(y, -2.0), z0 + iz * st))
			var hx := h[iz * nx + mini(ix + 1, nx - 1)] - h[iz * nx + maxi(ix - 1, 0)]
			var hz := h[mini(iz + 1, nz - 1) * nx + ix] - h[maxi(iz - 1, 0) * nx + ix]
			var n := Vector3(-hx, 2.0 * st, -hz).normalized()
			var shade := clampf(n.dot(Vector3(-0.5, 0.75, -0.45).normalized()) * 1.1, 0.35, 1.15)
			cols.append(_height_color(y) * shade)
	for iz in ez - cz:
		for ix in ex - cx:
			var a := iz * w + ix
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = am


static func _height_color(y: float) -> Color:
	if y < -0.3:
		return Color(0.1, 0.25, 0.45).lerp(Color(0.03, 0.08, 0.2), clampf(-y / 20.0, 0.0, 1.0))
	if y < 3.0:
		return Color(0.82, 0.76, 0.55)
	if y < 60.0:
		return Color(0.32, 0.55, 0.25).lerp(Color(0.25, 0.42, 0.2), y / 60.0)
	if y < 150.0:
		return Color(0.25, 0.42, 0.2).lerp(Color(0.45, 0.4, 0.32), (y - 60.0) / 90.0)
	return Color(0.45, 0.4, 0.32).lerp(Color(0.85, 0.85, 0.85), clampf((y - 150.0) / 120.0, 0.0, 1.0))


func _build_sea() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var w: float = (m["nx"] - 1) * m["step"]
	var d: float = (m["nz"] - 1) * m["step"]
	pm.size = Vector2(w + 4000.0, d + 4000.0)
	mi.mesh = pm
	mi.position = Vector3(m["x0"] + w * 0.5, 0.0, m["z0"] + d * 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.1, 0.3, 0.55, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	add_child(mi)


func _rebuild_chunks_near(p: Vector3, radius: float) -> void:
	var st: float = m["step"]
	for mi in _chunks:
		var cx: int = mi.get_meta("cx")
		var cz: int = mi.get_meta("cz")
		var r := Rect2(m["x0"] + cx * st, m["z0"] + cz * st, CHUNK * st, CHUNK * st).grow(radius + st)
		if r.has_point(Vector2(p.x, p.z)):
			_build_chunk(mi)


# ---------------------------------------------------------------------------
# Overlay: roads, control points, junctions

func _refresh_roads() -> void:
	_splines.clear()
	var roads: Array = m["roads"]
	for ri in roads.size():
		_splines.append(RoadNet.road_spline(m, ri, 4.0))
	_radii.clear()
	for n in m["nodes"]:
		_radii[int(n["id"])] = RoadNet.junction_radius(m, int(n["id"]), _splines)
	_redraw()


func _handle_size() -> float:
	return clampf(_cam_pos.y * 0.012, 3.0, 40.0)


func _redraw() -> void:
	if _overlay_mesh == null:
		return
	_overlay_mesh.clear_surfaces()
	_overlay_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _overlay_mat)
	var roads: Array = m["roads"]
	var hs := _handle_size()
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var sel: bool = selection.get("kind", "") in ["road", "point"] and int(selection.get("road", -1)) == ri
		var col: Color = ROAD_COLORS.get(r["type"], Color.WHITE)
		if sel:
			col = Color(1, 1, 1)
		col.a = 0.85
		_ribbon(_splines[ri], RoadNet.half_width(r), col)
	for ri in roads.size():
		var pts: Array = roads[ri]["pts"]
		for k in pts.size():
			if (k == 0 and int(roads[ri]["a"]) >= 0) or (k == pts.size() - 1 and int(roads[ri]["b"]) >= 0):
				continue
			var sel: bool = selection.get("kind", "") == "point" and int(selection.get("road", -1)) == ri and int(selection.get("i", -1)) == k
			_square(pts[k], hs * 0.5, Color(1, 0.2, 0.2) if sel else Color(1, 1, 1, 0.95))
	for n in m["nodes"]:
		var p := Vector2(n["x"], n["z"])
		var sel: bool = selection.get("kind", "") == "node" and int(selection.get("id", -1)) == int(n["id"])
		var col := Color(1, 0.2, 0.2) if sel else Color(0.3, 1.0, 0.4)
		_ring(p, float(_radii.get(int(n["id"]), 10.0)), maxf(hs * 0.18, 1.0), Color(1, 1, 1, 0.9))
		_square(p, hs * 0.7, col)
	if not _drawing.is_empty():
		var pts: Array = _drawing.duplicate()
		if _mouse_world != Vector3.INF:
			pts.append(Vector2(_mouse_world.x, _mouse_world.z))
		if pts.size() >= 2:
			var c := ROAD_COLORS.get(road_type, Color.WHITE) as Color
			c.a = 0.6
			_ribbon(RoadNet.catmull(pts, false, 4.0), float(RoadNet.TYPES[road_type]["width"]) * 0.5, c)
		for p in _drawing:
			_square(p, hs * 0.5, Color(1, 0.9, 0.2))
	if tool in ["raise", "lower", "flatten", "smooth", "land", "sea"] and _mouse_world != Vector3.INF:
		_ring(Vector2(_mouse_world.x, _mouse_world.z), brush_radius, maxf(hs * 0.15, 1.0), Color(1, 1, 1, 0.8))
	_overlay_mesh.surface_end()


func _y(p: Vector2) -> float:
	return maxf(height(p.x, p.y), 0.0) + 2.0


func _ribbon(s: PackedVector2Array, hw: float, col: Color) -> void:
	if s.size() < 2:
		return
	_overlay_mesh.surface_set_color(col)
	for i in s.size() - 1:
		var a := s[i]
		var b := s[i + 1]
		var t := (b - a).normalized()
		var l := Vector2(-t.y, t.x) * hw
		var a1 := Vector3(a.x + l.x, _y(a), a.y + l.y)
		var a2 := Vector3(a.x - l.x, _y(a), a.y - l.y)
		var b1 := Vector3(b.x + l.x, _y(b), b.y + l.y)
		var b2 := Vector3(b.x - l.x, _y(b), b.y - l.y)
		for v in [a1, a2, b2, a1, b2, b1]:
			_overlay_mesh.surface_add_vertex(v)


func _square(p: Vector2, r: float, col: Color) -> void:
	_overlay_mesh.surface_set_color(col)
	var y := _y(p) + 0.5
	var a := Vector3(p.x - r, y, p.y - r)
	var b := Vector3(p.x + r, y, p.y - r)
	var c := Vector3(p.x + r, y, p.y + r)
	var d := Vector3(p.x - r, y, p.y + r)
	for v in [a, b, c, a, c, d]:
		_overlay_mesh.surface_add_vertex(v)


func _ring(p: Vector2, r: float, w: float, col: Color) -> void:
	_overlay_mesh.surface_set_color(col)
	var seg := 40
	for k in seg:
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var o0 := Vector2(cos(a0), sin(a0))
		var o1 := Vector2(cos(a1), sin(a1))
		var p0 := p + o0 * (r - w)
		var p1 := p + o0 * (r + w)
		var q0 := p + o1 * (r - w)
		var q1 := p + o1 * (r + w)
		var v0 := Vector3(p0.x, _y(p0), p0.y)
		var v1 := Vector3(p1.x, _y(p1), p1.y)
		var w0 := Vector3(q0.x, _y(q0), q0.y)
		var w1 := Vector3(q1.x, _y(q1), q1.y)
		for v in [v0, v1, w1, v0, w1, w0]:
			_overlay_mesh.surface_add_vertex(v)


# ---------------------------------------------------------------------------
# Picking

func ground_hit(cam: Camera3D, screen: Vector2) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var t := 0.0
	for k in 2000:
		t += 8.0 if k > 0 else 0.0
		var p := o + d * t
		var hy := maxf(height(p.x, p.z), 0.0)
		if p.y <= hy:
			var lo := t - 8.0
			var hi := t
			for _j in 12:
				var mid := (lo + hi) * 0.5
				var q := o + d * mid
				if q.y <= maxf(height(q.x, q.z), 0.0):
					hi = mid
				else:
					lo = mid
			return o + d * hi
		if p.y < -100.0:
			break
	if d.y < -0.001:
		return o + d * (-o.y / d.y)
	return Vector3.INF


func _screen(cam: Camera3D, p: Vector2) -> Vector2:
	var v := Vector3(p.x, _y(p), p.y)
	if cam.is_position_behind(v):
		return Vector2.INF
	return cam.unproject_position(v)


## Handle under the mouse: node or control point.
func _pick_handle(cam: Camera3D, screen: Vector2) -> Dictionary:
	var best := {}
	var bd := PICK_PX
	for n in m["nodes"]:
		var sp := _screen(cam, Vector2(n["x"], n["z"]))
		var d := sp.distance_to(screen)
		if d < bd:
			bd = d
			best = {"kind": "node", "id": int(n["id"])}
	if not best.is_empty():
		return best
	var roads: Array = m["roads"]
	for ri in roads.size():
		var pts: Array = roads[ri]["pts"]
		for k in pts.size():
			if (k == 0 and int(roads[ri]["a"]) >= 0) or (k == pts.size() - 1 and int(roads[ri]["b"]) >= 0):
				continue
			var d := _screen(cam, pts[k]).distance_to(screen)
			if d < bd:
				bd = d
				best = {"kind": "point", "road": ri, "i": k}
	return best


func _pick_road(cam: Camera3D, screen: Vector2) -> int:
	var best := -1
	var bd := 12.0
	for ri in _splines.size():
		var s: PackedVector2Array = _splines[ri]
		for i in range(0, s.size(), 2):
			var d := _screen(cam, s[i]).distance_to(screen)
			if d < bd:
				bd = d
				best = ri
	return best


# ---------------------------------------------------------------------------
# Input from the 3D viewport (returns true when handled)

func handle_input(cam: Camera3D, event: InputEvent) -> bool:
	if m.is_empty():
		return false
	_cam_pos = cam.global_position
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse_world = ground_hit(cam, mm.position)
		if _dragging and tool == "select" and not selection.is_empty() and _mouse_world != Vector3.INF:
			_move_selection(Vector2(_mouse_world.x, _mouse_world.z))
			_drag_moved = true
			return true
		if _dragging and _is_brush() and _mouse_world != Vector3.INF:
			if _brush_last == Vector3.INF or Vector2(_mouse_world.x, _mouse_world.z).distance_to(Vector2(_brush_last.x, _brush_last.z)) > brush_radius * 0.2:
				_apply_brush(_mouse_world)
			return true
		if tool != "select":
			_redraw()
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			var hit := ground_hit(cam, mb.position)
			if tool == "select":
				return _select_press(cam, mb, hit)
			if tool == "draw":
				if hit != Vector3.INF:
					_draw_click(Vector2(hit.x, hit.z))
				return true
			if _is_brush():
				if hit == Vector3.INF:
					return true
				_push_undo()
				_flatten_h = height(hit.x, hit.z)
				_dragging = true
				_brush_last = Vector3.INF
				_apply_brush(hit)
				return true
		else:
			if _dragging:
				_dragging = false
				if tool == "select" and _drag_moved:
					_refresh_roads()
					_set_dirty("Áthelyezve.")
				elif _is_brush():
					_refresh_roads()
				return true
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return false
		if k.keycode == KEY_ESCAPE and not _drawing.is_empty():
			_drawing.clear()
			_redraw()
			changed.emit("Rajzolás megszakítva.")
			return true
		if (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and not _drawing.is_empty():
			finish_drawing()
			return true
		if k.keycode == KEY_DELETE and not selection.is_empty():
			delete_selected()
			return true
		if k.ctrl_pressed and k.keycode == KEY_Z:
			undo()
			return true
		if k.ctrl_pressed and k.keycode == KEY_Y:
			redo()
			return true
	return false


func _is_brush() -> bool:
	return tool in ["raise", "lower", "flatten", "smooth", "land", "sea"]


func _select_press(cam: Camera3D, mb: InputEventMouseButton, hit: Vector3) -> bool:
	if mb.double_click:
		var rd := _pick_road(cam, mb.position)
		if rd >= 0 and hit != Vector3.INF:
			_push_undo()
			var near := RoadNet.nearest_on_road(m, rd, Vector2(hit.x, hit.z))
			var pts: Array = m["roads"][rd]["pts"]
			pts.insert(int(near[2]) + 1, near[1])
			selection = {"kind": "point", "road": rd, "i": int(near[2]) + 1}
			_refresh_roads()
			_set_dirty("Új töréspont.")
			return true
	var h := _pick_handle(cam, mb.position)
	if not h.is_empty():
		selection = h
		_push_undo()
		_dragging = true
		_drag_moved = false
		_redraw()
		changed.emit(_selection_text())
		return true
	var ri := _pick_road(cam, mb.position)
	if ri >= 0:
		selection = {"kind": "road", "road": ri}
		_redraw()
		changed.emit(_selection_text())
		return true
	if not selection.is_empty():
		selection = {}
		_redraw()
		changed.emit("")
		return true
	return false


func _move_selection(p: Vector2) -> void:
	if selection.get("kind", "") == "node":
		var i := RoadNet.node_index(m, int(selection["id"]))
		if i >= 0:
			m["nodes"][i]["x"] = p.x
			m["nodes"][i]["z"] = p.y
			RoadNet.snap_ends(m)
	elif selection.get("kind", "") == "point":
		var pts: Array = m["roads"][int(selection["road"])]["pts"]
		pts[int(selection["i"])] = p
	_refresh_roads()


func _selection_text() -> String:
	match selection.get("kind", ""):
		"node":
			var id := int(selection["id"])
			var i := RoadNet.node_index(m, id)
			var set_r: float = m["nodes"][i]["r"] if i >= 0 else 0.0
			return "Kereszteződés #%d – %d út, sugár %.0f m%s" % [id, RoadNet.arms_of(m, id).size(), float(_radii.get(id, 0.0)), "" if set_r > 0.0 else " (automatikus)"]
		"point":
			var r: Dictionary = m["roads"][int(selection["road"])]
			return "Töréspont – %s (%s)" % [r["name"], RoadNet.TYPES[r["type"]]["label"]]
		"road":
			var r: Dictionary = m["roads"][int(selection["road"])]
			return "Út: %s (%s), %d töréspont" % [r["name"], RoadNet.TYPES[r["type"]]["label"], (r["pts"] as Array).size()]
	return ""


# ---------------------------------------------------------------------------
# Drawing roads

func _draw_click(p: Vector2) -> void:
	var target := RoadNet.snap_target(m, p)
	if _drawing.is_empty():
		_push_undo()
		_draw_start = target
		if target.size() == 2 and target[0] == "node":
			p = RoadNet.node_pos(m, int(target[1]))
		elif target.size() == 2 and target[0] == "road":
			var nid := RoadNet.split_road(m, int(target[1]), p)
			_draw_start = ["node", nid]
			p = RoadNet.node_pos(m, nid)
			_refresh_roads()
		_drawing.append(p)
		changed.emit("Kattints a következő pontokra. Enter vagy egy másik útra/kereszteződésre kattintás = kész, Esc = mégse.")
		_redraw()
		return
	if target.size() == 2 and _drawing.size() >= 1 and p.distance_to(_drawing[0]) > 30.0:
		var end_id := -1
		if target[0] == "node":
			end_id = int(target[1])
		else:
			end_id = RoadNet.split_road(m, int(target[1]), p)
		_drawing.append(RoadNet.node_pos(m, end_id))
		_finish(end_id)
		return
	_drawing.append(p)
	_redraw()


func finish_drawing() -> void:
	if _drawing.size() < 2:
		_drawing.clear()
		_redraw()
		changed.emit("Egy úthoz legalább két pont kell.")
		return
	_finish(-1)


func _finish(end_id: int) -> void:
	var a := -1
	if _draw_start.size() == 2 and _draw_start[0] == "node":
		a = int(_draw_start[1])
	var pts: Array[Vector2] = []
	for p in _drawing:
		pts.append(p)
	var r := {"id": RoadNet.next_id(m["roads"]), "name": "%s_%d" % [road_type, RoadNet.next_id(m["roads"])], "type": road_type, "a": a, "b": end_id, "pts": pts}
	m["roads"].append(r)
	RoadNet.snap_ends(m)
	_drawing.clear()
	_draw_start = []
	selection = {"kind": "road", "road": m["roads"].size() - 1}
	_refresh_roads()
	_set_dirty("Új út: %s." % RoadNet.TYPES[road_type]["label"])


# ---------------------------------------------------------------------------
# Editing commands (dock buttons)

func delete_selected() -> void:
	match selection.get("kind", ""):
		"point":
			var ri := int(selection["road"])
			var pts: Array = m["roads"][ri]["pts"]
			if pts.size() <= 2:
				changed.emit("Egy útnak legalább két pontja kell. Az egész utat az „Út törlése” gombbal törölheted.")
				return
			_push_undo()
			pts.remove_at(int(selection["i"]))
			selection = {"kind": "road", "road": ri}
			_refresh_roads()
			_set_dirty("Töréspont törölve.")
		"road":
			delete_road()
		"node":
			var id := int(selection["id"])
			var arms := RoadNet.arms_of(m, id)
			if arms.size() == 2:
				_push_undo()
				_merge_at(id, arms)
				selection = {}
				_refresh_roads()
				_set_dirty("Kereszteződés megszüntetve, a két út összekötve.")
			else:
				changed.emit("Ebbe a kereszteződésbe %d út fut. Előbb töröld a felesleges utat, és ha már csak kettő maradt, a kereszteződés törölhető." % arms.size())


func _merge_at(id: int, arms: Array) -> void:
	var r1: Dictionary = m["roads"][arms[0][0]]
	var r2: Dictionary = m["roads"][arms[1][0]]
	var p1: Array = r1["pts"].duplicate()
	var p2: Array = r2["pts"].duplicate()
	if arms[0][1] == 0:
		p1.reverse()
	if arms[1][1] == 1:
		p2.reverse()
	var a1 := int(r1["b"]) if arms[0][1] == 0 else int(r1["a"])
	var b2 := int(r2["b"]) if arms[1][1] == 0 else int(r2["a"])
	var pts: Array[Vector2] = []
	for p in p1:
		pts.append(p)
	for k in range(1, p2.size()):
		pts.append(p2[k])
	r1["pts"] = pts
	r1["a"] = a1
	r1["b"] = b2
	m["roads"].remove_at(arms[1][0])
	var i := RoadNet.node_index(m, id)
	if i >= 0:
		m["nodes"].remove_at(i)


func delete_road() -> void:
	if not selection.has("road"):
		return
	_push_undo()
	m["roads"].remove_at(int(selection["road"]))
	RoadNet.prune_nodes(m)
	selection = {}
	_refresh_roads()
	_set_dirty("Út törölve.")


func set_road_type(t: String) -> void:
	road_type = t
	if selection.has("road"):
		_push_undo()
		m["roads"][int(selection["road"])]["type"] = t
		_refresh_roads()
		_set_dirty("Útfajta: %s." % RoadNet.TYPES[t]["label"])
		changed.emit(_selection_text())


func set_node_radius(r: float) -> void:
	if selection.get("kind", "") != "node":
		return
	var i := RoadNet.node_index(m, int(selection["id"]))
	if i < 0:
		return
	_push_undo()
	m["nodes"][i]["r"] = r
	_refresh_roads()
	_set_dirty(_selection_text())


func selected_node_radius() -> float:
	if selection.get("kind", "") != "node":
		return -1.0
	var i := RoadNet.node_index(m, int(selection["id"]))
	return float(m["nodes"][i]["r"]) if i >= 0 else -1.0


func set_tool(t: String) -> void:
	if t != "draw" and not _drawing.is_empty():
		_drawing.clear()
	tool = t
	_redraw()


# ---------------------------------------------------------------------------
# Terrain brushes (on the 16 m painted grid)

func _apply_brush(p: Vector3) -> void:
	_brush_last = p
	var h: PackedFloat32Array = m["h"]
	var nx: int = m["nx"]
	var nz: int = m["nz"]
	var st: float = m["step"]
	var x0: float = m["x0"]
	var z0: float = m["z0"]
	var cx := (p.x - x0) / st
	var cz := (p.z - z0) / st
	var rc := brush_radius / st
	var src := h.duplicate()
	for iz in range(maxi(int(cz - rc) - 1, 0), mini(int(cz + rc) + 2, nz)):
		for ix in range(maxi(int(cx - rc) - 1, 0), mini(int(cx + rc) + 2, nx)):
			var d := Vector2(ix - cx, iz - cz).length() / rc
			if d >= 1.0:
				continue
			var w := (1.0 - d * d) * (1.0 - d * d) * brush_strength
			var i := iz * nx + ix
			match tool:
				"raise":
					h[i] += 6.0 * w
				"lower":
					h[i] -= 6.0 * w
				"flatten":
					h[i] = lerpf(h[i], _flatten_h, minf(w * 1.5, 1.0))
				"smooth":
					var acc := 0.0
					var cnt := 0
					for dz in range(-1, 2):
						for dx in range(-1, 2):
							var jx := clampi(ix + dx, 0, nx - 1)
							var jz := clampi(iz + dz, 0, nz - 1)
							acc += src[jz * nx + jx]
							cnt += 1
					h[i] = lerpf(h[i], acc / cnt, minf(w * 1.5, 1.0))
				"land":
					if h[i] < 4.0:
						h[i] = lerpf(h[i], 4.0, minf(w * 2.0, 1.0))
				"sea":
					if h[i] > -8.0:
						h[i] = lerpf(h[i], -8.0, minf(w * 2.0, 1.0))
			h[i] = clampf(h[i], -60.0, 500.0)
	m["h"] = h
	_rebuild_chunks_near(p, brush_radius)
	dirty = true
	_redraw()


# ---------------------------------------------------------------------------
# Undo / save / bake

func _snapshot() -> Dictionary:
	return {"h": (m["h"] as PackedFloat32Array).duplicate(), "nodes": (m["nodes"] as Array).duplicate(true), "roads": (m["roads"] as Array).duplicate(true)}


func _restore(snap: Dictionary) -> void:
	m["h"] = snap["h"]
	m["nodes"] = snap["nodes"]
	m["roads"] = snap["roads"]
	selection = {}
	_drawing.clear()
	for mi in _chunks:
		_build_chunk(mi)
	_refresh_roads()
	dirty = true


func _push_undo() -> void:
	_undo.append(_snapshot())
	if _undo.size() > 40:
		_undo.pop_front()
	_redo.clear()


func undo() -> void:
	if _undo.is_empty():
		changed.emit("Nincs mit visszavonni.")
		return
	_redo.append(_snapshot())
	_restore(_undo.pop_back())
	changed.emit("Visszavonva.")


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	_restore(_redo.pop_back())
	changed.emit("Újra.")


func _set_dirty(msg: String) -> void:
	dirty = true
	changed.emit(msg)


func save() -> bool:
	var err := RoadNet.save_map(m)
	if err != OK:
		changed.emit("Mentési hiba: %s" % error_string(err))
		return false
	dirty = false
	changed.emit("Elmentve: world/map.json")
	return true


## Saves, then builds the playable world (terrain, roads, junction check).
func bake() -> String:
	if not save():
		return "Mentési hiba."
	var res: Dictionary = WorldBake.bake(m)
	var lines: PackedStringArray = res["log"]
	var bad := PackedStringArray()
	for l in lines:
		if l.contains("HIBA"):
			bad.append(l)
	var text := "Világ legenerálva (%s). " % lines[lines.size() - 1]
	if res["ok"]:
		text += "Minden kereszteződés szintben van. Indíthatod F5-tel."
	else:
		text += "%d kereszteződésnél lépcső maradt:\n%s" % [res["errors"], "\n".join(bad)]
	changed.emit(text)
	return text
