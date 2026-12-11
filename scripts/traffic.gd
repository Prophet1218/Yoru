extends Node3D
## City traffic: traffic lights at every crossing and AI cars driving on the
## LEFT side (Japan) through the grid and around the expressway loop.

const CarModel := preload("res://scripts/car_model.gd")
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
# Traffic lights

func _phase(axis: int, group: int) -> int:
	var t := fmod(_t + group * 12.0, CYCLE)
	var start := 0.0 if axis == 0 else 12.0
	var local := t - start
	if local >= 0.0 and local < 9.0:
		return 0 # green
	if local >= 9.0 and local < 11.0:
		return 1 # yellow
	return 2 # red


func light_at(i: int, j: int, axis: int) -> int:
	return _phase(axis, (i + j) % 2)


func _build_signals() -> void:
	var cols := [Color(0.1, 1.0, 0.5), Color(1.0, 0.7, 0.05), Color(1.0, 0.08, 0.05)]
	var xf := {}
	for g in 2:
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
	var p: float = _city.PITCH
	var n: int = _city.N
	for i in range(0, n + 1):
		for j in range(0, n + 1):
			var g := (i + j) % 2
			var ctr := Vector3(i * p, 0.0, j * p)
			var o := hr + 0.9
			var corners := [[Vector3(o, 0, o), 0], [Vector3(-o, 0, -o), 0], [Vector3(o, 0, -o), 1], [Vector3(-o, 0, o), 1]]
			for cn in corners:
				var off: Vector3 = cn[0]
				var axis: int = cn[1]
				var base := ctr + off
				poles.append(Transform3D(Basis.from_scale(Vector3(0.18, 5.0, 0.18)), base + Vector3(0, 2.6, 0)))
				var along := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
				var head_size := Vector3(1.3, 0.35, 0.4) if axis == 0 else Vector3(0.4, 0.35, 1.3)
				heads.append(Transform3D(Basis.from_scale(head_size), base + Vector3(0, 5.2, 0)))
				for c in 3:
					var lp := base + along * ((c - 1) * 0.42) + Vector3(0, 5.42, 0)
					xf["%d_%d_%d" % [g, axis, c]].append(Transform3D(Basis.from_scale(Vector3(0.3, 0.12, 0.3)), lp))
				var cs := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = Vector3(0.3, 2.0, 0.3)
				cs.shape = bs
				cs.position = base + Vector3(0, 1.0, 0)
				body.add_child(cs)
	var box := BoxMesh.new()
	_mm(box, poles, Fx.lit(Color(0.15, 0.15, 0.17), 0.5))
	_mm(box, heads, Fx.lit(Color(0.03, 0.03, 0.035), 0.6))
	for key in xf:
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
	for g in 2:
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
# City cars

func _node_pos(i: int, j: int) -> Vector3:
	return Vector3(i * _city.PITCH, 0.0, j * _city.PITCH)


func _left(f: Vector3) -> Vector3:
	return Vector3(f.z, 0.0, -f.x)


func _valid(i: int, j: int, d: int) -> bool:
	var dv: Vector3 = DIRS[d]
	var ni := i + int(dv.x)
	var nj := j + int(dv.z)
	return ni >= 0 and nj >= 0 and ni <= _city.N and nj <= _city.N


func _spawn_city_car() -> void:
	var i := _rng.randi_range(0, _city.N)
	var j := _rng.randi_range(0, _city.N)
	var d := _rng.randi_range(0, 3)
	if not _valid(i, j, d):
		return
	var kind := _random_kind()
	var car := _make_car(_random_color(kind), kind)
	car["mode"] = "straight"
	car["d"] = d
	car["i"] = i
	car["j"] = j
	_start_straight(car, _rng.randf_range(0.0, 30.0))
	var p: Vector3 = car["pos"]
	for o in _cars:
		if (o["pos"] as Vector3).distance_to(p) < 14.0:
			car["body"].queue_free()
			return
	_cars.append(car)
	_place(car)


