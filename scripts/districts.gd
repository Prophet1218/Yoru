extends RefCounted
## Builds everything around the city grid: the Wangan expressway loop, the
## touge mountain road, connector roads, the drift plaza, the port with water,
## cranes and a ship, the elevated railway, city walls with exits, forests,
## hills and distant scenery. Uses the batching helpers of city.gd.

const RoadShader := preload("res://shaders/road.gdshader")
const Kenney := preload("res://scripts/kenney.gd")
const WaterShader := preload("res://shaders/water.gdshader")

const VIA_Z := 120.0 # elevated railway runs along this line
const VIA_Y := 9.0 # rail level
const PLAZA := Rect2(-170.0, 130.0, 130.0, 120.0)
const SEAWALL_Z := 470.0
const PIER := Rect2(-120.0, 438.0, 260.0, 102.0)

const LOOP_PTS := [
	Vector2(0, 425), Vector2(180, 428), Vector2(360, 425), Vector2(540, 418), Vector2(700, 405),
	Vector2(745, 330), Vector2(750, 180), Vector2(745, 30), Vector2(700, -60), Vector2(560, -95),
	Vector2(360, -100), Vector2(180, -98), Vector2(0, -95), Vector2(-160, -90), Vector2(-225, -20),
	Vector2(-235, 180), Vector2(-228, 360), Vector2(-170, 418), Vector2(-80, 425),
]
const TOUGE_PTS := [
	Vector2(372, 60), Vector2(430, 60), Vector2(470, 40), Vector2(520, 0), Vector2(580, -20),
	Vector2(640, 10), Vector2(660, 60), Vector2(620, 95), Vector2(560, 90), Vector2(520, 120),
	Vector2(540, 165), Vector2(610, 160), Vector2(680, 190), Vector2(690, 250), Vector2(640, 280),
	Vector2(580, 250), Vector2(520, 250), Vector2(470, 280), Vector2(430, 300), Vector2(372, 300),
]
const GANTRY_TEXT := ["湾岸線 東京", "横浜 15km", "出口 1km", "首都高 C1", "大黒 PA", "羽田 空港", "峠 方面", "港 出口"]


static var _loop_s := PackedVector3Array()


## Roads first, so city buildings can avoid them.
static func build_roads(c) -> void:
	_loop_s = _loop(c)
	_touge(c)
	_island_roads(c)
	_connectors(c, _loop_s)


static func build_rest(c) -> void:
	_water(c)
	_plaza(c)
	_port(c)
	_viaduct(c)
	_scenery(c, _loop_s)
	_island_scenery(c)


# ===========================================================================
# Geometry helpers

## Catmull-Rom spline through 2D points (x, z), resampled every `step` metres.
static func spline(points: Array, closed: bool, step: float = 2.0) -> PackedVector3Array:
	var dense := PackedVector3Array()
	var n := points.size()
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
			var q := 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)
			dense.append(Vector3(q.x, 0.0, q.y))
	if not closed:
		var last: Vector2 = points[n - 1]
		dense.append(Vector3(last.x, 0.0, last.y))
	var out := PackedVector3Array()
	out.append(dense[0])
	var acc := 0.0
	for i in range(1, dense.size()):
		var a := dense[i - 1]
		var b := dense[i]
		var seg := a.distance_to(b)
		while acc + seg >= step and seg > 0.0001:
			var t := (step - acc) / seg
			a = a.lerp(b, t)
			seg = a.distance_to(b)
			out.append(a)
			acc = 0.0
		acc += seg
	return out


static func tangent(s: PackedVector3Array, i: int, closed: bool) -> Vector3:
	var n := s.size()
	var a := (i - 1 + n) % n if closed else maxi(i - 1, 0)
	var b := (i + 1) % n if closed else mini(i + 1, n - 1)
	var t := s[b] - s[a]
	t.y = 0.0
	return t.normalized()


static func left_of(t: Vector3) -> Vector3:
	return Vector3(t.z, 0.0, -t.x)


static func ribbon(c, s: PackedVector3Array, width: float, mode: int, closed: bool, y: float) -> void:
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
	for i in count:
		var j := (i + 1) % n
		var v0 := dist[i]
		var v1 := dist[j] if j > i else dist[i] + s[i].distance_to(s[j])
		var a := s[i] + lefts[i] * hw + Vector3(0, y, 0)
		var b := s[i] - lefts[i] * hw + Vector3(0, y, 0)
		var a2 := s[j] + lefts[j] * hw + Vector3(0, y, 0)
		var b2 := s[j] - lefts[j] * hw + Vector3(0, y, 0)
		var verts := [[a, Vector2(0, v0)], [b, Vector2(1, v0)], [b2, Vector2(1, v1)], [a, Vector2(0, v0)], [b2, Vector2(1, v1)], [a2, Vector2(0, v1)]]
		for v in verts:
			st.set_normal(Vector3.UP)
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("width", width)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(mi)
	c.register_road(s, hw)
	c.map_roads.append([s, width])


static func edge(s: PackedVector3Array, i: int, closed: bool, side: float, off: float) -> Vector3:
	return s[i] + left_of(tangent(s, i, closed)) * side * off


## Guard rails ("rail") or concrete barriers ("barrier") along both road edges.
static func barriers(c, s: PackedVector3Array, half_width: float, closed: bool, gaps: Array, key: String, every: int = 2) -> void:
	var n := s.size()
	for side: float in [-1.0, 1.0]:
		var i := 0
		var end := n if closed else n - 1
		while i < end:
			var j := (i + every) % n if closed else mini(i + every, n - 1)
			if j == i:
				break
			var a := edge(s, i, closed, side, half_width + 0.6)
			var b := edge(s, j, closed, side, half_width + 0.6)
			var mid := (a + b) * 0.5
			var skip := false
			for g in gaps:
				var gp: Vector2 = g[0]
				if Vector2(mid.x, mid.z).distance_to(gp) < float(g[1]):
					skip = true
			if not skip:
				var dv := b - a
				var length := dv.length()
				var yaw := atan2(dv.x, dv.z)
				if key == "rail":
					c.add_box("rail", mid + Vector3(0, 0.62, 0), Vector3(0.1, 0.32, length + 0.05), yaw)
					c.add_box("pole", a + Vector3(0, 0.4, 0), Vector3(0.12, 0.8, 0.12))
				else:
					c.add_box("barrier", mid + Vector3(0, 0.45, 0), Vector3(0.5, 0.9, length + 0.05), yaw)
				c.collide(mid + Vector3(0, 0.6, 0), Vector3(0.45, 1.2, length + 0.3), yaw)
			i += every


## The point where a connector coming from `from` meets the loop edge.
static func gap_toward(s: PackedVector3Array, half_width: float, from: Vector2, to: Vector2) -> Array:
	var best := 0
	var bd := INF
	for i in s.size():
		var d := Vector2(s[i].x, s[i].z).distance_squared_to(to)
		if d < bd:
			bd = d
			best = i
	var e1 := edge(s, best, true, 1.0, half_width + 0.6)
	var e2 := edge(s, best, true, -1.0, half_width + 0.6)
	var p1 := Vector2(e1.x, e1.z)
	var p2 := Vector2(e2.x, e2.z)
	return [p1 if p1.distance_to(from) < p2.distance_to(from) else p2, 10.5]


# ===========================================================================
# Wangan expressway loop

static func _loop(c) -> PackedVector3Array:
	var s := spline(LOOP_PTS, true, 2.0)
	ribbon(c, s, 24.0, 1, true, 0.03)
	c.loop_samples = s
	c.loop_width = 24.0
	var n := s.size()
	# Lamps in pairs on both sides, every 60 m (none where other roads join)
	var joins: Array[Vector2] = [Vector2(60, 426), Vector2(300, 426), Vector2(180, -99), Vector2(-233, 180), Vector2(0, 425)]
	if c.terrain != null:
		for r in c.terrain.roads:
			var rs: PackedVector3Array = r["s"]
			for q in [rs[0], rs[rs.size() - 1]]:
				if c.ZONE.has_point(Vector2(q.x, q.z)):
					joins.append(Vector2(q.x, q.z))
	for i in range(0, n, 30):
		var t := tangent(s, i, true)
		for side: float in [-1.0, 1.0]:
			var l := left_of(t) * side
			var base := s[i] + l * 13.6
			var blocked := false
			for jp in joins:
				if jp.distance_to(Vector2(base.x, base.z)) < 30.0:
					blocked = true
			if blocked:
				continue
			_tall_lamp(c, base, -l, "sodium", Color(1.0, 0.62, 0.28), 6.0, 22.0)
	# Overhead sign gantries
	var g := 0
	for i in range(60, n, 230):
		var t := tangent(s, i, true)
		var l := left_of(t)
		var yaw_beam := atan2(l.x, l.z)
		for side: float in [-1.0, 1.0]:
			var p := s[i] + l * side * 13.4
			c.add_box("pole", p + Vector3(0, 3.8, 0), Vector3(0.5, 7.6, 0.5))
			c.collide(p + Vector3(0, 1.0, 0), Vector3(0.7, 2.0, 0.7))
		c.add_box("pole", s[i] + Vector3(0, 7.5, 0), Vector3(0.4, 0.5, 27.5), yaw_beam)
		var face_yaw := atan2(-t.x, -t.z)
		for side: float in [-1.0, 1.0]:
			var bp := s[i] + l * side * 6.0 + Vector3(0, 8.6, 0)
			c.add_box("green_sign", bp, Vector3(9.0, 2.2, 0.2), face_yaw)
			var txt: String = GANTRY_TEXT[g % GANTRY_TEXT.size()]
			c.label(txt, bp - t * 0.15, face_yaw, Color(1, 1, 1), 0.016)
			g += 1
	return s


