@tool
extends Node3D
## Yoru map editor (editor/terkepszerkeszto.tscn). Shows the island from world/map.json
## with the real road surfaces and junctions, and edits it with the "Yoru térkép" dock:
##  - drag a road end onto another road, junction or road end: they join automatically
##    (a junction is created, or two ends of the same road type melt into one road);
##  - drag a road end out of a junction: it detaches, and a road that then runs
##    straight through melts back into one piece;
##  - draw roads, move/insert/delete points, terrain brushes, undo.
## The plugin (plugin.gd) forwards the 3D viewport's mouse and keys here.

const RoadNet := preload("res://scripts/roadnet.gd")
const WorldBake := preload("res://scripts/world_bake.gd")
const RoadMesh := preload("res://scripts/road_mesh.gd")

signal changed(status: String)
signal hover(text: String)

const CHUNK := 32
const PICK_PX := 18.0
const SNAP_PX := 26.0
const ROAD_COLORS := {
	"autopalya": Color(1.0, 0.72, 0.25),
	"hegyi": Color(0.78, 0.55, 1.0),
	"parti": Color(0.3, 0.9, 0.85),
}
const BRUSHES := ["raise", "lower", "flatten", "smooth", "land", "sea"]

var m: Dictionary = {}
var tool := "select"
var road_type := "autopalya"
var brush_radius := 80.0
var brush_strength := 0.5
var selection: Dictionary = {}
var dirty := false

var _chunks: Array[MeshInstance3D] = []
var _preview: Node3D
var _road_meshes := {}      # road id -> MeshInstance3D
var _junction_meshes := {}  # node id -> MeshInstance3D
var _overlay_mesh: ImmediateMesh      # road lines and junction circles (changes with the map)
var _handles_mesh: ImmediateMesh      # points, hover, snap, drawing, brush (changes with the mouse)
var _overlay_mat: StandardMaterial3D
var _last_hover_text := ""
var _last_pick_screen := Vector2.INF
var _undo: Array = []
var _redo: Array = []
var _drawing: Array[Vector2] = []
var _draw_start: Array = []
var _mouse_world := Vector3.INF
var _cam: Camera3D
var _dragging := false
var _drag_moved := false
var _detached := false
var _snap: Dictionary = {}
var _hover: Dictionary = {}
var _brush_last := Vector3.INF
var _flatten_h := 0.0
var _splines: Array = []
var _radii := {}


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	# The map node stays where it is: everything is placed in world coordinates.
	set_meta("_edit_lock_", true)
	set_notify_transform(true)
	reload()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and transform != Transform3D.IDENTITY:
		transform = Transform3D.IDENTITY


func reload() -> void:
	for ch in get_children():
		ch.queue_free()
	_chunks.clear()
	_road_meshes.clear()
	_junction_meshes.clear()
	transform = Transform3D.IDENTITY
	m = RoadNet.load_map()
	if m.is_empty():
		changed.emit("Nem található a world/map.json.")
		return
	_build_terrain()
	_build_sea()
	_preview = Node3D.new()
	add_child(_preview)
	_overlay_mesh = ImmediateMesh.new()
	var ov := MeshInstance3D.new()
	ov.mesh = _overlay_mesh
	_handles_mesh = ImmediateMesh.new()
	var hv := MeshInstance3D.new()
	hv.mesh = _handles_mesh
	_overlay_mat = StandardMaterial3D.new()
	_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_mat.vertex_color_use_as_albedo = true
	_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_mat.no_depth_test = true
	_overlay_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_overlay_mat.render_priority = 10
	add_child(ov)
	add_child(hv)
	_undo.clear()
	_redo.clear()
	selection = {}
	dirty = false
	_refresh()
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
			var y: float = h[iz * nx + ix]
			verts.append(Vector3(x0 + ix * st, maxf(y, -2.0), z0 + iz * st))
			var hx: float = h[iz * nx + mini(ix + 1, nx - 1)] - h[iz * nx + maxi(ix - 1, 0)]
			var hz: float = h[mini(iz + 1, nz - 1) * nx + ix] - h[maxi(iz - 1, 0) * nx + ix]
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
# Road network helpers

func _ri(rid: int) -> int:
	var roads: Array = m["roads"]
	for i in roads.size():
		if int(roads[i]["id"]) == rid:
			return i
	return -1


func _road(rid: int) -> Dictionary:
	var i := _ri(rid)
	return m["roads"][i] if i >= 0 else {}


## Splines and junction radii for every road (after any change of the network).
func _compute() -> void:
	_splines.clear()
	var roads: Array = m["roads"]
	for ri in roads.size():
		_splines.append(RoadNet.road_spline(m, ri))
	_radii.clear()
	for n in m["nodes"]:
		_radii[int(n["id"])] = RoadNet.junction_radius(m, int(n["id"]), _splines)


func _refresh(dirty_rids: Array = [], dirty_nids: Array = []) -> void:
	_compute()
	_rebuild_preview(dirty_rids, dirty_nids)
	_redraw()