func _start_straight(car: Dictionary, s: float) -> void:
	var d: int = car["d"]
	var f: Vector3 = DIRS[d]
	var a := _node_pos(car["i"], car["j"])
	var hr: float = _city.HALF_ROAD
	car["a"] = a + f * (hr + 2.0) + _left(f) * LANE
	car["b"] = a + f * (_city.PITCH - hr - 3.0) + _left(f) * LANE
	car["len"] = (car["b"] as Vector3).distance_to(car["a"])
	car["s"] = s
	car["mode"] = "straight"
	car["fwd"] = f
	car["pos"] = (car["a"] as Vector3) + f * s


func _choose_turn(car: Dictionary) -> int:
	var d: int = car["d"]
	var ni: int = car["i"] + int((DIRS[d] as Vector3).x)
	var nj: int = car["j"] + int((DIRS[d] as Vector3).z)
	var options := []
	if _valid(ni, nj, d):
		options.append(d)
		options.append(d)
	if _valid(ni, nj, (d + 3) % 4):
		options.append((d + 3) % 4)
	if _valid(ni, nj, (d + 1) % 4):
		options.append((d + 1) % 4)
	if options.is_empty():
		return (d + 2) % 4
	return options[_rng.randi() % options.size()]


func _start_turn(car: Dictionary) -> void:
	var d: int = car["d"]
	var f: Vector3 = DIRS[d]
	var ni: int = car["i"] + int(f.x)
	var nj: int = car["j"] + int(f.z)
	var d2 := _choose_turn(car)
	var f2: Vector3 = DIRS[d2]
	var node := _node_pos(ni, nj)
	var hr: float = _city.HALF_ROAD
	var entry: Vector3 = car["b"]
	var exit := node + f2 * (hr + 2.0) + _left(f2) * LANE
	var ctrl := (entry + exit) * 0.5
	if d2 != d:
		ctrl = entry + f * (exit - entry).dot(f)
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
	car["s"] = 0.0
	car["mode"] = "turn"
	car["next_d"] = d2
	car["ni"] = ni
	car["nj"] = nj


func _bez(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return a * (u * u) + b * (2.0 * u * t) + c * (t * t)


func _bez_t(a: Vector3, b: Vector3, c: Vector3, t: float) -> Vector3:
	return ((b - a) * (2.0 * (1.0 - t)) + (c - b) * (2.0 * t)).normalized()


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
	var vmax := 12.0
	var target := vmax
	if car["mode"] == "straight":
		var remaining: float = car["len"] - car["s"]
		var d: int = car["d"]
		var f: Vector3 = DIRS[d]
		var ni: int = car["i"] + int(f.x)
		var nj: int = car["j"] + int(f.z)
		var ph := light_at(ni, nj, d % 2)
		if ph == 2 or (ph == 1 and remaining > 6.0):
			target = minf(target, sqrt(maxf(remaining - 0.5, 0.0) * 2.0 * 6.0))
	else:
		target = 6.5
	target = minf(target, _obstacle_limit(car, _cars, 2.0))
	var v: float = car["speed"]
	var braking := target < v - 0.3
	v = move_toward(v, target, (8.0 if braking else 3.0) * delta)
	car["speed"] = v
	car["s"] = car["s"] + v * delta
	if car["mode"] == "straight":
		if car["s"] >= car["len"]:
			_start_turn(car)
		else:
			car["pos"] = (car["a"] as Vector3) + (car["fwd"] as Vector3) * car["s"]
	if car["mode"] == "turn":
		var t := clampf(car["s"] / car["len"], 0.0, 1.0)
		car["pos"] = _bez(car["p0"], car["p1"], car["p2"], t)
		car["fwd"] = _bez_t(car["p0"], car["p1"], car["p2"], t)
		if t >= 1.0:
			car["d"] = car["next_d"]
			car["i"] = car["ni"]
			car["j"] = car["nj"]
			_start_straight(car, 0.0)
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
