extends Node3D
## Procedurally built neon district: road grid with many kinds of buildings
## (towers, apartments, shop rows, konbini, izakaya, arcades, hotels, garages,
## houses), gas stations, alleys, parking lots, shrine parks, street trees,
## Japanese neon / LED signs and screens. Surrounding districts are built by
## districts.gd. Repeated geometry is batched with MultiMesh.

const Fx := preload("res://scripts/fx.gd")
const CarModel := preload("res://scripts/car_model.gd")
const Districts := preload("res://scripts/districts.gd")
const BuildingShader := preload("res://shaders/building.gdshader")
const GroundShader := preload("res://shaders/ground.gdshader")
const FoliageShader := preload("res://shaders/foliage.gdshader")
const LedShader := preload("res://shaders/led.gdshader")
const FadeShader := preload("res://shaders/fade.gdshader")

const N := 6 # drivable blocks per side
const BLOCK := 46.0
const ROAD := 14.0
const PITCH := BLOCK + ROAD
const WALK := 3.0
const EXTENT := N * PITCH
const HALF_ROAD := ROAD * 0.5

const NEON := [
	Color(1.0, 0.15, 0.6), Color(0.1, 0.9, 1.0), Color(0.65, 0.25, 1.0),
	Color(1.0, 0.7, 0.15), Color(0.2, 1.0, 0.45), Color(1.0, 0.2, 0.15),
	Color(1.0, 1.0, 1.0), Color(1.0, 0.45, 0.1),
]
const WORDS := [
	"ラーメン", "居酒屋", "カラオケ", "焼肉", "寿司", "喫茶", "薬局", "本屋", "牛丼", "うどん",
	"そば", "焼鳥", "餃子", "酒場", "スナック", "美容室", "歯科", "不動産", "古着", "電器",
	"写真", "時計", "中古車", "タイヤ", "洗車", "駐車場", "営業中", "24時間", "激安", "新装開店",
	"夜", "月", "桜", "龍", "虎", "侍", "湾岸", "峠", "走り屋", "漫画", "ボウリング", "映画館",
	"銭湯", "温泉", "旅館", "酒", "バー", "ゲーム", "たこ焼き", "おでん", "天ぷら", "定食",
	"弁当", "花屋", "パン", "カレー", "麻雀", "占い", "整体", "眼鏡", "靴", "茶", "酒屋",
	"新宿", "渋谷", "池袋", "秋葉原", "銀座", "上野", "夜景", "ネオン", "東京", "大阪",
]
const MARQUEE := [
	"いらっしゃいませ ★ 本日も営業中 ★ ", "激安セール開催中 ★ 全品半額 ★ ",
	"走り屋歓迎 ★ 深夜営業 ★ ", "ようこそ夜の街へ ★ ", "カラオケ 一時間 500円 ★ ",
	"新装開店 ★ 大好評 ★ ", "ラーメン 替玉無料 ★ ", "首都高 湾岸線 渋滞なし ★ ",
]
const HOTEL_NAMES := ["ホテル月光", "ホテル夜桜", "ホテル星空", "ホテル銀河"]
const CAR_COLORS := [
	Color(0.85, 0.85, 0.88), Color(0.08, 0.08, 0.09), Color(0.7, 0.05, 0.07),
	Color(0.9, 0.55, 0.05), Color(0.1, 0.35, 0.2), Color(0.55, 0.56, 0.6),
	Color(0.1, 0.2, 0.6), Color(0.95, 0.85, 0.2),
]
const TREE_COLORS := {
	"round": [Color(0.07, 0.2, 0.09), Color(0.1, 0.25, 0.08), Color(0.05, 0.16, 0.08)],
	"sakura": [Color(0.95, 0.62, 0.76), Color(0.98, 0.75, 0.85)],
	"maple": [Color(0.75, 0.12, 0.05), Color(0.9, 0.35, 0.05)],
	"ginkgo": [Color(0.9, 0.75, 0.1)],
	"pine": [Color(0.04, 0.13, 0.07), Color(0.05, 0.16, 0.09)],
}
const SHADOW_KEYS := [
	"b0", "b1", "b2", "b3", "torii", "trunk", "wood", "roof", "pole", "vend0", "vend1", "vend2",
	"stone", "konbini", "plaster", "canopy", "concrete", "crane", "hull", "ware", "rock", "hill",
	"cont0", "cont1", "cont2", "cont3", "cont4", "cont5", "via", "tire",
]
const WET_KEYS := ["walk", "lot", "concrete", "stone", "mark", "pole", "plaza", "port"]
const LAMP_COLOR := Color(1.0, 0.74, 0.45)

var spawn_position := Vector3(3.0 * PITCH, 0.0, 3.0 * PITCH + 24.0)
## Walkable sidewalk rings for pedestrians: [Rect2 (x, z, w, d)]
var walk_rings: Array[Rect2] = []
## Places where people stand and watch: [Vector3 position, float yaw]
var spectators: Array = []
## Cones and other loose props (RigidBody3D)
var props: Array[RigidBody3D] = []
## Expressway loop samples (for AI traffic on the loop)
var loop_samples := PackedVector3Array()
var loop_width := 24.0

var _rng := RandomNumberGenerator.new()
var _body: StaticBody3D
var _mats := {}
var _boxes := {}
var _planes := {}
var _spheres := {}
var _trees := {}
var _leds := {0: [], 1: [], 2: []}
var _labels: Array[Dictionary] = []
var _marquees: Array[Dictionary] = []
var _lamps: Array[SpotLight3D] = []
var _night_lights: Array[Light3D] = []
var _shadowed: Array[SpotLight3D] = []
var _blinkers: Array[StandardMaterial3D] = []
var _night := -1.0
var _wet := -1.0
var _base_rough := {}
var _base_albedo := {}
var _road_grid := {}
var _marquee_t := 0.0
var _blink_t := 0.0


func build() -> void:
	_rng.seed = 7311
	_body = StaticBody3D.new()
	add_child(_body)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 2
	floor_body.collision_mask = 0
	var fs := CollisionShape3D.new()
	fs.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(fs)
	add_child(floor_body)

	_setup_materials()
	_ground()

	# Special blocks
	var special := {
		Vector2i(2, 2): "lot", Vector2i(4, 1): "shrine", Vector2i(1, 4): "gas",
		Vector2i(4, 4): "gas", Vector2i(0, 1): "gas", Vector2i(1, 1): "alley",
		Vector2i(3, 4): "alley", Vector2i(5, 3): "alley", Vector2i(2, 5): "lot", Vector2i(5, 0): "shrine",
	}
	for bx in range(-1, N + 1):
		for bz in range(-1, N + 1):
			var outer := bx < 0 or bz < 0 or bx >= N or bz >= N
			var kind: String = special.get(Vector2i(bx, bz), "outer" if outer else "city")
			if kind == "city" and _rng.randf() < 0.06:
				kind = "lot"
			_block(bx, bz, kind)
	_street_lights()
	Districts.build(self)
	_flush()


# ===========================================================================
# Materials

