@tool
extends RefCounted
## The island map (world/map.json): terrain heights painted in the map editor, plus the
## road network as a graph. Junctions are nodes; every road runs between two nodes (or
## ends freely, e.g. at the Wangan loop). Shared by the map editor, the world baker
## and the game.

const MAP_PATH := "res://world/map.json"

## Island road types (the "type" field of a road).
const TYPES := {
	"autopalya": {"mode": 1, "width": 20.0, "rails": "barrier", "lamps": "sodium", "label": "Autópálya"},
	"hegyi": {"mode": 0, "width": 9.0, "rails": "rail", "lamps": "touge", "label": "Hegyi út"},
	"parti": {"mode": 0, "width": 11.0, "rails": "rail", "lamps": "touge", "label": "Parti út"},
	"varosi": {"mode": 2, "width": 12.0, "rails": "none", "lamps": "city", "label": "Városi utca"},
	"wangan": {"mode": 1, "width": 24.0, "rails": "barrier", "lamps": "sodium", "label": "Wangan"},
}
const TYPE_ORDER := ["autopalya", "hegyi", "parti", "varosi", "wangan"]

const SAMPLE_STEP := 2.0
const SNAP_NODE := 26.0   # clicking this close to a junction connects to it
const SNAP_ROAD := 18.0   # clicking this close to a road makes a new junction on it
const MAX_RADIUS := 40.0
const CITY_MAX_RADIUS := 15.0


# ---------------------------------------------------------------------------
# Load / save

## Returns {x0, z0, step, nx, nz, h: PackedFloat32Array, nodes: Array, roads: Array}
## or an empty Dictionary.
static func load_map(path: String = MAP_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	var m := {
		"x0": float(d["x0"]), "z0": float(d["z0"]), "step": float(d["step"]),
		"nx": int(d["nx"]), "nz": int(d["nz"]), "nodes": [], "roads": [],
	}
	var raw := Marshalls.base64_to_raw(str(d["heights"]))
	var h := PackedFloat32Array()
	h.resize(m["nx"] * m["nz"])
	for i in h.size():
		h[i] = float(raw.decode_s16(i * 2)) / 4.0
	m["h"] = h
	for n in d.get("nodes", []):
		m["nodes"].append({"id": int(n["id"]), "x": float(n["x"]), "z": float(n["z"]), "r": float(n.get("r", 0.0))})
	for r in d.get("roads", []):
		var pts: Array[Vector2] = []
		for p in r["pts"]:
			pts.append(Vector2(float(p[0]), float(p[1])))
		m["roads"].append({
			"id": int(r["id"]), "name": str(r.get("name", "")), "type": str(r.get("type", "parti")),
			"a": int(r.get("a", -1)), "b": int(r.get("b", -1)), "pts": pts,
		})
	snap_ends(m)
	return m


static func save_map(m: Dictionary, path: String = MAP_PATH) -> Error:
	var h: PackedFloat32Array = m["h"]
	var raw := PackedByteArray()
	raw.resize(h.size() * 2)
	for i in h.size():
		raw.encode_s16(i * 2, clampi(int(round(h[i] * 4.0)), -32768, 32767))
	var nodes := []
	for n in m["nodes"]:
		nodes.append({"id": n["id"], "x": snappedf(n["x"], 0.1), "z": snappedf(n["z"], 0.1), "r": snappedf(n["r"], 0.1)})
	var roads := []
	for r in m["roads"]:
		var pts := []
		for p: Vector2 in r["pts"]:
			pts.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1)])
		roads.append({"id": r["id"], "name": r["name"], "type": r["type"], "a": r["a"], "b": r["b"], "pts": pts})
	var d := {
		"version": 2, "x0": m["x0"], "z0": m["z0"], "step": m["step"], "nx": m["nx"], "nz": m["nz"],
		"heights": Marshalls.raw_to_base64(raw), "nodes": nodes, "roads": roads,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(d, "", false))
	f.close()
	return OK


# ---------------------------------------------------------------------------
# Graph helpers