static func _tall_lamp(c, base: Vector3, toward: Vector3, mat: String, col: Color, energy: float, rng_m: float) -> void:
	var yaw := atan2(toward.x, toward.z)
	c.add_box("pole", base + Vector3(0, 4.5, 0), Vector3(0.25, 9.0, 0.25))
	c.add_box("pole", base + toward * 1.5 + Vector3(0, 8.9, 0), Vector3(0.14, 0.14, 3.0), yaw)
	var head := base + toward * 3.0 + Vector3(0, 8.8, 0)
	c.add_box(mat, head, Vector3(0.6, 0.16, 1.0), yaw)
	c.spot(head + Vector3(0, -0.2, 0), col, energy, rng_m, 65.0)
	c.collide(base + Vector3(0, 1.0, 0), Vector3(0.4, 2.0, 0.4))


# ===========================================================================
# Touge mountain road

static func _touge(c) -> void:
	var s := spline(TOUGE_PTS, false, 2.0)
	ribbon(c, s, 9.0, 0, false, 0.03)
	var n := s.size()
	barriers(c, s, 4.5, false, [], "rail", 2)
	# Delineator posts
	for i in range(4, n - 4, 8):
		for side: float in [-1.0, 1.0]:
			var p := edge(s, i, false, side, 5.6)
			c.add_box("vend2", p + Vector3(0, 0.5, 0), Vector3(0.12, 1.0, 0.12))
			c.add_box("reflector", p + Vector3(0, 0.95, 0), Vector3(0.14, 0.12, 0.14))
	# Chevron boards at the sharp bends
	var last_sign := -100
	for i in range(6, n - 6):
		if i - last_sign < 18:
			continue
		var t1 := tangent(s, i - 5, false)
		var t2 := tangent(s, i + 5, false)
		if t1.angle_to(t2) < 0.75:
			continue
		var curv := s[i + 5] + s[i - 5] - s[i] * 2.0
		curv.y = 0.0
		if curv.length() < 0.01:
			continue
		var outward := -curv.normalized()
		var p := s[i] + outward * 7.2
		var yaw := atan2(-outward.x, -outward.z)
		c.add_box("chev_board", p + Vector3(0, 1.4, 0), Vector3(3.4, 1.0, 0.12), yaw)
		c.add_box("pole", p + Vector3(0, 0.5, 0), Vector3(0.12, 1.0, 0.12))
		var turning_left := left_of(tangent(s, i, false)).dot(-outward) > 0.0
		c.label("<<<" if turning_left else ">>>", p + Vector3(0, 1.4, 0) - outward * 0.08, yaw, Color(1.0, 0.85, 0.1), 0.014)
		var lb := s[i] + outward * 9.0
		if not c.near_road(lb.x, lb.z, 0.3):
			_tall_lamp(c, lb, -outward, "lamp", Color(1.0, 0.72, 0.4), 5.0, 18.0)
		last_sign = i
	# Rocks along the road outside the rails
	for r in 160:
		var i: int = c._rng.randi_range(0, n - 1)
		var side := -1.0 if c._rng.randf() < 0.5 else 1.0
		var p := edge(s, i, false, side, c._rng.randf_range(7.5, 16.0))
		if c.near_road(p.x, p.z, 2.5):
			continue
		var sz: float = c._rng.randf_range(1.2, 4.0)
		c.add_box("rock", p + Vector3(0, sz * 0.35, 0), Vector3(sz, sz * 0.8, sz * c._rng.randf_range(0.7, 1.4)), c._rng.randf() * TAU)
	# Lookout spot with vending machines at the first hairpin
	var lp := Vector2(683, 58)
	c.add_box("lot", Vector3(lp.x, 0.008, lp.y), Vector3(10, 0.016, 14))
	c._vending(Vector3(lp.x + 3.0, 0.0, lp.y - 5.0), PI * 0.5)
	c._vending(Vector3(lp.x + 3.0, 0.0, lp.y - 3.8), PI * 0.5)
	c.label("峠 展望台", Vector3(lp.x + 4.5, 3.0, lp.y), PI * 0.5, Color(1.0, 0.8, 0.4), 0.012)


# ===========================================================================
# Connectors between areas

static func _connectors(c, loop: PackedVector3Array) -> void:
	var defs := [
		[Vector2(60, 372), Vector2(60, 426), true],
		[Vector2(300, 372), Vector2(300, 426), true],
		[Vector2(180, -12), Vector2(180, -99), true],
		[Vector2(-12, 180), Vector2(-40, 180), false],
		[Vector2(-170, 180), Vector2(-233, 180), true],
		[Vector2(0, 446), Vector2(0, 425), true],
	]
	var gaps := []
	for d in defs:
		var a: Vector2 = d[0]
		var b: Vector2 = d[1]
		var s := PackedVector3Array()
		var length := a.distance_to(b)
		var steps := int(ceil(length / 2.0))
		for k in steps + 1:
			var p := a.lerp(b, float(k) / steps)
			s.append(Vector3(p.x, 0.0, p.y))
		var e := s.size() - 1
		if _min_dist_full(loop, b) < 3.0:
			e = _trim_end(s, false, loop, 12.0)
			_mouth(c, s, e, false, loop, 12.0, 7.0)
		if e >= 1:
			ribbon(c, s.slice(0, e + 1), 14.0, 2, false, 0.03)
		if d[2]:
			gaps.append(gap_toward(loop, 12.0, a, b))
	# Island roads leave the loop through openings in its barriers
	if c.terrain != null:
		for r in c.terrain.roads:
			var rs: PackedVector3Array = r["s"]
			for end in 2:
				if int(r["a"] if end == 0 else r["b"]) >= 0:
					continue
				var a0 := Vector2(rs[0].x, rs[0].z) if end == 0 else Vector2(rs[rs.size() - 1].x, rs[rs.size() - 1].z)
				if not c.ZONE.has_point(a0) or _min_dist(loop, a0) > 20.0:
					continue
				var far := rs[mini(15, rs.size() - 1)] if end == 0 else rs[maxi(rs.size() - 16, 0)]
				var g := gap_toward(loop, 12.0, Vector2(far.x, far.z), a0)
				g[1] = float(r["width"]) * 0.5 + 2.5
				gaps.append(g)
	barriers(c, loop, 12.0, true, gaps, "barrier", 2)


# ===========================================================================
# Drift plaza