func _setup_materials() -> void:
	_mats["mark"] = Fx.lit(Color(0.75, 0.75, 0.72))
	_mats["walk"] = Fx.lit(Color(0.13, 0.13, 0.16))
	_mats["lot"] = Fx.lit(Color(0.075, 0.075, 0.09))
	_mats["plaza"] = Fx.lit(Color(0.085, 0.085, 0.095))
	_mats["port"] = Fx.lit(Color(0.16, 0.16, 0.17))
	_mats["grass"] = Fx.lit(Color(0.05, 0.11, 0.07))
	_mats["pole"] = Fx.lit(Color(0.12, 0.12, 0.14), 0.5)
	_mats["concrete"] = Fx.lit(Color(0.3, 0.3, 0.32))
	_mats["barrier"] = Fx.lit(Color(0.42, 0.42, 0.44))
	_mats["rail"] = _metal(Color(0.65, 0.66, 0.7))
	_mats["sign_back"] = Fx.lit(Color(0.03, 0.03, 0.04))
	_mats["torii"] = Fx.lit(Color(0.75, 0.08, 0.05))
	_mats["trunk"] = Fx.lit(Color(0.16, 0.1, 0.07))
	_mats["wood"] = Fx.lit(Color(0.22, 0.13, 0.08))
	_mats["roof"] = Fx.lit(Color(0.08, 0.08, 0.1))
	_mats["stone"] = Fx.lit(Color(0.35, 0.35, 0.36))
	_mats["rock"] = Fx.lit(Color(0.22, 0.21, 0.2))
	_mats["hill"] = Fx.lit(Color(0.04, 0.09, 0.05), 0.95)
	_mats["plaster"] = Fx.lit(Color(0.55, 0.52, 0.47))
	_mats["konbini"] = Fx.lit(Color(0.75, 0.76, 0.78))
	_mats["canopy"] = Fx.lit(Color(0.85, 0.85, 0.86))
	_mats["ware"] = _metal(Color(0.35, 0.37, 0.4))
	_mats["crane"] = _metal(Color(0.8, 0.25, 0.08))
	_mats["hull"] = Fx.lit(Color(0.05, 0.08, 0.16), 0.6)
	_mats["hull_red"] = Fx.lit(Color(0.45, 0.06, 0.05), 0.6)
	_mats["tire"] = Fx.lit(Color(0.03, 0.03, 0.03), 0.8)
	_mats["green_sign"] = Fx.emissive(Color(0.05, 0.4, 0.2), 0.6)
	_mats["chev_board"] = Fx.lit(Color(0.05, 0.05, 0.05))
	_mats["noren"] = Fx.lit(Color(0.08, 0.12, 0.35))
	_mats["awning0"] = Fx.lit(Color(0.6, 0.08, 0.08))
	_mats["awning1"] = Fx.lit(Color(0.08, 0.3, 0.15))
	_mats["awning2"] = Fx.lit(Color(0.08, 0.15, 0.45))
	_mats["awning3"] = Fx.lit(Color(0.8, 0.55, 0.1))
	_mats["stripe0"] = Fx.emissive(Color(0.1, 0.45, 1.0), 1.5)
	_mats["stripe1"] = Fx.emissive(Color(0.15, 0.85, 0.35), 1.5)
	_mats["stripe2"] = Fx.emissive(Color(1.0, 0.45, 0.1), 1.5)
	_mats["lamp"] = Fx.emissive(Color(1.0, 0.78, 0.5), 4.0)
	_mats["lamp_cool"] = Fx.emissive(Color(0.75, 0.88, 1.0), 4.0)
	_mats["sodium"] = Fx.emissive(Color(1.0, 0.6, 0.25), 4.0)
	_mats["lantern"] = Fx.emissive(Color(1.0, 0.6, 0.3), 3.0)
	_mats["chochin"] = Fx.emissive(Color(1.0, 0.18, 0.08), 3.0)
	_mats["glass_shop"] = Fx.emissive(Color(0.9, 0.95, 1.0), 2.5)
	_mats["canopy_light"] = Fx.emissive(Color(0.95, 0.97, 1.0), 3.0)
	_mats["reflector"] = Fx.emissive(Color(1.0, 0.55, 0.1), 2.0)
	_mats["vend_face"] = Fx.emissive(Color(0.85, 0.95, 1.0), 2.2)
	_mats["vend0"] = Fx.lit(Color(0.7, 0.08, 0.08))
	_mats["vend1"] = Fx.lit(Color(0.1, 0.25, 0.7))
	_mats["vend2"] = Fx.lit(Color(0.85, 0.85, 0.85))
	_mats["pump0"] = Fx.lit(Color(0.8, 0.1, 0.1))
	_mats["pump1"] = Fx.lit(Color(0.9, 0.9, 0.9))
	var cont := [Color(0.6, 0.1, 0.08), Color(0.1, 0.25, 0.55), Color(0.12, 0.4, 0.2),
		Color(0.85, 0.45, 0.08), Color(0.45, 0.46, 0.48), Color(0.85, 0.85, 0.82)]
	for i in cont.size():
		_mats["cont%d" % i] = Fx.lit(cont[i], 0.7)
	var aviation := Fx.emissive(Color(1.0, 0.05, 0.05), 6.0)
	_mats["aviation"] = aviation
	_blinkers.append(aviation)
	_mats["nav_green"] = Fx.emissive(Color(0.1, 1.0, 0.3), 4.0)
	_mats["via"] = _fade(Color(0.32, 0.32, 0.34))
	_mats["via_dark"] = _fade(Color(0.1, 0.1, 0.11))

	for key: String in WET_KEYS:
		var wm: StandardMaterial3D = _mats[key]
		_base_rough[key] = wm.roughness
		_base_albedo[key] = wm.albedo_color

	var bases := [Color(0.11, 0.11, 0.15), Color(0.15, 0.12, 0.14), Color(0.09, 0.11, 0.14),
		Color(0.16, 0.15, 0.17), Color(0.2, 0.17, 0.14), Color(0.07, 0.08, 0.1)]
	for i in bases.size():
		var m := ShaderMaterial.new()
		m.shader = BuildingShader
		m.set_shader_parameter("base_color", bases[i])
		m.set_shader_parameter("seed", float(i) * 13.7)
		_mats["b%d" % i] = m

	for i in NEON.size():
		var c: Color = NEON[i]
		_mats["neon%d" % i] = Fx.emissive(c, 4.5)


func _metal(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.7
	m.roughness = 0.35
	return m


func _fade(c: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FadeShader
	m.set_shader_parameter("color", c)
	return m


func building_key() -> String:
	return "b%d" % _rng.randi_range(0, 5)


# ===========================================================================
# Batching helpers (also used by districts.gd)

func add_box(key: String, center: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	if not _boxes.has(key):
		_boxes[key] = []
	_boxes[key].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(size), center))


func add_box_xf(key: String, xf: Transform3D) -> void:
	if not _boxes.has(key):
		_boxes[key] = []
	_boxes[key].append(xf)


func add_plane(key: String, center: Vector3, size: Vector2, yaw: float = 0.0) -> void:
	if not _planes.has(key):
		_planes[key] = []
	_planes[key].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(size.x, 1.0, size.y)), center))


func add_sphere(key: String, center: Vector3, size: Vector3) -> void:
	if not _spheres.has(key):
		_spheres[key] = []
	_spheres[key].append(Transform3D(Basis.from_scale(size), center))


func collide(center: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), center)
	_body.add_child(cs)


func add_led(mode: int, center: Vector3, size: Vector2, yaw: float, ca: Color, cb: Color, tilt: float = 0.0) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -tilt) * Basis.from_scale(Vector3(size.x, size.y, 1.0))
	_leds[mode].append([Transform3D(basis, center), ca, Color(_rng.randf(), cb.r, cb.g, cb.b)])


func spot(pos: Vector3, color: Color, energy: float, spot_range: float, angle: float, dir := Vector3.DOWN) -> void:
	var l := SpotLight3D.new()
	l.position = pos
	if dir.is_equal_approx(Vector3.DOWN):
		l.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	else:
		l.basis = Basis.looking_at(dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.FORWARD)
	l.light_color = color
	l.light_energy = energy
	l.spot_range = spot_range
	l.spot_angle = angle
	l.spot_attenuation = 0.8
	l.light_specular = 0.8
	l.set_meta("energy", energy)
	add_child(l)
	_lamps.append(l)