static func node_index(m: Dictionary, id: int) -> int:
	var nodes: Array = m["nodes"]
	for i in nodes.size():
		if int(nodes[i]["id"]) == id:
			return i
	return -1


static func node_pos(m: Dictionary, id: int) -> Vector2:
	var i := node_index(m, id)
	if i < 0:
		return Vector2.INF
	return Vector2(m["nodes"][i]["x"], m["nodes"][i]["z"])


static func next_id(list: Array) -> int:
	var best := 0
	for e in list:
		best = maxi(best, int(e["id"]))
	return best + 1


## Road ends attached to a node sit exactly on it.
static func snap_ends(m: Dictionary) -> void:
	for r in m["roads"]:
		var pts: Array = r["pts"]
		if pts.size() < 2:
			continue
		if int(r["a"]) >= 0:
			var p := node_pos(m, int(r["a"]))
			if p != Vector2.INF:
				pts[0] = p
		if int(r["b"]) >= 0:
			var p := node_pos(m, int(r["b"]))
			if p != Vector2.INF:
				pts[pts.size() - 1] = p


## [road index, end (0 = start, 1 = end)] for every road attached to a node.
static func arms_of(m: Dictionary, id: int) -> Array:
	var out := []
	var roads: Array = m["roads"]
	for ri in roads.size():
		if int(roads[ri]["a"]) == id:
			out.append([ri, 0])
		if int(roads[ri]["b"]) == id:
			out.append([ri, 1])
	return out


## Removes nodes no road uses any more.
static func prune_nodes(m: Dictionary) -> void:
	var used := {}
	for r in m["roads"]:
		used[int(r["a"])] = true
		used[int(r["b"])] = true
	var keep := []
	for n in m["nodes"]:
		if used.has(int(n["id"])):
			keep.append(n)
	m["nodes"] = keep


static func half_width(r: Dictionary) -> float:
	return float(TYPES.get(r["type"], TYPES["parti"])["width"]) * 0.5


# ---------------------------------------------------------------------------
# Splines

static func catmull(points: Array, closed: bool = false, step: float = SAMPLE_STEP, pre: Vector2 = Vector2.INF, post: Vector2 = Vector2.INF) -> PackedVector2Array:
	var n := points.size()
	var out := PackedVector2Array()
	if n == 0:
		return out
	if n == 1:
		out.append(points[0])
		return out
	var dense := PackedVector2Array()
	var segs := n if closed else n - 1
	for i in segs:
		for k in 24:
			dense.append(seg_point(points, i, k / 24.0, closed, pre, post))
	if not closed:
		dense.append(points[n - 1])
	out.append(dense[0])
	var acc := 0.0
	for i in range(1, dense.size()):
		var a := dense[i - 1]
		var b := dense[i]
		var seg := a.distance_to(b)
		while acc + seg >= step and seg > 1e-4:
			var t := (step - acc) / seg
			a = a + (b - a) * t
			seg = a.distance_to(b)
			out.append(a)
			acc = 0.0
		acc += seg
	if not closed and out[out.size() - 1].distance_to(points[n - 1]) > 0.3:
		out.append(points[n - 1])
	return out


## Point at u (0..1) on curve segment i (between control points i and i+1). Centripetal
## Catmull-Rom: never loops or overshoots, even next to very short segments.
## pre/post: the control point before the first / after the last one (when a road
## continues through a junction), otherwise the ends are extrapolated.
static func seg_point(points: Array, i: int, u: float, closed: bool = false, pre: Vector2 = Vector2.INF, post: Vector2 = Vector2.INF) -> Vector2:
	var n := points.size()
	var p1: Vector2 = points[i]
	var p2: Vector2 = points[(i + 1) % n]
	var p0: Vector2
	var p3: Vector2
	if closed or i > 0:
		p0 = points[(i - 1 + n) % n]
	elif pre != Vector2.INF:
		p0 = pre
	else:
		p0 = p1 + (p1 - p2)
	if closed or i + 2 < n:
		p3 = points[(i + 2) % n]
	elif post != Vector2.INF:
		p3 = post
	else:
		p3 = p2 + (p2 - p1)
	var t0 := 0.0
	var t1 := t0 + maxf(sqrt(p0.distance_to(p1)), 1e-3)
	var t2 := t1 + maxf(sqrt(p1.distance_to(p2)), 1e-3)
	var t3 := t2 + maxf(sqrt(p2.distance_to(p3)), 1e-3)
	var t := lerpf(t1, t2, u)
	var a1 := p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
	var a2 := p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
	var a3 := p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
	var b1 := a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
	var b2 := a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
	return b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))


