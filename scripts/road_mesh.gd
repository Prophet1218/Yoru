@tool
extends RefCounted
## Builds island road geometry from the road graph: road ribbons trimmed at junctions
## and one flat junction surface per junction (rounded corners). Used by the game
## (districts.gd) and by the map editor's live preview, so both look the same.
##
## roads: Array of {s: PackedVector3Array, width, type, a, b}
## nodes: Dictionary id -> {pos: Vector3, r: float, arms: [[road index, end]], real: bool}

const RoadShader := preload("res://shaders/road.gdshader")


static func left_of(t: Vector3) -> Vector3:
	return Vector3(t.z, 0.0, -t.x)


static func tangent(s: PackedVector3Array, i: int, closed: bool = false) -> Vector3:
	var n := s.size()
	var a := (i - 1 + n) % n if closed else maxi(i - 1, 0)
	var b := (i + 1) % n if closed else mini(i + 1, n - 1)
	var t := s[b] - s[a]
	t.y = 0.0
	return t.normalized()


static func material(mode: int, width: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("width", width)
	return m


## Road surface along samples s (UV.x across 0..1, UV.y metres along).
static func ribbon_mesh(s: PackedVector3Array, width: float, mode: int, y: float, closed: bool = false) -> MeshInstance3D:
	var n := s.size()
	var hw := width * 0.5
	var lefts := PackedVector3Array()
	var dist := PackedFloat32Array()
	var d := 0.0
	for i in n:
		if i > 0:
			d += s[i].distance_to(s[i - 1])
		dist.append(d)
		lefts.append(left_of(tangent(s, i, closed)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := n if closed else n - 1
	var up := Vector3(0, y, 0)
	for i in count:
		var j := (i + 1) % n
		var v0 := dist[i]
		var v1 := dist[j] if j > i else dist[i] + s[i].distance_to(s[j])
		var a := s[i] + lefts[i] * hw + up
		var b := s[i] - lefts[i] * hw + up
		var a2 := s[j] + lefts[j] * hw + up
		var b2 := s[j] - lefts[j] * hw + up
		for v in [[a, Vector2(0, v0)], [b, Vector2(1, v0)], [b2, Vector2(1, v1)], [a, Vector2(0, v0)], [b2, Vector2(1, v1)], [a2, Vector2(0, v1)]]:
			st.set_normal(Vector3.UP)
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material(mode, width)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Junction table from a node list [{id, pos, r}] and the roads.
static func node_table(roads: Array, node_list: Array) -> Dictionary:
	var nodes := {}
	for n in node_list:
		nodes[int(n["id"])] = {"pos": n["pos"], "r": float(n["r"]), "arms": [], "real": false}
	for ri in roads.size():
		for end in 2:
			var nid: int = roads[ri]["a"] if end == 0 else roads[ri]["b"]
			if nodes.has(nid):
				nodes[nid]["arms"].append([ri, end])
	for nid in nodes:
		nodes[nid]["real"] = is_junction(nodes[nid], roads)
	return nodes


## Drawn as a junction when three or more roads meet, or two meet at an angle or with
## different types. Two roads continuing straight on just join end to end.
static func is_junction(nd: Dictionary, roads: Array) -> bool:
	var arms: Array = nd["arms"]
	if arms.size() >= 3:
		return true
	if arms.size() < 2:
		return false
	if roads[arms[0][0]]["type"] != roads[arms[1][0]]["type"]:
		return true
	var cp := Vector2(nd["pos"].x, nd["pos"].z)
	var u0 := arm_dir(roads, arms[0], cp, 6.0)
	var u1 := arm_dir(roads, arms[1], cp, 6.0)
	return u0.angle_to(u1) < deg_to_rad(150.0)


## First sample (counted from the given end) at least `dist` metres from the centre.
static func trim_dist(s: PackedVector3Array, from_start: bool, cp: Vector2, dist: float) -> int:
	var n := s.size()
	for k in n:
		var i := k if from_start else n - 1 - k
		if Vector2(s[i].x, s[i].z).distance_to(cp) >= dist:
			return i
	return n - 1 if from_start else 0


## Outward direction (XZ) of a road arm at distance d from the junction centre.
static func arm_dir(roads: Array, arm: Array, cp: Vector2, d: float) -> Vector3:
	var s: PackedVector3Array = roads[arm[0]]["s"]
	var from_start: bool = arm[1] == 0
	var idx := trim_dist(s, from_start, cp, d)
	var nxt := clampi(idx + (1 if from_start else -1), 0, s.size() - 1)
	var prv := clampi(idx - (1 if from_start else -1), 0, s.size() - 1)
	var u := s[nxt] - s[prv]
	u.y = 0.0
	return u.normalized()


## Sample range [ia, ib] of a road outside its junctions; offset is added to the
## junction radius (negative: run into the junction surface).
static func road_range(r: Dictionary, nodes: Dictionary, offset: float) -> Vector2i:
	var s: PackedVector3Array = r["s"]
	var ia := 0
	var ib := s.size() - 1
	for end in 2:
		var nid: int = r["a"] if end == 0 else r["b"]
		if not nodes.has(nid) or not nodes[nid]["real"]:
			continue
		var nd: Dictionary = nodes[nid]
		var cp := Vector2(nd["pos"].x, nd["pos"].z)
		var i := trim_dist(s, end == 0, cp, float(nd["r"]) + offset)
		if end == 0:
			ia = i
		else:
			ib = i
	return Vector2i(ia, ib)


static func isect(a: Vector3, ua: Vector3, b: Vector3, ub: Vector3) -> Variant:
	var den := ua.x * ub.z - ua.z * ub.x
	if absf(den) < 0.15:
		return null
	var t := ((b.x - a.x) * ub.z - (b.z - a.z) * ub.x) / den
	return a + ua * t


## Outline of a junction surface: the ends of its roads joined by rounded corners.
static func junction_poly(nd: Dictionary, roads: Array) -> PackedVector3Array:
	var ctr: Vector3 = nd["pos"]
	var cp := Vector2(ctr.x, ctr.z)
	var rr: float = nd["r"]
	var arms := []
	for arm in nd["arms"]:
		var s: PackedVector3Array = roads[arm[0]]["s"]
		var idx := trim_dist(s, arm[1] == 0, cp, rr)
		var u := arm_dir(roads, arm, cp, rr)
		var p := s[idx]
		p.y = ctr.y
		arms.append([u, float(roads[arm[0]]["width"]) * 0.5, p])
	arms.sort_custom(func(p, q): return atan2((p[0] as Vector3).z, (p[0] as Vector3).x) < atan2((q[0] as Vector3).z, (q[0] as Vector3).x))
	var poly := PackedVector3Array()
	var n := arms.size()
	for k in n:
		var ua: Vector3 = arms[k][0]
		var ha: float = arms[k][1]
		var pa: Vector3 = arms[k][2]
		var la := left_of(ua)
		poly.append(pa + la * ha)
		poly.append(pa - la * ha)
		var ub: Vector3 = arms[(k + 1) % n][0]
		var hb: float = arms[(k + 1) % n][1]
		var pb: Vector3 = arms[(k + 1) % n][2]
		var lb := left_of(ub)
		var d := wrapf(atan2(ub.z, ub.x) - atan2(ua.z, ua.x), 0.0, TAU)
		if d > PI - 0.25:
			continue
		var ea := pa - la * ha
		var eb := pb + lb * hb
		var ci = isect(ea, ua, eb, ub)
		if ci != null:
			var cv: Vector3 = ci
			if Vector2(cv.x, cv.z).distance_to(cp) < rr * 2.5:
				for j in range(1, 8):
					var t := j / 8.0
					poly.append(ea.lerp(cv, t).lerp(cv.lerp(eb, t), t))
	for i in poly.size():
		poly[i].y = ctr.y
	return poly


static func junction_mesh(ctr: Vector3, poly: PackedVector3Array, y: float) -> MeshInstance3D:
	if poly.size() < 3:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, y, 0)
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		for v in [ctr, a, b]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex((v as Vector3) + top)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material(3, 20.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