static func _plaza(c) -> void:
	var r := PLAZA
	var ctr := Vector3(r.position.x + r.size.x * 0.5, 0.0, r.position.y + r.size.y * 0.5)
	c.add_box("plaza", ctr + Vector3(0, 0.006, 0), Vector3(r.size.x, 0.012, r.size.y))
	# Painted circle + lines
	var circle := ctr + Vector3(0, 0, 8)
	for k in 72:
		var a := TAU * k / 72.0
		c.add_plane("mark", circle + Vector3(cos(a) * 20.0, 0.02, sin(a) * 20.0), Vector2(0.3, 1.2), -a)
	for k in 6:
		c.add_plane("mark", Vector3(r.position.x + 15.0 + k * 18.0, 0.02, r.position.y + 12.0), Vector2(8.0, 0.3))
	# Tyre walls with openings on the connectors (z = 180)
	var x0 := r.position.x
	var x1 := r.position.x + r.size.x
	var z0 := r.position.y
	var z1 := r.position.y + r.size.y
	_tyre_wall(c, Vector2(x0, z0), Vector2(x1, z0))
	_tyre_wall(c, Vector2(x0, z1), Vector2(x1, z1))
	_tyre_wall(c, Vector2(x0, z0), Vector2(x0, 172.0))
	_tyre_wall(c, Vector2(x0, 188.0), Vector2(x0, z1))
	_tyre_wall(c, Vector2(x1, z0), Vector2(x1, 172.0))
	_tyre_wall(c, Vector2(x1, 188.0), Vector2(x1, z1))
	# Light towers
	for corner in [Vector3(x0 + 4, 0, z0 + 4), Vector3(x1 - 4, 0, z0 + 4), Vector3(x0 + 4, 0, z1 - 4), Vector3(x1 - 4, 0, z1 - 4)]:
		var p: Vector3 = corner
		c.add_box("pole", p + Vector3(0, 9.0, 0), Vector3(0.6, 18.0, 0.6))
		c.add_box("lamp_cool", p + Vector3(0, 18.2, 0), Vector3(3.0, 0.6, 1.2))
		var dir := (ctr - p) + Vector3(0, -30.0, 0)
		c.spot(p + Vector3(0, 17.8, 0), Color(0.85, 0.9, 1.0), 9.0, 55.0, 50.0, dir)
		c.collide(p + Vector3(0, 1.0, 0), Vector3(0.8, 2.0, 0.8))
	# Big LED board + name
	var bp := Vector3(ctr.x, 0.0, z0 - 3.0)
	c.add_box("pole", bp + Vector3(-7.0, 3.5, 0), Vector3(0.4, 7.0, 0.4))
	c.add_box("pole", bp + Vector3(7.0, 3.5, 0), Vector3(0.4, 7.0, 0.4))
	c.add_box("sign_back", bp + Vector3(0, 9.5, 0), Vector3(17.0, 6.5, 0.3))
	c.add_led(0, bp + Vector3(0, 9.5, 0.2), Vector2(16.0, 6.0), 0.0, Color(1.0, 0.2, 0.6), Color(0.1, 0.9, 1.0))
	c.label("ドリフト広場", bp + Vector3(0, 5.3, 0.2), 0.0, Color(1.0, 0.85, 0.3), 0.022, true)
	# Cones: slalom, circle, gates
	var x := x0 + 20.0
	while x < x1 - 15.0:
		_cone(c, Vector3(x, 0.0, z0 + 22.0))
		x += 9.0
	for k in 14:
		var a := TAU * k / 14.0
		_cone(c, circle + Vector3(cos(a) * 9.0, 0.0, sin(a) * 9.0))
	for k in 4:
		_cone(c, Vector3(x1 - 25.0, 0.0, z1 - 30.0 + k * 3.0))
		_cone(c, Vector3(x1 - 14.0, 0.0, z1 - 30.0 + k * 3.0))
	# Kickers (jump ramps) and a wave section
	for k in 2:
		var rp := Vector3(x0 + 30.0 + k * 50.0, 0.0, z1 - 20.0)
		_ramp(c, rp, Vector3(1, 0, 0), 2.6, 7.0, 0.9)
	_waves(c, Vector3(x0 + 70.0, 0.0, z0 + 40.0), Vector3(0, 0, 1), 3.0, 24.0, 0.28, 7)
	# Spectators behind the walls
	var sx := x0 + 6.0
	while sx < x1 - 6.0:
		if c._rng.randf() < 0.55:
			c.spectators.append([Vector3(sx, 0.0, z1 + 2.5 + c._rng.randf() * 2.0), 0.0])
		if c._rng.randf() < 0.35:
			c.spectators.append([Vector3(sx, 0.0, z0 - 2.0 - c._rng.randf() * 2.0), PI])
		sx += 2.2
	c.walk_rings.append(Rect2(x0 - 4.0, z0 - 4.0, r.size.x + 8.0, r.size.y + 8.0))


## Jump ramp: rises along `axis`, drops off at the end.
static func _ramp(c, pos: Vector3, axis: Vector3, half_width: float, length: float, height: float) -> void:
	var yaw := atan2(axis.x, axis.z)
	var pitch := atan2(height, length)
	var slope := sqrt(length * length + height * height)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis.from_scale(Vector3(half_width * 2.0, 0.25, slope))
	c.add_box_xf("ramp", Transform3D(basis, pos + Vector3(0, height * 0.5 - 0.1, 0)))
	c.add_box("bump_y", pos + axis * (length * 0.5) + Vector3(0, height * 0.5, 0), Vector3(half_width * 2.0, height, 0.2), yaw)
	c.add_feature(pos, axis, half_width, length, height, 1)


static func _waves(c, pos: Vector3, axis: Vector3, half_width: float, length: float, height: float, count: int) -> void:
	var yaw := atan2(axis.x, axis.z)
	var step := length / count
	for k in count:
		var cp := pos + axis * (-length * 0.5 + (k + 0.5) * step)
		var sz := Vector3(half_width * 2.0, height * 2.0, step) if absf(axis.z) > 0.5 else Vector3(step, height * 2.0, half_width * 2.0)
		c.add_sphere("wave_r" if k % 2 == 0 else "wave_w", cp, sz)
	c.add_feature(pos, axis, half_width, length, height, 2, count)


static func _tyre_wall(c, a: Vector2, b: Vector2) -> void:
	var d := b - a
	var length := d.length()
	var yaw := atan2(d.x, d.y)
	var steps := int(length / 1.1)
	for k in steps:
		var p := a.lerp(b, (k + 0.5) / steps)
		c.add_box("tire", Vector3(p.x, 0.45, p.y), Vector3(0.9, 0.9, 0.9), yaw + (k % 2) * 0.4)
	var mid := (a + b) * 0.5
	c.collide(Vector3(mid.x, 0.6, mid.y), Vector3(1.0, 1.2, length), yaw)


static func _cone(c, pos: Vector3) -> void:
	var body := RigidBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 1 | 2 | 4
	body.mass = 2.5
	body.position = pos + Vector3(0, 0.36, 0)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.22
	shape.height = 0.7
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.04
	cm.bottom_radius = 0.24
	cm.height = 0.7
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = _cone_mat()
	body.add_child(mi)
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.11
	bm.bottom_radius = 0.15
	bm.height = 0.12
	bm.radial_segments = 8
	bm.rings = 1
	band.mesh = bm
	band.position.y = 0.08
	band.material_override = _white_mat()
	body.add_child(band)
	c.add_child(body)
	c.props.append(body)


static var _cone_m: StandardMaterial3D
static var _white_m: StandardMaterial3D


static func _cone_mat() -> StandardMaterial3D:
	if _cone_m == null:
		_cone_m = StandardMaterial3D.new()
		_cone_m.albedo_color = Color(1.0, 0.35, 0.05)
		_cone_m.emission_enabled = true
		_cone_m.emission = Color(1.0, 0.3, 0.0)
		_cone_m.emission_energy_multiplier = 0.25
	return _cone_m


static func _white_mat() -> StandardMaterial3D:
	if _white_m == null:
		_white_m = StandardMaterial3D.new()
		_white_m.albedo_color = Color(0.95, 0.95, 0.95)
		_white_m.emission_enabled = true
		_white_m.emission = Color(1, 1, 1)
		_white_m.emission_energy_multiplier = 0.4
	return _white_m


# ===========================================================================
# Port and water

