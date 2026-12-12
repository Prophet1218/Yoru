@tool
extends RefCounted
## Builds the playable island from world/map.json: terrain heightmap (world/terrain.bin),
## beach mask (world/beach.bin) and the road layout with heights (world/world.json).
## Runs from the map editor's "Világ generálása" button and in CI (tools/bake_world.gd).
##
## Junctions: every road attached to a junction runs level with it for LANDING metres
## beyond the junction circle, so a junction is always one flat surface. check_junctions()
## measures that and the build fails if any step is above JUNCTION_TOL.

const RoadNet := preload("res://scripts/roadnet.gd")

const X0 := -1900.0
const Z0 := -2600.0
const STEP := 8.0
const NX := 538
const NZ := 476
const ZONE := Rect2(-300.0, -170.0, 1120.0, 1e6) # flat city/loop zone (x0, z0, w, open to the south)
const SEA_Z := 470.0
const VOLCANO := [650.0, -1350.0, 260.0, 400.0]
const LANDING := 20.0
const JUNCTION_TOL := 0.15
const CLEARANCE := 7.5
const INF_F := 1e20


static func bake(m: Dictionary, out_dir: String = "res://world") -> Dictionary:
	var msgs := PackedStringArray()
	var t0 := Time.get_ticks_msec()
	var roads: Array = m["roads"]
	# --- road curves and junctions
	var splines: Array = []
	for ri in roads.size():
		splines.append(RoadNet.road_spline(m, ri))
	var nodes: Array = m["nodes"]
	var radius := {}
	for n in nodes:
		radius[int(n["id"])] = RoadNet.junction_radius(m, int(n["id"]), splines)
	# --- base terrain (8 m grid) from the painted 16 m heights
	var N := NX * NZ
	var hb := PackedFloat32Array()
	hb.resize(N)
	var fz := PackedFloat32Array()
	fz.resize(N)
	var inside := PackedByteArray()
	inside.resize(N)
	var gh: PackedFloat32Array = m["h"]
	var gx0: float = m["x0"]
	var gz0: float = m["z0"]
	var gstep: float = m["step"]
	var gnx: int = m["nx"]
	var gnz: int = m["nz"]
	for iz in NZ:
		var z := Z0 + iz * STEP
		for ix in NX:
			var x := X0 + ix * STEP
			var i := iz * NX + ix
			hb[i] = _sample(gh, gnx, gnz, gx0, gz0, gstep, x, z)
			var w := zone_weight(x, z)
			fz[i] = w
			inside[i] = 1 if _inside(x, z) else 0
	# roads always stand on land
	var rdist := _road_raster_distance(splines)
	for i in N:
		if rdist[i] < 40.0:
			hb[i] = maxf(hb[i], (1.5 - maxf(rdist[i] - 20.0, 0.0) * 0.2) * clampf(fz[i] * 3.0, 0.0, 1.0))
	for iz in NZ:
		if Z0 + iz * STEP < SEA_Z:
			for ix in NX:
				if inside[iz * NX + ix] == 1:
					hb[iz * NX + ix] = 0.0
	var hl := _gauss(hb, 3.0)
	var hf := PackedFloat32Array()
	hf.resize(N)
	for iz in NZ:
		var z := Z0 + iz * STEP
		for ix in NX:
			var i := iz * NX + ix
			var x := X0 + ix * STEP
			var city_sea := inside[i] == 1 and z < SEA_Z
			if city_sea:
				hl[i] = 0.0
			var h := hb[i]
			if h > 0.5 and not city_sea:
				var detail := (fbm(x, z, 240.0, 3, 41) - 0.5) * clampf(h / 50.0, 0.0, 1.0) * 12.0 \
					+ (fbm(x, z, 70.0, 2, 43) - 0.5) * clampf(h / 30.0, 0.0, 1.0) * 3.0
				hf[i] = h + detail * fz[i]
			else:
				hf[i] = h
	msgs.append("terep: %d ms" % (Time.get_ticks_msec() - t0))
	# --- junction heights: average of the joining roads' own (smoothed, unconstrained)
	# heights at the junction, so a junction sits where its roads naturally are
	var node_sum := {}
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var free := _free_profile(splines[ri], hl, r)
		for end in 2:
			var nid := int(r["a"]) if end == 0 else int(r["b"])
			if nid < 0:
				continue
			var v: float = free[0] if end == 0 else free[free.size() - 1]
			var acc: Vector2 = node_sum.get(nid, Vector2.ZERO)
			node_sum[nid] = acc + Vector2(v, 1.0)
	var node_y := {}
	for n in nodes:
		var nid := int(n["id"])
		var x: float = n["x"]
		var z: float = n["z"]
		var zf := clampf(zone_weight(x, z) * 3.0, 0.0, 1.0)
		var y := _bilinear(hl, x, z) * zf
		if node_sum.has(nid):
			var acc: Vector2 = node_sum[nid]
			y = acc.x / acc.y
		if zf >= 1.0:
			y = maxf(y, 1.2)
		node_y[nid] = y
	# Junction heights must be reachable from each other within the roads' grade limit:
	# where two junctions are too far apart in height for the road between them, both
	# move towards each other (free road ends act as fixed anchors).
	var links := []
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var s2: PackedVector2Array = splines[ri]
		var t: Dictionary = RoadNet.TYPES.get(r["type"], RoadNet.TYPES["parti"])
		var gm := 0.11 if int(t["mode"]) == 0 else 0.07
		var length := maxf(s2.size() - 1, 1) * RoadNet.SAMPLE_STEP
		var a := int(r["a"])
		var b := int(r["b"])
		var la := float(radius.get(a, 0.0)) + LANDING if a >= 0 else 0.0
		var lb := float(radius.get(b, 0.0)) + LANDING if b >= 0 else 0.0
		var allowed := gm * maxf(length - la - lb, 0.0) * 0.85
		var free := _free_profile(s2, hl, r)
		links.append([a, b, allowed, free[0], free[free.size() - 1]])
	for _it in 80:
		var moved := 0.0
		for l in links:
			var a: int = l[0]
			var b: int = l[1]
			if a < 0 and b < 0:
				continue
			var ya: float = node_y[a] if a >= 0 else l[3]
			var yb: float = node_y[b] if b >= 0 else l[4]
			var diff := ya - yb
			var excess := absf(diff) - float(l[2])
			if excess <= 0.0:
				continue
			var sg := signf(diff)
			if a >= 0 and b >= 0:
				node_y[a] = ya - sg * excess * 0.5
				node_y[b] = yb + sg * excess * 0.5
			elif a >= 0:
				node_y[a] = ya - sg * excess
			else:
				node_y[b] = yb + sg * excess
			moved += excess
		if moved < 0.01:
			break
	# --- road heights
	var out_roads: Array = []
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var s2: PackedVector2Array = splines[ri]
		var t: Dictionary = RoadNet.TYPES.get(r["type"], RoadNet.TYPES["parti"])
		var n := s2.size()
		var y := PackedFloat32Array()
		y.resize(n)
		var zfs := PackedFloat32Array()
		zfs.resize(n)
		for i in n:
			y[i] = _bilinear(hl, s2[i].x, s2[i].y)
			zfs[i] = clampf(zone_weight(s2[i].x, s2[i].y) * 3.0, 0.0, 1.0)
		y = _box_smooth(y, 15)
		for i in n:
			y[i] *= zfs[i]
		var fixed := {}
		for end in 2:
			var nid := int(r["a"]) if end == 0 else int(r["b"])
			if nid < 0 or not node_y.has(nid):
				continue
			var np := RoadNet.node_pos(m, nid)
			var reach: float = radius[nid] + LANDING
			var i := 0 if end == 0 else n - 1
			var stepi := 1 if end == 0 else -1
			while i >= 0 and i < n and s2[i].distance_to(np) <= reach:
				fixed[i] = node_y[nid]
				i += stepi
			fixed[0 if end == 0 else n - 1] = node_y[nid]
		var g := (0.11 if int(t["mode"]) == 0 else 0.07) * RoadNet.SAMPLE_STEP
		for _k in 3:
			for i in fixed:
				y[i] = fixed[i]
			_grade(y, fixed, g)
		for i in fixed:
			y[i] = fixed[i]
		if not fixed.is_empty():
			for _k in 6:
				var ys := y.duplicate()
				for i in range(1, n - 1):
					if not fixed.has(i):
						ys[i] = (y[i - 1] + y[i] * 2.0 + y[i + 1]) * 0.25
				y = ys
			_grade(y, fixed, g)
		for i in n:
			if zfs[i] >= 1.0 and not fixed.has(i):
				y[i] = maxf(y[i], 1.2)
		var s3 := PackedVector3Array()
		s3.resize(n)
		for i in n:
			s3[i] = Vector3(s2[i].x, y[i], s2[i].y)
		out_roads.append({"r": r, "t": t, "s": s3, "fixed": fixed, "glim": g / RoadNet.SAMPLE_STEP, "bridges": []})
	_bridges(out_roads, msgs)
	for o in out_roads:
		var s: PackedVector3Array = o["s"]
		var worst := 0.0
		for i in range(1, s.size()):
			worst = maxf(worst, absf(s[i].y - s[i - 1].y) / maxf(Vector2(s[i].x - s[i - 1].x, s[i].z - s[i - 1].z).length(), 0.5))
		if worst > float(o["glim"]) * 1.6:
			msgs.append("meredek: %s %.0f%%" % [o["r"]["name"], worst * 100.0])
	msgs.append("utak: %d ms" % (Time.get_ticks_msec() - t0))
	# --- stamp roads into the terrain (cut and fill)
	var road_h := PackedFloat32Array()
	road_h.resize(N)
	road_h.fill(INF_F)
	var road_w := PackedFloat32Array()
	road_w.resize(N)
	var is_road := PackedByteArray()
	is_road.resize(N)
	for o in out_roads:
		var s: PackedVector3Array = o["s"]
		var hw := float(o["t"]["width"]) * 0.5
		var skip := PackedByteArray()
		skip.resize(s.size())
		for b in o["bridges"]:
			for i in range(b[0], b[1] + 1):
				skip[i] = 1
		for i in s.size():
			if skip[i] == 1:
				continue
			var ix := roundi((s[i].x - X0) / STEP)
			var iz := roundi((s[i].z - Z0) / STEP)
			if ix < 0 or ix >= NX or iz < 0 or iz >= NZ:
				continue
			var c := iz * NX + ix
			road_h[c] = minf(road_h[c], s[i].y)
			road_w[c] = maxf(road_w[c], hw)
			is_road[c] = 1
	for n in nodes:
		var nid := int(n["id"])
		var rr: float = radius[nid]
		var cx := roundi((float(n["x"]) - X0) / STEP)
		var cz := roundi((float(n["z"]) - Z0) / STEP)
		var k := int(ceil(rr / STEP))
		for dz in range(-k, k + 1):
			for dx in range(-k, k + 1):
				var ix := cx + dx
				var iz := cz + dz
				if ix < 0 or ix >= NX or iz < 0 or iz >= NZ:
					continue
				if Vector2(dx, dz).length() * STEP > rr:
					continue
				var c := iz * NX + ix
				road_h[c] = node_y[nid]
				road_w[c] = maxf(road_w[c], 4.0)
				is_road[c] = 1
	# lowest road height around each road cell (ground never above the road)
	var rmin := road_h.duplicate()
	for iz in NZ:
		for ix in NX:
			var c := iz * NX + ix
			if is_road[c] == 0:
				continue
			var v := road_h[c]
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var jx := ix + dx
					var jz := iz + dz
					if jx >= 0 and jx < NX and jz >= 0 and jz < NZ:
						v = minf(v, road_h[jz * NX + jx])
			rmin[c] = v
	var edt := _edt(is_road)
	var dist: PackedFloat32Array = edt[0]
	var src: PackedInt32Array = edt[1]
	var hc := PackedFloat32Array()
	hc.resize(N)
	var rh := PackedFloat32Array()
	rh.resize(N)
	var hwc := PackedFloat32Array()
	hwc.resize(N)
	for i in N:
		if src[i] < 0:
			hc[i] = hf[i]
			rh[i] = INF_F
			continue
		rh[i] = rmin[src[i]]
		hwc[i] = road_w[src[i]]
		var dd := maxf(dist[i] - hwc[i] - 6.0, 0.0)
		hc[i] = clampf(hf[i], rh[i] - 0.35 - 0.5 * dd, rh[i] - 0.35 + 0.5 * dd)
	var hs := _gauss(hc, 1.2)
	var h := PackedFloat32Array()
	h.resize(N)
	for i in N:
		var has_road := rh[i] < INF_F * 0.5
		var v := hc[i]
		var on_rd := has_road and dist[i] <= hwc[i] + 11.5
		if has_road and dist[i] < hwc[i] + 60.0:
			v = hs[i]
		if on_rd:
			v = minf(v, rh[i] - 0.3)
			if dist[i] <= hwc[i] + 2.0:
				v = rh[i] - 0.35
		var zw := _smoothstep(0.0, 0.15, fz[i])
		var out := hf[i] * (1.0 - zw) + v * zw
		if on_rd and fz[i] > 0.0:
			out = minf(out, rh[i] - 0.3)
		h[i] = out
	msgs.append("bevágások: %d ms" % (Time.get_ticks_msec() - t0))
	# --- beach mask
	var sea := PackedByteArray()
	sea.resize(N)
	for i in N:
		sea[i] = 1 if h[i] < -0.3 else 0
	var dsea: PackedFloat32Array = _edt(sea)[0]
	var beach := PackedByteArray()
	beach.resize(N)
	for i in N:
		var b := (1.0 - _smoothstep(12.0, 30.0, dsea[i])) * (1.0 - _smoothstep(3.0, 5.0, h[i]))
		if sea[i] == 1 or inside[i] == 1:
			b = 0.0
		beach[i] = int(clampf(b, 0.0, 1.0) * 255.0)
	# --- check and write
	var errors := check_junctions(m, out_roads, node_y, radius, msgs)
	var info := {"x0": X0, "z0": Z0, "step": STEP, "nx": NX, "nz": NZ, "volcano": VOLCANO, "roads": [], "nodes": []}
	for o in out_roads:
		var r: Dictionary = o["r"]
		var t: Dictionary = o["t"]
		var flat := []
		for p: Vector3 in o["s"]:
			flat.append(snappedf(p.x, 0.01))
			flat.append(snappedf(p.y, 0.01))
			flat.append(snappedf(p.z, 0.01))
		info["roads"].append({
			"name": r["name"], "type": r["type"], "mode": t["mode"], "width": t["width"], "rails": t["rails"],
			"lamps": t["lamps"], "a": r["a"], "b": r["b"], "pts": flat, "bridges": o["bridges"],
		})
	for n in nodes:
		var nid := int(n["id"])
		info["nodes"].append({"id": nid, "x": n["x"], "y": snappedf(node_y[nid], 0.01), "z": n["z"], "r": snappedf(radius[nid], 0.01)})
	var f := FileAccess.open(out_dir + "/terrain.bin", FileAccess.WRITE)
	f.store_buffer(h.to_byte_array())
	f.close()
	f = FileAccess.open(out_dir + "/beach.bin", FileAccess.WRITE)
	f.store_buffer(beach)
	f.close()
	f = FileAccess.open(out_dir + "/world.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(info, "", false))
	f.close()
	msgs.append("kész: %d ms" % (Time.get_ticks_msec() - t0))
	return {"ok": errors == 0, "errors": errors, "log": msgs}


## Every road at a junction must be level with it out to the junction circle + 8 m.
## A road's height profile without junction constraints (terrain, smoothed, grade-limited).
static func _free_profile(s2: PackedVector2Array, hl: PackedFloat32Array, r: Dictionary) -> PackedFloat32Array:
	var t: Dictionary = RoadNet.TYPES.get(r["type"], RoadNet.TYPES["parti"])
	var n := s2.size()
	var y := PackedFloat32Array()
	y.resize(n)
	for i in n:
		y[i] = _bilinear(hl, s2[i].x, s2[i].y)
	y = _box_smooth(y, 15)
	for i in n:
		y[i] *= clampf(zone_weight(s2[i].x, s2[i].y) * 3.0, 0.0, 1.0)
	var g := (0.11 if int(t["mode"]) == 0 else 0.07) * RoadNet.SAMPLE_STEP
	_grade(y, {}, g)
	return y


static func check_junctions(m: Dictionary, out_roads: Array, node_y: Dictionary, radius: Dictionary, msgs: PackedStringArray) -> int:
	var bad := 0
	for o in out_roads:
		var r: Dictionary = o["r"]
		var s: PackedVector3Array = o["s"]
		for end in 2:
			var nid := int(r["a"]) if end == 0 else int(r["b"])
			if nid < 0 or not node_y.has(nid):
				continue
			var np := RoadNet.node_pos(m, nid)
			var worst := 0.0
			var i := 0 if end == 0 else s.size() - 1
			var stepi := 1 if end == 0 else -1
			while i >= 0 and i < s.size() and Vector2(s[i].x, s[i].z).distance_to(np) <= float(radius[nid]) + 8.0:
				worst = maxf(worst, absf(s[i].y - float(node_y[nid])))
				i += stepi
			var ok := worst <= JUNCTION_TOL
			if not ok:
				bad += 1
			msgs.append("kereszteződés %d – %s (%s): lépcső %.2f m %s" % [nid, r["name"], "eleje" if end == 0 else "vége", worst, "ok" if ok else "HIBA"])
	return bad


# ---------------------------------------------------------------------------
# Bridges: two roads (or one with itself) crossing away from their ends

static func _bridges(out_roads: Array, msgs: PackedStringArray) -> void:
	var cell := 3.0
	var grid := {}
	for ri in out_roads.size():
		var s: PackedVector3Array = out_roads[ri]["s"]
		for i in s.size():
			var key := Vector2i(floori(s[i].x / cell), floori(s[i].z / cell))
			if not grid.has(key):
				grid[key] = []
			grid[key].append(Vector2i(ri, i))
	var cand := []
	for ri in out_roads.size():
		var s: PackedVector3Array = out_roads[ri]["s"]
		var na := s.size()
		for i in na:
			if mini(i, na - 1 - i) < 15:
				continue
			var p := Vector2(s[i].x, s[i].z)
			var key := Vector2i(floori(p.x / cell), floori(p.y / cell))
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					for e: Vector2i in grid.get(key + Vector2i(dx, dz), []):
						if e.x < ri or (e.x == ri and e.y <= i):
							continue
						if e.x == ri and absi(e.y - i) < 60:
							continue
						var so: PackedVector3Array = out_roads[e.x]["s"]
						if mini(e.y, so.size() - 1 - e.y) < 15:
							continue
						var d := p.distance_to(Vector2(so[e.y].x, so[e.y].z))
						if d < 2.6:
							cand.append([d, ri, i, e.x, e.y])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	var found := []
	for c in cand:
		var s: PackedVector3Array = out_roads[c[1]]["s"]
		var p := Vector2(s[c[2]].x, s[c[2]].z)
		var dup := false
		for f in found:
			if p.distance_to(f[5]) < 60.0:
				dup = true
				break
		if not dup:
			found.append([c[0], c[1], c[2], c[3], c[4], p])
	for f in found:
		var A: Dictionary = out_roads[f[1]]
		var B: Dictionary = out_roads[f[3]]
		var ia: int = f[2]
		var ib: int = f[4]
		var ya: float = (A["s"] as PackedVector3Array)[ia].y
		var yb: float = (B["s"] as PackedVector3Array)[ib].y
		var wa: float = A["t"]["width"]
		var wb: float = B["t"]["width"]
		var a_over := ya > yb + 0.5 or (absf(ya - yb) <= 0.5 and wa >= wb)
		var U := A if a_over else B
		var iu := ia if a_over else ib
		var L := B if a_over else A
		var il := ib if a_over else ia
		var li: int = f[3] if a_over else f[1]
		var su: PackedVector3Array = U["s"]
		var sl: PackedVector3Array = L["s"]
		var tu := _tan2(su, iu)
		var tl := _tan2(sl, il)
		var sn := maxf(absf(tu.x * tl.y - tu.y * tl.x), 0.4)
		var lw: float = L["t"]["width"]
		var half := (lw * 0.5 + 9.0) / sn
		var dy := su[iu].y - sl[il].y
		var need := maxf(CLEARANCE - dy, 0.0)
		var down := minf(need * 0.35, maxf(sl[il].y - 1.0, 0.0))
		var up := need - down
		_bump(U, iu, up, half)
		_bump(L, il, -down, lw * 0.5 + 6.0)
		var span := int(ceil(half / RoadNet.SAMPLE_STEP))
		U["bridges"].append([maxi(iu - span, 0), mini(iu + span, su.size() - 1), li])
		msgs.append("híd: %s a %s fölött (%.0f, %.0f), emelés %.1f m" % [U["r"]["name"], L["r"]["name"], su[iu].x, su[iu].z, up])


static func _tan2(s: PackedVector3Array, i: int) -> Vector2:
	var a := s[maxi(i - 3, 0)]
	var b := s[mini(i + 3, s.size() - 1)]
	return Vector2(b.x - a.x, b.z - a.z).normalized()


static func _bump(o: Dictionary, i: int, amount: float, plateau: float) -> void:
	if absf(amount) < 0.01:
		return
	var glim: float = o["glim"]
	var ramp := maxf(30.0, PI / 2.0 * absf(amount) / (0.7 * glim))
	var s: PackedVector3Array = o["s"]
	var fixed: Dictionary = o["fixed"]
	for k in s.size():
		if fixed.has(k):
			continue
		var d := absf(k - i) * RoadNet.SAMPLE_STEP
		var w := 0.0
		if d <= plateau:
			w = 1.0
		elif d < plateau + ramp:
			w = 0.5 * (1.0 + cos(PI * (d - plateau) / ramp))
		var p := s[k]
		p.y += amount * w
		s[k] = p
	o["s"] = s


# ---------------------------------------------------------------------------
# Grid helpers

static func zone_weight(x: float, z: float) -> float:
	if _inside(x, z):
		return 0.0
	var zx := maxf(maxf(ZONE.position.x - x, x - ZONE.end.x), 0.0)
	var zz := maxf(ZONE.position.y - z, 0.0)
	return _smoothstep(0.0, 320.0, sqrt(zx * zx + zz * zz))


static func _inside(x: float, z: float) -> bool:
	return x > ZONE.position.x and x < ZONE.end.x and z > ZONE.position.y


static func _smoothstep(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _sample(g: PackedFloat32Array, nx: int, nz: int, x0: float, z0: float, step: float, x: float, z: float) -> float:
	var fx := clampf((x - x0) / step, 0.0, nx - 1.001)
	var fzz := clampf((z - z0) / step, 0.0, nz - 1.001)
	var ix := int(fx)
	var iz := int(fzz)
	var tx := fx - ix
	var tz := fzz - iz
	var i := iz * nx + ix
	return (g[i] * (1.0 - tx) + g[i + 1] * tx) * (1.0 - tz) + (g[i + nx] * (1.0 - tx) + g[i + nx + 1] * tx) * tz


static func _bilinear(g: PackedFloat32Array, x: float, z: float) -> float:
	return _sample(g, NX, NZ, X0, Z0, STEP, x, z)


static func _box_smooth(y: PackedFloat32Array, k: int) -> PackedFloat32Array:
	var n := y.size()
	var out := PackedFloat32Array()
	out.resize(n)
	if n == 0:
		return out
	var acc := 0.0
	for j in range(-k, k + 1):
		acc += y[clampi(j, 0, n - 1)]
	for i in n:
		out[i] = acc / (2 * k + 1)
		acc += y[clampi(i + k + 1, 0, n - 1)] - y[clampi(i - k, 0, n - 1)]
	return out


static func _grade(y: PackedFloat32Array, fixed: Dictionary, g: float) -> void:
	var n := y.size()
	for i in range(1, n):
		if not fixed.has(i):
			y[i] = clampf(y[i], y[i - 1] - g, y[i - 1] + g)
	for i in range(n - 2, -1, -1):
		if not fixed.has(i):
			y[i] = clampf(y[i], y[i + 1] - g, y[i + 1] + g)


## Separable Gaussian blur of a grid (sigma in cells, edges clamped).
static func _gauss(src: PackedFloat32Array, sigma: float) -> PackedFloat32Array:
	var rad := int(ceil(sigma * 3.0))
	var ker := PackedFloat32Array()
	var tot := 0.0
	for k in range(-rad, rad + 1):
		var w := exp(-0.5 * (k * k) / (sigma * sigma))
		ker.append(w)
		tot += w
	for k in ker.size():
		ker[k] /= tot
	var tmp := PackedFloat32Array()
	tmp.resize(src.size())
	for iz in NZ:
		var row := iz * NX
		for ix in NX:
			var acc := 0.0
			for k in ker.size():
				acc += src[row + clampi(ix + k - rad, 0, NX - 1)] * ker[k]
			tmp[row + ix] = acc
	var out := PackedFloat32Array()
	out.resize(src.size())
	for iz in NZ:
		for ix in NX:
			var acc := 0.0
			for k in ker.size():
				acc += tmp[clampi(iz + k - rad, 0, NZ - 1) * NX + ix] * ker[k]
			out[iz * NX + ix] = acc
	return out


## Distance (m) from every cell to the nearest road centreline cell, capped (for the
## "roads stand on land" rule).
static func _road_raster_distance(splines: Array) -> PackedFloat32Array:
	var mask := PackedByteArray()
	mask.resize(NX * NZ)
	for s: PackedVector2Array in splines:
		for p in s:
			var ix := clampi(roundi((p.x - X0) / STEP), 0, NX - 1)
			var iz := clampi(roundi((p.y - Z0) / STEP), 0, NZ - 1)
			mask[iz * NX + ix] = 1
	return _edt(mask)[0]


## Exact Euclidean distance transform (Felzenszwalb) of a mask: returns
## [distance in metres, index of the nearest set cell (or -1)].
static func _edt(mask: PackedByteArray) -> Array:
	var N := NX * NZ
	var d1 := PackedFloat32Array()
	d1.resize(N)
	var c1 := PackedInt32Array()
	c1.resize(N)
	# rows
	var f := PackedFloat32Array()
	var v := PackedInt32Array()
	var zb := PackedFloat32Array()
	for iz in NZ:
		f.resize(NX)
		for ix in NX:
			f[ix] = 0.0 if mask[iz * NX + ix] == 1 else INF_F
		var res := _dt1d(f, NX, v, zb)
		var dd: PackedFloat32Array = res[0]
		var aa: PackedInt32Array = res[1]
		for ix in NX:
			d1[iz * NX + ix] = dd[ix]
			c1[iz * NX + ix] = aa[ix]
	# columns
	var dist := PackedFloat32Array()
	dist.resize(N)
	var src := PackedInt32Array()
	src.resize(N)
	for ix in NX:
		f.resize(NZ)
		for iz in NZ:
			f[iz] = d1[iz * NX + ix]
		var res := _dt1d(f, NZ, v, zb)
		var dd: PackedFloat32Array = res[0]
		var aa: PackedInt32Array = res[1]
		for iz in NZ:
			if dd[iz] >= INF_F * 0.5 or aa[iz] < 0:
				dist[iz * NX + ix] = INF_F
				src[iz * NX + ix] = -1
			else:
				dist[iz * NX + ix] = sqrt(dd[iz]) * STEP
				var row := aa[iz]
				src[iz * NX + ix] = row * NX + c1[row * NX + ix]
	return [dist, src]


static func _dt1d(f: PackedFloat32Array, n: int, v: PackedInt32Array, z: PackedFloat32Array) -> Array:
	var d := PackedFloat32Array()
	d.resize(n)
	var arg := PackedInt32Array()
	arg.resize(n)
	v.resize(n)
	z.resize(n + 1)
	var k := -1
	for q in n:
		if f[q] >= INF_F * 0.5:
			continue
		if k < 0:
			k = 0
			v[0] = q
			z[0] = -INF_F
			z[1] = INF_F
			continue
		var s := ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		while s <= z[k]:
			k -= 1
			if k < 0:
				break
			s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k])
		k += 1
		v[k] = q
		z[k] = s if k > 0 else -INF_F
		z[k + 1] = INF_F
	if k < 0:
		d.fill(INF_F)
		arg.fill(-1)
		return [d, arg]
	var j := 0
	for q in n:
		while z[j + 1] < q:
			j += 1
		var dq := float(q - v[j])
		d[q] = dq * dq + f[v[j]]
		arg[q] = v[j]
	return [d, arg]


# ---------------------------------------------------------------------------
# Value noise (same hash as the old generator)

static func _hash2(ix: int, iz: int, seed: int) -> float:
	var h := (ix * 374761393 + iz * 668265263 + seed * 1442695041) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


static func _vnoise(x: float, z: float, seed: int) -> float:
	var ix := floori(x)
	var iz := floori(z)
	var fx := x - ix
	var fzz := z - iz
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uz := fzz * fzz * (3.0 - 2.0 * fzz)
	var a := _hash2(ix, iz, seed)
	var b := _hash2(ix + 1, iz, seed)
	var c := _hash2(ix, iz + 1, seed)
	var d := _hash2(ix + 1, iz + 1, seed)
	return (a + (b - a) * ux) * (1.0 - uz) + (c + (d - c) * ux) * uz


static func fbm(x: float, z: float, period: float, octaves: int, seed: int) -> float:
	var s := 0.0
	var amp := 1.0
	var tot := 0.0
	var f := 1.0 / period
	for o in octaves:
		s += amp * _vnoise(x * f, z * f, seed + o * 17)
		tot += amp
		amp *= 0.5
		f *= 2.03
	return s / tot