## Live road preview: the same road surfaces and junctions the game builds, laid on the
## painted terrain (exact heights come from "Világ generálása").
func _rebuild_preview(dirty_rids: Array, dirty_nids: Array) -> void:
	if _preview == null:
		return
	var full := dirty_rids.is_empty() and dirty_nids.is_empty()
	var roads: Array = m["roads"]
	var node_y := {}
	var node_list := []
	for n in m["nodes"]:
		var nid := int(n["id"])
		var y := maxf(height(n["x"], n["z"]), 0.0) + 0.6
		node_y[nid] = y
		node_list.append({"id": nid, "pos": Vector3(n["x"], y, n["z"]), "r": float(_radii.get(nid, 10.0))})
	var proads := []
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var s2: PackedVector2Array = _splines[ri]
		var s3 := PackedVector3Array()
		s3.resize(s2.size())
		var ends := []
		for end in 2:
			var nid := int(r["a"]) if end == 0 else int(r["b"])
			if nid >= 0 and node_y.has(nid):
				ends.append([RoadNet.node_pos(m, nid), float(_radii.get(nid, 10.0)), float(node_y[nid])])
		for i in s2.size():
			var y := maxf(height(s2[i].x, s2[i].y), 0.0) + 0.6
			for e in ends:
				var w := 1.0 - clampf((s2[i].distance_to(e[0]) - float(e[1])) / 20.0, 0.0, 1.0)
				y = lerpf(y, float(e[2]), w * w * (3.0 - 2.0 * w))
			s3[i] = Vector3(s2[i].x, y, s2[i].y)
		var t: Dictionary = RoadNet.TYPES.get(r["type"], RoadNet.TYPES["parti"])
		proads.append({"s": s3, "width": t["width"], "mode": t["mode"], "type": r["type"], "a": r["a"], "b": r["b"]})
	var nodes := RoadMesh.node_table(proads, node_list)
	var keep := {}
	for ri in roads.size():
		var rid := int(roads[ri]["id"])
		keep[rid] = true
		if not full and not dirty_rids.has(rid) and _road_meshes.has(rid):
			continue
		if _road_meshes.has(rid):
			(_road_meshes[rid] as Node).queue_free()
			_road_meshes.erase(rid)
		var pr: Dictionary = proads[ri]
		var rg := RoadMesh.road_range(pr, nodes, -2.5)
		if rg.y - rg.x < 1:
			continue
		var s: PackedVector3Array = pr["s"]
		var mi := RoadMesh.ribbon_mesh(s.slice(rg.x, rg.y + 1), pr["width"], pr["mode"], 0.03)
		_preview.add_child(mi)
		_road_meshes[rid] = mi
	for rid in _road_meshes.keys():
		if not keep.has(rid):
			(_road_meshes[rid] as Node).queue_free()
			_road_meshes.erase(rid)
	for nid in _junction_meshes.keys():
		if full or dirty_nids.has(nid) or not nodes.has(nid):
			(_junction_meshes[nid] as Node).queue_free()
			_junction_meshes.erase(nid)
	for nid in nodes:
		if _junction_meshes.has(nid) or not nodes[nid]["real"]:
			continue
		var nd: Dictionary = nodes[nid]
		var mi := RoadMesh.junction_mesh(nd["pos"], RoadMesh.junction_poly(nd, proads), 0.06)
		if mi != null:
			_preview.add_child(mi)
			_junction_meshes[nid] = mi


## Roads and junctions touched when a node or a road changes shape: [road ids, node ids].
func _dirty_for_node(nid: int) -> Array:
	var rids := []
	var nids := [nid]
	for arm in RoadNet.arms_of(m, nid):
		var r: Dictionary = m["roads"][arm[0]]
		rids.append(int(r["id"]))
		for k in ["a", "b"]:
			if int(r[k]) >= 0 and not nids.has(int(r[k])):
				nids.append(int(r[k]))
	return [rids, nids]


func _dirty_for_road(rid: int) -> Array:
	var r := _road(rid)
	var nids := []
	for k in ["a", "b"]:
		if not r.is_empty() and int(r[k]) >= 0:
			nids.append(int(r[k]))
	var rids := [rid]
	for nid in nids:
		for arm in RoadNet.arms_of(m, nid):
			var o: int = int(m["roads"][arm[0]]["id"])
			if not rids.has(o):
				rids.append(o)
	return [rids, nids]


# ---------------------------------------------------------------------------
# Overlay: type lines, handles, junction circles, hover and snap highlights

func _handle_size() -> float:
	if _cam == null:
		return 6.0
	var d := _cam.global_position.y if _cam.projection == Camera3D.PROJECTION_PERSPECTIVE else _cam.size * 0.5
	return clampf(d * 0.012, 2.0, 40.0)


func _y(p: Vector2) -> float:
	return maxf(height(p.x, p.y), 0.0) + 2.0