static func _water(c) -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9000, 8000)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	mi.mesh = pm
	var m := ShaderMaterial.new()
	m.shader = WaterShader
	mi.material_override = m
	mi.position = Vector3(250.0, -0.6, -700.0) if c.terrain != null else Vector3(250.0, 0.025, SEAWALL_Z + 700.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(mi)


static func _port(c) -> void:
	var p := PIER
	var pc := Vector3(p.position.x + p.size.x * 0.5, 0.0, p.position.y + p.size.y * 0.5)
	c.add_box("port", pc + Vector3(0, 0.03, 0), Vector3(p.size.x, 0.06, p.size.y))
	var px0 := p.position.x
	var px1 := p.position.x + p.size.x
	var pz1 := p.position.y + p.size.y
	# Sea walls (water side of everything) + pier edges
	_sea_wall(c, Vector2(c.ZONE.position.x, SEAWALL_Z), Vector2(px0, SEAWALL_Z))
	_sea_wall(c, Vector2(px1, SEAWALL_Z), Vector2(c.ZONE.end.x, SEAWALL_Z))
	_sea_wall(c, Vector2(px0, SEAWALL_Z), Vector2(px0, pz1))
	_sea_wall(c, Vector2(px1, SEAWALL_Z), Vector2(px1, pz1))
	_sea_wall(c, Vector2(px0, pz1), Vector2(px1, pz1))

	# Container stacks
	var colors := 6
	for bx in 4:
		for bz in 3:
			var x_start := -45.0 + bx * 45.0
			var z_start := 448.0 + bz * 27.0
			for col in 3:
				for row in 6:
					var h: int = c._rng.randi_range(1, 4)
					var cx := x_start + col * 12.6 + 6.1
					var cz := z_start + row * 2.8
					for lvl in h:
						c.add_box("cont%d" % c._rng.randi_range(0, colors - 1), Vector3(cx, 1.3 + lvl * 2.6, cz), Vector3(12.1, 2.55, 2.42))
					c.collide(Vector3(cx, 1.3, cz), Vector3(12.2, 2.6, 2.5))
	# Warehouses
	for wx: float in [-104.0, -74.0]:
		var wc := Vector3(wx, 0.0, 500.0)
		c.add_box("ware", wc + Vector3(0, 6.0, 0), Vector3(24.0, 12.0, 40.0))
		c.add_box("roof", wc + Vector3(0, 12.2, 0), Vector3(25.0, 0.4, 41.0))
		c.collide(wc + Vector3(0, 2.0, 0), Vector3(24.0, 4.0, 40.0))
		for dz: float in [-10.0, 6.0]:
			c.add_box("pole", wc + Vector3(12.05, 3.0, dz), Vector3(0.1, 5.5, 7.0))
			c.add_box("lamp_cool", wc + Vector3(12.1, 6.2, dz), Vector3(0.12, 0.3, 3.0))
			c.spot(wc + Vector3(12.8, 6.4, dz), Color(0.8, 0.88, 1.0), 4.0, 12.0, 75.0)
		c.label("倉庫 %d" % (1 if wx < -80.0 else 2), wc + Vector3(0, 9.0, 20.1), 0.0, Color(0.9, 0.9, 0.9), 0.02)
	# Gantry cranes at the quay
	for cx: float in [-10.0, 70.0]:
		var base := Vector3(cx, 0.0, pz1)
		for lx: float in [-8.0, 8.0]:
			for lz: float in [-9.0, 9.0]:
				c.add_box("crane", base + Vector3(lx, 15.0, lz), Vector3(1.2, 30.0, 1.2))
			c.collide(base + Vector3(lx, 1.0, -9.0), Vector3(1.4, 2.0, 1.4))
		c.add_box("crane", base + Vector3(0, 30.5, 0), Vector3(18.0, 2.0, 20.0))
		c.add_box("crane", base + Vector3(0, 32.5, 25.0), Vector3(2.4, 1.6, 75.0))
		c.add_box("concrete", base + Vector3(3.0, 29.0, 6.0), Vector3(3.0, 2.5, 3.0))
		c.add_box("aviation", base + Vector3(0, 33.6, 61.0), Vector3(0.5, 0.5, 0.5))
		c.add_box("aviation", base + Vector3(-8.5, 31.8, -9.5), Vector3(0.5, 0.5, 0.5))
		c.add_box("aviation", base + Vector3(8.5, 31.8, -9.5), Vector3(0.5, 0.5, 0.5))
	# Ship moored at the quay
	var sc := Vector3(30.0, 0.0, pz1 + 22.0)
	c.add_box("hull", sc + Vector3(0, 2.5, 0), Vector3(190.0, 7.0, 24.0))
	c.add_box("hull_red", sc + Vector3(0, 0.3, 0), Vector3(191.0, 0.8, 24.4))
	c.add_box("concrete", sc + Vector3(0, 6.05, 0), Vector3(186.0, 0.1, 22.0))
	for k in 12:
		for r in 7:
			var h: int = c._rng.randi_range(1, 3)
			for lvl in h:
				c.add_box("cont%d" % c._rng.randi_range(0, colors - 1), sc + Vector3(-80.0 + k * 13.0, 7.4 + lvl * 2.6, -8.4 + r * 2.8), Vector3(12.1, 2.55, 2.42))
	var bridge := sc + Vector3(84.0, 0.0, 0.0)
	c.add_box("b5", bridge + Vector3(0, 13.0, 0), Vector3(12.0, 14.0, 20.0))
	c.add_box("crane", bridge + Vector3(-7.0, 18.0, 0), Vector3(3.0, 8.0, 4.0))
	c.add_box("aviation", bridge + Vector3(0, 20.5, 0), Vector3(0.5, 0.5, 0.5))
	c.add_box("nav_green", sc + Vector3(-95.0, 6.5, -12.5), Vector3(0.6, 0.6, 0.6))
	c.omni(bridge + Vector3(-7.0, 15.0, -11.0), Color(1.0, 0.85, 0.6), 3.0, 18.0)
	c.label("YORU MARU", sc + Vector3(-60.0, 4.0, -12.1), PI, Color(1, 1, 1), 0.04)
	c.collide(sc + Vector3(0, 2.0, 0), Vector3(190.0, 4.0, 24.0))
	# High-mast lights
	for mx: float in [-40.0, 40.0, 120.0]:
		var m := Vector3(mx, 0.0, 458.0)
		c.add_box("pole", m + Vector3(0, 11.0, 0), Vector3(0.7, 22.0, 0.7))
		c.add_box("sodium", m + Vector3(0, 22.2, 0), Vector3(3.0, 0.5, 3.0))
		c.spot(m + Vector3(0, 21.8, 0), Color(1.0, 0.65, 0.3), 9.0, 45.0, 70.0)
		c.collide(m + Vector3(0, 1.0, 0), Vector3(0.9, 2.0, 0.9))
	_ramp(c, Vector3(px0 + 70.0, 0.0, p.position.y + 18.0), Vector3(1, 0, 0), 2.8, 8.0, 1.1)
	c.label("港", Vector3(px1 - 6.0, 6.0, p.position.y + 4.0), 0.0, Color(0.6, 0.85, 1.0), 0.04)
	c.walk_rings.append(Rect2(px0 + 3.0, p.position.y + 3.0, p.size.x - 6.0, 8.0))


static func _sea_wall(c, a: Vector2, b: Vector2) -> void:
	var d := b - a
	var length := d.length()
	var yaw := atan2(d.x, d.y)
	var mid := (a + b) * 0.5
	c.add_box("barrier", Vector3(mid.x, 0.45, mid.y), Vector3(0.6, 0.9, length), yaw)
	c.collide(Vector3(mid.x, 0.6, mid.y), Vector3(0.8, 1.2, length), yaw)


# ===========================================================================
# Elevated railway (deck, pillars, rails). Trains are moved by train.gd.

static func _viaduct(c) -> void:
	var x := -330.0
	while x < 860.0:
		var cx := x + 30.0
		c.add_box("via", Vector3(cx, VIA_Y - 0.4, VIA_Z), Vector3(60.0, 0.8, 9.0))
		c.add_box("via", Vector3(cx, VIA_Y + 0.45, VIA_Z - 4.4), Vector3(60.0, 0.9, 0.25))
		c.add_box("via", Vector3(cx, VIA_Y + 0.45, VIA_Z + 4.4), Vector3(60.0, 0.9, 0.25))
		for tz: float in [-2.0, 2.0]:
			c.add_box("via_dark", Vector3(cx, VIA_Y + 0.02, VIA_Z + tz), Vector3(60.0, 0.06, 2.4))
			c.add_box("rail", Vector3(cx, VIA_Y + 0.12, VIA_Z + tz - 0.72), Vector3(60.0, 0.12, 0.08))
			c.add_box("rail", Vector3(cx, VIA_Y + 0.12, VIA_Z + tz + 0.72), Vector3(60.0, 0.12, 0.08))
		x += 60.0
	# Pillars every 30 m: inside the city on the road's centre line (not at crossings),
	# outside only where they don't block a road.
	x = -330.0
	while x <= 860.0:
		var ok: bool = not c.near_road(x, VIA_Z, 4.5) and not PLAZA.has_point(Vector2(x, VIA_Z))
		if ok:
			c.add_box("via", Vector3(x, (VIA_Y - 0.8) * 0.5, VIA_Z), Vector3(1.4, VIA_Y - 0.8, 1.8))
			c.add_box("via", Vector3(x, VIA_Y - 1.0, VIA_Z), Vector3(1.6, 0.6, 8.0))
			c.collide(Vector3(x, 1.0, VIA_Z), Vector3(1.5, 2.0, 1.9))
		x += 30.0


# ===========================================================================
# Forests, hills, distant scenery

static func _scenery(c, loop: PackedVector3Array) -> void:
	var rng: RandomNumberGenerator = c._rng
	var city_lo: float = -22.0
	var city_hi: float = c.EXTENT + 22.0
	# Inside the loop, outside the city
	for k in 2600:
		var x := rng.randf_range(-215.0, 735.0)
		var z := rng.randf_range(-80.0, 405.0)
		if x > city_lo and x < city_hi and z > city_lo and z < city_hi:
			continue
		if PLAZA.grow(6.0).has_point(Vector2(x, z)):
			continue
		var tsz: float = rng.randf_range(0.7, 1.4)
		if c.near_road(x, z, 4.0 + tsz * 3.0):
			continue
		if absf(z - VIA_Z) < 6.0:
			continue
		var touge := x > 413.0
		c.tree(Vector3(x, 0.0, z), c.random_tree_type(false), rng.randf_range(0.8, 1.4) if touge else rng.randf_range(0.7, 1.1))
	# Dense forest on the mountain
	for k in 2400:
		var x := rng.randf_range(416.0, 735.0)
		var z := rng.randf_range(-80.0, 405.0)
		if c.near_road(x, z, 8.0) or absf(z - VIA_Z) < 6.0:
			continue
		c.tree(Vector3(x, 0.0, z), "pine" if rng.randf() < 0.65 else c.random_tree_type(false), rng.randf_range(0.9, 1.5))
	# Hills in the mountain area
	for k in 90:
		var x := rng.randf_range(430.0, 730.0)
		var z := rng.randf_range(-70.0, 400.0)
		if c.near_road(x, z, 22.0):
			continue
		var r := rng.randf_range(18.0, 40.0)
		c.add_sphere("hill", Vector3(x, -r * 0.05, z), Vector3(r, rng.randf_range(6.0, 16.0), r * rng.randf_range(0.8, 1.3)))
	# Outside the loop: trees and far towers (no collision needed)
	var centre := Vector2(255.0, 165.0)
	for i in range(0, loop.size(), 9):
		var p := Vector2(loop[i].x, loop[i].z)
		var out := (p - centre).normalized()
		for k in 3:
			var q := p + out * rng.randf_range(24.0, 140.0) + Vector2(rng.randf_range(-12, 12), rng.randf_range(-12, 12))
			if q.y > SEAWALL_Z - 4.0:
				continue
			if c.near_road(q.x, q.y, 6.0):
				continue
			var gy: float = c.ground_y(q.x, q.y)
			if gy < -0.2:
				continue
			if rng.randf() < 0.3 and (p - centre).length() > 0.0 and out.y < 0.5:
				var h := rng.randf_range(15.0, 60.0)
				var w := rng.randf_range(12.0, 26.0)
				if c.near_road(q.x, q.y, w * 0.75 + 4.0):
					continue
				c.add_box(c.building_key(), Vector3(q.x, gy + h * 0.5 - 1.0, q.y), Vector3(w, h + 2.0, w * rng.randf_range(0.7, 1.3)))
				c.collide(Vector3(q.x, gy + 1.0, q.y), Vector3(w, 2.0, w))
				if h > 40.0:
					c.add_box("aviation", Vector3(q.x, gy + h + 0.3, q.y), Vector3(0.5, 0.5, 0.5))
			else:
				var ts: float = rng.randf_range(0.8, 1.4)
				if c.near_road(q.x, q.y, 4.0 + ts * 3.0):
					continue
				c.tree(Vector3(q.x, gy, q.y), c.random_tree_type(false), ts)


# ===========================================================================
# The island around the city (world/ data from tools/worldgen/gen.py)

const PA_TEXT := ["海岸線", "夜山 方面", "西峠", "北港", "灯台 5km", "出口 2km", "火山 展望台", "湾岸 方面"]


static func _min_dist(s: PackedVector3Array, p: Vector2) -> float:
	var best := INF
	for i in range(0, s.size(), 2):
		best = minf(best, Vector2(s[i].x, s[i].z).distance_to(p))
	return best


## Index of the first sample (from that end) outside the joined road's surface.
static func _trim_end(s: PackedVector3Array, from_start: bool, host_all: PackedVector3Array, hhw: float) -> int:
	var n := s.size()
	var host := _local_host(host_all, s[0] if from_start else s[n - 1], 260.0)
	for k in mini(80, n / 2):
		var i := k if from_start else n - 1 - k
		if _min_dist_full(host, Vector2(s[i].x, s[i].z)) >= hhw + 6.0:
			return i
	return 0 if from_start else n - 1


static func _min_dist_full(s: PackedVector3Array, p: Vector2) -> float:
	var best := INF
	for q in s:
		var d := (q.x - p.x) * (q.x - p.x) + (q.z - p.y) * (q.z - p.y)
		if d < best:
			best = d
	return sqrt(best)


static func _bez(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	return a.lerp(b, t).lerp(b.lerp(c, t), t)


static func _local_host(host: PackedVector3Array, centre: Vector3, radius: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var r2 := radius * radius
	for q in host:
		if (q.x - centre.x) * (q.x - centre.x) + (q.z - centre.z) * (q.z - centre.z) < r2:
			out.append(q)
	return out


## Mouth where a road joins another: follows the joining road's own line and height,
## widening smoothly towards the other road and stopping just inside its edge line.
static func _mouth(c, s: PackedVector3Array, i: int, from_start: bool, host: PackedVector3Array, hhw: float, hw: float) -> void:
	var n := s.size()
	var local := _local_host(host, s[i], 220.0)
	if local.is_empty():
		return
	# stop exactly at the joined road's edge: its own edge line and lanes stay visible
	var edge := hhw
	var step := 1 if from_start else -1
	# first sample (from the joining end) that is out at the host's edge
	var k0 := 0 if from_start else n - 1
	while k0 != i and _min_dist_full(local, Vector2(s[k0].x, s[k0].z)) < edge:
		k0 += step
	var span := absi(i - k0)
	if span < 1:
		return
	var lefts := PackedVector3Array()
	var rights := PackedVector3Array()
	var k := k0
	while true:
		var u := float(absi(k - k0)) / span
		var wh := hw + 5.0 * (1.0 - u) * (1.0 - u)
		var t := tangent(s, k, false)
		var l := left_of(t)
		var y := s[k].y + 0.035
		for side in 2:
			var dir := l if side == 0 else -l
			var w := wh
			# never reach further into the joined road than its edge strip
			var q := s[k] + dir * w
			var tries := 0
			while _min_dist_full(local, Vector2(q.x, q.z)) < edge and w > hw * 0.5 and tries < 12:
				w *= 0.85
				q = s[k] + dir * w
				tries += 1
			q.y = y
			if side == 0:
				lefts.append(q)
			else:
				rights.append(q)
		if k == i:
			break
		k += step
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in lefts.size() - 1:
		for v in [lefts[j], rights[j], rights[j + 1], lefts[j], rights[j + 1], lefts[j + 1]]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", 3)
	m.set_shader_parameter("width", hw * 2.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(mi)
	# map: one small convex quad per segment (draws correctly along curves)
	for j in lefts.size() - 1:
		c.map_polys.append(PackedVector2Array([Vector2(lefts[j].x, lefts[j].z), Vector2(rights[j].x, rights[j].z),
			Vector2(rights[j + 1].x, rights[j + 1].z), Vector2(lefts[j + 1].x, lefts[j + 1].z)]))


static func _near_gap(p: Vector3, gaps: Array, extra: float = 0.0) -> bool:
	for g in gaps:
		if Vector2(p.x, p.z).distance_to(g[0] as Vector2) < float(g[1]) + extra:
			return true
	return false


static func _island_roads(c) -> void:
	if c.terrain == null:
		return
	var roads: Array = c.terrain.roads
	# Junctions come from the map editor: each road knows the junction at either end
	var nodes := {}
	for n in c.terrain.nodes:
		nodes[int(n["id"])] = {"pos": n["pos"], "r": float(n["r"]), "arms": []}
	for ri in roads.size():
		for end in 2:
			var nid: int = roads[ri]["a"] if end == 0 else roads[ri]["b"]
			if nodes.has(nid):
				nodes[nid]["arms"].append([ri, end])
	var real := {}
	for nid in nodes:
		real[nid] = _is_junction(nodes[nid], roads)
	var gantry := 0
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var s: PackedVector3Array = r["s"]
		var width: float = r["width"]
		var hw := width * 0.5
		var mode: int = r["mode"]
		var n := s.size()
		var ia := 0          # ribbon range (runs 2.5 m into junction surfaces: no seams)
		var ib := n - 1
		var ja := 0          # rails and roadside range (stops at the junction edge)
		var jb := n - 1
		var gaps := []
		for end in 2:
			var nid: int = r["a"] if end == 0 else r["b"]
			var q := s[0] if end == 0 else s[n - 1]
			if nodes.has(nid):
				if not real[nid]:
					continue
				var nd: Dictionary = nodes[nid]
				var cp := Vector2(nd["pos"].x, nd["pos"].z)
				var rr: float = nd["r"]
				var i := _trim_dist(s, end == 0, cp, rr - 2.5)
				var j := _trim_dist(s, end == 0, cp, rr + 1.0)
				if end == 0:
					ia = i
					ja = j
				else:
					ib = i
					jb = j
				gaps.append([cp, rr + 3.0])
			elif c.ZONE.has_point(Vector2(q.x, q.z)) and _min_dist(c.loop_samples, Vector2(q.x, q.z)) < 20.0:
				# free end on the Wangan loop: flared mouth onto the loop
				var i := _trim_end(s, end == 0, c.loop_samples, 12.0)
				_mouth(c, s, i, end == 0, c.loop_samples, 12.0, hw)
				if end == 0:
					ia = i
					ja = i
				else:
					ib = i
					jb = i
				gaps.append([Vector2(q.x, q.z), 22.0])
		if ib - ia >= 1:
			ribbon(c, s.slice(ia, ib + 1), width, mode, false, 0.03)
		for b in r.get("bridges", []):
			_bridge(c, s, hw, int(b[0]), int(b[1]), roads[int(b[2])])
		if jb - ja < 2:
			continue
		var part := s.slice(ja, jb + 1)
		if mode == 1:
			barriers(c, part, hw, false, gaps, "barrier", 3)
			gantry = _expressway_dressing(c, part, hw, gaps, gantry)
		else:
			barriers(c, part, hw, false, gaps, "rail", 3)
			_mountain_dressing(c, part, hw, gaps)
	for nid in nodes:
		if real[nid]:
			_junction_surface(c, nodes[nid], roads)


## A node is drawn as a junction when three or more roads meet, or two meet at an angle.
## Two roads continuing straight on (a road the editor split) just join end to end.
static func _is_junction(nd: Dictionary, roads: Array) -> bool:
	var arms: Array = nd["arms"]
	if arms.size() >= 3:
		return true
	if arms.size() < 2:
		return false
	var cp := Vector2(nd["pos"].x, nd["pos"].z)
	var u0 := _arm_dir(roads, arms[0], cp, 6.0)
	var u1 := _arm_dir(roads, arms[1], cp, 6.0)
	return u0.angle_to(u1) < deg_to_rad(150.0) or roads[arms[0][0]]["type"] != roads[arms[1][0]]["type"]


## Outward direction (XZ) of a road arm at distance d from the junction centre.
static func _arm_dir(roads: Array, arm: Array, cp: Vector2, d: float) -> Vector3:
	var s: PackedVector3Array = roads[arm[0]]["s"]
	var from_start: bool = arm[1] == 0
	var idx := _trim_dist(s, from_start, cp, d)
	var nxt := clampi(idx + (1 if from_start else -1), 0, s.size() - 1)
	var prv := clampi(idx - (1 if from_start else -1), 0, s.size() - 1)
	var u := s[nxt] - s[prv]
	u.y = 0.0
	return u.normalized()


## First sample (counted from the given end) at least `dist` metres from the centre.
static func _trim_dist(s: PackedVector3Array, from_start: bool, cp: Vector2, dist: float) -> int:
	var n := s.size()
	for k in n:
		var i := k if from_start else n - 1 - k
		if Vector2(s[i].x, s[i].z).distance_to(cp) >= dist:
			return i
	return n - 1 if from_start else 0


## 2D intersection of the lines a + ua*t and b + ub*s (XZ plane), or null.
static func _isect(a: Vector3, ua: Vector3, b: Vector3, ub: Vector3) -> Variant:
	var den := ua.x * ub.z - ua.z * ub.x
	if absf(den) < 0.15:
		return null
	var t := ((b.x - a.x) * ub.z - (b.z - a.z) * ub.x) / den
	return a + ua * t


## Junction surface: one flat polygon at the junction's height joining the ends of its
## roads, with rounded corners between neighbouring roads.
static func _junction_surface(c, nd: Dictionary, roads: Array) -> void:
	var ctr: Vector3 = nd["pos"]
	var cp := Vector2(ctr.x, ctr.z)
	var rr: float = nd["r"]
	var arms := []
	for arm in nd["arms"]:
		var s: PackedVector3Array = roads[arm[0]]["s"]
		var idx := _trim_dist(s, arm[1] == 0, cp, rr)
		var u := _arm_dir(roads, arm, cp, rr)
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
		# rounded corner between arm a's right kerb and arm b's left kerb
		var ea := pa - la * ha
		var eb := pb + lb * hb
		var ci = _isect(ea, ua, eb, ub)
		if ci != null:
			var cv: Vector3 = ci
			if Vector2(cv.x, cv.z).distance_to(cp) < rr * 2.5:
				for j in range(1, 8):
					var t := j / 8.0
					poly.append(ea.lerp(cv, t).lerp(cv.lerp(eb, t), t))
	if poly.size() < 3:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, 0.06, 0)
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		a.y = ctr.y
		b.y = ctr.y
		for v in [ctr, a, b]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex((v as Vector3) + top)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", 3)
	m.set_shader_parameter("width", 20.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(mi)
	c.register_road(PackedVector3Array([ctr]), rr)
	var mp := PackedVector2Array()
	for q in poly:
		mp.append(Vector2(q.x, q.z))
	c.map_polys.append(mp)


## Bridge deck under the road between samples i0..i1, with piers that keep clear of the
## road passing underneath.
static func _bridge(c, s: PackedVector3Array, hw: float, i0: int, i1: int, lower: Dictionary) -> void:
	var t = c.terrain
	var ls: PackedVector3Array = lower["s"]
	var lhw: float = float(lower["width"]) * 0.5
	for i in range(i0, i1, 2):
		var j := mini(i + 2, i1)
		var a := s[i]
		var b := s[j]
		var mid := (a + b) * 0.5
		var dv := b - a
		var yaw := atan2(dv.x, dv.z)
		var length := Vector2(dv.x, dv.z).length() + 0.1
		var pitch := atan2(-(b.y - a.y), length)
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
		c.add_box_xf("via", Transform3D(basis * Basis.from_scale(Vector3(hw * 2.0 + 1.6, 1.3, length)), mid + Vector3(0, -0.66, 0)))
		c.add_box_xf("via_dark", Transform3D(basis * Basis.from_scale(Vector3(hw * 2.0 + 1.0, 0.2, length)), mid + Vector3(0, -1.35, 0)))
	# Piers every ~12 m, two per bent, never on the road below
	var i := i0 + 3
	while i <= i1 - 3:
		var tg := tangent(s, i, false)
		var l := left_of(tg)
		for side: float in [-1.0, 1.0]:
			var p := s[i] + l * side * (hw - 1.2)
			var clear := true
			for k in range(0, ls.size(), 2):
				if Vector2(ls[k].x - p.x, ls[k].z - p.z).length() < lhw + 2.5:
					clear = false
					break
			if not clear:
				continue
			var g: float = t.height(p.x, p.z)
			var top := s[i].y - 1.3
			if top - g < 1.0:
				continue
			c.add_box("via", Vector3(p.x, (top + g) * 0.5 - 0.5, p.z), Vector3(1.5, top - g + 1.0, 1.5))
			c.collide(Vector3(p.x, g + 1.0, p.z), Vector3(1.6, 2.0, 1.6))
		i += 6


static func _expressway_dressing(c, s: PackedVector3Array, hw: float, gaps: Array, gantry: int) -> int:
	var n := s.size()
	# Lamps in pairs on both sides, evenly every 60 m
	for i in range(15, n - 15, 30):
		if _near_gap(s[i], gaps, 6.0) or c.ZONE.has_point(Vector2(s[i].x, s[i].z)):
			continue
		var t := tangent(s, i, false)
		for side: float in [-1.0, 1.0]:
			var l := left_of(t) * side
			var base := s[i] + l * (hw + 1.6)
			if c.near_road(base.x, base.z, 0.3):
				continue
			_tall_lamp(c, base, -l, "sodium", Color(1.0, 0.62, 0.28), 6.0, 22.0)
	for i in range(160, n - 60, 330):
		if _near_gap(s[i], gaps, 20.0):
			continue
		var t := tangent(s, i, false)
		var l := left_of(t)
		var yaw_beam := atan2(l.x, l.z)
		for side: float in [-1.0, 1.0]:
			var p := s[i] + l * side * (hw + 1.4)
			c.add_box("pole", p + Vector3(0, 3.8, 0), Vector3(0.5, 7.6, 0.5))
			c.collide(p + Vector3(0, 1.0, 0), Vector3(0.7, 2.0, 0.7))
		c.add_box("pole", s[i] + Vector3(0, 7.5, 0), Vector3(0.4, 0.5, hw * 2.0 + 3.5), yaw_beam)
		var face_yaw := atan2(-t.x, -t.z)
		for side: float in [-1.0, 1.0]:
			var bp := s[i] + l * side * (hw * 0.5) + Vector3(0, 8.6, 0)
			c.add_box("green_sign", bp, Vector3(hw * 0.85, 2.2, 0.2), face_yaw)
			c.label(PA_TEXT[gantry % PA_TEXT.size()], bp - t * 0.15, face_yaw, Color(1, 1, 1), 0.016)
			gantry += 1
	return gantry


static func _mountain_dressing(c, s: PackedVector3Array, hw: float, gaps: Array) -> void:
	var n := s.size()
	# Delineator posts
	for i in range(4, n - 4, 8):
		if _near_gap(s[i], gaps):
			continue
		for side: float in [-1.0, 1.0]:
			var p := edge(s, i, false, side, hw + 1.1)
			c.add_box("vend2", p + Vector3(0, 0.5, 0), Vector3(0.12, 1.0, 0.12))
			c.add_box("reflector", p + Vector3(0, 0.95, 0), Vector3(0.14, 0.12, 0.14))
	# Coastal / country roads: lamps always on the same side, every 50 m
	if hw >= 5.0:
		for i in range(25, n - 25, 25):
			if _near_gap(s[i], gaps, 3.0):
				continue
			var l := left_of(tangent(s, i, false))
			var base := s[i] + l * (hw + 2.1)
			if c.near_road(base.x, base.z, 0.3):
				continue
			_tall_lamp(c, base, -l, "lamp", Color(1.0, 0.72, 0.4), 5.0, 18.0)
	_chevrons(c, s, hw, gaps)


## Chevron boards on the outside of sharp bends.
static func _chevrons(c, s: PackedVector3Array, hw: float, gaps: Array) -> void:
	var n := s.size()
	var last_sign := -100
	for i in range(6, n - 6):
		if i - last_sign < 18:
			continue
		var t1 := tangent(s, i - 5, false)
		var t2 := tangent(s, i + 5, false)
		if t1.angle_to(t2) < 0.75:
			continue
		var curv := s[i + 5] + s[i - 5] - s[i] * 2.0
		curv.y = 0.0
		if curv.length() < 0.01:
			continue
		var outward := -curv.normalized()
		var p := s[i] + outward * (hw + 2.7)
		if _near_gap(p, gaps) or c.near_road(p.x, p.z, 0.5):
			continue
		var yaw := atan2(-outward.x, -outward.z)
		c.add_box("chev_board", p + Vector3(0, 1.4, 0), Vector3(3.4, 1.0, 0.12), yaw)
		c.add_box("pole", p + Vector3(0, 0.5, 0), Vector3(0.12, 1.0, 0.12))
		var turning_left := left_of(tangent(s, i, false)).dot(-outward) > 0.0
		c.label("<<<" if turning_left else ">>>", p + Vector3(0, 1.4, 0) - outward * 0.08, yaw, Color(1.0, 0.85, 0.1), 0.014)
		last_sign = i


static var _use_kenney := false


static func _island_scenery(c) -> void:
	var t = c.terrain
	if t == null:
		return
	_use_kenney = Kenney.available("nature-kit", "tree_default")
	var rng: RandomNumberGenerator = c._rng
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.0045
	var b: Rect2 = t.bounds()
	var zone_big: Rect2 = c.ZONE.grow(30.0)
	# Forests: denser in patches and on the hills, none on rock or beaches
	for k in 100000:
		var x := rng.randf_range(b.position.x, b.end.x)
		var z := rng.randf_range(b.position.y, b.end.y)
		if zone_big.has_point(Vector2(x, z)):
			continue
		var h: float = t.height(x, z)
		if h < 3.2 or h > 180.0:
			continue
		var dens := noise.get_noise_2d(x, z) * 0.5 + 0.5
		var want := clampf((dens - 0.3) * 2.6, 0.0, 1.0) * (1.0 if h > 18.0 else 0.45)
		if rng.randf() > want:
			continue
		var nrm: Vector3 = t.normal(x, z)
		if nrm.y < 0.82:
			continue
		var size := rng.randf_range(0.9, 1.5)
		if c.near_road(x, z, 4.0 + size * 3.0):
			continue
		var solid: bool = c.near_road(x, z, 30.0)
		if _use_kenney:
			var list: Array = Kenney.TREES_HIGH if (h > 65.0 or rng.randf() < 0.35) else (Kenney.TREES_FALL if rng.randf() < 0.28 else Kenney.TREES_LOW)
			var model: String = list[rng.randi() % list.size()]
			var sc := rng.randf_range(5.5, 8.0) * size
			c.kprop("nature-kit", model, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x, h - 0.3, z)))
			if solid:
				c.collide(Vector3(x, h + 1.0, z), Vector3(0.6, 2.0, 0.6))
			if rng.randf() < 0.3:
				var bm: String = Kenney.BUSHES[rng.randi() % Kenney.BUSHES.size()]
				var bx := x + rng.randf_range(-4.0, 4.0)
				var bz := z + rng.randf_range(-4.0, 4.0)
				if not c.near_road(bx, bz, 2.5):
					c.kprop("nature-kit", bm, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(4.0, 7.0)), Vector3(bx, t.height(bx, bz) - 0.2, bz)))
		else:
			var type: String = "pine" if (h > 65.0 or rng.randf() < 0.45) else c.random_tree_type(false)
			c.tree(Vector3(x, h - 0.25, z), type, size, solid)
	# Rocks on the steep slopes
	for k in 6000:
		var x := rng.randf_range(b.position.x, b.end.x)
		var z := rng.randf_range(b.position.y, b.end.y)
		if zone_big.has_point(Vector2(x, z)):
			continue
		var h: float = t.height(x, z)
		if h < 8.0:
			continue
		var nrm: Vector3 = t.normal(x, z)
		if nrm.y > 0.86 and h < 150.0:
			continue
		if c.near_road(x, z, 5.0):
			continue
		var sz: float = rng.randf_range(1.5, 5.0)
		if _use_kenney:
			var rm: String = Kenney.ROCKS[rng.randi() % Kenney.ROCKS.size()]
			c.kprop("nature-kit", rm, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sz * 2.2), Vector3(x, h - 0.4, z)))
		else:
			c.add_box("rock", Vector3(x, h + sz * 0.15, z), Vector3(sz, sz * 0.7, sz * rng.randf_range(0.7, 1.4)), rng.randf() * TAU)
	_villages(c, rng)
	_landmarks(c, rng)
	_utility_poles(c, rng)


