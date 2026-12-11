extends Node3D
## Commuter trains on the elevated railway (two tracks, opposite directions).

const Districts := preload("res://scripts/districts.gd")
const FadeShader := preload("res://shaders/fade.gdshader")

const CARS := 5
const CAR_LEN := 20.0
const X_MIN := -420.0
const X_MAX := 950.0

var night := 0.0
## 0..1 how loud the nearest train should be for the player
var proximity := 0.0

var _player: Node3D
var _trains: Array[Dictionary] = []
var _window_mats: Array[ShaderMaterial] = []
var _rng := RandomNumberGenerator.new()


func setup(player: Node3D) -> void:
	_player = player
	_rng.seed = 31
	var stripes := [Color(0.1, 0.6, 0.3), Color(0.95, 0.5, 0.1)]
	for k in 2:
		var dir := 1.0 if k == 0 else -1.0
		var tz := Districts.VIA_Z + (2.0 if k == 0 else -2.0)
		var root := Node3D.new()
		add_child(root)
		var body := _mat(Color(0.75, 0.77, 0.8), 0.0, Color.BLACK)
		var stripe := _mat(stripes[k], 0.0, Color.BLACK)
		var roof := _mat(Color(0.25, 0.26, 0.28), 0.0, Color.BLACK)
		var win := _mat(Color(0.1, 0.1, 0.12), 2.0, Color(1.0, 0.92, 0.75))
		_window_mats.append(win)
		var head := _mat(Color(1, 1, 1), 5.0, Color(1.0, 0.95, 0.85))
		var tail := _mat(Color(0.5, 0, 0), 4.0, Color(1.0, 0.1, 0.05))
		var y := Districts.VIA_Y
		for i in CARS:
			var cx := -i * (CAR_LEN + 0.6) * dir
			_box(root, Vector3(cx, y + 1.9, 0), Vector3(CAR_LEN - 0.3, 3.1, 2.9), body)
			_box(root, Vector3(cx, y + 1.25, 0), Vector3(CAR_LEN - 0.25, 0.28, 2.95), stripe)
			_box(root, Vector3(cx, y + 2.45, 0), Vector3(CAR_LEN - 2.0, 0.8, 2.96), win)
			_box(root, Vector3(cx, y + 3.55, 0), Vector3(CAR_LEN - 0.8, 0.25, 2.5), roof)
		_box(root, Vector3((CAR_LEN * 0.5) * dir, y + 1.1, 0), Vector3(0.1, 0.25, 2.0), head)
		_box(root, Vector3(-((CARS - 1) * (CAR_LEN + 0.6) + CAR_LEN * 0.5) * dir, y + 1.1, 0), Vector3(0.1, 0.25, 2.0), tail)
		var start := X_MIN if dir > 0.0 else X_MAX
		root.position = Vector3(start + _rng.randf_range(0.0, 300.0) * dir, 0.0, tz)
		_trains.append({"node": root, "dir": dir, "speed": 24.0, "wait": 0.0})


func _mat(c: Color, energy: float, em: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FadeShader
	m.set_shader_parameter("color", c)
	m.set_shader_parameter("emission_color", em)
	m.set_shader_parameter("emission_energy", energy)
	m.set_shader_parameter("roughness", 0.35)
	m.set_shader_parameter("metallic", 0.4)
	return m


func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


func _process(delta: float) -> void:
	if _player == null:
		return
	for w in _window_mats:
		w.set_shader_parameter("emission_energy", lerpf(0.3, 2.2, night))
	var near := 0.0
	var pp := _player.global_position
	for t in _trains:
		var node: Node3D = t["node"]
		var dir: float = t["dir"]
		if float(t["wait"]) > 0.0:
			t["wait"] = float(t["wait"]) - delta
			if float(t["wait"]) <= 0.0:
				node.position.x = X_MIN if dir > 0.0 else X_MAX
				node.visible = true
			continue
		node.position.x += dir * float(t["speed"]) * delta
		if (dir > 0.0 and node.position.x > X_MAX + CARS * CAR_LEN) or (dir < 0.0 and node.position.x < X_MIN - CARS * CAR_LEN):
			t["wait"] = _rng.randf_range(10.0, 30.0)
			node.visible = false
			continue
		var length := CARS * (CAR_LEN + 0.6)
		var head_x := node.position.x
		var tail_x := head_x - length * dir
		var cx := clampf(pp.x, minf(head_x, tail_x), maxf(head_x, tail_x))
		var d := Vector2(cx - pp.x, node.position.z - pp.z).length()
		near = maxf(near, clampf(1.0 - d / 70.0, 0.0, 1.0))
	proximity = near
