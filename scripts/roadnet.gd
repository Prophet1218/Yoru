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
}
const TYPE_ORDER := ["autopalya", "hegyi", "parti"]

const SAMPLE_STEP := 2.0
const SNAP_NODE := 26.0   # clicking this close to a junction connects to it
const SNAP_ROAD := 18.0   # clicking this close to a road makes a new junction on it
const MAX_RADIUS := 40.0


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
# Splines (same curve as the old offline generator)

static func catmull(points: Array, closed: bool = false, step: float = SAMPLE_STEP) -> PackedVector2Array:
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
		var p0: Vector2 = points[(i - 1 + n) % n] if (closed or i > 0) else points[0]
		var p1: Vector2 = points[i]
		var p2: Vector2 = points[(i + 1) % n]
		var p3: Vector2 = points[(i + 2) % n] if (closed or i + 2 < n) else points[n - 1]
		for k in 24:
			var t := k / 24.0
			var t2 := t * t
			var t3 := t2 * t
			dense.append(0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3))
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


static func road_spline(r: Dictionary) -> PackedVector2Array:
	return catmull(r["pts"], false, SAMPLE_STEP)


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
	for arm in arms:
		var r: Dictionary = m["roads"][arm[0]]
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
	return clampf(t, hw_max + 2.0, MAX_RADIUS)


# ---------------------------------------------------------------------------
# Editing

## Nearest point on a road's curve: [distance, point, control segment index].
static func nearest_on_road(r: Dictionary, p: Vector2) -> Array:
	var pts: Array = r["pts"]
	var n := pts.size()
	var best := [INF, Vector2.ZERO, 0]
	for i in n - 1:
		var p0: Vector2 = pts[i - 1] if i > 0 else pts[0]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[i + 2] if i + 2 < n else pts[n - 1]
		var prev := p1
		for k in range(1, 25):
			var t := k / 24.0
			var t2 := t * t
			var t3 := t2 * t
			var q: Vector2 = 0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)
			var c := Geometry2D.get_closest_point_to_segment(p, prev, q)
			var d := c.distance_to(p)
			if d < best[0]:
				best = [d, c, i]
			prev = q
	return best


## Splits road ri at point p (on or near it) with a new junction. Returns the node id.
static func split_road(m: Dictionary, ri: int, p: Vector2) -> int:
	var r: Dictionary = m["roads"][ri]
	var near := nearest_on_road(r, p)
	var q: Vector2 = near[1]
	var k: int = near[2]
	var pts: Array = r["pts"]
	var nid := next_id(m["nodes"])
	m["nodes"].append({"id": nid, "x": q.x, "z": q.y, "r": 0.0})
	var first: Array[Vector2] = []
	for i in k + 1:
		first.append(pts[i])
	if first[first.size() - 1].distance_to(q) > 4.0:
		first.append(q)
	else:
		first[first.size() - 1] = q
	var second: Array[Vector2] = [q]
	for i in range(k + 1, pts.size()):
		if i == k + 1 and (pts[i] as Vector2).distance_to(q) <= 4.0 and i < pts.size() - 1:
			continue
		second.append(pts[i])
	if first.size() < 2:
		first.insert(0, pts[0])
	if second.size() < 2:
		second.append(pts[pts.size() - 1])
	var old_b := int(r["b"])
	r["pts"] = first
	r["b"] = nid
	var r2 := {"id": next_id(m["roads"]), "name": r["name"], "type": r["type"], "a": nid, "b": old_b, "pts": second}
	m["roads"].insert(ri + 1, r2)
	return nid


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
		var s := road_spline(roads[ri])
		for q in s:
			var d := q.distance_to(p)
			if d < br:
				br = d
				best_r = ri
	if best_r >= 0:
		return ["road", best_r]
	return []