func omni(pos: Vector3, color: Color, energy: float, omni_range: float) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = omni_range
	l.light_specular = 0.9
	l.set_meta("energy", energy)
	add_child(l)
	_night_lights.append(l)


func label(text: String, pos: Vector3, yaw: float, col: Color, pixel: float = 0.011, flicker := false, font_size: int = 72) -> Label3D:
	var lab := Label3D.new()
	lab.text = text
	lab.font_size = font_size
	lab.pixel_size = pixel
	lab.shaded = false
	lab.double_sided = false
	lab.outline_size = 0
	lab.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	add_child(lab)
	var d := {"label": lab, "col": col, "flicker": flicker, "t": _rng.randf_range(0.5, 5.0), "dim": false}
	_labels.append(d)
	_apply_label(d)
	return lab


func tree(pos: Vector3, type: String, size: float = 1.0, solid: bool = true) -> void:
	var colors: Array = TREE_COLORS[type]
	var col: Color = colors[_rng.randi() % colors.size()]
	if not _trees.has(type):
		_trees[type] = []
	if type == "pine":
		add_box("trunk", pos + Vector3(0, 1.0 * size, 0), Vector3(0.35, 2.0, 0.35) * size)
		_trees[type].append([Transform3D(Basis.from_scale(Vector3(2.6, 3.6, 2.6) * size), pos + Vector3(0, 3.6 * size, 0)), col])
		_trees[type].append([Transform3D(Basis.from_scale(Vector3(1.9, 3.0, 1.9) * size), pos + Vector3(0, 5.6 * size, 0)), col])
	else:
		add_box("trunk", pos + Vector3(0, 1.1 * size, 0), Vector3(0.35, 2.2, 0.35) * size)
		var r := _rng.randf_range(2.2, 3.2) * size
		_trees[type].append([Transform3D(Basis.from_scale(Vector3(r, r * 0.8, r)), pos + Vector3(0, 2.2 * size + r * 0.35, 0)), col])
		if _rng.randf() < 0.5:
			var r2 := r * 0.65
			_trees[type].append([Transform3D(Basis.from_scale(Vector3(r2, r2 * 0.8, r2)), pos + Vector3(r * 0.3, 2.2 * size + r * 0.75, -r * 0.2)), col])
	if solid:
		collide(pos + Vector3(0, 1.0, 0), Vector3(0.5, 2.0, 0.5))


func random_tree_type(city: bool) -> String:
	var r := _rng.randf()
	if city:
		if r < 0.3: return "sakura"
		if r < 0.5: return "maple"
		if r < 0.62: return "ginkgo"
		return "round"
	if r < 0.55: return "pine"
	if r < 0.85: return "round"
	if r < 0.93: return "maple"
	return "sakura"


