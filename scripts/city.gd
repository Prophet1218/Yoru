extends Node3D
## Procedurally built neon night district: road grid, buildings with lit
## windows, neon signs, street lights, vending machines, parking lots and a
## small shrine park. Repeated geometry is batched with MultiMesh.

const Fx := preload("res://scripts/fx.gd")
const CarModel := preload("res://scripts/car_model.gd")
const BuildingShader := preload("res://shaders/building.gdshader")
const GroundShader := preload("res://shaders/ground.gdshader")
const FoliageShader := preload("res://shaders/foliage.gdshader")

const N := 6 # drivable blocks per side
const BLOCK := 46.0
const ROAD := 14.0
const PITCH := BLOCK + ROAD
const WALK := 3.0
const EXTENT := N * PITCH
const POOL_Y := 0.14

const NEON := [
	Color(1.0, 0.15, 0.6), Color(0.1, 0.9, 1.0), Color(0.65, 0.25, 1.0),
	Color(1.0, 0.7, 0.15), Color(0.2, 1.0, 0.45), Color(1.0, 0.2, 0.15),
]
const WORDS := ["ラーメン", "カラオケ", "居酒屋", "寿司", "焼肉", "喫茶", "ホテル", "酒", "夜", "湾岸", "ゲーム", "バー", "峠", "走"]
const CAR_COLORS := [
	Color(0.85, 0.85, 0.88), Color(0.08, 0.08, 0.09), Color(0.7, 0.05, 0.07),
	Color(0.9, 0.55, 0.05), Color(0.1, 0.35, 0.2), Color(0.55, 0.56, 0.6),
]
const SHADOW_KEYS := ["b0", "b1", "b2", "b3", "torii", "leaf", "trunk", "wood", "roof", "pole", "vend0", "vend1", "vend2", "stone"]
const WET_KEYS := ["walk", "lot", "concrete", "stone", "mark", "pole"]
const LAMP_COLOR := Color(1.0, 0.74, 0.45)

var spawn_position := Vector3(3.0 * PITCH, 0.0, 3.0 * PITCH + 24.0)

var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _mats := {}
var _boxes := {}
var _planes := {}
var _pools := {}
var _pool_colors := {}
var _labels: Array[Dictionary] = []
var _lamps: Array[SpotLight3D] = []
var _night_lights: Array[Light3D] = [] # neon / vending / lantern lights with their base energy in meta
var _shadowed: Array[SpotLight3D] = []
var _night := -1.0
var _wet := -1.0
var _base_rough := {}
var _base_albedo := {}


func build() -> void:
	_rng.seed = 7311
	_body = StaticBody3D.new()
	add_child(_body)
	_setup_materials()
	_ground()
	for bx in range(-1, N + 1):
		for bz in range(-1, N + 1):
			_block(bx, bz)
	_street_lights()
	_bounds()
	_flush()


# --------------------------------------------------------------------------
# Materials