static func road_spline(m: Dictionary, ri: int, step: float = SAMPLE_STEP) -> PackedVector2Array:
	var r: Dictionary = m["roads"][ri]
	return catmull(r["pts"], false, step, continuation(m, ri, 0), continuation(m, ri, 1))


## If the road continues through the junction at this end (another road of the same
## type leaving roughly straight on), that road's next control point, else INF. Keeps
## a road that is split by a junction one smooth curve.
static func continuation(m: Dictionary, ri: int, end: int) -> Vector2:
	var r: Dictionary = m["roads"][ri]
	var nid := int(r["a"]) if end == 0 else int(r["b"])
	var pts: Array = r["pts"]
	if nid < 0 or pts.size() < 2:
		return Vector2.INF
	var c: Vector2 = pts[0] if end == 0 else pts[pts.size() - 1]
	var inner: Vector2 = pts[1] if end == 0 else pts[pts.size() - 2]
	var mine := (inner - c).normalized()
	var best := Vector2.INF
	var best_dot := -0.5 # at least 120 degrees apart
	for arm in arms_of(m, nid):
		if arm[0] == ri and arm[1] == end:
			continue
		var o: Dictionary = m["roads"][arm[0]]
		if o["type"] != r["type"]:
			continue
		var op: Array = o["pts"]
		if op.size() < 2:
			continue
		var q: Vector2 = op[1] if arm[1] == 0 else op[op.size() - 2]
		var d := mine.dot((q - c).normalized())
		if d < best_dot:
			best_dot = d
			best = q
	return best


## Outward direction of a road at one of its ends (from samples a few metres in).
static func end_dir(s: PackedVector2Array, end: int) -> Vector2:
	var n := s.size()
	if n < 2:
		return Vector2.RIGHT
	if end == 0:
		return (s[mini(4, n - 1)] - s[0]).normalized()
	return (s[maxi(n - 5, 0)] - s[n - 1]).normalized()


## Junction radius: big enough that neighbouring roads don't overlap before they leave
## the junction (wider for sharp angles), or the radius set by hand in the editor.
static func junction_radius(m: Dictionary, id: int, splines: Array) -> float:
	var i := node_index(m, id)
	if i < 0:
		return 0.0
	var set_r: float = m["nodes"][i]["r"]
	if set_r > 0.0:
		return set_r
	var arms := arms_of(m, id)
	var dirs := []
	var hw_max := 0.0
	var all_city := true
	var any_city := false
	for arm in arms:
		var r: Dictionary = m["roads"][arm[0]]
		if r["type"] != "varosi":
			all_city = false
		else:
			any_city = true
		var hw := half_width(r)
		hw_max = maxf(hw_max, hw)
		dirs.append([end_dir(splines[arm[0]], arm[1]), hw])
	if dirs.size() < 2:
		return hw_max
	dirs.sort_custom(func(p, q): return (p[0] as Vector2).angle() < (q[0] as Vector2).angle())
	var t := hw_max + 3.0
	for k in dirs.size():
		var ua: Vector2 = dirs[k][0]
		var ub: Vector2 = dirs[(k + 1) % dirs.size()][0]
		var ang := wrapf(ub.angle() - ua.angle(), 0.0, TAU)
		if dirs.size() == 2:
			ang = minf(ang, TAU - ang)
		var hw := maxf(float(dirs[k][1]), float(dirs[(k + 1) % dirs.size()][1]))
		if ang > 0.05 and ang < PI - 0.2:
			t = maxf(t, hw / tan(ang * 0.5) + 3.0)
	# city street junctions stay compact (as in the old city grid)
	var cap := CITY_MAX_RADIUS if all_city else (CITY_MAX_RADIUS + 8.0 if any_city else MAX_RADIUS)
	return clampf(t, hw_max + 2.0, cap)