## Small villages along the coastal and mountain roads (houses, a shop, lamps).
static func _villages(c, rng: RandomNumberGenerator) -> void:
	var t = c.terrain
	for r in t.roads:
		var s: PackedVector3Array = r["s"]
		var hw: float = float(r["width"]) * 0.5
		var i := 80
		while i < s.size() - 80:
			var p := s[i]
			var ok: bool = p.y > 3.0 and p.y < 45.0 and not c.ZONE.grow(80.0).has_point(Vector2(p.x, p.z))
			if ok and rng.randf() < 0.6:
				_village(c, s, i, hw, rng)
				i += 300
			else:
				i += 90


static func _village(c, s: PackedVector3Array, centre: int, hw: float, rng: RandomNumberGenerator) -> void:
	var t = c.terrain
	var shop_done := false
	var j := centre - 45
	while j < centre + 45:
		var tg := tangent(s, j, false)
		for side: float in [-1.0, 1.0]:
			if rng.randf() < 0.3:
				continue
			var w := rng.randf_range(8.0, 12.0)
			var d := rng.randf_range(8.0, 11.0)
			var l := left_of(tg) * side
			var pos := s[j] + l * (hw + 4.0 + d * 0.5)
			var basis := Basis(Vector3.UP, atan2(-l.x, -l.z))
			var o := Transform3D(basis, Vector3(pos.x, 0.0, pos.z))
			# Keep to gentle ground; sit the house on its lowest corner
			var lo := INF
			var hi := -INF
			for q in [Vector3(-w, 0, -d), Vector3(w, 0, -d), Vector3(-w, 0, d), Vector3(w, 0, d)]:
				var wp: Vector3 = o * ((q as Vector3) * 0.5)
				var gh: float = t.height(wp.x, wp.z)
				lo = minf(lo, gh)
				hi = maxf(hi, gh)
			if hi - lo > 2.5 or lo < 2.0:
				continue
			if not c._footprint_free(o, w, d, 1.5):
				continue
			o.origin.y = hi
			if not shop_done and rng.randf() < 0.35:
				c._konbini(o, w + 3.0, d)
				shop_done = true
			elif rng.randf() < 0.12:
				c._izakaya(o, w, d)
			elif rng.randf() < 0.4 and Kenney.available("city-kit-commercial", "building-a"):
				var bm: String = Kenney.BUILDINGS[rng.randi() % Kenney.BUILDINGS.size()]
				var bs := minf(w, d) / 0.95
				c.kprop("city-kit-commercial", bm, Transform3D(basis.scaled(Vector3.ONE * bs), o.origin))
				c.collide(o.origin + Vector3(0, 2.0, 0), Vector3(w * 0.9, 4.0, d * 0.9), atan2(-l.x, -l.z))
			else:
				c._house(o, w, d)
			var ph := hi - lo + 0.6
			c.add_box_xf("concrete", Transform3D(basis * Basis.from_scale(Vector3(w + 0.6, ph, d + 0.6)), Vector3(pos.x, hi + 0.05 - ph * 0.5, pos.z)))
			c._occupy(o, w, d)
		j += 7
	# A few street lamps through the village
	for k in range(centre - 40, centre + 41, 20):
		var l := left_of(tangent(s, k, false))
		var base := s[k] + l * (hw + 1.4)
		if c.near_road(base.x, base.z, 0.3):
			continue
		c._lamp(base, -l)