## Handle position of a road end attached to a junction (just outside its circle).
func _arm_handle(ri: int, end: int) -> Vector2:
	var r: Dictionary = m["roads"][ri]
	var nid := int(r["a"]) if end == 0 else int(r["b"])
	var np := RoadNet.node_pos(m, nid)
	var rr: float = _radii.get(nid, 10.0)
	var s: PackedVector2Array = _splines[ri]
	var n := s.size()
	for k in n:
		var i := k if end == 0 else n - 1 - k
		if s[i].distance_to(np) >= rr + 4.0:
			return s[i]
	return s[n - 1 if end == 0 else 0]


func _redraw() -> void:
	_redraw_static()
	_redraw_handles()


## Road lines and junction circles: only when the map changes.
func _redraw_static() -> void:
	if _overlay_mesh == null:
		return
	_overlay_mesh.clear_surfaces()
	_overlay_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _overlay_mat)
	var roads: Array = m["roads"]
	var hs := _handle_size()
	var sel_rid := int(selection.get("rid", -1))
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var col: Color = ROAD_COLORS.get(r["type"], Color.WHITE)
		if int(r["id"]) == sel_rid:
			col = Color(1, 1, 1)
		col.a = 0.9 if int(r["id"]) == sel_rid else 0.55
		_ribbon(_overlay_mesh, _splines[ri], maxf(hs * 0.12, 0.6), col)
	for n in m["nodes"]:
		var nid := int(n["id"])
		_ring(_overlay_mesh, Vector2(n["x"], n["z"]), float(_radii.get(nid, 10.0)), maxf(hs * 0.12, 0.6), Color(1, 1, 1, 0.7))
	_overlay_mesh.surface_end()


## Handles, hover and snap highlights, road being drawn, brush: cheap, follows the mouse.
func _redraw_handles() -> void:
	if _handles_mesh == null:
		return
	var im := _handles_mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _overlay_mat)
	var roads: Array = m["roads"]
	var hs := _handle_size()
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		for end in 2:
			if int(r["a"] if end == 0 else r["b"]) < 0:
				continue
			var h := {"kind": "arm", "rid": int(r["id"]), "end": end}
			var c: Color = ROAD_COLORS.get(r["type"], Color.WHITE)
			_diamond(im, _arm_handle(ri, end), hs * 0.55, _handle_color(h, c))
		var pts: Array = r["pts"]
		for k in pts.size():
			var is_end := k == 0 or k == pts.size() - 1
			if (k == 0 and int(r["a"]) >= 0) or (k == pts.size() - 1 and int(r["b"]) >= 0):
				continue
			var h := {"kind": "point", "rid": int(r["id"]), "i": k}
			_square(im, pts[k], hs * (0.7 if is_end else 0.45), _handle_color(h, Color(1, 0.85, 0.2) if is_end else Color(1, 1, 1, 0.95)))
	for n in m["nodes"]:
		var h := {"kind": "node", "id": int(n["id"])}
		_square(im, Vector2(n["x"], n["z"]), hs * 0.75, _handle_color(h, Color(0.3, 1.0, 0.4)))
	if not _snap.is_empty():
		var sp: Vector2 = _snap["pos"]
		_ring(im, sp, hs * 1.6, maxf(hs * 0.25, 1.0), Color(1, 0.3, 0.9))
	if not _drawing.is_empty():
		var pts: Array = _drawing.duplicate()
		if _mouse_world != Vector3.INF:
			pts.append(_snap["pos"] if not _snap.is_empty() else Vector2(_mouse_world.x, _mouse_world.z))
		if pts.size() >= 2:
			var c := ROAD_COLORS.get(road_type, Color.WHITE) as Color
			c.a = 0.6
			_ribbon(im, RoadNet.catmull(pts, false, 4.0), float(RoadNet.TYPES[road_type]["width"]) * 0.5, c)
		for p in _drawing:
			_square(im, p, hs * 0.5, Color(1, 0.9, 0.2))
	if tool in BRUSHES and _mouse_world != Vector3.INF:
		_ring(im, Vector2(_mouse_world.x, _mouse_world.z), brush_radius, maxf(hs * 0.15, 1.0), Color(1, 1, 1, 0.8))
	im.surface_end()