# ---------------------------------------------------------------------------
# Editing

## Nearest point on a road's curve: [distance, point, control segment index].
static func nearest_on_road(m: Dictionary, ri: int, p: Vector2) -> Array:
	var r: Dictionary = m["roads"][ri]
	var pts: Array = r["pts"]
	var pre := continuation(m, ri, 0)
	var post := continuation(m, ri, 1)
	var best := [INF, Vector2.ZERO, 0]
	for i in pts.size() - 1:
		var prev: Vector2 = pts[i]
		for k in range(1, 25):
			var q := seg_point(pts, i, k / 24.0, false, pre, post)
			var c := Geometry2D.get_closest_point_to_segment(p, prev, q)
			var d := c.distance_to(p)
			if d < best[0]:
				best = [d, c, i]
			prev = q
	return best


## Splits road ri at point p (on or near it) with a new junction. Returns the node id.
## A control point close to the split point is moved onto it (no short kinked segments);
## a point near a free road end turns that end into a junction instead.
static func split_road(m: Dictionary, ri: int, p: Vector2) -> int:
	const SN := 15.0
	var r: Dictionary = m["roads"][ri]
	var near := nearest_on_road(m, ri, p)
	var q: Vector2 = near[1]
	var pts: Array = r["pts"]
	var nid := next_id(m["nodes"])
	for end in 2:
		var ep: Vector2 = pts[0] if end == 0 else pts[pts.size() - 1]
		var key := "a" if end == 0 else "b"
		if ep.distance_to(q) < SN and int(r[key]) < 0:
			m["nodes"].append({"id": nid, "x": ep.x, "z": ep.y, "r": 0.0})
			r[key] = nid
			return nid
	m["nodes"].append({"id": nid, "x": q.x, "z": q.y, "r": 0.0})
	split_at(m, ri, int(near[2]), q, nid)
	return nid


## Splits road ri on its control segment k at point q, both halves meeting at node nid.
static func split_at(m: Dictionary, ri: int, k: int, q: Vector2, nid: int) -> void:
	const SN := 15.0
	var r: Dictionary = m["roads"][ri]
	var pts: Array = r["pts"]
	var n := pts.size()
	var cut_a := k + 1   # first keeps pts[0 .. cut_a-1]
	var cut_b := k + 1   # second keeps pts[cut_b ..]
	if k > 0 and (pts[k] as Vector2).distance_to(q) < SN:
		cut_a = k
	elif k + 1 < n - 1 and (pts[k + 1] as Vector2).distance_to(q) < SN:
		cut_b = k + 2
	var first: Array[Vector2] = []
	for i in cut_a:
		first.append(pts[i])
	first.append(q)
	var second: Array[Vector2] = [q]
	for i in range(cut_b, n):
		second.append(pts[i])
	var old_b := int(r["b"])
	r["pts"] = first
	r["b"] = nid
	var r2 := {"id": next_id(m["roads"]), "name": r["name"], "type": r["type"], "a": nid, "b": old_b, "pts": second}
	m["roads"].insert(ri + 1, r2)


## Every place where roads cross (away from junctions) becomes a junction: both roads
## are split there and share a node. Also handles a road crossing itself.
## Returns the number of junctions added.
static func resolve_crossings(m: Dictionary) -> int:
	var added := 0
	for _iter in 200:
		var c := _find_crossing(m)
		if c.is_empty():
			break
		var p: Vector2 = c["p"]
		var nid := next_id(m["nodes"])
		m["nodes"].append({"id": nid, "x": p.x, "z": p.y, "r": 0.0})
		var ri: int = c["ri"]
		var rj: int = c["rj"]
		var ki: int = c["ki"]
		var kj: int = c["kj"]
		if ri == rj:
			# split at the later pass first, then the earlier one (indices stay valid)
			split_at(m, ri, maxi(ki, kj), p, nid)
			split_at(m, ri, mini(ki, kj), p, nid)
		else:
			# split the later road in the list first so the earlier index stays valid
			var hi := maxi(ri, rj)
			var lo := mini(ri, rj)
			split_at(m, hi, kj if hi == rj else ki, p, nid)
			split_at(m, lo, ki if lo == ri else kj, p, nid)
		snap_ends(m)
		added += 1
	return added