static func _landmarks(c, rng: RandomNumberGenerator) -> void:
	var t = c.terrain
	for r in t.roads:
		var s: PackedVector3Array = r["s"]
		var hw: float = float(r["width"]) * 0.5
		if r["name"] == "touge_yoru":
			# Summit lookout: parking, vending machines, torii and a sign
			var top := 0
			for i in s.size():
				if s[i].y > s[top].y:
					top = i
			var tg := tangent(s, top, false)
			var l := left_of(tg)
			var side := 1.0
			if t.height(s[top].x + l.x * 20.0, s[top].z + l.z * 20.0) < t.height(s[top].x - l.x * 20.0, s[top].z - l.z * 20.0):
				side = -1.0
			var lot := s[top] + l * side * (hw + 9.0)
			var yaw := atan2(tg.x, tg.z)
			c.add_box("lot", lot + Vector3(0, -0.2, 0), Vector3(14.0, 0.6, 22.0), yaw)
			for k in 4:
				c.add_plane("mark", lot + tg * (-7.5 + k * 5.0) + Vector3(0, 0.12, 0), Vector2(0.15, 5.0), yaw + PI * 0.5)
			c._vending(lot + l * side * 6.0 + tg * 2.0, atan2(-l.x * side, -l.z * side))
			c._vending(lot + l * side * 6.0 + tg * 3.2, atan2(-l.x * side, -l.z * side))
			var tp := lot + l * side * 5.0 - tg * 7.0
			for px: float in [-1.6, 1.6]:
				c.add_box("torii", tp + tg * px + Vector3(0, 2.0, 0), Vector3(0.35, 4.0, 0.35))
			c.add_box("torii", tp + Vector3(0, 4.1, 0), Vector3(0.4, 0.3, 4.6), yaw)
			c.add_box("torii", tp + Vector3(0, 3.5, 0), Vector3(0.25, 0.22, 3.8), yaw)
			c.label("夜山 山頂 展望台", lot + Vector3(0, 3.5, 0), atan2(-l.x * side, -l.z * side) + PI, Color(1.0, 0.8, 0.4), 0.014)
			c.spot(lot + Vector3(0, 7.0, 0), Color(1.0, 0.75, 0.45), 5.0, 18.0, 70.0)
		elif r["name"] == "touge_nishi":
			# Wind turbines on the ridge next to the west pass
			var placed := 0
			var i := 60
			while i < s.size() - 60 and placed < 8:
				var tg := tangent(s, i, false)
				var l := left_of(tg) * (1.0 if placed % 2 == 0 else -1.0)
				var p := s[i] + l * rng.randf_range(45.0, 80.0)
				var h: float = t.height(p.x, p.z)
				if h > 60.0 and not c.near_road(p.x, p.z, 12.0):
					_turbine(c, Vector3(p.x, h, p.z), rng.randf() * TAU)
					placed += 1
					i += 90
				else:
					i += 20
	# Roadworks on the shoulder of a mountain road (Kenney city kit)
	if Kenney.available("city-kit-roads", "construction-barrier"):
		var done := 0
		for r in t.roads:
			var s: PackedVector3Array = r["s"]
			if int(r["mode"]) != 0 or done >= 3 or s.size() < 240:
				continue
			var hw: float = float(r["width"]) * 0.5
			var i := s.size() / 3 + done * 40
			var tg := tangent(s, i, false)
			var l := left_of(tg)
			var yaw := atan2(tg.x, tg.z)
			for k in 5:
				var p := s[i + k * 2] + l * (hw + 1.6)
				c.kprop("city-kit-roads", "construction-barrier", Transform3D(Basis(Vector3.UP, yaw + PI * 0.5).scaled(Vector3.ONE * 8.0), p))
			c.kprop("city-kit-roads", "construction-light", Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 8.0), s[i - 2] + l * (hw + 1.6)))
			c.omni(s[i - 2] + l * (hw + 1.6) + Vector3(0, 2.0, 0), Color(1.0, 0.6, 0.15), 2.0, 9.0)
			for k in 4:
				c.kprop("city-kit-roads", "construction-cone", Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 8.0), s[i - 6 + k * 5] + l * (hw - 0.4)))
			done += 1
	# Lighthouse on the northern cape
	var best := Vector3.ZERO
	var x := -400.0
	while x <= 900.0:
		var z := -1900.0
		while z > -2600.0:
			var h: float = t.height(x, z)
			if h < 2.5:
				break
			if z < best.z and h > 4.0:
				best = Vector3(x, h, z)
			z -= 10.0
		x += 25.0
	if best != Vector3.ZERO:
		var lp := best + Vector3(0, 0, 12.0)
		lp.y = t.height(lp.x, lp.z)
		for k in 5:
			var r := 2.4 - k * 0.3
			c.add_box("plaster", lp + Vector3(0, 2.0 + k * 4.0, 0), Vector3(r * 2.0, 4.0, r * 2.0), k * 0.4)
		c.add_box("hull_red", lp + Vector3(0, 21.0, 0), Vector3(2.6, 2.0, 2.6))
		c.add_box("lamp_cool", lp + Vector3(0, 22.6, 0), Vector3(1.6, 1.2, 1.6))
		c.add_box("hull_red", lp + Vector3(0, 23.6, 0), Vector3(2.2, 0.8, 2.2))
		c.omni(lp + Vector3(0, 22.6, 0), Color(1.0, 0.95, 0.8), 6.0, 40.0)
		c.collide(lp + Vector3(0, 2.0, 0), Vector3(4.8, 4.0, 4.8))
		c.label("灯台", lp + Vector3(0, 6.0, 2.5), 0.0, Color(1, 1, 1), 0.02)