func _same_handle(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or a.get("kind") != b.get("kind"):
		return false
	match a["kind"]:
		"node":
			return a["id"] == b["id"]
		"arm":
			return a["rid"] == b["rid"] and a["end"] == b["end"]
		"point":
			return a["rid"] == b["rid"] and a["i"] == b["i"]
	return false


func _handle_color(h: Dictionary, base: Color) -> Color:
	if _same_handle(h, selection):
		return Color(1, 0.2, 0.2)
	if _same_handle(h, _hover):
		return Color(1, 0.55, 0.1)
	return base


func _ribbon(im: ImmediateMesh, s: PackedVector2Array, hw: float, col: Color) -> void:
	if s.size() < 2:
		return
	im.surface_set_color(col)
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
			im.surface_add_vertex(v)


func _square(im: ImmediateMesh, p: Vector2, r: float, col: Color) -> void:
	im.surface_set_color(col)
	var y := _y(p) + 0.5
	var a := Vector3(p.x - r, y, p.y - r)
	var b := Vector3(p.x + r, y, p.y - r)
	var c := Vector3(p.x + r, y, p.y + r)
	var d := Vector3(p.x - r, y, p.y + r)
	for v in [a, b, c, a, c, d]:
		im.surface_add_vertex(v)


func _diamond(im: ImmediateMesh, p: Vector2, r: float, col: Color) -> void:
	im.surface_set_color(col)
	var y := _y(p) + 0.5
	var a := Vector3(p.x - r, y, p.y)
	var b := Vector3(p.x, y, p.y - r)
	var c := Vector3(p.x + r, y, p.y)
	var d := Vector3(p.x, y, p.y + r)
	for v in [a, b, c, a, c, d]:
		im.surface_add_vertex(v)


func _ring(im: ImmediateMesh, p: Vector2, r: float, w: float, col: Color) -> void:
	im.surface_set_color(col)
	var seg := 40
	for k in seg:
		var o0 := Vector2(cos(TAU * k / seg), sin(TAU * k / seg))
		var o1 := Vector2(cos(TAU * (k + 1) / seg), sin(TAU * (k + 1) / seg))
		var p0 := p + o0 * (r - w)
		var p1 := p + o0 * (r + w)
		var q0 := p + o1 * (r - w)
		var q1 := p + o1 * (r + w)
		var v0 := Vector3(p0.x, _y(p0), p0.y)
		var v1 := Vector3(p1.x, _y(p1), p1.y)
		var w0 := Vector3(q0.x, _y(q0), q0.y)
		var w1 := Vector3(q1.x, _y(q1), q1.y)
		for v in [v0, v1, w1, v0, w1, w0]:
			im.surface_add_vertex(v)


# ---------------------------------------------------------------------------
# Picking

func ground_hit(cam: Camera3D, screen: Vector2) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var t := 0.0
	for k in 2500:
		t += 8.0 if k > 0 else 0.0
		var p := o + d * t
		if p.y <= maxf(height(p.x, p.z), 0.0):
			var lo := maxf(t - 8.0, 0.0)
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


## Handle under the mouse: junction, road end at a junction, or control point.
func _pick_handle(cam: Camera3D, screen: Vector2) -> Dictionary:
	var best := {}
	var bd := PICK_PX
	for n in m["nodes"]:
		var d := _screen(cam, Vector2(n["x"], n["z"])).distance_to(screen)
		if d < bd:
			bd = d
			best = {"kind": "node", "id": int(n["id"])}
	var roads: Array = m["roads"]
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		for end in 2:
			if int(r["a"] if end == 0 else r["b"]) < 0:
				continue
			var d := _screen(cam, _arm_handle(ri, end)).distance_to(screen)
			if d < bd:
				bd = d
				best = {"kind": "arm", "rid": int(r["id"]), "end": end}
		var pts: Array = r["pts"]
		for k in pts.size():
			if (k == 0 and int(r["a"]) >= 0) or (k == pts.size() - 1 and int(r["b"]) >= 0):
				continue
			var d := _screen(cam, pts[k]).distance_to(screen)
			if d < bd:
				bd = d
				best = {"kind": "point", "rid": int(r["id"]), "i": k}
	return best


## Road under the mouse: [road index or -1, nearest curve point].
func _pick_road(cam: Camera3D, screen: Vector2, exclude_rid: int = -1) -> Array:
	var best := -1
	var bd := 14.0
	var bp := Vector2.ZERO
	for ri in _splines.size():
		if int(m["roads"][ri]["id"]) == exclude_rid:
			continue
		var s: PackedVector2Array = _splines[ri]
		for i in s.size():
			var d := _screen(cam, s[i]).distance_to(screen)
			if d < bd:
				bd = d
				best = ri
				bp = s[i]
	return [best, bp]


## What a road end dragged to this screen point would join (not road exclude_rid):
## {kind: node|end|road, pos, ...} or {}.
func _snap_at(cam: Camera3D, screen: Vector2, exclude_rid: int) -> Dictionary:
	var best := {}
	var bd := SNAP_PX
	for n in m["nodes"]:
		var p := Vector2(n["x"], n["z"])
		var d := _screen(cam, p).distance_to(screen)
		if d < bd:
			bd = d
			best = {"kind": "node", "id": int(n["id"]), "pos": p}
	var roads: Array = m["roads"]
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		if int(r["id"]) == exclude_rid:
			continue
		var pts: Array = r["pts"]
		for end in 2:
			if int(r["a"] if end == 0 else r["b"]) >= 0:
				continue
			var p: Vector2 = pts[0] if end == 0 else pts[pts.size() - 1]
			var d := _screen(cam, p).distance_to(screen)
			if d < bd:
				bd = d
				best = {"kind": "end", "rid": int(r["id"]), "end": end, "pos": p}
	if not best.is_empty():
		return best
	var pr := _pick_road(cam, screen, exclude_rid)
	if pr[0] >= 0:
		return {"kind": "road", "rid": int(m["roads"][pr[0]]["id"]), "pos": pr[1]}
	return {}


# ---------------------------------------------------------------------------
# Input from the 3D viewport (returns true when handled)

func handle_input(cam: Camera3D, event: InputEvent) -> bool:
	if m.is_empty():
		return false
	_cam = cam
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse_world = ground_hit(cam, mm.position)
		if _dragging:
			_drag_motion(cam, mm.position)
			return true
		_update_hover(cam, mm.position)
		return false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			var hit := ground_hit(cam, mb.position)
			_mouse_world = hit
			if tool == "select":
				_select_press(cam, mb, hit)
			elif tool == "draw":
				if hit != Vector3.INF:
					_draw_click(cam, mb.position, Vector2(hit.x, hit.z))
			elif tool in BRUSHES and hit != Vector3.INF:
				_push_undo()
				_flatten_h = height(hit.x, hit.z)
				_dragging = true
				_brush_last = Vector3.INF
				_apply_brush(hit)
			return true
		if _dragging:
			_drag_release()
		return true
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return false
		if k.keycode == KEY_ESCAPE and not _drawing.is_empty():
			cancel_drawing()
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


func _update_hover(cam: Camera3D, screen: Vector2) -> void:
	var h := _hover
	var snap := _snap
	# search for handles only when the mouse really moved (a few pixels)
	if _last_pick_screen == Vector2.INF or screen.distance_to(_last_pick_screen) > 3.0:
		_last_pick_screen = screen
		h = _pick_handle(cam, screen) if tool == "select" else {}
		snap = _snap_at(cam, screen, -1) if tool == "draw" else {}
	var changed_h: bool = not _same_handle(h, _hover) or snap.get("pos", Vector2.INF) != _snap.get("pos", Vector2.INF)
	_hover = h
	_snap = snap
	if changed_h or tool == "draw" or tool in BRUSHES:
		_redraw_handles()
	var txt := ""
	if _mouse_world != Vector3.INF:
		txt = "x %.0f  z %.0f  magasság %.0f m" % [_mouse_world.x, _mouse_world.z, height(_mouse_world.x, _mouse_world.z)]
	match h.get("kind", ""):
		"node":
			txt += "  ·  kereszteződés (húzd: mozgatás)"
		"arm":
			txt += "  ·  útvég a kereszteződésben (húzd ki: leválasztás, vagy át egy másik útra)"
		"point":
			var r := _road(int(h["rid"]))
			var n: int = (r["pts"] as Array).size()
			var i := int(h["i"])
			txt += "  ·  %s" % ("szabad útvég (húzd egy másik útra: összeolvad)" if (i == 0 or i == n - 1) else "töréspont (húzd: mozgatás)")
	if not snap.is_empty():
		txt += "  ·  csatlakozik: %s" % {"node": "kereszteződéshez", "end": "útvéghez", "road": "úthoz"}[snap["kind"]]
	if txt != _last_hover_text:
		_last_hover_text = txt
		hover.emit(txt)


func _select_press(cam: Camera3D, mb: InputEventMouseButton, hit: Vector3) -> void:
	if mb.double_click:
		var pr := _pick_road(cam, mb.position)
		if pr[0] >= 0 and hit != Vector3.INF:
			_push_undo()
			var near := RoadNet.nearest_on_road(m, pr[0], Vector2(hit.x, hit.z))
			var pts: Array = m["roads"][pr[0]]["pts"]
			pts.insert(int(near[2]) + 1, near[1])
			selection = {"kind": "point", "rid": int(m["roads"][pr[0]]["id"]), "i": int(near[2]) + 1}
			_refresh()
			_set_dirty("Új töréspont.")
			return
	var h := _pick_handle(cam, mb.position)
	if not h.is_empty():
		_push_undo()
		_detached = h["kind"] == "arm"
		if _detached:
			h = _detach(int(h["rid"]), int(h["end"]))
			_refresh()
		selection = h
		_dragging = true
		_drag_moved = false
		_redraw()
		changed.emit(_selection_text())
		return
	var pr := _pick_road(cam, mb.position)
	if pr[0] >= 0:
		selection = {"kind": "road", "rid": int(m["roads"][pr[0]]["id"])}
	else:
		selection = {}
	_redraw()
	changed.emit(_selection_text())


func _is_free_end(sel: Dictionary) -> bool:
	if sel.get("kind", "") != "point":
		return false
	var r := _road(int(sel["rid"]))
	if r.is_empty():
		return false
	var i := int(sel["i"])
	var n: int = (r["pts"] as Array).size()
	return (i == 0 and int(r["a"]) < 0) or (i == n - 1 and int(r["b"]) < 0)


func _drag_motion(cam: Camera3D, screen: Vector2) -> void:
	if tool in BRUSHES:
		if _mouse_world != Vector3.INF and (_brush_last == Vector3.INF or Vector2(_mouse_world.x, _mouse_world.z).distance_to(Vector2(_brush_last.x, _brush_last.z)) > brush_radius * 0.2):
			_apply_brush(_mouse_world)
		return
	if selection.is_empty() or _mouse_world == Vector3.INF:
		return
	var p := Vector2(_mouse_world.x, _mouse_world.z)
	_drag_moved = true
	match selection["kind"]:
		"node":
			var nid := int(selection["id"])
			var i := RoadNet.node_index(m, nid)
			m["nodes"][i]["x"] = p.x
			m["nodes"][i]["z"] = p.y
			RoadNet.snap_ends(m)
			var dset := _dirty_for_node(nid)
			_refresh(dset[0], dset[1])
		"point":
			var rid := int(selection["rid"])
			_snap = {}
			if _is_free_end(selection):
				_snap = _snap_at(cam, screen, rid)
				if not _snap.is_empty():
					p = _snap["pos"]
			var pts: Array = _road(rid)["pts"]
			pts[int(selection["i"])] = p
			var dset := _dirty_for_road(rid)
			_refresh(dset[0], dset[1])


func _drag_release() -> void:
	_dragging = false
	if tool in BRUSHES:
		_refresh()
		return
	if not _drag_moved:
		_snap = {}
		if _detached:
			# just a click on a road end at a junction: nothing changes
			var snap: Dictionary = _undo.pop_back()
			_restore(snap)
			dirty = false
		_detached = false
		_redraw()
		return
	_detached = false
	if _is_free_end(selection) and not _snap.is_empty():
		var rid := int(selection["rid"])
		var r := _road(rid)
		var end := 0 if int(selection["i"]) == 0 else 1
		var what := _attach_end(r, end, _snap)
		_snap = {}
		_heal_all()
		selection = {"kind": "road", "rid": rid} if _ri(rid) >= 0 else {}
		_refresh()
		_set_dirty(what)
		return
	_snap = {}
	_heal_all()
	if selection.has("rid") and _ri(int(selection["rid"])) < 0:
		selection = {}
	_refresh()
	_set_dirty("Áthelyezve.")


func _selection_text() -> String:
	match selection.get("kind", ""):
		"node":
			var id := int(selection["id"])
			var i := RoadNet.node_index(m, id)
			if i < 0:
				return ""
			var set_r: float = m["nodes"][i]["r"]
			return "Kereszteződés #%d – %d út, sugár %.0f m%s" % [id, RoadNet.arms_of(m, id).size(), float(_radii.get(id, 0.0)), "" if set_r > 0.0 else " (automatikus)"]
		"point":
			var r := _road(int(selection["rid"]))
			if r.is_empty():
				return ""
			return "%s – %s (%s)" % ["Szabad útvég" if _is_free_end(selection) else "Töréspont", r["name"], RoadNet.TYPES[r["type"]]["label"]]
		"road":
			var r := _road(int(selection["rid"]))
			if r.is_empty():
				return ""
			return "Út: %s (%s), %d töréspont" % [r["name"], RoadNet.TYPES[r["type"]]["label"], (r["pts"] as Array).size()]
	return ""


# ---------------------------------------------------------------------------
# Joining and separating roads

## Detaches a road end from its junction; returns the selection for dragging that end.
func _detach(rid: int, end: int) -> Dictionary:
	var r := _road(rid)
	var key := "a" if end == 0 else "b"
	var nid := int(r[key])
	r[key] = -1
	_heal(nid)
	var n: int = (r["pts"] as Array).size()
	return {"kind": "point", "rid": rid, "i": 0 if end == 0 else n - 1}


## Joins road end `end` of r to a snap target. Returns a status text.
func _attach_end(r: Dictionary, end: int, target: Dictionary) -> String:
	var key := "a" if end == 0 else "b"
	match target["kind"]:
		"node":
			r[key] = int(target["id"])
			RoadNet.snap_ends(m)
			return "Útvég a kereszteződéshez csatlakoztatva."
		"road":
			var nid := RoadNet.split_road(m, _ri(int(target["rid"])), target["pos"])
			r[key] = nid
			RoadNet.snap_ends(m)
			return "Kereszteződés létrehozva, az utak összeolvadtak."
		"end":
			var o := _road(int(target["rid"]))
			var oend := int(target["end"])
			if o["type"] == r["type"]:
				_merge_roads(r, end, o, oend)
				return "A két útvég egy úttá olvadt össze."
			var nid := RoadNet.next_id(m["nodes"])
			var p: Vector2 = target["pos"]
			m["nodes"].append({"id": nid, "x": p.x, "z": p.y, "r": 0.0})
			r[key] = nid
			o["a" if oend == 0 else "b"] = nid
			RoadNet.snap_ends(m)
			return "Két különböző útfajta: kereszteződés jött létre."
	return ""


## r's end `end` continues into o's end `oend`: o is appended to r and removed.
func _merge_roads(r: Dictionary, end: int, o: Dictionary, oend: int) -> void:
	var p1: Array = (r["pts"] as Array).duplicate()
	var p2: Array = (o["pts"] as Array).duplicate()
	var keep_a := int(r["b"]) if end == 0 else int(r["a"])
	var far_b := int(o["b"]) if oend == 0 else int(o["a"])
	if end == 0:
		p1.reverse()
	if oend == 1:
		p2.reverse()
	var pts: Array[Vector2] = []
	for p in p1:
		pts.append(p)
	var start := 0
	if (p2[0] as Vector2).distance_to(pts[pts.size() - 1]) < 25.0:
		start = 1
		pts[pts.size() - 1] = ((p2[0] as Vector2) + pts[pts.size() - 1]) * 0.5
	for k in range(start, p2.size()):
		pts.append(p2[k])
	r["pts"] = pts
	r["a"] = keep_a
	r["b"] = far_b
	m["roads"].remove_at(_ri(int(o["id"])))
	RoadNet.snap_ends(m)


## Tidies a junction after a change: no roads → removed; one road → its end becomes
## free; two roads of the same type running straight through → one road again.
func _heal(nid: int) -> void:
	if nid < 0 or RoadNet.node_index(m, nid) < 0:
		return
	var arms := RoadNet.arms_of(m, nid)
	if arms.size() == 0:
		m["nodes"].remove_at(RoadNet.node_index(m, nid))
	elif arms.size() == 1:
		var r: Dictionary = m["roads"][arms[0][0]]
		r["a" if arms[0][1] == 0 else "b"] = -1
		m["nodes"].remove_at(RoadNet.node_index(m, nid))
	elif arms.size() == 2:
		if arms[0][0] == arms[1][0]:
			return
		var r1: Dictionary = m["roads"][arms[0][0]]
		var r2: Dictionary = m["roads"][arms[1][0]]
		if r1["type"] != r2["type"]:
			return
		var c := RoadNet.node_pos(m, nid)
		var p1: Array = r1["pts"]
		var p2: Array = r2["pts"]
		var i1: Vector2 = p1[1] if arms[0][1] == 0 else p1[p1.size() - 2]
		var i2: Vector2 = p2[1] if arms[1][1] == 0 else p2[p2.size() - 2]
		if (i1 - c).normalized().dot((i2 - c).normalized()) > -0.85:
			return # an angle: stays a junction
		r1["a" if arms[0][1] == 0 else "b"] = -1
		r2["a" if arms[1][1] == 0 else "b"] = -1
		m["nodes"].remove_at(RoadNet.node_index(m, nid))
		_merge_roads(r1, arms[0][1], r2, arms[1][1])


func _heal_all() -> void:
	var ids := []
	for n in m["nodes"]:
		ids.append(int(n["id"]))
	for nid in ids:
		_heal(nid)


# ---------------------------------------------------------------------------
# Drawing roads

## A new junction at a snap target (for the start or end of a drawn road); returns its id.
func _junction_at(target: Dictionary) -> int:
	match target["kind"]:
		"node":
			return int(target["id"])
		"road":
			return RoadNet.split_road(m, _ri(int(target["rid"])), target["pos"])
		"end":
			var o := _road(int(target["rid"]))
			var nid := RoadNet.next_id(m["nodes"])
			var tp: Vector2 = target["pos"]
			m["nodes"].append({"id": nid, "x": tp.x, "z": tp.y, "r": 0.0})
			o["a" if int(target["end"]) == 0 else "b"] = nid
			return nid
	return -1


func _draw_click(cam: Camera3D, screen: Vector2, p: Vector2) -> void:
	var target := _snap_at(cam, screen, -1)
	if _drawing.is_empty():
		_push_undo()
		_draw_start = []
		if not target.is_empty():
			var nid := _junction_at(target)
			_draw_start = ["node", nid]
			p = RoadNet.node_pos(m, nid)
			_refresh()
		_drawing.append(p)
		changed.emit("Kattints a következő pontokra. Egy másik útra, útvégre vagy kereszteződésre kattintva oda csatlakozik és kész. Enter = kész szabad véggel, Esc = mégse.")
		_redraw_handles()
		return
	if not target.is_empty() and p.distance_to(_drawing[0]) > 25.0:
		var end_id := _junction_at(target)
		_drawing.append(RoadNet.node_pos(m, end_id))
		_finish(end_id)
		return
	_drawing.append(p)
	_redraw_handles()


func finish_drawing() -> void:
	if _drawing.size() < 2:
		cancel_drawing()
		changed.emit("Egy úthoz legalább két pont kell.")
		return
	_finish(-1)


func cancel_drawing() -> void:
	_drawing.clear()
	_draw_start = []
	_heal_all()
	_refresh()
	changed.emit("Rajzolás megszakítva.")


func _finish(end_id: int) -> void:
	var a := -1
	if _draw_start.size() == 2 and _draw_start[0] == "node":
		a = int(_draw_start[1])
	var pts: Array[Vector2] = []
	for p in _drawing:
		pts.append(p)
	var rid := RoadNet.next_id(m["roads"])
	var r := {"id": rid, "name": "%s_%d" % [road_type, rid], "type": road_type, "a": a, "b": end_id, "pts": pts}
	m["roads"].append(r)
	RoadNet.snap_ends(m)
	_drawing.clear()
	_draw_start = []
	_heal_all()
	selection = {"kind": "road", "rid": rid} if _ri(rid) >= 0 else {}
	_refresh()
	_set_dirty("Új út: %s." % RoadNet.TYPES[road_type]["label"])


# ---------------------------------------------------------------------------
# Editing commands (dock buttons)

func delete_selected() -> void:
	match selection.get("kind", ""):
		"point":
			var r := _road(int(selection["rid"]))
			var pts: Array = r["pts"]
			if pts.size() <= 2:
				changed.emit("Egy útnak legalább két pontja kell. Az egész utat az „Út törlése” gombbal törölheted.")
				return
			_push_undo()
			pts.remove_at(int(selection["i"]))
			selection = {"kind": "road", "rid": int(r["id"])}
			_refresh()
			_set_dirty("Töréspont törölve.")
		"road":
			delete_road()
		"node":
			var id := int(selection["id"])
			var arms := RoadNet.arms_of(m, id)
			if arms.size() > 2:
				changed.emit("Ebbe a kereszteződésbe %d út fut. Húzd ki vagy töröld a felesleges utat; ha már csak kettő marad, a kereszteződés törölhető." % arms.size())
				return
			_push_undo()
			if arms.size() == 2 and arms[0][0] != arms[1][0] and m["roads"][arms[0][0]]["type"] == m["roads"][arms[1][0]]["type"]:
				var r1: Dictionary = m["roads"][arms[0][0]]
				var r2: Dictionary = m["roads"][arms[1][0]]
				r1["a" if arms[0][1] == 0 else "b"] = -1
				r2["a" if arms[1][1] == 0 else "b"] = -1
				m["nodes"].remove_at(RoadNet.node_index(m, id))
				_merge_roads(r1, arms[0][1], r2, arms[1][1])
			else:
				for arm in arms:
					m["roads"][arm[0]]["a" if arm[1] == 0 else "b"] = -1
				m["nodes"].remove_at(RoadNet.node_index(m, id))
			selection = {}
			_refresh()
			_set_dirty("Kereszteződés megszüntetve.")


func delete_road() -> void:
	if not selection.has("rid"):
		return
	var r := _road(int(selection["rid"]))
	if r.is_empty():
		return
	_push_undo()
	var ends := [int(r["a"]), int(r["b"])]
	m["roads"].remove_at(_ri(int(selection["rid"])))
	for nid in ends:
		_heal(nid)
	selection = {}
	_refresh()
	_set_dirty("Út törölve.")


func set_road_type(t: String) -> void:
	road_type = t
	if selection.has("rid") and not _road(int(selection["rid"])).is_empty():
		_push_undo()
		_road(int(selection["rid"]))["type"] = t
		_refresh()
		_set_dirty("Útfajta: %s." % RoadNet.TYPES[t]["label"])


func set_node_radius(r: float) -> void:
	if selection.get("kind", "") != "node":
		return
	var i := RoadNet.node_index(m, int(selection["id"]))
	if i < 0:
		return
	_push_undo()
	m["nodes"][i]["r"] = r
	_refresh()
	_set_dirty(_selection_text())


func selected_node_radius() -> float:
	if selection.get("kind", "") != "node":
		return -1.0
	var i := RoadNet.node_index(m, int(selection["id"]))
	return float(m["nodes"][i]["r"]) if i >= 0 else -1.0


func selected_road_type() -> String:
	if not selection.has("rid"):
		return ""
	var r := _road(int(selection["rid"]))
	return "" if r.is_empty() else str(r["type"])


func set_tool(t: String) -> void:
	if t != "draw" and not _drawing.is_empty():
		cancel_drawing()
	tool = t
	_hover = {}
	_snap = {}
	_redraw_handles()


# ---------------------------------------------------------------------------
# Terrain brushes (on the 16 m painted grid)

func _apply_brush(p: Vector3) -> void:
	_brush_last = p
	var h: PackedFloat32Array = m["h"]
	var nx: int = m["nx"]
	var nz: int = m["nz"]
	var st: float = m["step"]
	var cx := (p.x - float(m["x0"])) / st
	var cz := (p.z - float(m["z0"])) / st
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
					for dz in range(-1, 2):
						for dx in range(-1, 2):
							acc += src[clampi(iz + dz, 0, nz - 1) * nx + clampi(ix + dx, 0, nx - 1)]
					h[i] = lerpf(h[i], acc / 9.0, minf(w * 1.5, 1.0))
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
	_redraw_handles()


# ---------------------------------------------------------------------------
# Undo / save / bake

func _snapshot() -> Dictionary:
	return {"h": (m["h"] as PackedFloat32Array).duplicate(), "nodes": (m["nodes"] as Array).duplicate(true), "roads": (m["roads"] as Array).duplicate(true)}


func _restore(snap: Dictionary) -> void:
	var terrain_changed: bool = snap["h"] != m["h"]
	m["h"] = snap["h"]
	m["nodes"] = snap["nodes"]
	m["roads"] = snap["roads"]
	selection = {}
	_drawing.clear()
	if terrain_changed:
		for mi in _chunks:
			_build_chunk(mi)
	_refresh()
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