func _setup_materials() -> void:
	_mats["asphalt"] = Fx.lit(Color(0.05, 0.05, 0.065), 0.55)
	_mats["mark"] = Fx.lit(Color(0.75, 0.75, 0.72))
	_mats["walk"] = Fx.lit(Color(0.13, 0.13, 0.16))
	_mats["lot"] = Fx.lit(Color(0.075, 0.075, 0.09))
	_mats["grass"] = Fx.lit(Color(0.05, 0.11, 0.07))
	_mats["pole"] = Fx.lit(Color(0.12, 0.12, 0.14))
	_mats["concrete"] = Fx.lit(Color(0.3, 0.3, 0.32))
	_mats["sign_back"] = Fx.lit(Color(0.03, 0.03, 0.04))
	_mats["torii"] = Fx.lit(Color(0.75, 0.08, 0.05))
	_mats["trunk"] = Fx.lit(Color(0.16, 0.1, 0.07))
	var leaf := ShaderMaterial.new()
	leaf.shader = FoliageShader
	_mats["leaf"] = leaf
	_mats["wood"] = Fx.lit(Color(0.2, 0.12, 0.08))
	_mats["roof"] = Fx.lit(Color(0.08, 0.08, 0.1))
	_mats["stone"] = Fx.lit(Color(0.35, 0.35, 0.36))
	_mats["lamp"] = Fx.emissive(Color(1.0, 0.78, 0.5), 4.0)
	_mats["lamp_cool"] = Fx.emissive(Color(0.75, 0.88, 1.0), 4.0)
	_mats["lantern"] = Fx.emissive(Color(1.0, 0.6, 0.3), 3.0)
	_mats["vend_face"] = Fx.emissive(Color(0.85, 0.95, 1.0), 2.2)
	_mats["vend0"] = Fx.lit(Color(0.7, 0.08, 0.08))
	_mats["vend1"] = Fx.lit(Color(0.1, 0.25, 0.7))
	_mats["vend2"] = Fx.lit(Color(0.85, 0.85, 0.85))

	for key: String in WET_KEYS:
		var wm: StandardMaterial3D = _mats[key]
		_base_rough[key] = wm.roughness
		_base_albedo[key] = wm.albedo_color

	var bases := [Color(0.11, 0.11, 0.15), Color(0.15, 0.12, 0.14), Color(0.09, 0.11, 0.14), Color(0.16, 0.15, 0.17)]
	for i in 4:
		var m := ShaderMaterial.new()
		m.shader = BuildingShader
		m.set_shader_parameter("base_color", bases[i])
		m.set_shader_parameter("seed", float(i) * 13.7)
		_mats["b%d" % i] = m

	for i in NEON.size():
		var c: Color = NEON[i]
		_mats["neon%d" % i] = Fx.emissive(c, 4.5)
		_pool_colors["neon%d" % i] = Fx.scaled(c, 0.42)
	_pool_colors["warm"] = Fx.scaled(Color(1.0, 0.62, 0.32), 0.5)
	_pool_colors["cool"] = Fx.scaled(Color(0.6, 0.78, 1.0), 0.4)
	_pool_colors["vend"] = Fx.scaled(Color(0.75, 0.9, 1.0), 0.38)
	_pool_colors["lantern"] = Fx.scaled(Color(1.0, 0.55, 0.25), 0.5)


# --------------------------------------------------------------------------
# Batching helpers

func _add_box(key: String, center: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	if not _boxes.has(key):
		_boxes[key] = []
	_boxes[key].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(size), center))


func _add_plane(key: String, center: Vector3, size: Vector2, yaw: float = 0.0) -> void:
	if not _planes.has(key):
		_planes[key] = []
	_planes[key].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(size.x, 1.0, size.y)), center))


func _pool(key: String, pos: Vector3, diameter: float) -> void:
	if not _pools.has(key):
		_pools[key] = []
	_pools[key].append(Transform3D(Basis.from_scale(Vector3(diameter, 1.0, diameter)), Vector3(pos.x, POOL_Y, pos.z)))


func _collide(center: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), center)
	_body.add_child(cs)


