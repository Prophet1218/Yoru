extends Node3D
## City traffic: traffic lights at every crossing and AI cars driving on the
## LEFT side (Japan) through the grid and around the expressway loop.

const CarModel := preload("res://scripts/car_model.gd")
const Kenney := preload("res://scripts/kenney.gd")
const Fx := preload("res://scripts/fx.gd")

const CYCLE := 24.0
const LANE := 3.6
const DIRS := [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]
const COLORS := [
	Color(0.9, 0.9, 0.92), Color(0.06, 0.06, 0.07), Color(0.75, 0.06, 0.06), Color(0.15, 0.3, 0.6),
	Color(0.55, 0.56, 0.6), Color(0.95, 0.85, 0.2), Color(0.1, 0.35, 0.2), Color(0.85, 0.45, 0.1),
]
const CITY_CARS := 18
const LOOP_CARS := 12

var night := 0.0

var _city
var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _light_mats := {}
var _light_state := {}
var _cars: Array[Dictionary] = []
var _loop_cars: Array[Dictionary] = []
var _loop := PackedVector3Array()
var _loop_len := 0.0


func setup(city, player: Node3D) -> void:
	_city = city
	_player = player
	_rng.seed = 4242
	_prepare_edges()
	_build_signals()
	_loop = city.loop_samples
	_loop_len = _loop.size() * 2.0
	var tries := 0
	while _cars.size() < CITY_CARS and tries < 400:
		tries += 1
		_spawn_city_car()
	for k in LOOP_CARS:
		_spawn_loop_car(k)


# ===========================================================================
# Traffic lights (only at crossings of 3+ streets)

func _phase(axis: int, group: int) -> int:
	var t := fmod(_t + group * 6.0, CYCLE)
	var local := t - (0.0 if axis == 0 else 12.0)
	if local >= 0.0 and local < 9.0:
		return 0
	if local >= 9.0 and local < 11.0:
		return 1
	return 2


func _axis_of(v: Vector3) -> int:
	return 0 if absf(v.x) > absf(v.z) else 1


func light_for(node: int, dir_in: Vector3) -> int:
	if not _city.node_signal[node]:
		return 0
	return _phase(_axis_of(dir_in), node % 4)


func _build_signals() -> void:
	var cols := [Color(0.1, 1.0, 0.5), Color(1.0, 0.7, 0.05), Color(1.0, 0.08, 0.05)]
	var xf := {}
	for g in 4:
		for axis in 2:
			for c in 3:
				var key := "%d_%d_%d" % [g, axis, c]
				_light_mats[key] = Fx.emissive(cols[c], 0.2)
				xf[key] = []
	var poles := []
	var heads := []
	var body := StaticBody3D.new()
	add_child(body)
	var hr: float = _city.HALF_ROAD
	var arms := []
	for ni in _city.nodes.size():
		if not _city.node_signal[ni]:
			continue
		var g: int = ni % 4
		for ei in _city.node_edges[ni]:
			var trim: float = _city.trim_of(ni, ei)
			var e: Dictionary = _city.edges[ei]
			var s: PackedVector3Array = e["s"]
			var from_a: bool = e["a"] == ni
			var idx: int = _city._trim_index(s, from_a, trim + 1.0)
			var nxt := clampi(idx + (2 if from_a else -2), 0, s.size() - 1)
			var out := (s[nxt] - s[idx]).normalized() # away from the junction
			out.y = 0.0
			var axis := _axis_of(out)
			var l := Vector3(out.z, 0, -out.x)
			# Approaching cars drive on the left (the -l side): pole on that kerb,
			# arm reaching over their lane, lamps facing them.
			var base := s[idx] - l * (hr + 0.7)
			var yaw := atan2(l.x, l.z)
			poles.append(Transform3D(Basis.from_scale(Vector3(0.2, 5.6, 0.2)), base + Vector3(0, 2.8, 0)))
			arms.append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.12, 0.12, 4.4)), base + l * 2.2 + Vector3(0, 5.45, 0)))
			var head := base + l * 3.9 + Vector3(0, 5.2, 0)
			heads.append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.36, 0.38, 1.4)), head))
			for c in 3:
				# green on the driver's left, red on the right (Japanese layout)
				var lp := head + l * ((c - 1) * 0.43) + out * 0.12 + Vector3(0, 0.2, 0)
				xf["%d_%d_%d" % [g, axis, c]].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.36, 0.1, 0.34)), lp))
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(0.3, 2.0, 0.3)
			cs.shape = bs
			cs.position = base + Vector3(0, 1.0, 0)
			body.add_child(cs)
	var box := BoxMesh.new()
	_mm(box, poles, Fx.lit(Color(0.15, 0.15, 0.17), 0.5))
	_mm(box, arms, Fx.lit(Color(0.15, 0.15, 0.17), 0.5))
	_mm(box, heads, Fx.lit(Color(0.03, 0.03, 0.035), 0.6))
	for key in xf:
		if (xf[key] as Array).size() > 0:
			_mm(box, xf[key], _light_mats[key])


