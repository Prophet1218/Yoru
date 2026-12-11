extends Node3D
## People walking around the blocks (clear umbrellas when it rains), stepping
## aside when a car comes close, and spectators who cheer when you drift by.

const COUNT := 90
const SPECTATOR_MAX := 70

var rain := 0.0

var _player
var _peds: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _body_mesh: CapsuleMesh
var _head_mesh: SphereMesh
var _umb_mesh: CylinderMesh
var _clothes: Array[StandardMaterial3D] = []
var _skins: Array[StandardMaterial3D] = []
var _umbrellas: Array[StandardMaterial3D] = []
var _paths: Array[PackedVector3Array] = []
var _ends := {} # "pathindex_end" -> Array of [path, end]


func setup(city, player) -> void:
	_player = player
	_rng.seed = 777
	_body_mesh = CapsuleMesh.new()
	_body_mesh.radius = 0.2
	_body_mesh.height = 1.45
	_body_mesh.radial_segments = 8
	_body_mesh.rings = 2
	_head_mesh = SphereMesh.new()
	_head_mesh.radius = 0.13
	_head_mesh.height = 0.26
	_head_mesh.radial_segments = 8
	_head_mesh.rings = 4
	_umb_mesh = CylinderMesh.new()
	_umb_mesh.top_radius = 0.03
	_umb_mesh.bottom_radius = 0.6
	_umb_mesh.height = 0.28
	_umb_mesh.radial_segments = 10
	_umb_mesh.rings = 1
	for c in [Color(0.08, 0.08, 0.1), Color(0.2, 0.22, 0.3), Color(0.55, 0.12, 0.12), Color(0.85, 0.85, 0.8),
			Color(0.15, 0.35, 0.55), Color(0.35, 0.3, 0.22), Color(0.6, 0.45, 0.2), Color(0.5, 0.2, 0.45),
			Color(0.1, 0.3, 0.2), Color(0.9, 0.6, 0.65)]:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.8
		_clothes.append(m)
	for c in [Color(0.93, 0.78, 0.65), Color(0.85, 0.65, 0.5), Color(0.6, 0.42, 0.3)]:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		_skins.append(m)
	var clear := StandardMaterial3D.new()
	clear.albedo_color = Color(0.9, 0.95, 1.0, 0.4)
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.roughness = 0.1
	clear.cull_mode = BaseMaterial3D.CULL_DISABLED
	_umbrellas.append(clear)
	_umbrellas.append(clear)
	for c in [Color(0.7, 0.08, 0.1), Color(0.08, 0.1, 0.25), Color(0.05, 0.05, 0.05)]:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_umbrellas.append(m)

	_paths = city.walk_paths
	_link_paths()
	if not _paths.is_empty():
		for k in COUNT:
			var pi := _rng.randi() % _paths.size()
			var p := _make_person()
			p["mode"] = "path"
			p["path"] = pi
			p["dir"] = 1 if _rng.randf() < 0.5 else -1
			p["i"] = _rng.randi() % maxi((_paths[pi] as PackedVector3Array).size() - 1, 1)
			p["f"] = 0.0
			p["speed"] = _rng.randf_range(1.0, 1.6)
			p["static"] = false
			_peds.append(p)
	var rings: Array[Rect2] = city.walk_rings
	if not rings.is_empty():
		for k in 20:
			var r: Rect2 = rings[_rng.randi() % rings.size()]
			var p := _make_person()
			p["ring"] = r
			p["perim"] = 2.0 * (r.size.x + r.size.y)
			p["t"] = _rng.randf() * float(p["perim"])
			p["speed"] = _rng.randf_range(1.0, 1.6)
			p["dir"] = 1.0 if _rng.randf() < 0.5 else -1.0
			p["static"] = false
			p["mode"] = "ring"
			_peds.append(p)
	var spots: Array = city.spectators.duplicate()
	spots.shuffle()
	for k in mini(SPECTATOR_MAX, spots.size()):
		var s: Array = spots[k]
		var p := _make_person()
		p["static"] = true
		p["base"] = s[0]
		p["yaw"] = float(s[1]) + _rng.randf_range(-0.4, 0.4)
		_peds.append(p)


func _link_paths() -> void:
	for a in _paths.size():
		for ea in 2:
			var pa: PackedVector3Array = _paths[a]
			var qa := pa[0] if ea == 0 else pa[pa.size() - 1]
			var list := []
			for b in _paths.size():
				if b == a:
					continue
				var pb: PackedVector3Array = _paths[b]
				for eb in 2:
					var qb := pb[0] if eb == 0 else pb[pb.size() - 1]
					if qa.distance_to(qb) < 24.0:
						list.append([b, eb])
			_ends["%d_%d" % [a, ea]] = list


func _advance_path(p: Dictionary, delta: float) -> Vector3:
	if p.has("cross"):
		var c: Array = p["cross"]
		var a: Vector3 = c[0]
		var b: Vector3 = c[1]
		var t: float = float(c[2]) + float(p["speed"]) * delta / maxf(a.distance_to(b), 0.1)
		if t >= 1.0:
			p.erase("cross")
			return b
		c[2] = t
		return a.lerp(b, t)
	var path: PackedVector3Array = _paths[p["path"]]
	var i: int = p["i"]
	var dir: int = p["dir"]
	var j := i + dir
	if j < 0 or j >= path.size():
		# End of this sidewalk: cross to a neighbouring one or turn back
		var end := 0 if dir < 0 else 1
		var options: Array = _ends.get("%d_%d" % [p["path"], end], [])
		if options.is_empty() or _rng.randf() < 0.15:
			p["dir"] = -dir
			return path[i]
		var o: Array = options[_rng.randi() % options.size()]
		var np: PackedVector3Array = _paths[o[0]]
		var start_i: int = 0 if int(o[1]) == 0 else np.size() - 1
		p["cross"] = [path[i], np[start_i], 0.0]
		p["path"] = o[0]
		p["i"] = start_i
		p["dir"] = 1 if start_i == 0 else -1
		return path[i]
	var a2 := path[i]
	var b2 := path[j]
	var f: float = float(p["f"]) + float(p["speed"]) * delta / maxf(a2.distance_to(b2), 0.05)
	if f >= 1.0:
		p["i"] = j
		p["f"] = 0.0
		return b2
	p["f"] = f
	return a2.lerp(b2, f)


