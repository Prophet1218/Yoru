@tool
extends RefCounted
## Builds the playable island from world/map.json: a flat island (land at height 0, a
## gently sloping beach and sea floor), all roads at height 0, and every place where
## roads cross turned into a junction. Writes world/terrain.bin, world/beach.bin and
## world/world.json. Runs from the map editor's "Világ generálása" button and in CI
## (tools/bake_world.gd).

const RoadNet := preload("res://scripts/roadnet.gd")

const X0 := -1900.0
const Z0 := -2600.0
const STEP := 8.0
const NX := 538
const NZ := 476
const ZONE := Rect2(-300.0, -170.0, 1120.0, 1e6) # city/loop zone (x0, z0, w, open to the south)
const SEA_Z := 470.0
const VOLCANO := [650.0, -1350.0, 0.0, 400.0]
const ROAD_Y := 0.0
const INF_F := 1e20


static func bake(m_in: Dictionary, out_dir: String = "res://world") -> Dictionary:
	var msgs := PackedStringArray()
	var t0 := Time.get_ticks_msec()
	var m := m_in.duplicate(true)
	var crossings := RoadNet.resolve_crossings(m)
	if crossings > 0:
		msgs.append("útkereszteződésből kereszteződés: %d" % crossings)
	var roads: Array = m["roads"]
	var splines: Array = []
	for ri in roads.size():
		splines.append(RoadNet.road_spline(m, ri))
	var radius := {}
	for n in m["nodes"]:
		radius[int(n["id"])] = RoadNet.junction_radius(m, int(n["id"]), splines)
	# --- land / sea from the painted map; roads always stand on land
	var N := NX * NZ
	var land := PackedByteArray()
	land.resize(N)
	var inside := PackedByteArray()
	inside.resize(N)
	var gh: PackedFloat32Array = m["h"]
	for iz in NZ:
		var z := Z0 + iz * STEP
		for ix in NX:
			var x := X0 + ix * STEP
			var i := iz * NX + ix
			var ins := _inside(x, z)
			inside[i] = 1 if ins else 0
			var hv := _sample(gh, m["nx"], m["nz"], m["x0"], m["z0"], m["step"], x, z)
			# the city/loop zone and a band around it are always land (no channels at its edge)
			var near_zone := zone_weight(x, z) < 0.3 and z < SEA_Z
			land[i] = 1 if (hv > 0.5 or (ins and z < SEA_Z) or near_zone) else 0
	var road_mask := PackedByteArray()
	road_mask.resize(N)
	for s: PackedVector2Array in splines:
		for p in s:
			var ix := clampi(roundi((p.x - X0) / STEP), 0, NX - 1)
			var iz := clampi(roundi((p.y - Z0) / STEP), 0, NZ - 1)
			road_mask[iz * NX + ix] = 1
	var droad: PackedFloat32Array = _edt(road_mask)[0]
	for i in N:
		if droad[i] < 36.0:
			land[i] = 1
	# --- heights: land flat at 0, beach dipping to the waterline, sea floor deepening
	var sea := PackedByteArray()
	sea.resize(N)
	for i in N:
		sea[i] = 1 - land[i]
	var d_to_sea: PackedFloat32Array = _edt(sea)[0]
	var d_to_land: PackedFloat32Array = _edt(land)[0]
	var h := PackedFloat32Array()
	h.resize(N)
	var beach := PackedByteArray()
	beach.resize(N)
	for i in N:
		if land[i] == 1:
			var near_road := droad[i] < 30.0
			var dip := 0.0 if (near_road or inside[i] == 1) else -0.25 * (1.0 - _smoothstep(0.0, 20.0, d_to_sea[i]))
			h[i] = ROAD_Y + dip
			if inside[i] == 0:
				beach[i] = int(clampf(1.0 - _smoothstep(12.0, 30.0, d_to_sea[i]), 0.0, 1.0) * 255.0)
		else:
			h[i] = -1.0 - 19.0 * clampf(d_to_land[i] / 120.0, 0.0, 1.0)
	msgs.append("terep: %d ms" % (Time.get_ticks_msec() - t0))
	# --- check: no road may run into the sea
	var errors := 0
	for ri in roads.size():
		var s: PackedVector2Array = splines[ri]
		var wet := 0
		for p in s:
			if _bilinear(h, p.x, p.y) < -0.5:
				wet += 1
		if wet > 0:
			msgs.append("HIBA: %s %d ponton tengerben" % [roads[ri]["name"], wet])
			errors += 1
	# --- write
	var info := {"x0": X0, "z0": Z0, "step": STEP, "nx": NX, "nz": NZ, "volcano": VOLCANO, "roads": [], "nodes": []}
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var t: Dictionary = RoadNet.TYPES.get(r["type"], RoadNet.TYPES["parti"])
		var flat := []
		for p: Vector2 in splines[ri]:
			flat.append(snappedf(p.x, 0.01))
			flat.append(ROAD_Y)
			flat.append(snappedf(p.y, 0.01))
		info["roads"].append({
			"name": r["name"], "type": r["type"], "mode": t["mode"], "width": t["width"], "rails": t["rails"],
			"lamps": t["lamps"], "a": r["a"], "b": r["b"], "pts": flat, "bridges": [],
		})
	for n in m["nodes"]:
		var nid := int(n["id"])
		info["nodes"].append({"id": nid, "x": n["x"], "y": ROAD_Y, "z": n["z"], "r": snappedf(radius[nid], 0.01)})
	var f := FileAccess.open(out_dir + "/terrain.bin", FileAccess.WRITE)
	f.store_buffer(h.to_byte_array())
	f.close()
	f = FileAccess.open(out_dir + "/beach.bin", FileAccess.WRITE)
	f.store_buffer(beach)
	f.close()
	f = FileAccess.open(out_dir + "/world.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(info, "", false))
	f.close()
	msgs.append("%d út, %d kereszteződés" % [roads.size(), m["nodes"].size()])
	msgs.append("kész: %d ms" % (Time.get_ticks_msec() - t0))
	return {"ok": errors == 0, "errors": errors, "log": msgs, "map": m, "crossings": crossings}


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


## Exact Euclidean distance transform (Felzenszwalb) of a mask: returns
## [distance in metres, index of the nearest set cell (or -1)].
static func _edt(mask: PackedByteArray) -> Array:
	var N := NX * NZ
	var d1 := PackedFloat32Array()
	d1.resize(N)
	var c1 := PackedInt32Array()
	c1.resize(N)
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