## First crossing between two road curves (or a curve and itself) that is not near a
## junction: {p, ri, ki, rj, kj} (k = control segment) or {}.
static func _find_crossing(m: Dictionary) -> Dictionary:
	var roads: Array = m["roads"]
	var cell := 40.0
	var grid := {}
	var polys := []
	for ri in roads.size():
		var pts: Array = roads[ri]["pts"]
		var pre := continuation(m, ri, 0)
		var post := continuation(m, ri, 1)
		var dense := PackedVector2Array()
		var segk := PackedInt32Array()
		for k in pts.size() - 1:
			for t in 12:
				dense.append(seg_point(pts, k, t / 12.0, false, pre, post))
				segk.append(k)
		dense.append(pts[pts.size() - 1])
		segk.append(pts.size() - 2)
		polys.append([dense, segk])
		for i in dense.size() - 1:
			var a := dense[i]
			var b := dense[i + 1]
			var x0 := floori(minf(a.x, b.x) / cell)
			var x1 := floori(maxf(a.x, b.x) / cell)
			var z0 := floori(minf(a.y, b.y) / cell)
			var z1 := floori(maxf(a.y, b.y) / cell)
			for gx in range(x0, x1 + 1):
				for gz in range(z0, z1 + 1):
					var key := Vector2i(gx, gz)
					if not grid.has(key):
						grid[key] = []
					grid[key].append(Vector2i(ri, i))
	var node_pts := []
	for n in m["nodes"]:
		node_pts.append(Vector2(n["x"], n["z"]))
	for key in grid:
		var list: Array = grid[key]
		for u in list.size():
			for v in range(u + 1, list.size()):
				var A: Vector2i = list[u]
				var B: Vector2i = list[v]
				if A.x == B.x and absi(A.y - B.y) < 4:
					continue
				var da: PackedVector2Array = polys[A.x][0]
				var db: PackedVector2Array = polys[B.x][0]
				var hit = Geometry2D.segment_intersects_segment(da[A.y], da[A.y + 1], db[B.y], db[B.y + 1])
				if hit == null:
					continue
				var p: Vector2 = hit
				var near_node := false
				for np: Vector2 in node_pts:
					if np.distance_to(p) < 12.0:
						near_node = true
						break
				if near_node:
					continue
				# not at the very ends of a road (those are joins, not crossings)
				var ra: PackedVector2Array = da
				var rb: PackedVector2Array = db
				if p.distance_to(ra[0]) < 8.0 or p.distance_to(ra[ra.size() - 1]) < 8.0 or p.distance_to(rb[0]) < 8.0 or p.distance_to(rb[rb.size() - 1]) < 8.0:
					continue
				var ka: int = (polys[A.x][1] as PackedInt32Array)[A.y]
				var kb: int = (polys[B.x][1] as PackedInt32Array)[B.y]
				if A.x == B.x and ka == kb:
					continue
				return {"p": p, "ri": A.x, "ki": ka, "rj": B.x, "kj": kb}
	return {}


## What a click at p would attach to: ["node", id] / ["road", road index] / [].
static func snap_target(m: Dictionary, p: Vector2, exclude_road: int = -1) -> Array:
	var best_n := -1
	var bd := SNAP_NODE
	for n in m["nodes"]:
		var d := Vector2(n["x"], n["z"]).distance_to(p)
		if d < bd:
			bd = d
			best_n = int(n["id"])
	if best_n >= 0:
		return ["node", best_n]
	var best_r := -1
	var br := SNAP_ROAD
	var roads: Array = m["roads"]
	for ri in roads.size():
		if ri == exclude_road:
			continue
		var s := road_spline(m, ri, 4.0)
		for q in s:
			var d := q.distance_to(p)
			if d < br:
				br = d
				best_r = ri
	if best_r >= 0:
		return ["road", best_r]
	return []