func _mm(mesh: Mesh, xforms: Array, mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _update_signals() -> void:
	for g in 4:
		for axis in 2:
			var ph := _phase(axis, g)
			var key := "%d_%d" % [g, axis]
			if _light_state.get(key, -1) == ph:
				continue
			_light_state[key] = ph
			for c in 3:
				var m: StandardMaterial3D = _light_mats["%d_%d_%d" % [g, axis, c]]
				m.emission_energy_multiplier = 6.0 if c == ph else 0.15


# ===========================================================================
# Car bodies

func _make_car(color: Color, kind: int) -> Dictionary:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.8, 1.2, 4.4)
	cs.shape = bs
	cs.position = Vector3(0, 0.6, 0)
	body.add_child(cs)
	var m := CarModel.new()
	body.add_child(m)
	var model: String = "taxi" if kind == 2 else Kenney.TRAFFIC[_rng.randi() % Kenney.TRAFFIC.size()]
	if not m.build_kenney(model, true):
		if kind == 1:
			m.build_van(color)
		else:
			m.build(color, true)
		if kind == 2:
			m.add_taxi_sign()
	add_child(body)
	return {"body": body, "model": m, "speed": 0.0, "pos": Vector3.ZERO, "fwd": Vector3.FORWARD}


func _random_kind() -> int:
	var r := _rng.randf()
	if r < 0.2:
		return 1
	if r < 0.4:
		return 2
	return 0


func _random_color(kind: int) -> Color:
	if kind == 2:
		return [Color(0.06, 0.06, 0.07), Color(0.95, 0.75, 0.1), Color(0.1, 0.3, 0.2)][_rng.randi() % 3]
	return COLORS[_rng.randi() % COLORS.size()]


# ===========================================================================
# City cars (road graph)

func _left(f: Vector3) -> Vector3:
	return Vector3(f.z, 0.0, -f.x)


func _prepare_edges() -> void:
	for e in _city.edges:
		var s: PackedVector3Array = e["s"]
		var cum := PackedFloat32Array()
		var d := 0.0
		cum.append(0.0)
		for i in range(1, s.size()):
			d += s[i].distance_to(s[i - 1])
			cum.append(d)
		e["cum"] = cum
		e["len"] = d


## Centre point and travel direction on edge e at distance `dist` from its start node.
func _edge_at(e: Dictionary, dist: float, forward: bool) -> Array:
	var s: PackedVector3Array = e["s"]
	var cum: PackedFloat32Array = e["cum"]
	var length: float = e["len"]
	var d := clampf(dist if forward else length - dist, 0.0, length)
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if cum[mid] < d:
			lo = mid
		else:
			hi = mid
	var seg := maxf(cum[hi] - cum[lo], 0.0001)
	var p := s[lo].lerp(s[hi], (d - cum[lo]) / seg)
	var t := (s[hi] - s[lo]).normalized()
	if not forward:
		t = -t
	return [p, t]