static func _turbine(c, base: Vector3, yaw: float) -> void:
	c.add_box("plaster", base + Vector3(0, 14.0, 0), Vector3(1.4, 28.0, 1.4))
	c.add_box("plaster", base + Vector3(0, 28.5, 0), Vector3(1.6, 1.6, 4.0), yaw)
	var fwd := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var hub := base + Vector3(0, 28.5, 0) + fwd * 2.2
	for k in 3:
		var a := TAU * k / 3.0 + 0.3
		var dir := Vector3(cos(a) * cos(yaw), sin(a), -cos(a) * sin(yaw))
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, a - PI * 0.5) * Basis.from_scale(Vector3(0.6, 13.0, 0.25))
		c.add_box_xf("plaster", Transform3D(basis, hub + dir * 6.5))
	c.add_box("aviation", base + Vector3(0, 29.6, 0), Vector3(0.5, 0.5, 0.5))
	c.collide(base + Vector3(0, 1.0, 0), Vector3(1.6, 2.0, 1.6))


## Japanese utility poles with wires along the coastal and country roads.
static func _utility_poles(c, rng: RandomNumberGenerator) -> void:
	if not Kenney.available("city-kit-roads", "electricity-pole-single"):
		return
	var t = c.terrain
	for r in t.roads:
		if int(r["mode"]) != 0 or float(r["width"]) < 10.0:
			continue
		var s: PackedVector3Array = r["s"]
		var hw: float = float(r["width"]) * 0.5
		var prev := Vector3.INF
		var i := 10
		while i < s.size() - 10:
			var tg := tangent(s, i, false)
			var l := left_of(tg)
			var p := s[i] + l * (hw + 3.2)
			if c.ZONE.has_point(Vector2(p.x, p.z)) or c.near_road(p.x, p.z, 1.5):
				prev = Vector3.INF
				i += 17
				continue
			p.y = t.height(p.x, p.z)
			var yaw := atan2(l.x, l.z)
			c.kprop("city-kit-roads", "electricity-pole-single", Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 18.0), p))
			c.collide(p + Vector3(0, 1.0, 0), Vector3(0.5, 2.0, 0.5))
			var top := p + Vector3(0, 8.9, 0)
			if prev != Vector3.INF and prev.distance_to(top) < 60.0:
				var mid := (prev + top) * 0.5 + Vector3(0, -0.5, 0)
				var dv := top - prev
				var wy := atan2(dv.x, dv.z)
				var pitch := atan2(-dv.y, Vector2(dv.x, dv.z).length())
				for off: float in [-1.4, 1.4]:
					var o := Basis(Vector3.UP, yaw) * Vector3(0, 0, off)
					c.add_box_xf("wire", Transform3D(Basis(Vector3.UP, wy) * Basis(Vector3.RIGHT, pitch) * Basis.from_scale(Vector3(0.04, 0.04, dv.length())), mid + o))
			prev = top
			i += 17