func _multimesh(mesh: Mesh, xforms: Array, mat: Material, shadows: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _flush() -> void:
	var box := BoxMesh.new()
	for key in _boxes:
		_multimesh(box, _boxes[key], _mats[key], SHADOW_KEYS.has(key))
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	for key in _planes:
		_multimesh(plane, _planes[key], _mats[key], false)
	for key in _pools:
		_multimesh(plane, _pools[key], Fx.pool_material(_pool_colors[key]), false)


# --------------------------------------------------------------------------
# Roads

func _ground() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var sz := EXTENT + PITCH * 2.0 + 80.0
	pm.size = Vector2(sz, sz)
	mi.mesh = pm
	var gm := ShaderMaterial.new()
	gm.shader = GroundShader
	gm.set_shader_parameter("pitch", PITCH)
	gm.set_shader_parameter("road", ROAD)
	gm.set_shader_parameter("extent", EXTENT)
	mi.material_override = gm
	mi.position = Vector3(EXTENT * 0.5, 0.0, EXTENT * 0.5)
	add_child(mi)


func _near_crossing(s: float) -> bool:
	var m := fposmod(s, PITCH)
	return m < ROAD * 0.5 + 4.5 or m > PITCH - ROAD * 0.5 - 4.5


func _street_lights() -> void:
	for i in range(0, N + 1):
		var c := i * PITCH
		var k := 0
		var s := 10.0
		while s < EXTENT - 5.0:
			if not _near_crossing(s):
				var side := 1.0 if k % 2 == 0 else -1.0
				if i == 0:
					side = 1.0
				elif i == N:
					side = -1.0
				var edge := ROAD * 0.5 + 0.7
				_lamp(Vector3(c + side * edge, 0.0, s), Vector3(-side, 0.0, 0.0))
				_lamp(Vector3(s, 0.0, c + side * edge), Vector3(0.0, 0.0, -side))
				k += 1
			s += 22.0


func _lamp(base: Vector3, toward: Vector3) -> void:
	var along_x := absf(toward.x) > 0.5
	_add_box("pole", base + Vector3(0, 3.3, 0), Vector3(0.2, 6.6, 0.2))
	var arm_size := Vector3(2.2, 0.12, 0.12) if along_x else Vector3(0.12, 0.12, 2.2)
	_add_box("pole", base + toward * 1.1 + Vector3(0, 6.55, 0), arm_size)
	var head := base + toward * 2.2 + Vector3(0, 6.42, 0)
	var head_size := Vector3(0.9, 0.14, 0.5) if along_x else Vector3(0.5, 0.14, 0.9)
	_add_box("lamp", head, head_size)
	_spot(head + Vector3(0, -0.15, 0), LAMP_COLOR, 5.0, 16.0, 62.0)
	_collide(base + Vector3(0, 1.0, 0), Vector3(0.35, 2.0, 0.35))


func _bounds() -> void:
	var lo := -ROAD * 0.5 - 0.5
	var hi := EXTENT + ROAD * 0.5 + 0.5
	var mid := EXTENT * 0.5
	var length := EXTENT + ROAD + 2.0
	var walls := [
		[Vector3(lo, 0.55, mid), Vector3(1.0, 1.1, length)],
		[Vector3(hi, 0.55, mid), Vector3(1.0, 1.1, length)],
		[Vector3(mid, 0.55, lo), Vector3(length, 1.1, 1.0)],
		[Vector3(mid, 0.55, hi), Vector3(length, 1.1, 1.0)],
	]
	for w in walls:
		_add_box("concrete", w[0], w[1])
		_collide(w[0], w[1])


# --------------------------------------------------------------------------
# Blocks

func _block(bx: int, bz: int) -> void:
	var outer := bx < 0 or bz < 0 or bx >= N or bz >= N
	var x0 := bx * PITCH + ROAD * 0.5
	var z0 := bz * PITCH + ROAD * 0.5
	var center := Vector3(x0 + BLOCK * 0.5, 0.0, z0 + BLOCK * 0.5)
	var kind := "city"
	if not outer:
		if bx == 2 and bz == 2:
			kind = "lot"
		elif bx == 4 and bz == 1:
			kind = "shrine"
		else:
			var r := _rng.randf()
			if r < 0.1:
				kind = "lot"
			elif r < 0.15:
				kind = "shrine"
	match kind:
		"lot":
			_parking_lot(center)
		"shrine":
			_shrine(center)
		_:
			_city_block(x0, z0, outer)


func _city_block(x0: float, z0: float, outer: bool) -> void:
	_add_box("walk", Vector3(x0 + BLOCK * 0.5, 0.06, z0 + BLOCK * 0.5), Vector3(BLOCK, 0.12, BLOCK))
	var inner := BLOCK - WALK * 2.0
	var ix := x0 + WALK
	var iz := z0 + WALK
	var nx := 2 if _rng.randf() < 0.75 else 1
	var nz := 2 if _rng.randf() < 0.75 else 1
	var lw := inner / nx
	var ld := inner / nz
	for i in nx:
		for j in nz:
			var w := lw - _rng.randf_range(0.8, 3.0)
			var d := ld - _rng.randf_range(0.8, 3.0)
			var c := Vector3(ix + (i + 0.5) * lw, 0.0, iz + (j + 0.5) * ld)
			var r := _rng.randf()
			var h := 0.0
			if r < 0.55:
				h = _rng.randf_range(6.0, 12.0)
			elif r < 0.88:
				h = _rng.randf_range(14.0, 24.0)
			else:
				h = _rng.randf_range(26.0, 42.0)
			_building(c, w, d, h, not outer)
			# Signs only on facades the camera can see (+Z and +X)
			if j == nz - 1 and _rng.randf() < 0.65:
				_sign(c + Vector3(0, 0, d * 0.5), Vector3(0, 0, 1), w, h)
			if i == nx - 1 and _rng.randf() < 0.65:
				_sign(c + Vector3(w * 0.5, 0, 0), Vector3(1, 0, 0), d, h)
			if not outer and j == nz - 1 and _rng.randf() < 0.3:
				_vending(c + Vector3(_rng.randf_range(-w * 0.3, w * 0.3), 0.0, d * 0.5 + 0.55), 0.0)


func _building(c: Vector3, w: float, d: float, h: float, collide: bool) -> void:
	var key := "b%d" % _rng.randi_range(0, 3)
	_add_box(key, c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	if h > 16.0 and _rng.randf() < 0.5:
		var th := _rng.randf_range(4.0, 10.0)
		_add_box(key, c + Vector3(0, h + th * 0.5, 0), Vector3(w * 0.6, th, d * 0.6))
	elif h < 30.0 and _rng.randf() < 0.22:
		var ci := _rng.randi() % NEON.size()
		var bw := w * 0.7
		_add_box("neon%d" % ci, c + Vector3(0, h + 1.9, d * 0.5 - 0.4), Vector3(bw, 2.6, 0.25))
		_add_box("pole", c + Vector3(0, h + 0.3, d * 0.5 - 0.6), Vector3(bw * 0.9, 0.6, 0.2))
	if collide:
		_collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))