func _make_person() -> Dictionary:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh
	body.material_override = _clothes[_rng.randi() % _clothes.size()]
	body.position = Vector3(0, 0.85, 0)
	root.add_child(body)
	var head := MeshInstance3D.new()
	head.mesh = _head_mesh
	head.material_override = _skins[_rng.randi() % _skins.size()]
	head.position = Vector3(0, 1.68, 0)
	root.add_child(head)
	var umb := MeshInstance3D.new()
	umb.mesh = _umb_mesh
	umb.material_override = _umbrellas[_rng.randi() % _umbrellas.size()]
	umb.position = Vector3(0.1, 2.05, 0)
	umb.visible = false
	umb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(umb)
	var sc := _rng.randf_range(0.9, 1.1)
	root.scale = Vector3(sc, sc, sc)
	add_child(root)
	return {"node": root, "umb": umb, "flee": Vector2.ZERO, "phase": _rng.randf() * TAU, "umb_at": _rng.randf_range(0.08, 0.35), "cheer": 0.0}


func _ring_point(r: Rect2, t: float) -> Array:
	var w := r.size.x
	var h := r.size.y
	t = fposmod(t, 2.0 * (w + h))
	if t < w:
		return [Vector2(r.position.x + t, r.position.y), Vector2(1, 0)]
	t -= w
	if t < h:
		return [Vector2(r.end.x, r.position.y + t), Vector2(0, 1)]
	t -= h
	if t < w:
		return [Vector2(r.end.x - t, r.end.y), Vector2(-1, 0)]
	t -= w
	return [Vector2(r.position.x, r.end.y - t), Vector2(0, -1)]


var _frame := 0


func _process(frame_delta: float) -> void:
	if _player == null:
		return
	_frame += 1
	var pp: Vector3 = _player.global_position
	var player_speed: float = _player.speed
	var drifting: bool = _player.rear_slip > 0.4 and player_speed > 6.0
	var pi := 0
	for p in _peds:
		pi += 1
		var node: Node3D = p["node"]
		# Far away walkers update every 8th frame only
		var acc: float = float(p.get("acc", 0.0)) + frame_delta
		var far := absf(node.position.x - pp.x) + absf(node.position.z - pp.z) > 140.0
		if far and (pi + _frame) % 8 != 0:
			p["acc"] = acc
			continue
		p["acc"] = 0.0
		var delta: float = minf(acc, 0.5)
		var umb: MeshInstance3D = p["umb"]
		umb.visible = rain > float(p["umb_at"])
		if p["static"]:
			var base: Vector3 = p["base"]
			var d := Vector2(base.x - pp.x, base.z - pp.z).length()
			if drifting and d < 30.0:
				p["cheer"] = 1.5
			var cheer: float = maxf(float(p["cheer"]) - delta, 0.0)
			p["cheer"] = cheer
			p["phase"] = float(p["phase"]) + delta * (9.0 if cheer > 0.0 else 1.5)
			var hop := absf(sin(float(p["phase"]))) * (0.35 if cheer > 0.0 else 0.02)
			node.position = base + Vector3(0, 0.12 + hop, 0)
			node.rotation.y = float(p["yaw"])
			continue
		var pos2: Vector2
		var dir2: Vector2
		if p["mode"] == "path":
			var before := Vector3(node.position.x, 0, node.position.z) - Vector3((p["flee"] as Vector2).x, 0, (p["flee"] as Vector2).y)
			var q := _advance_path(p, delta)
			pos2 = Vector2(q.x, q.z)
			var mv := pos2 - Vector2(before.x, before.z)
			dir2 = mv.normalized() if mv.length() > 0.001 else Vector2(0, -1)
		else:
			p["t"] = float(p["t"]) + float(p["speed"]) * float(p["dir"]) * delta
			var rp: Array = _ring_point(p["ring"], p["t"])
			pos2 = rp[0]
			dir2 = (rp[1] as Vector2) * float(p["dir"])
		# Step aside when a car comes close
		var flee: Vector2 = p["flee"]
		var away := Vector2(pos2.x + flee.x - pp.x, pos2.y + flee.y - pp.z)
		var dist := away.length()
		if dist < 7.0 and player_speed > 2.0 and dist > 0.01:
			flee += away / dist * (7.0 - dist) * 2.5 * delta
			if flee.length() > 3.0:
				flee = flee.normalized() * 3.0
		else:
			flee = flee.move_toward(Vector2.ZERO, delta * 0.8)
		p["flee"] = flee
		p["phase"] = float(p["phase"]) + delta * float(p["speed"]) * 6.0
		var bob := absf(sin(float(p["phase"]))) * 0.05
		node.position = Vector3(pos2.x + flee.x, 0.12 + bob, pos2.y + flee.y)
		node.rotation.y = atan2(-dir2.x, -dir2.y)