func steam(pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 18
	p.lifetime = 2.6
	p.local_coords = false
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Fx.radial_texture()
	var q := QuadMesh.new()
	q.material = m
	p.mesh = q
	p.direction = Vector3(0, 1, 0)
	p.spread = 15.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.2
	p.gravity = Vector3(0.3, 0.4, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.set_color(0, Color(0.9, 0.9, 0.95, 0.28))
	g.set_color(1, Color(0.8, 0.8, 0.9, 0.0))
	p.color_ramp = g
	add_child(p)


# --- road proximity (for placing trees, pillars etc.)

func register_road(samples: PackedVector3Array, half_width: float) -> void:
	for p in samples:
		var key := Vector2i(int(floor(p.x / 20.0)), int(floor(p.z / 20.0)))
		if not _road_grid.has(key):
			_road_grid[key] = []
		_road_grid[key].append(Vector3(p.x, p.z, half_width))


func near_road(x: float, z: float, margin: float) -> bool:
	# City grid
	if x > -HALF_ROAD - margin and z > -HALF_ROAD - margin and x < EXTENT + HALF_ROAD + margin and z < EXTENT + HALF_ROAD + margin:
		var dx := absf(x - roundf(x / PITCH) * PITCH)
		var dz := absf(z - roundf(z / PITCH) * PITCH)
		if (dx < HALF_ROAD + margin and z > -HALF_ROAD and z < EXTENT + HALF_ROAD) or (dz < HALF_ROAD + margin and x > -HALF_ROAD and x < EXTENT + HALF_ROAD):
			return true
	var cx := int(floor(x / 20.0))
	var cz := int(floor(z / 20.0))
	for ix in range(cx - 2, cx + 3):
		for iz in range(cz - 2, cz + 3):
			var key := Vector2i(ix, iz)
			if not _road_grid.has(key):
				continue
			for s: Vector3 in _road_grid[key]:
				var r := s.z + margin
				if (s.x - x) * (s.x - x) + (s.y - z) * (s.y - z) < r * r:
					return true
	return false


# ===========================================================================
# Flush batches into MultiMeshes

func _multimesh(mesh: Mesh, xforms: Array, mat: Material, shadows: bool) -> MultiMeshInstance3D:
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
	return mmi


func _flush() -> void:
	var box := BoxMesh.new()
	for key in _boxes:
		_multimesh(box, _boxes[key], _mats[key], SHADOW_KEYS.has(key))
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	for key in _planes:
		_multimesh(plane, _planes[key], _mats[key], false)
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 10
	sphere.rings = 5
	for key in _spheres:
		_multimesh(sphere, _spheres[key], _mats[key], SHADOW_KEYS.has(key))

	# Trees: colour per instance
	var canopy := SphereMesh.new()
	canopy.radius = 0.5
	canopy.height = 1.0
	canopy.radial_segments = 7
	canopy.rings = 4
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.5
	cone.height = 1.0
	cone.radial_segments = 7
	cone.rings = 1
	var fol := ShaderMaterial.new()
	fol.shader = FoliageShader
	for type in _trees:
		var list: Array = _trees[type]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = cone if type == "pine" else canopy
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = fol
		add_child(mmi)

	# LED screens / chase lights / text boards
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for mode in _leds:
		var list: Array = _leds[mode]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i][0])
			mm.set_instance_color(i, list[i][1])
			mm.set_instance_custom_data(i, list[i][2])
		var mat := ShaderMaterial.new()
		mat.shader = LedShader
		mat.set_shader_parameter("mode", mode)
		mat.set_shader_parameter("energy", 3.0 if mode == 0 else 4.0)
		mat.set_shader_parameter("res", Vector2(48, 27) if mode == 0 else (Vector2(40, 1) if mode == 1 else Vector2(64, 9)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


# ===========================================================================
# Ground, street lights

func _ground() -> void:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1600, 1600)
	mi.mesh = pm
	var gm := ShaderMaterial.new()
	gm.shader = GroundShader
	gm.set_shader_parameter("pitch", PITCH)
	gm.set_shader_parameter("road", ROAD)
	gm.set_shader_parameter("extent", EXTENT)
	mi.material_override = gm
	mi.position = Vector3(250.0, 0.0, 250.0)
	add_child(mi)


func _near_crossing(s: float) -> bool:
	var m := fposmod(s, PITCH)
	return m < HALF_ROAD + 4.5 or m > PITCH - HALF_ROAD - 4.5


func _street_lights() -> void:
	for i in range(0, N + 1):
		var c := i * PITCH
		var k := 0
		var s := 10.0
		while s < EXTENT - 5.0:
			if not _near_crossing(s):
				var side := 1.0 if k % 2 == 0 else -1.0
				var edge := HALF_ROAD + 0.7
				_lamp(Vector3(c + side * edge, 0.0, s), Vector3(-side, 0.0, 0.0))
				_lamp(Vector3(s, 0.0, c + side * edge), Vector3(0.0, 0.0, -side))
				k += 1
			s += 22.0


func _lamp(base: Vector3, toward: Vector3) -> void:
	var along_x := absf(toward.x) > 0.5
	add_box("pole", base + Vector3(0, 3.3, 0), Vector3(0.2, 6.6, 0.2))
	var arm_size := Vector3(2.2, 0.12, 0.12) if along_x else Vector3(0.12, 0.12, 2.2)
	add_box("pole", base + toward * 1.1 + Vector3(0, 6.55, 0), arm_size)
	var head := base + toward * 2.2 + Vector3(0, 6.42, 0)
	var head_size := Vector3(0.9, 0.14, 0.5) if along_x else Vector3(0.5, 0.14, 0.9)
	add_box("lamp", head, head_size)
	spot(head + Vector3(0, -0.15, 0), LAMP_COLOR, 5.0, 16.0, 62.0)
	collide(base + Vector3(0, 1.0, 0), Vector3(0.35, 2.0, 0.35))


# ===========================================================================
# Blocks

func _block(bx: int, bz: int, kind: String) -> void:
	var x0 := bx * PITCH + HALF_ROAD
	var z0 := bz * PITCH + HALF_ROAD
	var center := Vector3(x0 + BLOCK * 0.5, 0.0, z0 + BLOCK * 0.5)
	match kind:
		"lot":
			_parking_lot(center)
		"shrine":
			_shrine(center)
		"gas":
			_gas_block(x0, z0)
		"alley":
			_alley_block(x0, z0)
		"outer":
			_city_block(x0, z0, true)
		_:
			_city_block(x0, z0, false)
	if kind != "outer":
		walk_rings.append(Rect2(x0 + 1.4, z0 + 1.4, BLOCK - 2.8, BLOCK - 2.8))


func _city_block(x0: float, z0: float, outer: bool) -> void:
	add_box("walk", Vector3(x0 + BLOCK * 0.5, 0.06, z0 + BLOCK * 0.5), Vector3(BLOCK, 0.12, BLOCK))
	var inner := BLOCK - WALK * 2.0
	var nx := 2 if _rng.randf() < 0.8 else 1
	var nz := 2 if _rng.randf() < 0.8 else 1
	var lw := inner / nx
	var ld := inner / nz
	for i in nx:
		for j in nz:
			var c := Vector3(x0 + WALK + (i + 0.5) * lw, 0.0, z0 + WALK + (j + 0.5) * ld)
			_lot(c, lw, ld, j == nz - 1, i == nx - 1, outer)
	if not outer:
		_street_trees(x0, z0)


## One building lot. fz/fx: the lot faces the +Z / +X road (visible to the camera).
func _lot(c: Vector3, lw: float, ld: float, fz: bool, fx: bool, outer: bool) -> void:
	var w := lw - _rng.randf_range(0.8, 2.5)
	var d := ld - _rng.randf_range(0.8, 2.5)
	var r := _rng.randf()
	if outer:
		_tower(c, w, d, _rng.randf_range(10.0, 40.0), fz, fx)
	elif r < 0.2:
		_tower(c, w, d, _rng.randf_range(16.0, 44.0), fz, fx)
	elif r < 0.33:
		_apartment(c, w, d, fz, fx)
	elif r < 0.5:
		_shop_row(c, w, d, fz, fx)
	elif r < 0.58:
		_konbini(c, w, d, fz, fx)
	elif r < 0.7:
		_izakaya(c, w, d, fz, fx)
	elif r < 0.77:
		_arcade(c, w, d, fz, fx)
	elif r < 0.82:
		_hotel(c, w, d, fz, fx)
	elif r < 0.87:
		_garage(c, w, d, fz, fx)
	else:
		_house(c, w, d, fz, fx)


func _facades(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> Array:
	var out := []
	if fz:
		out.append([c + Vector3(0, 0, d * 0.5), Vector3(0, 0, 1), w])
	if fx:
		out.append([c + Vector3(w * 0.5, 0, 0), Vector3(1, 0, 0), d])
	return out


func _signs(c: Vector3, w: float, d: float, h: float, fz: bool, fx: bool, chance: float = 0.85) -> void:
	for f in _facades(c, w, d, fz, fx):
		if _rng.randf() < chance:
			_sign(f[0], f[1], f[2], h)
		if _rng.randf() < chance * 0.55:
			_proj_sign(f[0], f[1], f[2], h)
		if _rng.randf() < chance * 0.3:
			_sign(f[0], f[1], f[2], h)


# --- building types -------------------------------------------------------

func _tower(c: Vector3, w: float, d: float, h: float, fz: bool, fx: bool) -> void:
	var key := building_key()
	add_box(key, c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	var top := h
	if h > 18.0 and _rng.randf() < 0.55:
		var th := _rng.randf_range(4.0, 12.0)
		add_box(key, c + Vector3(0, h + th * 0.5, 0), Vector3(w * 0.62, th, d * 0.62))
		top = h + th
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	_signs(c, w, d, h, fz, fx)
	if _rng.randf() < 0.45:
		_roof_sign(c, w, d, h)
	if _rng.randf() < 0.3:
		add_box("pole", c + Vector3(w * 0.25, top + 1.0, -d * 0.2), Vector3(2.0, 2.0, 2.0)) # water tank / AC
	if top > 34.0:
		add_box("aviation", c + Vector3(0, top + 0.3, 0), Vector3(0.4, 0.4, 0.4))


func _apartment(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := _rng.randf_range(12.0, 27.0)
	var key := "b%d" % [0, 3, 4][_rng.randi() % 3]
	add_box(key, c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	if fz:
		var y := 3.2
		while y < h - 1.0:
			add_box("concrete", c + Vector3(0, y, d * 0.5 + 0.55), Vector3(w * 0.92, 0.16, 1.1))
			add_box("rail", c + Vector3(0, y + 0.5, d * 0.5 + 1.08), Vector3(w * 0.92, 0.9, 0.05))
			if _rng.randf() < 0.5:
				add_box("vend2", c + Vector3(_rng.randf_range(-w * 0.4, w * 0.4), y + 0.35, d * 0.5 + 0.45), Vector3(0.8, 0.55, 0.3))
			y += 3.2
	if fx and _rng.randf() < 0.5:
		_sign(c + Vector3(w * 0.5, 0, 0), Vector3(1, 0, 0), d, h)
	add_box("pole", c + Vector3(-w * 0.2, h + 1.2, 0), Vector3(3.0, 2.4, 3.0))


func _shop_row(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := _rng.randf_range(6.0, 10.0)
	add_box(building_key(), c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for f in _facades(c, w, d, fz, fx):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := 0.0 if n.z > 0.5 else PI * 0.5
		var aw := "awning%d" % (_rng.randi() % 4)
		add_box(aw, face + n * 0.7 + Vector3(0, 2.8, 0), Vector3(fw * 0.9, 0.18, 1.4), yaw)
		# sign board over the awning
		var word: String = WORDS[_rng.randi() % WORDS.size()]
		var ci := _rng.randi() % NEON.size()
		var bw := minf(fw * 0.8, word.length() * 1.0 + 1.5)
		add_box("neon%d" % ci, face + n * 0.12 + Vector3(0, 4.0, 0), Vector3(bw + 0.16, 1.36, 0.1), yaw)
		add_box("sign_back", face + n * 0.2 + Vector3(0, 4.0, 0), Vector3(bw, 1.2, 0.1), yaw)
		label(word, face + n * 0.28 + Vector3(0, 4.0, 0), yaw, NEON[ci], 0.011, _rng.randf() < 0.12)
		omni(face + n * 2.0 + Vector3(0, 2.2, 0), NEON[ci], 1.6, 7.0)
		if _rng.randf() < 0.5:
			_proj_sign(face, n, fw, h)
		if _rng.randf() < 0.3:
			_vending(face + n * 0.6 + (Basis(Vector3.UP, yaw) * Vector3.RIGHT) * (fw * 0.35), yaw)
	if _rng.randf() < 0.3:
		_roof_sign(c, w, d, h)


func _konbini(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := 4.6
	add_box("konbini", c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	var brand := _rng.randi() % 3
	for f in _facades(c, w, d, fz or not fx, fx):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := 0.0 if n.z > 0.5 else PI * 0.5
		add_box("glass_shop", face + n * 0.03 + Vector3(0, 1.5, 0), Vector3(fw * 0.85, 2.5, 0.05), yaw)
		add_box("stripe%d" % brand, face + n * 0.04 + Vector3(0, 3.15, 0), Vector3(fw, 0.25, 0.05), yaw)
		add_box("stripe%d" % ((brand + 1) % 3), face + n * 0.04 + Vector3(0, 3.45, 0), Vector3(fw, 0.25, 0.05), yaw)
		add_box("canopy", face + n * 0.6 + Vector3(0, 4.0, 0), Vector3(fw, 0.35, 1.2), yaw)
		label(["ヨルマート", "ネオンマート", "ツキマート"][brand], face + n * 1.25 + Vector3(0, 4.0, 0), yaw, Color(1, 1, 1), 0.009)
		label("24時間", face + n * 0.1 + Vector3(fw * 0.3 if n.z > 0.5 else 0.0, 3.9, 0.0 if n.z > 0.5 else -fw * 0.3), yaw, Color(1.0, 0.9, 0.3), 0.007)
		spot(face + n * 3.0 + Vector3(0, 4.2, 0), Color(0.92, 0.96, 1.0), 4.0, 9.0, 70.0)
		_vending(face + n * 0.6 + (Basis(Vector3.UP, yaw) * Vector3.RIGHT) * (fw * 0.45 + 0.2), yaw)
	add_box("pole", c + Vector3(0, h + 0.5, 0), Vector3(w * 0.4, 1.0, d * 0.4))


func _izakaya(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := _rng.randf_range(6.0, 8.0)
	add_box("wood", c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	add_box("roof", c + Vector3(0, h + 0.2, 0), Vector3(w + 1.2, 0.45, d + 1.2))
	add_box("roof", c + Vector3(0, 3.3, 0), Vector3(w + 1.0, 0.18, d + 1.0))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for f in _facades(c, w, d, fz, fx):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := 0.0 if n.z > 0.5 else PI * 0.5
		var t := Basis(Vector3.UP, yaw) * Vector3.RIGHT
		var x := -fw * 0.42
		while x <= fw * 0.42:
			add_sphere("chochin", face + n * 0.55 + t * x + Vector3(0, 2.75, 0), Vector3(0.5, 0.7, 0.5))
			x += 1.3
		add_box("noren", face + n * 0.08 + Vector3(0, 2.0, 0), Vector3(2.2, 0.8, 0.05), yaw)
		add_box("glass_shop", face + n * 0.04 + t * (fw * 0.25) + Vector3(0, 1.3, 0), Vector3(fw * 0.3, 1.6, 0.04), yaw)
		omni(face + n * 1.5 + Vector3(0, 2.5, 0), Color(1.0, 0.35, 0.15), 2.2, 7.5)
		_proj_sign(face, n, fw, h)
		if _rng.randf() < 0.6:
			steam(face + n * 1.5 + t * (fw * 0.3) + Vector3(0, 0.4, 0))
		if _rng.randf() < 0.4:
			_marquee(face + n * 0.2 + Vector3(0, 4.6, 0), yaw, fw * 0.75)


func _arcade(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := _rng.randf_range(10.0, 16.0)
	add_box(building_key(), c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for f in _facades(c, w, d, fz or not fx, fx):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := 0.0 if n.z > 0.5 else PI * 0.5
		var ca: Color = NEON[_rng.randi() % NEON.size()]
		var cb: Color = NEON[_rng.randi() % NEON.size()]
		add_led(0, face + n * 0.08 + Vector3(0, h * 0.55, 0), Vector2(fw * 0.82, h * 0.45), yaw, ca, cb)
		add_led(1, face + n * 0.1 + Vector3(0, h * 0.55 + h * 0.25, 0), Vector2(fw * 0.9, 0.35), yaw, cb, ca)
		add_led(1, face + n * 0.1 + Vector3(0, h * 0.55 - h * 0.25, 0), Vector2(fw * 0.9, 0.35), yaw, cb, ca)
		add_led(1, face + n * 0.1 + Vector3(0, 3.0, 0), Vector2(fw * 0.95, 0.3), yaw, ca, cb)
		label(["ゲームセンター", "ゲーム", "アミューズメント"][_rng.randi() % 3], face + n * 0.3 + Vector3(0, 2.2, 0), yaw, Color(1, 0.95, 0.5), 0.012, true)
		add_box("glass_shop", face + n * 0.03 + Vector3(0, 1.2, 0), Vector3(fw * 0.8, 2.2, 0.04), yaw)
		omni(face + n * 2.5 + Vector3(0, 3.0, 0), ca, 2.5, 10.0)


func _hotel(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var h := _rng.randf_range(28.0, 46.0)
	add_box(building_key(), c + Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	add_box("aviation", c + Vector3(0, h + 0.3, 0), Vector3(0.4, 0.4, 0.4))
	var hname: String = HOTEL_NAMES[_rng.randi() % HOTEL_NAMES.size()]
	var ci := _rng.randi() % NEON.size()
	var f: Array = _facades(c, w, d, fz or not fx, fx)[0]
	var face: Vector3 = f[0]
	var n: Vector3 = f[1]
	var fw: float = f[2]
	var yaw := 0.0 if n.z > 0.5 else PI * 0.5
	var t := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var chars := PackedStringArray()
	for ch in hname:
		chars.append(ch)
	var sh := hname.length() * 1.6 + 1.0
	var base := face + t * (fw * 0.38) + Vector3(0, h - sh * 0.5 - 2.0, 0)
	add_box("neon%d" % ci, base + n * 0.15, Vector3(2.2, sh + 0.2, 0.15), yaw)
	add_box("sign_back", base + n * 0.25, Vector3(2.0, sh, 0.1), yaw)
	var lab := label("\n".join(chars), base + n * 0.33, yaw, NEON[ci], 0.02, true)
	lab.line_spacing = -6.0
	omni(base + n * 3.0, NEON[ci], 3.0, 14.0)
	_signs(c, w, d, 8.0, fz, fx, 0.6)


func _garage(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var levels := 4
	for l in levels + 1:
		add_box("concrete", c + Vector3(0, l * 3.0, 0), Vector3(w, 0.35, d))
	for px: float in [-0.45, 0.0, 0.45]:
		for pz: float in [-0.45, 0.45]:
			add_box("concrete", c + Vector3(px * w, levels * 1.5, pz * d), Vector3(0.6, levels * 3.0, 0.6))
	collide(c + Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for l in range(1, levels + 1):
		for k in 2:
			if _rng.randf() < 0.6:
				var m := CarModel.new()
				add_child(m)
				m.build(CAR_COLORS[_rng.randi() % CAR_COLORS.size()], false)
				m.position = c + Vector3(_rng.randf_range(-w * 0.3, w * 0.3), l * 3.0 + 0.18, _rng.randf_range(-d * 0.25, d * 0.25))
				m.rotation.y = _rng.randf() * TAU
	var f: Array = _facades(c, w, d, fz or not fx, fx)[0]
	var n: Vector3 = f[1]
	var yaw := 0.0 if n.z > 0.5 else PI * 0.5
	var face: Vector3 = f[0]
	add_box("stripe0", face + n * 0.2 + Vector3(0, 9.0, 0), Vector3(1.8, 1.8, 0.15), yaw)
	label("P", face + n * 0.32 + Vector3(0, 9.0, 0), yaw, Color(1, 1, 1), 0.02)
	label("駐車場", face + n * 0.32 + Vector3(0, 7.3, 0), yaw, Color(0.6, 0.85, 1.0), 0.01)


func _house(c: Vector3, w: float, d: float, fz: bool, fx: bool) -> void:
	var hw := minf(w, 11.0)
	var hd := minf(d, 10.0)
	var h := _rng.randf_range(5.0, 7.0)
	add_box("plaster", c + Vector3(0, h * 0.5, 0), Vector3(hw, h, hd))
	add_box("roof", c + Vector3(0, h + 0.3, 0), Vector3(hw + 1.2, 0.6, hd + 1.2))
	add_box("roof", c + Vector3(0, h + 0.9, 0), Vector3(hw * 0.7, 0.6, hd * 0.55))
	add_box("roof", c + Vector3(0, h + 1.4, 0), Vector3(hw * 0.4, 0.4, hd * 0.25))
	collide(c + Vector3(0, 2.0, 0), Vector3(hw, 4.0, hd))
	add_box("glass_shop", c + Vector3(0, 1.6, hd * 0.5 + 0.03), Vector3(hw * 0.4, 1.0, 0.04))
	if w - hw > 3.0 or d - hd > 3.0 or _rng.randf() < 0.6:
		tree(c + Vector3(w * 0.4, 0.12, d * 0.4), random_tree_type(true), 0.7)


# --- signs ----------------------------------------------------------------

func _sign(face: Vector3, normal: Vector3, face_w: float, h: float) -> void:
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var yaw := 0.0 if normal.z > 0.5 else PI * 0.5
	var tangent := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var word: String = WORDS[_rng.randi() % WORDS.size()]
	var vertical := _rng.randf() < 0.55 and h > 7.0
	var text := word
	var sw := 0.0
	var sh := 0.0
	var y := 0.0
	if vertical:
		var chars := PackedStringArray()
		for ch in word:
			chars.append(ch)
		text = "\n".join(chars)
		sw = 1.3
		sh = word.length() * 0.95 + 0.5
		var lo := 2.6 + sh * 0.5
		var hi := maxf(lo, h - sh * 0.5 - 0.4)
		y = _rng.randf_range(lo, minf(hi, lo + 6.0))
	else:
		sw = minf(face_w * 0.85, word.length() * 0.95 + 1.0)
		sh = 1.3
		y = _rng.randf_range(3.0, clampf(h - 1.2, 3.0, 9.0))
	var room := maxf((face_w - sw) * 0.5 - 0.3, 0.0)
	var off := _rng.randf_range(-room, room)
	var base := face + tangent * off + Vector3(0, y, 0)
	if _rng.randf() < 0.25:
		# LED text board instead of neon
		add_led(2, base + normal * 0.2, Vector2(sw, sh), yaw, col, NEON[_rng.randi() % NEON.size()])
		add_box("sign_back", base + normal * 0.1, Vector3(sw + 0.2, sh + 0.2, 0.1), yaw)
	else:
		add_box("neon%d" % ci, base + normal * 0.12, Vector3(sw + 0.16, sh + 0.16, 0.12), yaw)
		add_box("sign_back", base + normal * 0.22, Vector3(sw, sh, 0.1), yaw)
		var lab := label(text, base + normal * 0.3, yaw, col, 0.011, _rng.randf() < 0.18)
		if vertical:
			lab.line_spacing = -10.0
	omni(base + normal * 1.4 + Vector3(0, -0.5, 0), col, 2.4, 9.0)


## Vertical sign sticking out of the facade (tategaki), readable from the side.
func _proj_sign(face: Vector3, normal: Vector3, face_w: float, h: float) -> void:
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var word: String = WORDS[_rng.randi() % WORDS.size()]
	var chars := PackedStringArray()
	for ch in word:
		chars.append(ch)
	var sh := word.length() * 0.95 + 0.6
	if h < sh + 3.5:
		return
	var face_yaw := 0.0 if normal.z > 0.5 else PI * 0.5
	var tangent := Basis(Vector3.UP, face_yaw) * Vector3.RIGHT
	var off := _rng.randf_range(-face_w * 0.4, face_w * 0.4)
	var y := _rng.randf_range(3.0 + sh * 0.5, maxf(3.0 + sh * 0.5, minf(h - sh * 0.5 - 0.3, 12.0)))
	var base := face + tangent * off + normal * 0.85 + Vector3(0, y, 0)
	# Panel lies in the plane of the normal; its visible side faces +X or +Z.
	var side_yaw := PI * 0.5 if normal.z > 0.5 else 0.0
	var side := Vector3(1, 0, 0) if normal.z > 0.5 else Vector3(0, 0, 1)
	add_box("neon%d" % ci, base, Vector3(1.45, sh + 0.15, 0.2), side_yaw)
	add_box("sign_back", base + side * 0.08, Vector3(1.3, sh, 0.12), side_yaw)
	var lab := label("\n".join(chars), base + side * 0.16, side_yaw, col, 0.011, _rng.randf() < 0.15)
	lab.line_spacing = -10.0
	add_box("pole", face + tangent * off + normal * 0.4 + Vector3(0, y + sh * 0.5 + 0.05, 0), Vector3(0.1, 0.1, 0.9), face_yaw)


func _roof_sign(c: Vector3, w: float, d: float, h: float) -> void:
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var bw := minf(w * 0.8, 14.0)
	var bh := _rng.randf_range(2.6, 4.5)
	var pos := c + Vector3(0, h + 0.8 + bh * 0.5, d * 0.5 - 0.6)
	add_box("pole", c + Vector3(0, h + 0.4, d * 0.5 - 0.9), Vector3(bw * 0.9, 0.8, 0.3))
	if _rng.randf() < 0.5:
		add_led(0, pos + Vector3(0, 0, 0.1), Vector2(bw, bh), 0.0, col, NEON[_rng.randi() % NEON.size()], 0.15)
		add_box("sign_back", pos, Vector3(bw + 0.3, bh + 0.3, 0.2))
	else:
		var word: String = WORDS[_rng.randi() % WORDS.size()]
		add_box("neon%d" % ci, pos, Vector3(bw + 0.2, bh + 0.2, 0.2))
		add_box("sign_back", pos + Vector3(0, 0, 0.12), Vector3(bw, bh, 0.1))
		label(word, pos + Vector3(0, 0, 0.2), 0.0, col, minf(0.03, bw / maxf(word.length(), 1.0) / 72.0 * 0.9), _rng.randf() < 0.2)
	omni(pos + Vector3(0, 0, 2.5), col, 2.0, 12.0)


func _marquee(pos: Vector3, yaw: float, width: float) -> void:
	var w := clampf(width, 3.0, 9.0)
	add_box("sign_back", pos, Vector3(w + 0.2, 0.9, 0.12), yaw)
	var n := Basis(Vector3.UP, yaw) * Vector3.BACK
	add_led(1, pos + n * 0.07 + Vector3(0, 0.5, 0), Vector2(w + 0.2, 0.12), yaw, Color(1, 0.8, 0.2), Color(1, 0.2, 0.1))
	var lab := label("", pos + n * 0.08, yaw, Color(1.0, 0.55, 0.1), 0.0085)
	var text: String = MARQUEE[_rng.randi() % MARQUEE.size()]
	_marquees.append({"label": lab, "text": text, "i": _rng.randi() % text.length(), "w": int(w * 1.3)})


func _vending(pos: Vector3, yaw: float) -> void:
	var key := "vend%d" % (_rng.randi() % 3)
	add_box(key, pos + Vector3(0, 0.95, 0), Vector3(1.0, 1.9, 0.75), yaw)
	var n := Basis(Vector3.UP, yaw) * Vector3.BACK
	add_box("vend_face", pos + Vector3(0, 1.15, 0) + n * 0.38, Vector3(0.8, 1.2, 0.04), yaw)
	omni(pos + n * 0.9 + Vector3(0, 1.2, 0), Color(0.8, 0.9, 1.0), 1.2, 4.0)
	collide(pos + Vector3(0, 0.95, 0), Vector3(1.0, 1.9, 0.75), yaw)
	spectators.append([pos + n * 1.2, yaw])


func _street_trees(x0: float, z0: float) -> void:
	var sides := [
		[Vector3(x0, 0, z0 + 1.0), Vector3(1, 0, 0)],
		[Vector3(x0, 0, z0 + BLOCK - 1.0), Vector3(1, 0, 0)],
		[Vector3(x0 + 1.0, 0, z0), Vector3(0, 0, 1)],
		[Vector3(x0 + BLOCK - 1.0, 0, z0), Vector3(0, 0, 1)],
	]
	for s in sides:
		if _rng.randf() > 0.35:
			continue
		var type := random_tree_type(true)
		var start: Vector3 = s[0]
		var dir: Vector3 = s[1]
		var t := 6.0
		while t < BLOCK - 5.0:
			var p := start + dir * t + Vector3(0, 0.12, 0)
			add_box("stone", p + Vector3(0, 0.2, 0), Vector3(1.2, 0.4, 1.2))
			tree(p + Vector3(0, 0.3, 0), type, 0.75)
			t += 8.5


# --- special blocks --------------------------------------------------------

func _parking_lot(center: Vector3) -> void:
	add_box("lot", center + Vector3(0, 0.005, 0), Vector3(BLOCK, 0.01, BLOCK))
	var slots := 0
	for row: float in [-1.0, 1.0]:
		var zc := center.z + row * (BLOCK * 0.5 - 3.5)
		var x := -BLOCK * 0.5 + 3.0
		slots = 0
		while x <= BLOCK * 0.5 - 3.0:
			add_plane("mark", Vector3(center.x + x, 0.02, zc), Vector2(0.15, 5.0))
			x += 2.9
			slots += 1
	for px: float in [-12.0, 12.0]:
		var b := center + Vector3(px, 0, 0)
		add_box("pole", b + Vector3(0, 3.5, 0), Vector3(0.25, 7.0, 0.25))
		add_box("lamp_cool", b + Vector3(0, 7.0, 0), Vector3(1.2, 0.18, 1.2))
		spot(b + Vector3(0, 6.85, 0), Color(0.78, 0.88, 1.0), 6.0, 20.0, 75.0)
		collide(b + Vector3(0, 1.0, 0), Vector3(0.4, 2.0, 0.4))
	var used := {}
	for n in 6:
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
		collide(Vector3(px, 0.6, pz), Vector3(1.8, 1.2, 4.4))
	# Ticket machine + sign
	add_box("stripe0", center + Vector3(BLOCK * 0.5 - 2.0, 3.0, BLOCK * 0.5 - 2.0), Vector3(1.6, 1.6, 0.15))
	label("P", center + Vector3(BLOCK * 0.5 - 2.0, 3.0, BLOCK * 0.5 - 1.9), 0.0, Color(1, 1, 1), 0.018)
	add_box("pole", center + Vector3(BLOCK * 0.5 - 2.0, 1.1, BLOCK * 0.5 - 2.0), Vector3(0.15, 2.2, 0.15))


func _shrine(center: Vector3) -> void:
	add_box("walk", center + Vector3(0, 0.06, 0), Vector3(BLOCK, 0.12, BLOCK))
	var inner := BLOCK - WALK * 2.0
	add_box("grass", center + Vector3(0, 0.13, 0), Vector3(inner, 0.04, inner))
	add_box("stone", center + Vector3(0, 0.16, inner * 0.25), Vector3(3.0, 0.04, inner * 0.5))
	var hall := center + Vector3(0, 0, -6)
	add_box("wood", hall + Vector3(0, 1.8, 0), Vector3(8, 3.6, 6))
	add_box("roof", hall + Vector3(0, 4.0, 0), Vector3(10, 0.7, 8))
	add_box("roof", hall + Vector3(0, 4.6, 0), Vector3(7, 0.6, 5))
	collide(hall + Vector3(0, 2, 0), Vector3(8, 4, 6))
	var tz := center.z + inner * 0.5 - 1.5
	for sx: float in [-2.7, 2.7]:
		var p := Vector3(center.x + sx, 0, tz)
		add_box("torii", p + Vector3(0, 2.8, 0), Vector3(0.45, 5.6, 0.45))
		collide(p + Vector3(0, 1, 0), Vector3(0.5, 2, 0.5))
	add_box("torii", Vector3(center.x, 4.7, tz), Vector3(6.4, 0.32, 0.36))
	add_box("torii", Vector3(center.x, 5.75, tz), Vector3(8.0, 0.45, 0.6))
	add_box("sign_back", Vector3(center.x, 6.05, tz), Vector3(8.6, 0.2, 0.75))
	for sx: float in [-4.5, 4.5]:
		var lp := Vector3(center.x + sx, 0, tz - 4.0)
		add_box("stone", lp + Vector3(0, 0.6, 0), Vector3(0.5, 1.2, 0.5))
		add_box("lantern", lp + Vector3(0, 1.4, 0), Vector3(0.6, 0.45, 0.6))
		add_box("stone", lp + Vector3(0, 1.75, 0), Vector3(0.8, 0.2, 0.8))
		omni(lp + Vector3(0, 1.4, 0), Color(1.0, 0.6, 0.3), 1.5, 6.0)
		collide(lp + Vector3(0, 1, 0), Vector3(0.6, 2, 0.6))
	for n in 16:
		var tx := _rng.randf_range(-inner * 0.45, inner * 0.45)
		var tz2 := _rng.randf_range(-inner * 0.45, inner * 0.45)
		if absf(tx) < 6.5 and tz2 > -11.0:
			continue
		tree(center + Vector3(tx, 0.14, tz2), ["sakura", "maple", "pine", "round"][_rng.randi() % 4], _rng.randf_range(0.8, 1.15))


func _gas_block(x0: float, z0: float) -> void:
	var hb := BLOCK * 0.5
	# Three normal quarters, the +X/+Z quarter is the station forecourt
	add_box("walk", Vector3(x0 + hb * 0.5, 0.06, z0 + hb), Vector3(hb, 0.12, BLOCK))
	add_box("walk", Vector3(x0 + hb * 1.5, 0.06, z0 + hb * 0.5), Vector3(hb, 0.12, hb))
	var inner := hb - WALK
	_lot(Vector3(x0 + WALK + inner * 0.5, 0, z0 + WALK + inner * 0.5), inner, inner, false, false, false)
	_lot(Vector3(x0 + WALK + inner * 0.5, 0, z0 + hb + inner * 0.5), inner, inner, true, false, false)
	_lot(Vector3(x0 + hb + inner * 0.5, 0, z0 + WALK + inner * 0.5), inner, inner, false, true, false)
	var fc := Vector3(x0 + hb * 1.5, 0, z0 + hb * 1.5)
	add_box("lot", fc + Vector3(0, 0.005, 0), Vector3(hb, 0.01, hb))
	var cc := fc + Vector3(1.0, 0, 1.0)
	add_box("canopy", cc + Vector3(0, 5.6, 0), Vector3(15.0, 0.5, 12.0))
	add_box("canopy_light", cc + Vector3(0, 5.33, 0), Vector3(14.0, 0.05, 11.0))
	var brand := _rng.randi() % 3
	add_box("stripe%d" % brand, cc + Vector3(0, 5.6, 6.02), Vector3(15.0, 0.45, 0.05))
	add_box("stripe%d" % brand, cc + Vector3(7.52, 5.6, 0), Vector3(0.05, 0.45, 12.0))
	for px: float in [-5.5, 5.5]:
		for pz: float in [-3.5, 3.5]:
			add_box("canopy", cc + Vector3(px, 2.7, pz), Vector3(0.45, 5.4, 0.45))
			collide(cc + Vector3(px, 1.0, pz), Vector3(0.5, 2.0, 0.5))
	for pz: float in [-3.5, 3.5]:
		add_box("concrete", cc + Vector3(0, 0.12, pz), Vector3(6.0, 0.25, 1.2))
		collide(cc + Vector3(0, 0.6, pz), Vector3(6.0, 1.2, 1.2))
		for px: float in [-1.8, 1.8]:
			add_box("pump%d" % (brand % 2), cc + Vector3(px, 1.0, pz), Vector3(0.9, 1.6, 0.6))
			add_box("vend_face", cc + Vector3(px, 1.35, pz + 0.31), Vector3(0.5, 0.35, 0.02))
	spot(cc + Vector3(-3.0, 5.2, 0), Color(0.95, 0.97, 1.0), 7.0, 12.0, 80.0)
	spot(cc + Vector3(3.0, 5.2, 0), Color(0.95, 0.97, 1.0), 7.0, 12.0, 80.0)
	# Kiosk
	var k := fc + Vector3(-7.0, 0, -7.0)
	add_box("konbini", k + Vector3(0, 2.0, 0), Vector3(7.0, 4.0, 6.0))
	add_box("glass_shop", k + Vector3(0, 1.4, 3.03), Vector3(5.5, 2.2, 0.04))
	collide(k + Vector3(0, 2.0, 0), Vector3(7.0, 4.0, 6.0))
	# Price tower at the corner
	var pt := fc + Vector3(hb * 0.5 - 1.5, 0, hb * 0.5 - 1.5)
	add_box("pole", pt + Vector3(0, 3.5, 0), Vector3(0.4, 7.0, 0.4))
	add_box("stripe%d" % brand, pt + Vector3(0, 7.6, 0), Vector3(2.6, 1.6, 0.4))
	label(["ヨル石油", "ネオン石油", "月光石油"][brand], pt + Vector3(0, 7.6, 0.22), 0.0, Color(1, 1, 1), 0.01)
	add_box("sign_back", pt + Vector3(0, 5.6, 0), Vector3(2.4, 2.2, 0.3))
	label("レギュラー 172\nハイオク 183\n軽油 154", pt + Vector3(0, 5.6, 0.17), 0.0, Color(1.0, 0.35, 0.2), 0.006)
	collide(pt + Vector3(0, 1.0, 0), Vector3(0.5, 2.0, 0.5))
	walk_rings.append(Rect2(x0 + 1.4, z0 + 1.4, hb - 2.8, hb - 2.8))


func _alley_block(x0: float, z0: float) -> void:
	var gap := 6.0
	var hd := (BLOCK - gap) * 0.5
	# Two halves with an alley (along X) in between
	add_box("walk", Vector3(x0 + BLOCK * 0.5, 0.06, z0 + hd * 0.5), Vector3(BLOCK, 0.12, hd))
	add_box("walk", Vector3(x0 + BLOCK * 0.5, 0.06, z0 + BLOCK - hd * 0.5), Vector3(BLOCK, 0.12, hd))
	var az := z0 + hd + gap * 0.5
	var lw := (BLOCK - WALK * 2.0) / 3.0
	for i in 3:
		var cx := x0 + WALK + (i + 0.5) * lw
		var depth := hd - WALK - 0.8
		var cn := Vector3(cx, 0, z0 + WALK + depth * 0.5)
		var cs := Vector3(cx, 0, az + gap * 0.5 + 0.8 + depth * 0.5)
		var w := lw - 0.6
		# North row faces the alley (+Z), visible from the camera
		var r := _rng.randf()
		if r < 0.45:
			_izakaya(cn, w, depth, true, i == 2)
		elif r < 0.75:
			_shop_row(cn, w, depth, true, i == 2)
		else:
			_tower(cn, w, depth, _rng.randf_range(8.0, 20.0), true, i == 2)
		if _rng.randf() < 0.5:
			_izakaya(cs, w, depth, true, i == 2)
		else:
			_shop_row(cs, w, depth, true, i == 2)
	# Lantern strings across the alley
	var x := x0 + 4.0
	while x < x0 + BLOCK - 3.0:
		add_box("pole", Vector3(x, 4.2, az), Vector3(0.03, 0.03, gap))
		for k in 4:
			var lz := az - gap * 0.375 + k * gap * 0.25
			add_sphere("chochin" if (k + int(x)) % 2 == 0 else "lantern", Vector3(x, 3.9, lz), Vector3(0.35, 0.5, 0.35))
		x += 4.5
	for k in 3:
		omni(Vector3(x0 + 8.0 + k * 15.0, 3.6, az), Color(1.0, 0.45, 0.2), 2.0, 8.0)
	steam(Vector3(x0 + BLOCK * 0.5, 0.05, az))
	label("横丁", Vector3(x0 + BLOCK - 2.0, 5.2, az), PI * 0.5, Color(1.0, 0.85, 0.4), 0.014)
	walk_rings.append(Rect2(x0 + 2.0, az - 1.5, BLOCK - 4.0, 3.0))


# ===========================================================================
# Runtime: lights by time of day, wetness, shadows, flicker, marquees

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
	for key in ["lamp", "lamp_cool", "sodium"]:
		(_mats[key] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.0, 4.0, n)
	(_mats["lantern"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.2, 3.0, n)
	(_mats["chochin"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.4, 3.0, n)
	(_mats["vend_face"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.8, 2.2, n)
	(_mats["glass_shop"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.6, 2.5, n)
	(_mats["canopy_light"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.6, 3.0, n)
	(_mats["reflector"] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.1, 2.0, n)
	for i in 3:
		(_mats["stripe%d" % i] as StandardMaterial3D).emission_energy_multiplier = lerpf(0.4, 1.5, n)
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


## Only the lights closest to the car cast shadows.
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

	_marquee_t -= delta
	if _marquee_t <= 0.0:
		_marquee_t = 0.22
		for m in _marquees:
			var text: String = m["text"]
			var i: int = (int(m["i"]) + 1) % text.length()
			m["i"] = i
			var w: int = m["w"]
			var s := (text + text).substr(i, w)
			(m["label"] as Label3D).text = s

	_blink_t += delta
	var on := fmod(_blink_t, 1.6) < 0.5
	for b in _blinkers:
		b.emission_energy_multiplier = 6.0 if on else 0.2