func _sign(face: Vector3, normal: Vector3, face_w: float, h: float) -> void:
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var yaw := 0.0 if normal.z > 0.5 else PI * 0.5
	var tangent := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var word: String = WORDS[_rng.randi() % WORDS.size()]
	var vertical := _rng.randf() < 0.55 and h > 7.0

	var lab := Label3D.new()
	lab.font_size = 72
	lab.pixel_size = 0.011
	lab.shaded = false
	lab.double_sided = false
	lab.outline_size = 0
	lab.modulate = Color(col.r * 2.4, col.g * 2.4, col.b * 2.4, 1.0)

	var sw := 0.0
	var sh := 0.0
	var y := 0.0
	if vertical:
		var chars := PackedStringArray()
		for ch in word:
			chars.append(ch)
		lab.text = "\n".join(chars)
		lab.line_spacing = -10.0
		sw = 1.3
		sh = word.length() * 0.95 + 0.5
		var lo := 2.6 + sh * 0.5
		var hi := maxf(lo, h - sh * 0.5 - 0.4)
		y = _rng.randf_range(lo, minf(hi, lo + 4.0))
	else:
		lab.text = word
		sw = minf(face_w * 0.85, word.length() * 0.95 + 1.0)
		sh = 1.3
		y = _rng.randf_range(3.0, clampf(h - 1.2, 3.0, 6.5))
	var room := maxf((face_w - sw) * 0.5 - 0.3, 0.0)
	var off := _rng.randf_range(-room, room)
	var base := face + tangent * off + Vector3(0, y, 0)

	_add_box("neon%d" % ci, base + normal * 0.12, Vector3(sw + 0.16, sh + 0.16, 0.12), yaw)
	_add_box("sign_back", base + normal * 0.22, Vector3(sw, sh, 0.1), yaw)
	lab.transform = Transform3D(Basis(Vector3.UP, yaw), base + normal * 0.3)
	add_child(lab)
	_omni(base + normal * 1.4 + Vector3(0, -0.5, 0), col, 2.6, 9.0)
	_labels.append({"label": lab, "col": col, "flicker": _rng.randf() < 0.18, "t": _rng.randf_range(0.5, 5.0), "dim": false})


func _vending(pos: Vector3, yaw: float) -> void:
	var key := "vend%d" % (_rng.randi() % 3)
	_add_box(key, pos + Vector3(0, 0.95, 0), Vector3(1.0, 1.9, 0.75), yaw)
	var n := Basis(Vector3.UP, yaw) * Vector3.BACK
	_add_box("vend_face", pos + Vector3(0, 1.15, 0) + n * 0.38, Vector3(0.8, 1.2, 0.04), yaw)
	_omni(pos + n * 0.9 + Vector3(0, 1.2, 0), Color(0.8, 0.9, 1.0), 1.2, 4.0)
	_collide(pos + Vector3(0, 0.95, 0), Vector3(1.0, 1.9, 0.75), yaw)