func _spawn_city_car() -> void:
	var ei := _rng.randi_range(0, _city.edges.size() - 1)
	var e: Dictionary = _city.edges[ei]
	var length: float = e["len"]
	if length < 30.0:
		return
	var kind := _random_kind()
	var car := _make_car(_random_color(kind), kind)
	car["e"] = ei
	car["fw"] = _rng.randf() < 0.5
	car["mode"] = "straight"
	var e0: Dictionary = _city.edges[ei]
	var tmax: float = maxf(_city.trim_of(e0["a"], ei), _city.trim_of(e0["b"], ei))
	var lo: float = tmax + 2.0
	var hi: float = length - tmax - 6.0
	if hi <= lo:
		car["body"].queue_free()
		return
	car["s"] = _rng.randf_range(lo, hi)
	_update_pos(car)
	var p: Vector3 = car["pos"]
	for o in _cars:
		if (o["pos"] as Vector3).distance_to(p) < 14.0:
			car["body"].queue_free()
			return
	_cars.append(car)
	_place(car)


func _update_pos(car: Dictionary) -> void:
	var e: Dictionary = _city.edges[car["e"]]
	var r := _edge_at(e, car["s"], car["fw"])
	var t: Vector3 = r[1]
	car["fwd"] = t
	car["pos"] = (r[0] as Vector3) + _left(t) * LANE


func _end_node(car: Dictionary) -> int:
	var e: Dictionary = _city.edges[car["e"]]
	return e["b"] if car["fw"] else e["a"]


func _start_turn(car: Dictionary) -> void:
	var node := _end_node(car)
	var options: Array = (_city.node_edges[node] as Array).duplicate()
	if options.size() > 1:
		options.erase(car["e"])
	var ne: int = options[_rng.randi() % options.size()]
	var e2: Dictionary = _city.edges[ne]
	var fw2: bool = e2["a"] == node
	var start: float = _city.trim_of(node, ne) + 2.0
	var r := _edge_at(e2, start, fw2)
	var t2: Vector3 = r[1]
	var exit := (r[0] as Vector3) + _left(t2) * LANE
	var entry: Vector3 = car["pos"]
	var ctrl: Vector3 = _city.nodes[node]
	ctrl = ctrl + (_left(car["fwd"]) + _left(t2)) * (LANE * 0.5)
	car["p0"] = entry
	car["p1"] = ctrl
	car["p2"] = exit
	var length := 0.0
	var prev := entry
	for k in range(1, 9):
		var q := _bez(entry, ctrl, exit, k / 8.0)
		length += prev.distance_to(q)
		prev = q
	car["len"] = maxf(length, 0.5)
	car["t"] = 0.0
	car["mode"] = "turn"
	car["next_e"] = ne
	car["next_fw"] = fw2