func _parking_lot(center: Vector3) -> void:
	_add_box("lot", center + Vector3(0, 0.005, 0), Vector3(BLOCK, 0.01, BLOCK))
	var slots := 0
	for row: float in [-1.0, 1.0]:
		var zc := center.z + row * (BLOCK * 0.5 - 3.5)
		var x := -BLOCK * 0.5 + 3.0
		slots = 0
		while x <= BLOCK * 0.5 - 3.0:
			_add_plane("mark", Vector3(center.x + x, 0.02, zc), Vector2(0.15, 5.0))
			x += 2.9
			slots += 1
	for px: float in [-12.0, 12.0]:
		var b := center + Vector3(px, 0, 0)
		_add_box("pole", b + Vector3(0, 3.5, 0), Vector3(0.25, 7.0, 0.25))
		_add_box("lamp_cool", b + Vector3(0, 7.0, 0), Vector3(1.2, 0.18, 1.2))
		_spot(b + Vector3(0, 6.85, 0), Color(0.78, 0.88, 1.0), 6.0, 20.0, 75.0)
		_collide(b + Vector3(0, 1.0, 0), Vector3(0.4, 2.0, 0.4))
	# Parked cars
	var used := {}
	for n in 5:
		var row := -1.0 if _rng.randf() < 0.5 else 1.0
		var slot := _rng.randi_range(0, maxi(slots - 2, 0))
		var id := "%d_%d" % [int(row), slot]
		if used.has(id):
			continue
		used[id] = true
		var px := center.x - BLOCK * 0.5 + 3.0 + slot * 2.9 + 1.45
		var pz := center.z + row * (BLOCK * 0.5 - 3.5)
		var m := CarModel.new()
		add_child(m)
		m.build(CAR_COLORS[_rng.randi() % CAR_COLORS.size()], false)
		m.position = Vector3(px, 0, pz)
		m.rotation.y = 0.0 if _rng.randf() < 0.5 else PI
		_collide(Vector3(px, 0.6, pz), Vector3(1.8, 1.2, 4.4))


func _shrine(center: Vector3) -> void:
	_add_box("walk", center + Vector3(0, 0.06, 0), Vector3(BLOCK, 0.12, BLOCK))
	var inner := BLOCK - WALK * 2.0
	_add_box("grass", center + Vector3(0, 0.13, 0), Vector3(inner, 0.04, inner))
	_add_box("stone", center + Vector3(0, 0.16, inner * 0.25), Vector3(3.0, 0.04, inner * 0.5))
	# Hall
	var hall := center + Vector3(0, 0, -6)
	_add_box("wood", hall + Vector3(0, 1.8, 0), Vector3(8, 3.6, 6))
	_add_box("roof", hall + Vector3(0, 4.0, 0), Vector3(10, 0.7, 8))
	_add_box("roof", hall + Vector3(0, 4.6, 0), Vector3(7, 0.6, 5))
	_collide(hall + Vector3(0, 2, 0), Vector3(8, 4, 6))
	# Torii gate at the +Z entrance
	var tz := center.z + inner * 0.5 - 1.5
	for sx: float in [-2.7, 2.7]:
		var p := Vector3(center.x + sx, 0, tz)
		_add_box("torii", p + Vector3(0, 2.8, 0), Vector3(0.45, 5.6, 0.45))
		_collide(p + Vector3(0, 1, 0), Vector3(0.5, 2, 0.5))
	_add_box("torii", Vector3(center.x, 4.7, tz), Vector3(6.4, 0.32, 0.36))
	_add_box("torii", Vector3(center.x, 5.75, tz), Vector3(8.0, 0.45, 0.6))
	_add_box("sign_back", Vector3(center.x, 6.05, tz), Vector3(8.6, 0.2, 0.75))
	# Stone lanterns
	for sx: float in [-4.5, 4.5]:
		var lp := Vector3(center.x + sx, 0, tz - 4.0)
		_add_box("stone", lp + Vector3(0, 0.6, 0), Vector3(0.5, 1.2, 0.5))
		_add_box("lantern", lp + Vector3(0, 1.4, 0), Vector3(0.6, 0.45, 0.6))
		_add_box("stone", lp + Vector3(0, 1.75, 0), Vector3(0.8, 0.2, 0.8))
		_omni(lp + Vector3(0, 1.4, 0), Color(1.0, 0.6, 0.3), 1.5, 6.0)
		_collide(lp + Vector3(0, 1, 0), Vector3(0.6, 2, 0.6))
	# Trees
	for n in 14:
		var tx := _rng.randf_range(-inner * 0.45, inner * 0.45)
		var tz2 := _rng.randf_range(-inner * 0.45, inner * 0.45)
		if absf(tx) < 6.5 and tz2 > -11.0:
			continue
		var tp := center + Vector3(tx, 0, tz2)
		_add_box("trunk", tp + Vector3(0, 1.3, 0), Vector3(0.4, 2.6, 0.4))
		var s := _rng.randf_range(2.6, 4.2)
		_add_box("leaf", tp + Vector3(0, 3.4, 0), Vector3(s, s * 0.8, s), _rng.randf() * PI)
		_add_box("leaf", tp + Vector3(0, 4.6, 0), Vector3(s * 0.6, s * 0.6, s * 0.6), _rng.randf() * PI)
		_collide(tp + Vector3(0, 1, 0), Vector3(0.6, 2, 0.6))