func _bez(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return a * (u * u) + b * (2.0 * u * t) + c * (t * t)


func _bez_t(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	var d := (b - a) * (2.0 * (1.0 - t)) + (c - b) * (2.0 * t)
	return d.normalized() if d.length() > 0.001 else Vector3.FORWARD


func _obstacle_limit(car: Dictionary, all: Array, lateral: float) -> float:
	var p: Vector3 = car["pos"]
	var f: Vector3 = car["fwd"]
	var l := _left(f)
	var limit := INF
	for o in all:
		if is_same(o, car):
			continue
		var rel: Vector3 = (o["pos"] as Vector3) - p
		var ahead := rel.dot(f)
		if ahead <= 0.0 or ahead > 16.0:
			continue
		if absf(rel.dot(l)) > lateral:
			continue
		if (o["fwd"] as Vector3).dot(f) < 0.2:
			continue
		limit = minf(limit, maxf(0.0, (ahead - 7.0) * 1.3))
	var pr := _player.global_position - p
	var pa := pr.dot(f)
	if pa > 0.0 and pa < 18.0 and absf(pr.dot(l)) < 2.6:
		limit = minf(limit, maxf(0.0, (pa - 7.0) * 1.2))
	return limit


func _update_city_car(car: Dictionary, delta: float) -> void:
	var target := 12.0
	if car["mode"] == "straight":
		var e: Dictionary = _city.edges[car["e"]]
		var stop: float = float(e["len"]) - _city.trim_of(_end_node(car), car["e"]) - 4.8
		var remaining: float = stop - float(car["s"])
		var ph := light_for(_end_node(car), car["fwd"])
		if ph == 2 or (ph == 1 and remaining > 6.0):
			target = minf(target, sqrt(maxf(remaining - 0.5, 0.0) * 2.0 * 6.0))
		if remaining < 12.0:
			target = minf(target, 8.0)
	else:
		target = 6.5
	target = minf(target, _obstacle_limit(car, _cars, 2.0))
	var v: float = car["speed"]
	var braking := target < v - 0.3
	v = move_toward(v, target, (8.0 if braking else 3.0) * delta)
	car["speed"] = v
	if car["mode"] == "straight":
		car["s"] = float(car["s"]) + v * delta
		var e: Dictionary = _city.edges[car["e"]]
		if float(car["s"]) >= float(e["len"]) - _city.trim_of(_end_node(car), car["e"]) - 4.8:
			_start_turn(car)
		else:
			_update_pos(car)
	if car["mode"] == "turn":
		car["t"] = float(car["t"]) + v * delta
		var t := clampf(float(car["t"]) / float(car["len"]), 0.0, 1.0)
		car["pos"] = _bez(car["p0"], car["p1"], car["p2"], t)
		car["fwd"] = _bez_t(car["p0"], car["p1"], car["p2"], t)
		if t >= 1.0:
			var jn := _end_node(car)
			car["e"] = car["next_e"]
			car["fw"] = car["next_fw"]
			car["s"] = _city.trim_of(jn, car["e"]) + 2.0
			car["mode"] = "straight"
			_update_pos(car)
	car["braking"] = braking or v < 0.2
	_place(car)


func _place(car: Dictionary) -> void:
	var f: Vector3 = car["fwd"]
	var body: AnimatableBody3D = car["body"]
	body.global_transform = Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), car["pos"])


# ===========================================================================
# Expressway loop cars

func _loop_pos(s: float) -> Vector3:
	var n := _loop.size()
	var x := fposmod(s, _loop_len) / 2.0
	var i := int(floor(x)) % n
	return _loop[i].lerp(_loop[(i + 1) % n], x - floor(x))


func _spawn_loop_car(k: int) -> void:
	if _loop.size() < 10:
		return
	var kind := _random_kind()
	var car := _make_car(_random_color(kind), kind)
	car["s"] = _loop_len * k / LOOP_CARS + _rng.randf_range(0.0, 40.0)
	car["dir"] = 1.0 if k % 2 == 0 else -1.0
	car["lane"] = [2.0, 6.0, 10.0][_rng.randi() % 3]
	car["vmax"] = _rng.randf_range(20.0, 30.0)
	car["speed"] = car["vmax"]
	_loop_cars.append(car)
	_update_loop_car(car, 0.0)


func _update_loop_car(car: Dictionary, delta: float) -> void:
	var dir: float = car["dir"]
	var target: float = car["vmax"]
	target = minf(target, _obstacle_limit(car, _loop_cars, 1.8) * 2.0 + 0.0)
	var v: float = car["speed"]
	var braking := target < v - 0.3
	v = move_toward(v, target, (9.0 if braking else 2.5) * delta)
	car["speed"] = v
	car["s"] = fposmod(car["s"] + v * delta * dir, _loop_len)
	var s: float = car["s"]
	var p := _loop_pos(s)
	var p2 := _loop_pos(s + 2.0 * dir)
	var f := (p2 - p)
	f.y = 0.0
	f = f.normalized()
	car["fwd"] = f
	car["pos"] = p + _left(f) * float(car["lane"])
	car["braking"] = braking
	_place(car)


# ===========================================================================

func _physics_process(delta: float) -> void:
	if _city == null:
		return
	_t += delta
	_update_signals()
	for car in _cars:
		_update_city_car(car, delta)
	for car in _loop_cars:
		_update_loop_car(car, delta)


func _process(delta: float) -> void:
	var lights := night > 0.35
	for car in _cars:
		var m = car["model"]
		m.set_headlights(lights, delta)
		m.set_brake(car.get("braking", false))
	for car in _loop_cars:
		var m = car["model"]
		m.set_headlights(lights, delta)
		m.set_brake(car.get("braking", false))