# --------------------------------------------------------------------------

func _spot(pos: Vector3, color: Color, energy: float, spot_range: float, angle: float) -> void:
	var l := SpotLight3D.new()
	l.position = pos
	l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	l.light_color = color
	l.light_energy = energy
	l.spot_range = spot_range
	l.spot_angle = angle
	l.spot_attenuation = 0.8
	l.light_specular = 0.8
	l.set_meta("energy", energy)
	add_child(l)
	_lamps.append(l)


func _omni(pos: Vector3, color: Color, energy: float, omni_range: float) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = omni_range
	l.light_specular = 0.9
	l.set_meta("energy", energy)
	add_child(l)
	_night_lights.append(l)


## 0 = day (lights off), 1 = night (everything lit)
func set_night(n: float) -> void:
	if absf(n - _night) < 0.01:
		return
	_night = n
	var on := n > 0.03
	for l in _lamps:
		l.visible = on
		l.light_energy = float(l.get_meta("energy")) * n
	for l in _night_lights:
		l.visible = on
		l.light_energy = float(l.get_meta("energy")) * n
	(_mats["lamp"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.0, 4.0, n)
	(_mats["lamp_cool"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.0, 4.0, n)
	(_mats["lantern"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.2, 3.0, n)
	(_mats["vend_face"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.8, 2.2, n)
	for i in NEON.size():
		(_mats["neon%d" % i] as StandardMaterial3D).emission_energy_multiplier = lerpf(1.0, 4.5, n)
	for d in _labels:
		_apply_label(d)


func set_wetness(w: float) -> void:
	if absf(w - _wet) < 0.01:
		return
	_wet = w
	for key: String in WET_KEYS:
		var m: StandardMaterial3D = _mats[key]
		var br: float = _base_rough[key]
		var ba: Color = _base_albedo[key]
		m.roughness = lerpf(br, 0.12, w * 0.9)
		m.albedo_color = ba * lerpf(1.0, 0.62, w)


## Only the street lights closest to the car cast shadows.
func update_shadows(focus: Vector3, count: int = 4) -> void:
	var best: Array = []
	for l in _lamps:
		if not l.visible:
			continue
		var d := l.global_position.distance_squared_to(focus)
		if d > 900.0:
			continue
		best.append([d, l])
	best.sort_custom(func(a, b): return a[0] < b[0])
	var keep: Array[SpotLight3D] = []
	for i in mini(count, best.size()):
		keep.append(best[i][1])
	for l in _shadowed:
		if not keep.has(l):
			l.shadow_enabled = false
	for l in keep:
		l.shadow_enabled = true
	_shadowed = keep


func _apply_label(d: Dictionary) -> void:
	var lab: Label3D = d["label"]
	var col: Color = d["col"]
	var k := lerpf(1.0, 2.4, maxf(_night, 0.0))
	if d["dim"]:
		k *= 0.12
	lab.modulate = Color(col.r * k, col.g * k, col.b * k, 1.0)


func _process(delta: float) -> void:
	for d in _labels:
		if not d["flicker"]:
			continue
		d["t"] -= delta
		if d["t"] > 0.0:
			continue
		if not d["dim"]:
			d["dim"] = true
			d["t"] = _rng.randf_range(0.04, 0.14)
		else:
			d["dim"] = false
			d["t"] = _rng.randf_range(0.08, 0.3) if _rng.randf() < 0.5 else _rng.randf_range(1.5, 7.0)
		_apply_label(d)
