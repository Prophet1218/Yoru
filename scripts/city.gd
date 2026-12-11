extends Node3D
## Organic neon city: a jittered road graph with curved streets, buildings
## lining the roads (towers, apartments, shop rows, konbini, izakaya, arcades,
## hotels, garages, houses, gas stations), parks, shrines, parking lots,
## yokocho lanes, sidewalks, street lights, trees, Japanese neon / LED signs.
## Surrounding districts come from districts.gd.

const Fx := preload("res://scripts/fx.gd")
const CarModel := preload("res://scripts/car_model.gd")
const Districts := preload("res://scripts/districts.gd")
const BuildingShader := preload("res://shaders/building.gdshader")
const GroundShader := preload("res://shaders/ground.gdshader")
const FoliageShader := preload("res://shaders/foliage.gdshader")
const LedShader := preload("res://shaders/led.gdshader")
const FadeShader := preload("res://shaders/fade.gdshader")
const RoadShader := preload("res://shaders/road.gdshader")
const Terrain := preload("res://scripts/terrain.gd")
const Kenney := preload("res://scripts/kenney.gd")

const GRID := 6 # cells per side
const SPACING := 60.0
const EXTENT := GRID * SPACING
const ROAD_W := 12.0
const HALF_ROAD := ROAD_W * 0.5
const WALK := 3.2
const NODE_R := 9.0
## Camera looks from this ground direction: faces whose normal points here are visible.
const CAM := Vector2(0.42, 0.91)
## Flat area around the city, the Wangan loop, plaza and port (ground y = 0).
const ZONE := Rect2(-300.0, -170.0, 1120.0, 640.0)
const EXITS := [Vector2i(6, 1), Vector2i(6, 5), Vector2i(1, 6), Vector2i(5, 6), Vector2i(3, 0), Vector2i(0, 3)]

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
	"b0", "b1", "b2", "b3", "b4", "b5", "torii", "trunk", "wood", "roof", "pole", "vend0", "vend1", "vend2",
	"stone", "konbini", "plaster", "canopy", "concrete", "crane", "hull", "ware", "rock", "hill",
	"cont0", "cont1", "cont2", "cont3", "cont4", "cont5", "via", "tire", "ramp",
]
const WET_KEYS := ["walk", "lot", "concrete", "stone", "mark", "pole", "plaza", "port"]
const MAP_COLORS := {
	"b0": Color(0.24, 0.24, 0.36), "b1": Color(0.34, 0.26, 0.32), "b2": Color(0.2, 0.27, 0.36),
	"b3": Color(0.36, 0.34, 0.4), "b4": Color(0.44, 0.38, 0.3), "b5": Color(0.16, 0.18, 0.24),
	"wood": Color(0.45, 0.28, 0.18), "plaster": Color(0.6, 0.58, 0.53), "konbini": Color(0.8, 0.8, 0.82),
	"canopy": Color(0.9, 0.9, 0.9), "lot": Color(0.16, 0.16, 0.2), "plaza": Color(0.18, 0.18, 0.22),
	"port": Color(0.3, 0.3, 0.32), "grass": Color(0.12, 0.28, 0.16), "ware": Color(0.38, 0.4, 0.44),
	"hull": Color(0.1, 0.14, 0.28), "torii": Color(0.85, 0.15, 0.1), "via": Color(0.5, 0.5, 0.55),
	"cont0": Color(0.6, 0.1, 0.08), "cont1": Color(0.1, 0.25, 0.55), "cont2": Color(0.12, 0.4, 0.2),
	"cont3": Color(0.85, 0.45, 0.08), "cont4": Color(0.45, 0.46, 0.48), "cont5": Color(0.85, 0.85, 0.82),
}
const LAMP_COLOR := Color(1.0, 0.74, 0.45)

var spawn_position := Vector3.ZERO
var spawn_heading := 0.0
var walk_rings: Array[Rect2] = []
var walk_paths: Array[PackedVector3Array] = []
var spectators: Array = []
var props: Array[RigidBody3D] = []
var loop_samples := PackedVector3Array()
var loop_width := 24.0

# Road graph (used by traffic)
var nodes: Array[Vector3] = []
var edges: Array[Dictionary] = []
var node_edges: Array = []
var node_signal: Array[bool] = []
## Distance from each node's centre to where its streets begin (junction size).
var node_trim: Array[float] = []

# Map data
var map_roads: Array = [] # [PackedVector3Array, width]
var map_polys: Array = [] # junction surfaces (PackedVector2Array)
var map_rects: Array = [] # [Vector2 centre, Vector2 size, yaw, Color]

# Drivable height features (bumps, ramps, waves)
var features: Array[Dictionary] = []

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
var _lights_on := false
var _light_focus := Vector3.ZERO
var _wet := -1.0
var _base_rough := {}
var _base_albedo := {}
var _road_grid := {}
var terrain: Terrain = null
var _city_grid := {}
var _occupied := {}
var _marquee_t := 0.0
var _blink_t := 0.0
var _node_index := {}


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
	_road_graph()
	_build_roads()
	Districts.build_roads(self)
	_frontage_all()
	_fillers()
	_street_trees()
	Districts.build_rest(self)
	_flush()


# ===========================================================================
# Materials

func _setup_materials() -> void:
	_mats["mark"] = Fx.lit(Color(0.75, 0.75, 0.72))
	_mats["mark_dim"] = Fx.lit(Color(0.36, 0.36, 0.35))
	_mats["walk"] = Fx.lit(Color(0.16, 0.16, 0.19))
	_mats["lot"] = Fx.lit(Color(0.075, 0.075, 0.09))
	_mats["plaza"] = Fx.lit(Color(0.085, 0.085, 0.095))
	_mats["port"] = Fx.lit(Color(0.16, 0.16, 0.17))
	_mats["grass"] = Fx.lit(Color(0.05, 0.11, 0.07))
	_mats["pole"] = Fx.lit(Color(0.12, 0.12, 0.14), 0.5)
	_mats["wire"] = Fx.lit(Color(0.02, 0.02, 0.025), 0.6)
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
	_mats["bump_y"] = Fx.lit(Color(0.85, 0.65, 0.05), 0.6)
	_mats["bump_k"] = Fx.lit(Color(0.05, 0.05, 0.05), 0.6)
	_mats["ramp"] = Fx.lit(Color(0.32, 0.32, 0.35), 0.7)
	_mats["wave_r"] = Fx.lit(Color(0.75, 0.08, 0.08), 0.6)
	_mats["wave_w"] = Fx.lit(Color(0.85, 0.85, 0.85), 0.6)
	_mats["bench"] = Fx.lit(Color(0.3, 0.2, 0.12))
	for i in 4:
		_mats["awning%d" % i] = Fx.lit([Color(0.6, 0.08, 0.08), Color(0.08, 0.3, 0.15), Color(0.08, 0.15, 0.45), Color(0.8, 0.55, 0.1)][i])
	for i in 3:
		_mats["stripe%d" % i] = Fx.emissive([Color(0.1, 0.45, 1.0), Color(0.15, 0.85, 0.35), Color(1.0, 0.45, 0.1)][i], 1.5)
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
		_mats["neon%d" % i] = Fx.emissive(NEON[i], 4.5)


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
	add_box_xf(key, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(size), center))


func add_box_xf(key: String, xf: Transform3D) -> void:
	if not _boxes.has(key):
		_boxes[key] = []
	_boxes[key].append(xf)
	if MAP_COLORS.has(key) and xf.origin.y < 30.0:
		var s := xf.basis.get_scale()
		map_rects.append([Vector2(xf.origin.x, xf.origin.z), Vector2(s.x, s.z), xf.basis.get_euler().y, MAP_COLORS[key]])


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
		var nd := dir.normalized()
		l.basis = Basis.looking_at(nd, Vector3.UP if absf(nd.y) < 0.95 else Vector3.FORWARD)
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
	lab.visibility_range_end = 90.0
	lab.visibility_range_end_margin = 10.0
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


func add_feature(center: Vector3, axis: Vector3, across: float, length: float, height: float, profile: int, waves: int = 1) -> void:
	var a := Vector2(axis.x, axis.z).normalized()
	features.append({"c": Vector2(center.x, center.z), "a": a, "across": across, "len": length, "h": height, "p": profile, "n": waves})


# --- road proximity ---------------------------------------------------------

func register_road(samples: PackedVector3Array, half_width: float) -> void:
	for p in samples:
		var key := Vector2i(int(floor(p.x / 20.0)), int(floor(p.z / 20.0)))
		if not _road_grid.has(key):
			_road_grid[key] = []
		_road_grid[key].append(Vector4(p.x, p.z, half_width, p.y))


func near_road(x: float, z: float, margin: float) -> bool:
	var cx := int(floor(x / 20.0))
	var cz := int(floor(z / 20.0))
	for ix in range(cx - 2, cx + 3):
		for iz in range(cz - 2, cz + 3):
			var key := Vector2i(ix, iz)
			if not _road_grid.has(key):
				continue
			for s: Vector4 in _road_grid[key]:
				var r := s.z + margin
				if (s.x - x) * (s.x - x) + (s.y - z) * (s.y - z) < r * r:
					return true
	return false


## Nearest road point and its direction (for resetting the car).
func nearest_road(p: Vector3) -> Array:
	var best := Vector3.ZERO
	var bd := INF
	var cx := int(floor(p.x / 20.0))
	var cz := int(floor(p.z / 20.0))
	for r in range(1, 12):
		for ix in range(cx - r, cx + r + 1):
			for iz in range(cz - r, cz + r + 1):
				var key := Vector2i(ix, iz)
				if not _road_grid.has(key):
					continue
				for s: Vector4 in _road_grid[key]:
					var d := (s.x - p.x) * (s.x - p.x) + (s.y - p.z) * (s.y - p.z)
					if d < bd:
						bd = d
						best = Vector3(s.x, s.w, s.y)
		if bd < INF:
			break
	var dir := Vector3.FORWARD
	var second := best
	var bd2 := INF
	var key0 := Vector2i(int(floor(best.x / 20.0)), int(floor(best.z / 20.0)))
	for ix in range(key0.x - 1, key0.x + 2):
		for iz in range(key0.y - 1, key0.y + 2):
			var key := Vector2i(ix, iz)
			if not _road_grid.has(key):
				continue
			for s: Vector4 in _road_grid[key]:
				var q := Vector3(s.x, s.w, s.y)
				var d := q.distance_squared_to(best)
				if d > 0.5 and d < bd2:
					bd2 = d
					second = q
	if second != best:
		dir = Vector3(second.x - best.x, 0.0, second.z - best.z).normalized()
	return [best, dir]


## Ground height for the car's suspension: sidewalks, bumps, ramps, waves.
func height_at(x: float, z: float, ref: float = NAN) -> float:
	var h := 0.0
	var p := Vector2(x, z)
	for f in features:
		var rel: Vector2 = p - (f["c"] as Vector2)
		var a: Vector2 = f["a"]
		var u := rel.dot(a)
		var v := absf(rel.dot(Vector2(-a.y, a.x)))
		var length: float = f["len"]
		if v > float(f["across"]) or absf(u) > length * 0.5:
			continue
		var t := u / length + 0.5
		var fh: float = f["h"]
		match int(f["p"]):
			0:
				h = maxf(h, fh * sin(PI * t))
			1:
				h = maxf(h, fh * t)
			_:
				h = maxf(h, fh * 0.5 * (1.0 - cos(TAU * float(f["n"]) * t)))
	if not ZONE.has_point(p):
		var on_road := not is_nan(road_height(x, z, 0.8, ref))
		return h + base_height_at(x, z, ref) + _rough(x, z, 0.012 if on_road else 0.05)
	if h > 0.0:
		return h
	var cx := int(floor(x / 20.0))
	var cz := int(floor(z / 20.0))
	var dmin := INF
	var nmin := INF
	for ix in range(cx - 1, cx + 2):
		for iz in range(cz - 1, cz + 2):
			var key := Vector2i(ix, iz)
			if not _city_grid.has(key):
				continue
			for s: Vector3 in _city_grid[key]:
				var d := (s.x - x) * (s.x - x) + (s.y - z) * (s.y - z)
				if s.z > 0.5:
					nmin = minf(nmin, d)
				else:
					dmin = minf(dmin, d)
	if nmin < (NODE_R + 0.5) * (NODE_R + 0.5):
		return _rough(x, z, 0.012)
	if dmin < HALF_ROAD * HALF_ROAD:
		return _rough(x, z, 0.012)
	if dmin < (HALF_ROAD + WALK) * (HALF_ROAD + WALK):
		return 0.12
	return _rough(x, z, 0.02)


## Small surface undulations so the suspension keeps working (metres of amplitude).
func _rough(x: float, z: float, amp: float) -> float:
	return amp * (sin(x * 1.7 + z * 0.4) * sin(z * 1.3 - x * 0.6) + 0.5 * sin(x * 3.1 - z * 2.3))


## Smooth ground the car rides on outside the flat zone: island roads, else terrain.
## `ref` is the car's current height: where roads cross on a bridge it picks the level
## closest to it (on the deck stays on the deck, under it stays under).
func base_height_at(x: float, z: float, ref: float = NAN) -> float:
	if terrain == null or ZONE.has_point(Vector2(x, z)):
		return 0.0
	var rh := road_height(x, z, 0.8, ref)
	if not is_nan(rh):
		return rh
	return terrain.height(x, z)


## Height of the road surface at (x, z), NAN when not on a road.
func road_height(x: float, z: float, margin: float, ref: float = NAN) -> float:
	var cx := int(floor(x / 20.0))
	var cz := int(floor(z / 20.0))
	var near: Array[Vector4] = []
	var pick := NAN
	var best := INF
	for ix in range(cx - 1, cx + 2):
		for iz in range(cz - 1, cz + 2):
			var key := Vector2i(ix, iz)
			if not _road_grid.has(key):
				continue
			for s: Vector4 in _road_grid[key]:
				var d2 := (s.x - x) * (s.x - x) + (s.y - z) * (s.y - z)
				var r := s.z + margin
				if d2 < r * r:
					near.append(s)
					var score := d2 if is_nan(ref) else absf(s.w - ref)
					if score < best:
						best = score
						pick = s.w
	if near.is_empty():
		return NAN
	var wsum := 0.0
	var hsum := 0.0
	for s in near:
		if absf(s.w - pick) > 2.5:
			continue
		var w := 1.0 / ((s.x - x) * (s.x - x) + (s.y - z) * (s.y - z) + 1.0)
		wsum += w
		hsum += w * s.w
	return hsum / wsum


## Ground level for placing objects (terrain outside the zone).
func ground_y(x: float, z: float) -> float:
	if terrain == null or ZONE.has_point(Vector2(x, z)):
		return 0.0
	return terrain.height(x, z)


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


func _parked_car(m) -> void:
	if not m.build_kenney(Kenney.PARKED[_rng.randi() % Kenney.PARKED.size()], false):
		m.build(CAR_COLORS[_rng.randi() % CAR_COLORS.size()], false)


## Kenney models batched by cell: kit/model -> [Transform3D]
var _kprops := {}


func kprop(kit: String, model: String, xf: Transform3D) -> void:
	var key := kit + "/" + model
	if not _kprops.has(key):
		_kprops[key] = []
	_kprops[key].append(xf)


## Splits a batch into 256 m cells so the camera only draws nearby ones.
func _cells(list: Array, nested: bool) -> Array:
	var buckets := {}
	for item in list:
		var xf: Transform3D = item[0] if nested else item
		var key := Vector2i(int(floor(xf.origin.x / 256.0)), int(floor(xf.origin.z / 256.0)))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(item)
	return buckets.values()


func _flush() -> void:
	var box := BoxMesh.new()
	for key in _boxes:
		for part in _cells(_boxes[key], false):
			_multimesh(box, part, _mats[key], SHADOW_KEYS.has(key))
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	for key in _planes:
		for part in _cells(_planes[key], false):
			_multimesh(plane, part, _mats[key], false)
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 10
	sphere.rings = 5
	for key in _spheres:
		for part in _cells(_spheres[key], false):
			_multimesh(sphere, part, _mats[key], SHADOW_KEYS.has(key))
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
		for list in _cells(_trees[type], true):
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
	for key in _kprops:
		var parts: PackedStringArray = (key as String).split("/")
		var ms: Array = Kenney.meshes(parts[0], parts[1])
		for part in _cells(_kprops[key], false):
			for pair in ms:
				var local: Transform3D = pair[1]
				var xs := []
				for xf: Transform3D in part:
					xs.append(xf * local)
				var mmi := _multimesh(pair[0], xs, null, true)
				mmi.material_override = null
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
# Ground and road graph

func _ground() -> void:
	var t := Terrain.new()
	if t.load_world():
		terrain = t
		var tm := ShaderMaterial.new()
		tm.shader = GroundShader
		tm.set_shader_parameter("extent", EXTENT)
		tm.set_shader_parameter("zone", Vector4(ZONE.position.x, ZONE.position.y, ZONE.end.x, ZONE.end.y))
		terrain.build(self, tm)
		return
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1600, 1600)
	mi.mesh = pm
	var gm := ShaderMaterial.new()
	gm.shader = GroundShader
	gm.set_shader_parameter("extent", EXTENT)
	mi.material_override = gm
	mi.position = Vector3(250.0, 0.0, 250.0)
	add_child(mi)


func _road_graph() -> void:
	for i in GRID + 1:
		for j in GRID + 1:
			var p := Vector3(i * SPACING, 0.0, j * SPACING)
			var ij := Vector2i(i, j)
			var boundary := i == 0 or j == 0 or i == GRID or j == GRID
			if EXITS.has(ij):
				pass
			elif boundary:
				if i == 0 or i == GRID:
					p.z += _rng.randf_range(-10.0, 10.0)
				else:
					p.x += _rng.randf_range(-10.0, 10.0)
			else:
				p += Vector3(_rng.randf_range(-14.0, 14.0), 0.0, _rng.randf_range(-14.0, 14.0))
			_node_index[ij] = nodes.size()
			nodes.append(p)
			node_edges.append([])
	var pairs := []
	for i in GRID + 1:
		for j in GRID + 1:
			if i < GRID:
				pairs.append([Vector2i(i, j), Vector2i(i + 1, j)])
			if j < GRID:
				pairs.append([Vector2i(i, j), Vector2i(i, j + 1)])
	# Remove some interior streets
	pairs.shuffle()
	var keep := []
	var removed := 0
	for pr in pairs:
		var a: Vector2i = pr[0]
		var b: Vector2i = pr[1]
		var interior := a.x > 0 and a.y > 0 and a.x < GRID and a.y < GRID and b.x > 0 and b.y > 0 and b.x < GRID and b.y < GRID
		if interior and removed < 11 and _rng.randf() < 0.35:
			removed += 1
			continue
		keep.append(pr)
	# Diagonal streets through a few cells
	for k in 5:
		var i := _rng.randi_range(0, GRID - 1)
		var j := _rng.randi_range(0, GRID - 1)
		if _rng.randf() < 0.5:
			keep.append([Vector2i(i, j), Vector2i(i + 1, j + 1)])
		else:
			keep.append([Vector2i(i + 1, j), Vector2i(i, j + 1)])
	# Curved edges
	var seen := {}
	for pr in keep:
		var ia: int = _node_index[pr[0]]
		var ib: int = _node_index[pr[1]]
		var key := Vector2i(mini(ia, ib), maxi(ia, ib))
		if seen.has(key):
			continue
		seen[key] = true
		var a := nodes[ia]
		var b := nodes[ib]
		var mid := (a + b) * 0.5
		var dirv := (b - a).normalized()
		var perp := Vector3(dirv.z, 0, -dirv.x)
		var bend := 0.0
		if _rng.randf() < 0.65:
			bend = _rng.randf_range(-15.0, 15.0)
		var pts := [Vector2(a.x, a.z), Vector2(mid.x + perp.x * bend, mid.z + perp.z * bend), Vector2(b.x, b.z)]
		var s := Districts.spline(pts, false, 2.0)
		var length := 0.0
		for i in range(1, s.size()):
			length += s[i].distance_to(s[i - 1])
		node_edges[ia].append(edges.size())
		node_edges[ib].append(edges.size())
		edges.append({"a": ia, "b": ib, "s": s, "len": length})
	for i in nodes.size():
		node_signal.append((node_edges[i] as Array).size() >= 3)
	# Spawn on a street near the centre
	var best := 0
	var bd := INF
	for k in edges.size():
		var s: PackedVector3Array = edges[k]["s"]
		var m := s[s.size() / 2]
		var d := m.distance_to(Vector3(EXTENT * 0.5, 0, EXTENT * 0.5 + 20.0))
		if d < bd:
			bd = d
			best = k
	var es: PackedVector3Array = edges[best]["s"]
	var mi := es.size() / 2
	var t := (es[mi + 1] - es[mi]).normalized()
	spawn_position = es[mi] + Vector3(t.z, 0, -t.x) * 3.0
	spawn_heading = atan2(-t.x, -t.z)


## Outward directions of a node's streets (plus the exit road for boundary exits).
func _node_arms(ni: int) -> Array:
	var arms := []
	for ei in node_edges[ni]:
		var e: Dictionary = edges[ei]
		var es: PackedVector3Array = e["s"]
		var from_a: bool = e["a"] == ni
		var p0 := es[0] if from_a else es[es.size() - 1]
		var p1 := es[mini(4, es.size() - 1)] if from_a else es[maxi(es.size() - 5, 0)]
		arms.append([(p1 - p0).normalized(), HALF_ROAD, ei])
	for k in EXITS.size():
		if _node_index.get(EXITS[k], -1) == ni:
			var ij: Vector2i = EXITS[k]
			var dirv := Vector3.RIGHT
			if ij.y == GRID:
				dirv = Vector3.BACK
			elif ij.y == 0:
				dirv = Vector3.FORWARD
			elif ij.x == 0:
				dirv = Vector3.LEFT
			arms.append([dirv, 7.0, -1])
	arms.sort_custom(func(p, q): return atan2((p[0] as Vector3).z, (p[0] as Vector3).x) < atan2((q[0] as Vector3).z, (q[0] as Vector3).x))
	return arms


func _compute_trims() -> void:
	node_trim.clear()
	for ni in nodes.size():
		var arms := _node_arms(ni)
		var t := 8.0
		for k in arms.size():
			if arms.size() < 2:
				break
			var ua: Vector3 = arms[k][0]
			var ub: Vector3 = arms[(k + 1) % arms.size()][0]
			var ang := ua.angle_to(ub)
			if ang > 0.05 and ang < PI - 0.3:
				t = maxf(t, HALF_ROAD / tan(ang * 0.5) + 2.0)
		var is_exit := false
		for ij in EXITS:
			if _node_index.get(ij, -1) == ni:
				is_exit = true
		node_trim.append(12.0 if is_exit else clampf(t, 8.0, 15.0))


## Junction size towards one street: never more than 45% of the street, so short
## streets between two junctions don't vanish.
func trim_of(ni: int, ei: int) -> float:
	if ei < 0:
		return node_trim[ni]
	return minf(node_trim[ni], float(edges[ei]["len"]) * 0.45)


## Where an arm of junction ni ends: [point, outward direction, trim].
func _arm_end(ni: int, arm: Array) -> Array:
	var ei: int = arm[2]
	var t := trim_of(ni, ei)
	if ei < 0:
		var u: Vector3 = arm[0]
		return [nodes[ni] + u * t, u, t]
	var e: Dictionary = edges[ei]
	var es: PackedVector3Array = e["s"]
	var from_a: bool = e["a"] == ni
	var idx := _trim_index(es, from_a, t)
	var nxt := clampi(idx + (1 if from_a else -1), 0, es.size() - 1)
	var prv := clampi(idx - (1 if from_a else -1), 0, es.size() - 1)
	var u := es[nxt] - es[prv]
	u.y = 0.0
	return [es[idx], u.normalized(), t]


func _trim_index(s: PackedVector3Array, from_start: bool, dist: float) -> int:
	var acc := 0.0
	if from_start:
		for i in range(1, s.size()):
			acc += s[i].distance_to(s[i - 1])
			if acc >= dist:
				return i
		return s.size() - 1
	for i in range(s.size() - 2, -1, -1):
		acc += s[i].distance_to(s[i + 1])
		if acc >= dist:
			return i
	return 0


func _left(t: Vector3) -> Vector3:
	return Vector3(t.z, 0, -t.x)


## 2D intersection of the lines a + ua*t and b + ub*s (XZ plane).
func _intersect(a: Vector3, ua: Vector3, b: Vector3, ub: Vector3) -> Variant:
	var den := ua.x * ub.z - ua.z * ub.x
	if absf(den) < 0.15:
		return null
	var dx := b.x - a.x
	var dz := b.z - a.z
	var t := (dx * ub.z - dz * ub.x) / den
	return a + ua * t


func _build_roads() -> void:
	_compute_trims()
	# Register every street first so sidewalks and trees can avoid all of them
	for e in edges:
		register_road(e["s"], HALF_ROAD)
	for i in nodes.size():
		register_road(PackedVector3Array([nodes[i]]), node_trim[i])
	for e in edges:
		var s: PackedVector3Array = e["s"]
		var ia: int = e["a"]
		var ib: int = e["b"]
		var na: Vector3 = nodes[ia]
		var nb: Vector3 = nodes[ib]
		var ta: float = trim_of(ia, edges.find(e))
		var tb: float = trim_of(ib, edges.find(e))
		# The street runs 2.5 m into each junction surface so no seam shows
		var i0 := _trim_index(s, true, maxf(ta - 2.5, 0.0))
		var i1 := _trim_index(s, false, maxf(tb - 2.5, 0.0))
		if i1 - i0 >= 1:
			Districts.ribbon(self, s.slice(i0, i1 + 1), ROAD_W, 2, false, 0.03)
		for p in s:
			_city_add(p, 0.0)
		# Sidewalks on both sides, trimmed at the crossings and wherever they
		# would run over another street.
		for side: float in [-1.0, 1.0]:
			var path := PackedVector3Array()
			for i in s.size():
				var p := s[i]
				var ok := p.distance_to(na) >= ta + 0.5 and p.distance_to(nb) >= tb + 0.5
				var q := p + _left(Districts.tangent(s, i, false)) * side * (HALF_ROAD + WALK * 0.5)
				if ok and near_road(q.x, q.z, 0.9):
					ok = false
				if ok:
					path.append(q)
				elif path.size() >= 2:
					_strip(path, WALK, 0.12, _mats["walk"])
					walk_paths.append(path)
					path = PackedVector3Array()
				else:
					path = PackedVector3Array()
			if path.size() >= 2:
				_strip(path, WALK, 0.12, _mats["walk"])
				walk_paths.append(path)
		# Zebra crossings and stop lines at signalised ends
		for end in 2:
			var node: int = ia if end == 0 else ib
			if not node_signal[node]:
				continue
			var idx := _trim_index(s, end == 0, (ta if end == 0 else tb) + 1.6)
			var t := Districts.tangent(s, idx, false)
			if end == 1:
				t = -t # outward from the node
			var l := _left(t)
			var yaw := atan2(t.x, t.z)
			var k := -HALF_ROAD + 1.0
			while k <= HALF_ROAD - 1.0:
				add_plane("mark", s[idx] + l * k + Vector3(0, 0.09, 0), Vector2(0.55, 2.4), yaw)
				k += 1.15
			# Stop line across the incoming (left-hand) lane
			var sp := s[idx] + t * 2.6 - l * (HALF_ROAD * 0.5)
			add_plane("mark", sp + Vector3(0, 0.09, 0), Vector2(HALF_ROAD - 0.4, 0.45), yaw + PI * 0.5)
		# Street lights: in pairs on both kerbs, evenly spaced
		var length: float = e["len"]
		var start := ta + 7.0
		var usable := length - ta - tb - 14.0
		if usable > 0.0:
			var count := maxi(1, int(round(usable / 38.0)) + 1)
			for k in count:
				var at := start + (usable * (float(k) / float(count - 1)) if count > 1 else usable * 0.5)
				var idx := clampi(_trim_index(s, true, at), 1, s.size() - 2)
				var t := Districts.tangent(s, idx, false)
				for side: float in [-1.0, 1.0]:
					var l := _left(t) * side
					_lamp(s[idx] + l * (HALF_ROAD + 0.55), -l)
		# Speed bump on some streets
		if _rng.randf() < 0.22 and s.size() > 16:
			var mi := s.size() / 2
			var t := Districts.tangent(s, mi, false)
			var yaw := atan2(t.x, t.z)
			var l := Vector3(t.z, 0, -t.x)
			add_box("bump_y", s[mi] + Vector3(0, 0.08, 0), Vector3(ROAD_W - 0.4, 0.16, 1.3), yaw)
			for k in 5:
				add_box("bump_k", s[mi] + l * (-4.8 + k * 2.4) + Vector3(0, 0.09, 0), Vector3(1.0, 0.16, 1.32), yaw)
			add_feature(s[mi], t, HALF_ROAD, 1.5, 0.17, 0)
	for i in nodes.size():
		_junction(i)
		_city_add(nodes[i], 1.0)


## Junction surface: a polygon joining the ends of its streets with rounded
## kerb corners, plus curved corner sidewalks.
func _junction(ni: int) -> void:
	var c := nodes[ni]
	var arms := _node_arms(ni)
	var ends := []
	for arm in arms:
		ends.append(_arm_end(ni, arm))
	var poly := PackedVector3Array()
	var n := arms.size()
	for k in n:
		var ua: Vector3 = ends[k][1]
		var ha: float = arms[k][1]
		var la := _left(ua)
		var pa: Vector3 = ends[k][0]
		poly.append(pa + la * ha)
		poly.append(pa - la * ha)
		if n < 2:
			continue
		var ub: Vector3 = ends[(k + 1) % n][1]
		var hb: float = arms[(k + 1) % n][1]
		var lb := _left(ub)
		var pb: Vector3 = ends[(k + 1) % n][0]
		var d := wrapf(atan2(ub.z, ub.x) - atan2(ua.z, ua.x), 0.0, TAU)
		if d > PI - 0.25:
			continue
		# Corner between arm a's (-la) kerb and arm b's (+lb) kerb
		var ea := pa - la * ha
		var eb := pb + lb * hb
		var ci = _intersect(ea, ua, eb, ub)
		if ci != null:
			var cv: Vector3 = ci
			for q in [0.25, 0.5, 0.75]:
				var t: float = q
				poly.append(ea.lerp(cv, t).lerp(cv.lerp(eb, t), t))
		# Curved corner sidewalk
		var wa := pa - la * (ha + WALK * 0.5)
		var wb := pb + lb * (hb + WALK * 0.5)
		var cw = _intersect(wa, ua, wb, ub)
		if cw != null and arms[k][2] >= 0 and arms[(k + 1) % n][2] >= 0:
			var cwv: Vector3 = cw
			var path := PackedVector3Array()
			for j in 9:
				var t := j / 8.0
				path.append(wa.lerp(cwv, t).lerp(cwv.lerp(wb, t), t))
			_strip(path, WALK, 0.12, _mats["walk"])
	if poly.size() < 3:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in poly.size():
		var a := poly[k]
		var b := poly[(k + 1) % poly.size()]
		for v in [c, a, b]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex((v as Vector3) + Vector3(0, 0.06, 0))
	# Faint dotted turn guides between neighbouring streets (as painted in Japan)
	if n >= 3:
		for k in n:
			var pa2: Vector3 = ends[k][0]
			var pb2: Vector3 = ends[(k + 1) % n][0]
			var ua2: Vector3 = ends[k][1]
			var ub2: Vector3 = ends[(k + 1) % n][1]
			var d2 := wrapf(atan2(ub2.z, ub2.x) - atan2(ua2.z, ua2.x), 0.0, TAU)
			if d2 > PI * 0.8:
				continue
			var a2 := pa2 - _left(ua2) * 1.5
			var b2 := pb2 + _left(ub2) * 1.5
			var length := a2.distance_to(c) + c.distance_to(b2)
			var dots := int(length / 1.8)
			for j in range(1, dots):
				var tt := float(j) / dots
				var q := a2.lerp(c, tt).lerp(c.lerp(b2, tt), tt)
				var q2 := a2.lerp(c, tt + 0.01).lerp(c.lerp(b2, tt + 0.01), tt + 0.01)
				var dv := q2 - q
				add_plane("mark_dim", q + Vector3(0, 0.085, 0), Vector2(0.18, 0.7), atan2(dv.x, dv.z))
	var mp := PackedVector2Array()
	for q in poly:
		mp.append(Vector2(q.x, q.z))
	map_polys.append(mp)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", 3)
	m.set_shader_parameter("width", ROAD_W)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _city_add(p: Vector3, kind: float) -> void:
	var key := Vector2i(int(floor(p.x / 20.0)), int(floor(p.z / 20.0)))
	if not _city_grid.has(key):
		_city_grid[key] = []
	_city_grid[key].append(Vector3(p.x, p.z, kind))


func _strip(path: PackedVector3Array, width: float, y: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	for i in range(path.size() - 1):
		var t0 := Districts.tangent(path, i, false)
		var l0 := Vector3(t0.z, 0, -t0.x) * hw
		var t1 := Districts.tangent(path, i + 1, false)
		var l1 := Vector3(t1.z, 0, -t1.x) * hw
		var up := Vector3(0, y, 0)
		var a := path[i] + l0 + up
		var b := path[i] - l0 + up
		var a2 := path[i + 1] + l1 + up
		var b2 := path[i + 1] - l1 + up
		for v in [a, b, b2, a, b2, a2]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _disc(c: Vector3, r: float, y: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 24
	for k in segs:
		var a0 := TAU * k / segs
		var a1 := TAU * (k + 1) / segs
		for v in [Vector3.ZERO, Vector3(cos(a0), 0, sin(a0)) * r, Vector3(cos(a1), 0, sin(a1)) * r]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.0))
			st.add_vertex(c + v + Vector3(0, y, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = RoadShader
	m.set_shader_parameter("mode", 3)
	m.set_shader_parameter("width", ROAD_W)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _lamp(base: Vector3, toward: Vector3) -> void:
	var yaw := atan2(toward.x, toward.z)
	add_box("pole", base + Vector3(0, 3.3, 0), Vector3(0.2, 6.6, 0.2))
	add_box("pole", base + toward * 1.1 + Vector3(0, 6.55, 0), Vector3(0.12, 0.12, 2.2), yaw)
	var head := base + toward * 2.2 + Vector3(0, 6.42, 0)
	add_box("lamp", head, Vector3(0.5, 0.14, 0.9), yaw)
	spot(head + Vector3(0, -0.15, 0), LAMP_COLOR, 5.0, 16.0, 62.0)
	collide(base + Vector3(0, 1.0, 0), Vector3(0.35, 2.0, 0.35))


# ===========================================================================
# Placement: footprints must stay off roads, sidewalks and other buildings

func _footprint_free(o: Transform3D, w: float, d: float, margin: float = WALK + 0.6) -> bool:
	for p in _lattice(o, w, d):
		if near_road(p.x, p.z, margin):
			return false
		if absf(p.z - Districts.VIA_Z) < 6.5:
			return false
		if Districts.PLAZA.grow(4.0).has_point(Vector2(p.x, p.z)):
			return false
		if _occupied.has(Vector2i(int(floor(p.x / 2.5)), int(floor(p.z / 2.5)))):
			return false
	return true


func _occupy(o: Transform3D, w: float, d: float) -> void:
	for p in _lattice(o, w + 1.0, d + 1.0):
		_occupied[Vector2i(int(floor(p.x / 2.5)), int(floor(p.z / 2.5)))] = true


func _lattice(o: Transform3D, w: float, d: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var nx := maxi(2, int(ceil(w / 2.2)))
	var nz := maxi(2, int(ceil(d / 2.2)))
	for i in nx + 1:
		for j in nz + 1:
			out.append(o * Vector3(-w * 0.5 + w * i / nx, 0, -d * 0.5 + d * j / nz))
	return out


func _frontage_all() -> void:
	for e in edges:
		for side: float in [-1.0, 1.0]:
			_frontage(e, side)


func _frontage(e: Dictionary, side: float) -> void:
	var s: PackedVector3Array = e["s"]
	var length: float = e["len"]
	var pos := NODE_R + 1.0
	while pos < length - NODE_R - 4.0:
		var w := _rng.randf_range(9.0, 20.0)
		var d := _rng.randf_range(14.0, 30.0)
		var idx := clampi(int((pos + w * 0.5) / 2.0), 1, s.size() - 2)
		var t := Districts.tangent(s, idx, false)
		var l := Vector3(t.z, 0, -t.x) * side
		var facing := -l
		var basis := Basis(Vector3.UP, atan2(facing.x, facing.z))
		var placed := false
		for attempt in 3:
			var o := Transform3D(basis, s[idx] + l * (HALF_ROAD + WALK + 1.0 + d * 0.5))
			if _footprint_free(o, w, d):
				_building(o, w, d)
				_occupy(o, w, d)
				placed = true
				break
			d *= 0.7
			w *= 0.8
		pos += (w + _rng.randf_range(0.4, 1.6)) if placed else 3.0


## Interior of each cell: parks, shrines, parking lots, yokocho, towers.
func _fillers() -> void:
	for i in GRID:
		for j in GRID:
			var a: Vector3 = nodes[_node_index[Vector2i(i, j)]]
			var b: Vector3 = nodes[_node_index[Vector2i(i + 1, j)]]
			var c: Vector3 = nodes[_node_index[Vector2i(i, j + 1)]]
			var d: Vector3 = nodes[_node_index[Vector2i(i + 1, j + 1)]]
			var ctr := (a + b + c + d) * 0.25
			var dirv := (b - a).normalized()
			var basis := Basis(Vector3.UP, atan2(dirv.x, dirv.z) + PI * 0.5)
			var special_done := false
			for attempt in 14:
				var off := Vector3(_rng.randf_range(-16.0, 16.0), 0, _rng.randf_range(-16.0, 16.0)) if attempt > 0 else Vector3.ZERO
				var o := Transform3D(basis, ctr + off)
				var r := _rng.randf()
				var kind := "tower"
				if not special_done:
					if r < 0.22:
						kind = "park"
					elif r < 0.34:
						kind = "shrine"
					elif r < 0.5:
						kind = "lot"
					elif r < 0.62:
						kind = "yokocho"
				for size: float in [28.0, 22.0, 16.0, 12.0]:
					if kind != "tower" and size < 16.0:
						break
					if _footprint_free(o, size, size, WALK + 0.8):
						match kind:
							"park":
								_park(o, size)
							"shrine":
								_shrine(o, size)
							"lot":
								_parking_lot(o, size)
							"yokocho":
								_yokocho(o, size)
							_:
								_building(o, size * 0.85, size * 0.85)
						if kind != "tower":
							special_done = true
						_occupy(o, size, size)
						break


func _street_trees() -> void:
	for path in walk_paths:
		if _rng.randf() > 0.4:
			continue
		var type := random_tree_type(true)
		var acc := 0.0
		for i in range(1, path.size()):
			acc += path[i].distance_to(path[i - 1])
			if acc < 9.0:
				continue
			acc = 0.0
			var p := path[i]
			if near_road(p.x, p.z, 1.1):
				continue
			var junction_near := false
			for ni in nodes.size():
				if Vector2(nodes[ni].x, nodes[ni].z).distance_to(Vector2(p.x, p.z)) < node_trim[ni] + 5.0:
					junction_near = true
					break
			if junction_near:
				continue
			var lamp_near := false
			for l in _lamps:
				if Vector2(l.position.x, l.position.z).distance_to(Vector2(p.x, p.z)) < 4.0:
					lamp_near = true
					break
			if lamp_near:
				continue
			add_box("stone", p + Vector3(0, 0.3, 0), Vector3(1.1, 0.36, 1.1))
			tree(p + Vector3(0, 0.4, 0), type, 0.72)


# ===========================================================================
# Buildings (local frame o: origin = footprint centre, +Z = front towards the road)

func _lb(o: Transform3D, key: String, lc: Vector3, size: Vector3) -> void:
	add_box_xf(key, Transform3D(o.basis * Basis.from_scale(size), o * lc))


func _lcol(o: Transform3D, lc: Vector3, size: Vector3) -> void:
	collide(o * lc, size, o.basis.get_euler().y)


func _visible(n: Vector3) -> bool:
	return Vector2(n.x, n.z).dot(CAM) > 0.12


## Facades: front always (unless front_always is false), other sides when visible.
## Each entry: [world centre at ground, world normal, width]
func _facades(o: Transform3D, w: float, d: float, front_always: bool = true) -> Array:
	var out := []
	var faces := [[Vector3(0, 0, d * 0.5), Vector3(0, 0, 1), w], [Vector3(w * 0.5, 0, 0), Vector3(1, 0, 0), d],
		[Vector3(-w * 0.5, 0, 0), Vector3(-1, 0, 0), d], [Vector3(0, 0, -d * 0.5), Vector3(0, 0, -1), w]]
	for k in faces.size():
		var f: Array = faces[k]
		var n: Vector3 = o.basis * (f[1] as Vector3)
		if (k == 0 and front_always) or _visible(n):
			out.append([o * (f[0] as Vector3), n, f[2]])
	return out


func _yaw_of(n: Vector3) -> float:
	return atan2(n.x, n.z)


func _building(o: Transform3D, w: float, d: float) -> void:
	var r := _rng.randf()
	if w >= 20.0 and d >= 18.0 and r < 0.09:
		_gas_station(o, w, d)
	elif r < 0.25:
		_tower(o, w, d, _rng.randf_range(16.0, 44.0))
	elif r < 0.37:
		_apartment(o, w, d)
	elif r < 0.53:
		_shop_row(o, w, d)
	elif r < 0.6:
		_konbini(o, w, d)
	elif r < 0.71:
		_izakaya(o, w, d)
	elif r < 0.78:
		_arcade(o, w, d)
	elif r < 0.83:
		_hotel(o, w, d)
	elif r < 0.88:
		_garage(o, w, d)
	else:
		_house(o, w, d)


func _signs(o: Transform3D, w: float, d: float, h: float, chance: float = 0.85) -> void:
	for f in _facades(o, w, d, false):
		if _rng.randf() < chance:
			_sign(f[0], f[1], f[2], h)
		if _rng.randf() < chance * 0.55:
			_proj_sign(f[0], f[1], f[2], h)
		if _rng.randf() < chance * 0.3:
			_sign(f[0], f[1], f[2], h)


func _tower(o: Transform3D, w: float, d: float, h: float) -> void:
	var key := building_key()
	_lb(o, key, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	var top := h
	if h > 18.0 and _rng.randf() < 0.55:
		var th := _rng.randf_range(4.0, 12.0)
		_lb(o, key, Vector3(0, h + th * 0.5, 0), Vector3(w * 0.62, th, d * 0.62))
		top = h + th
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	_signs(o, w, d, h)
	if _rng.randf() < 0.45:
		_roof_sign(o, w, d, h)
	if _rng.randf() < 0.3:
		_lb(o, "pole", Vector3(w * 0.25, top + 1.0, -d * 0.2), Vector3(2.0, 2.0, 2.0))
	if top > 34.0:
		_lb(o, "aviation", Vector3(0, top + 0.3, 0), Vector3(0.4, 0.4, 0.4))


func _apartment(o: Transform3D, w: float, d: float) -> void:
	var h := _rng.randf_range(12.0, 27.0)
	var key := "b%d" % [0, 3, 4][_rng.randi() % 3]
	_lb(o, key, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	var y := 3.2
	while y < h - 1.0:
		_lb(o, "concrete", Vector3(0, y, d * 0.5 + 0.55), Vector3(w * 0.92, 0.16, 1.1))
		_lb(o, "rail", Vector3(0, y + 0.5, d * 0.5 + 1.08), Vector3(w * 0.92, 0.9, 0.05))
		if _rng.randf() < 0.5:
			_lb(o, "vend2", Vector3(_rng.randf_range(-w * 0.4, w * 0.4), y + 0.35, d * 0.5 + 0.45), Vector3(0.8, 0.55, 0.3))
		y += 3.2
	for f in _facades(o, w, d, false):
		if _rng.randf() < 0.4:
			_sign(f[0], f[1], f[2], h)
	_lb(o, "pole", Vector3(-w * 0.2, h + 1.2, 0), Vector3(3.0, 2.4, 3.0))


func _shop_row(o: Transform3D, w: float, d: float) -> void:
	var h := _rng.randf_range(6.0, 10.0)
	_lb(o, building_key(), Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	var front: Array = _facades(o, w, d)[0]
	var face: Vector3 = front[0]
	var n: Vector3 = front[1]
	var yaw := _yaw_of(n)
	var tg := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	add_box("awning%d" % (_rng.randi() % 4), face + n * 0.7 + Vector3(0, 2.8, 0), Vector3(w * 0.9, 0.18, 1.4), yaw)
	var word: String = WORDS[_rng.randi() % WORDS.size()]
	var ci := _rng.randi() % NEON.size()
	var bw := minf(w * 0.8, word.length() * 1.0 + 1.5)
	add_box("neon%d" % ci, face + n * 0.12 + Vector3(0, 4.0, 0), Vector3(bw + 0.16, 1.36, 0.1), yaw)
	add_box("sign_back", face + n * 0.2 + Vector3(0, 4.0, 0), Vector3(bw, 1.2, 0.1), yaw)
	label(word, face + n * 0.28 + Vector3(0, 4.0, 0), yaw, NEON[ci], 0.011, _rng.randf() < 0.12)
	omni(face + n * 2.0 + Vector3(0, 2.2, 0), NEON[ci], 1.6, 7.0)
	if _rng.randf() < 0.3:
		_vending(face + n * 0.6 + tg * (w * 0.35), yaw)
	_signs(o, w, d, h, 0.6)
	if _rng.randf() < 0.3:
		_roof_sign(o, w, d, h)


func _konbini(o: Transform3D, w: float, d: float) -> void:
	var h := 4.6
	_lb(o, "konbini", Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	var brand := _rng.randi() % 3
	var front: Array = _facades(o, w, d)[0]
	var face: Vector3 = front[0]
	var n: Vector3 = front[1]
	var yaw := _yaw_of(n)
	var tg := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	add_box("glass_shop", face + n * 0.03 + Vector3(0, 1.5, 0), Vector3(w * 0.85, 2.5, 0.05), yaw)
	add_box("stripe%d" % brand, face + n * 0.04 + Vector3(0, 3.15, 0), Vector3(w, 0.25, 0.05), yaw)
	add_box("stripe%d" % ((brand + 1) % 3), face + n * 0.04 + Vector3(0, 3.45, 0), Vector3(w, 0.25, 0.05), yaw)
	add_box("canopy", face + n * 0.6 + Vector3(0, 4.0, 0), Vector3(w, 0.35, 1.2), yaw)
	label(["ヨルマート", "ネオンマート", "ツキマート"][brand], face + n * 1.25 + Vector3(0, 4.0, 0), yaw, Color(1, 1, 1), 0.009)
	label("24時間", face + n * 0.1 + tg * (w * 0.3) + Vector3(0, 3.9, 0), yaw, Color(1.0, 0.9, 0.3), 0.007)
	spot(face + n * 3.0 + Vector3(0, 4.2, 0), Color(0.92, 0.96, 1.0), 4.0, 9.0, 70.0)
	_vending(face + n * 0.6 + tg * (w * 0.45 + 0.2), yaw)
	_lb(o, "pole", Vector3(0, h + 0.5, 0), Vector3(w * 0.4, 1.0, d * 0.4))
	_signs(o, w, d, 8.0, 0.4)


func _izakaya(o: Transform3D, w: float, d: float) -> void:
	var h := _rng.randf_range(6.0, 8.0)
	_lb(o, "wood", Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lb(o, "roof", Vector3(0, h + 0.2, 0), Vector3(w + 1.2, 0.45, d + 1.2))
	_lb(o, "roof", Vector3(0, 3.3, 0), Vector3(w + 1.0, 0.18, d + 1.0))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for f in _facades(o, w, d):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := _yaw_of(n)
		var tg := Basis(Vector3.UP, yaw) * Vector3.RIGHT
		var x := -fw * 0.42
		while x <= fw * 0.42:
			add_sphere("chochin", face + n * 0.55 + tg * x + Vector3(0, 2.75, 0), Vector3(0.5, 0.7, 0.5))
			x += 1.3
		add_box("noren", face + n * 0.08 + Vector3(0, 2.0, 0), Vector3(2.2, 0.8, 0.05), yaw)
		add_box("glass_shop", face + n * 0.04 + tg * (fw * 0.25) + Vector3(0, 1.3, 0), Vector3(fw * 0.3, 1.6, 0.04), yaw)
		omni(face + n * 1.5 + Vector3(0, 2.5, 0), Color(1.0, 0.35, 0.15), 2.2, 7.5)
		_proj_sign(face, n, fw, h)
		if _rng.randf() < 0.5:
			steam(face + n * 1.5 + tg * (fw * 0.3) + Vector3(0, 0.4, 0))
		if _rng.randf() < 0.4:
			_marquee(face + n * 0.2 + Vector3(0, 4.6, 0), yaw, fw * 0.75)


func _arcade(o: Transform3D, w: float, d: float) -> void:
	var h := _rng.randf_range(10.0, 16.0)
	_lb(o, building_key(), Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for f in _facades(o, w, d):
		var face: Vector3 = f[0]
		var n: Vector3 = f[1]
		var fw: float = f[2]
		var yaw := _yaw_of(n)
		var ca: Color = NEON[_rng.randi() % NEON.size()]
		var cb: Color = NEON[_rng.randi() % NEON.size()]
		add_led(0, face + n * 0.08 + Vector3(0, h * 0.55, 0), Vector2(fw * 0.82, h * 0.45), yaw, ca, cb)
		add_led(1, face + n * 0.1 + Vector3(0, h * 0.8, 0), Vector2(fw * 0.9, 0.35), yaw, cb, ca)
		add_led(1, face + n * 0.1 + Vector3(0, h * 0.3, 0), Vector2(fw * 0.9, 0.35), yaw, cb, ca)
		label(["ゲームセンター", "ゲーム", "アミューズメント"][_rng.randi() % 3], face + n * 0.3 + Vector3(0, 2.2, 0), yaw, Color(1, 0.95, 0.5), 0.012, true)
		add_box("glass_shop", face + n * 0.03 + Vector3(0, 1.2, 0), Vector3(fw * 0.8, 2.2, 0.04), yaw)
		omni(face + n * 2.5 + Vector3(0, 3.0, 0), ca, 2.5, 10.0)


func _hotel(o: Transform3D, w: float, d: float) -> void:
	var h := _rng.randf_range(28.0, 46.0)
	_lb(o, building_key(), Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	_lb(o, "aviation", Vector3(0, h + 0.3, 0), Vector3(0.4, 0.4, 0.4))
	var fl := _facades(o, w, d, false)
	if fl.is_empty():
		fl = _facades(o, w, d)
	var f: Array = fl[0]
	var face: Vector3 = f[0]
	var n: Vector3 = f[1]
	var fw: float = f[2]
	var yaw := _yaw_of(n)
	var tg := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var hname: String = HOTEL_NAMES[_rng.randi() % HOTEL_NAMES.size()]
	var ci := _rng.randi() % NEON.size()
	var chars := PackedStringArray()
	for ch in hname:
		chars.append(ch)
	var sh := hname.length() * 1.6 + 1.0
	var base := face + tg * (fw * 0.38) + Vector3(0, h - sh * 0.5 - 2.0, 0)
	add_box("neon%d" % ci, base + n * 0.15, Vector3(2.2, sh + 0.2, 0.15), yaw)
	add_box("sign_back", base + n * 0.25, Vector3(2.0, sh, 0.1), yaw)
	var lab := label("\n".join(chars), base + n * 0.33, yaw, NEON[ci], 0.02, true)
	lab.line_spacing = -6.0
	omni(base + n * 3.0, NEON[ci], 3.0, 14.0)
	_signs(o, w, d, 8.0, 0.6)


func _garage(o: Transform3D, w: float, d: float) -> void:
	var levels := 4
	for l in levels + 1:
		_lb(o, "concrete", Vector3(0, l * 3.0, 0), Vector3(w, 0.35, d))
	for px: float in [-0.45, 0.0, 0.45]:
		for pz: float in [-0.45, 0.45]:
			_lb(o, "concrete", Vector3(px * w, levels * 1.5, pz * d), Vector3(0.6, levels * 3.0, 0.6))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(w, 4.0, d))
	for l in range(1, levels + 1):
		for k in 2:
			if _rng.randf() < 0.6:
				var m := CarModel.new()
				add_child(m)
				_parked_car(m)
				m.position = o * Vector3(_rng.randf_range(-w * 0.3, w * 0.3), l * 3.0 + 0.18, _rng.randf_range(-d * 0.25, d * 0.25))
				m.rotation.y = _rng.randf() * TAU
	var f: Array = _facades(o, w, d)[0]
	var n: Vector3 = f[1]
	var face: Vector3 = f[0]
	var yaw := _yaw_of(n)
	add_box("stripe0", face + n * 0.2 + Vector3(0, 9.0, 0), Vector3(1.8, 1.8, 0.15), yaw)
	label("P", face + n * 0.32 + Vector3(0, 9.0, 0), yaw, Color(1, 1, 1), 0.02)
	label("駐車場", face + n * 0.32 + Vector3(0, 7.3, 0), yaw, Color(0.6, 0.85, 1.0), 0.01)


func _house(o: Transform3D, w: float, d: float) -> void:
	var hw := minf(w, 11.0)
	var hd := minf(d, 10.0)
	var h := _rng.randf_range(5.0, 7.0)
	_lb(o, "plaster", Vector3(0, h * 0.5, 0), Vector3(hw, h, hd))
	_lb(o, "roof", Vector3(0, h + 0.3, 0), Vector3(hw + 1.2, 0.6, hd + 1.2))
	_lb(o, "roof", Vector3(0, h + 0.9, 0), Vector3(hw * 0.7, 0.6, hd * 0.55))
	_lb(o, "roof", Vector3(0, h + 1.4, 0), Vector3(hw * 0.4, 0.4, hd * 0.25))
	_lcol(o, Vector3(0, 2.0, 0), Vector3(hw, 4.0, hd))
	_lb(o, "glass_shop", Vector3(0, 1.6, hd * 0.5 + 0.03), Vector3(hw * 0.4, 1.0, 0.04))
	if w - hw > 3.0 or d - hd > 3.0 or _rng.randf() < 0.6:
		tree(o * Vector3(w * 0.4, 0.0, -d * 0.35), random_tree_type(true), 0.7)


func _gas_station(o: Transform3D, w: float, d: float) -> void:
	_lb(o, "lot", Vector3(0, 0.005, 0), Vector3(w, 0.01, d))
	var cc := Vector3(0, 0, d * 0.15)
	_lb(o, "canopy", cc + Vector3(0, 5.6, 0), Vector3(w * 0.7, 0.5, d * 0.5))
	_lb(o, "canopy_light", cc + Vector3(0, 5.33, 0), Vector3(w * 0.66, 0.05, d * 0.46))
	var brand := _rng.randi() % 3
	_lb(o, "stripe%d" % brand, cc + Vector3(0, 5.6, d * 0.25 + 0.02), Vector3(w * 0.7, 0.45, 0.05))
	for px: float in [-0.28, 0.28]:
		for pz: float in [-0.17, 0.17]:
			var lp := cc + Vector3(px * w, 2.7, pz * d)
			_lb(o, "canopy", lp, Vector3(0.45, 5.4, 0.45))
			_lcol(o, Vector3(lp.x, 1.0, lp.z), Vector3(0.5, 2.0, 0.5))
	for pz: float in [-0.12, 0.12]:
		var ip := cc + Vector3(0, 0.12, pz * d)
		_lb(o, "concrete", ip, Vector3(6.0, 0.25, 1.2))
		_lcol(o, Vector3(ip.x, 0.6, ip.z), Vector3(6.0, 1.2, 1.2))
		for px: float in [-1.8, 1.8]:
			_lb(o, "pump%d" % (brand % 2), ip + Vector3(px, 0.9, 0), Vector3(0.9, 1.6, 0.6))
	spot(o * (cc + Vector3(-w * 0.15, 5.2, 0)), Color(0.95, 0.97, 1.0), 7.0, 12.0, 80.0)
	spot(o * (cc + Vector3(w * 0.15, 5.2, 0)), Color(0.95, 0.97, 1.0), 7.0, 12.0, 80.0)
	var k := Vector3(-w * 0.3, 0, -d * 0.3)
	_lb(o, "konbini", k + Vector3(0, 2.0, 0), Vector3(7.0, 4.0, 6.0))
	_lb(o, "glass_shop", k + Vector3(0, 1.4, 3.03), Vector3(5.5, 2.2, 0.04))
	_lcol(o, k + Vector3(0, 2.0, 0), Vector3(7.0, 4.0, 6.0))
	var pt := o * Vector3(w * 0.42, 0, d * 0.42)
	var yaw := o.basis.get_euler().y
	if not _visible(o.basis * Vector3.BACK):
		yaw += PI
	var n := Basis(Vector3.UP, yaw) * Vector3.BACK
	add_box("pole", pt + Vector3(0, 3.5, 0), Vector3(0.4, 7.0, 0.4))
	add_box("stripe%d" % brand, pt + Vector3(0, 7.6, 0), Vector3(2.6, 1.6, 0.4), yaw)
	label(["ヨル石油", "ネオン石油", "月光石油"][brand], pt + Vector3(0, 7.6, 0) + n * 0.22, yaw, Color(1, 1, 1), 0.01)
	add_box("sign_back", pt + Vector3(0, 5.6, 0), Vector3(2.4, 2.2, 0.3), yaw)
	label("レギュラー 172\nハイオク 183\n軽油 154", pt + Vector3(0, 5.6, 0) + n * 0.17, yaw, Color(1.0, 0.35, 0.2), 0.006)
	collide(pt + Vector3(0, 1.0, 0), Vector3(0.5, 2.0, 0.5))


# --- signs ------------------------------------------------------------------

func _sign(face: Vector3, normal: Vector3, face_w: float, h: float) -> void:
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var yaw := _yaw_of(normal)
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
		add_led(2, base + normal * 0.2, Vector2(sw, sh), yaw, col, NEON[_rng.randi() % NEON.size()])
		add_box("sign_back", base + normal * 0.1, Vector3(sw + 0.2, sh + 0.2, 0.1), yaw)
	else:
		add_box("neon%d" % ci, base + normal * 0.12, Vector3(sw + 0.16, sh + 0.16, 0.12), yaw)
		add_box("sign_back", base + normal * 0.22, Vector3(sw, sh, 0.1), yaw)
		var lab := label(text, base + normal * 0.3, yaw, col, 0.011, _rng.randf() < 0.18)
		if vertical:
			lab.line_spacing = -10.0
	omni(base + normal * 1.4 + Vector3(0, -0.5, 0), col, 2.4, 9.0)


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
	var face_yaw := _yaw_of(normal)
	var tangent := Basis(Vector3.UP, face_yaw) * Vector3.RIGHT
	var off := _rng.randf_range(-face_w * 0.4, face_w * 0.4)
	var y := _rng.randf_range(3.0 + sh * 0.5, maxf(3.0 + sh * 0.5, minf(h - sh * 0.5 - 0.3, 12.0)))
	var base := face + tangent * off + normal * 0.85 + Vector3(0, y, 0)
	var side_yaw := face_yaw + PI * 0.5
	var side := Basis(Vector3.UP, side_yaw) * Vector3.BACK
	if not _visible(side):
		side_yaw = face_yaw - PI * 0.5
		side = -side
	add_box("neon%d" % ci, base, Vector3(1.45, sh + 0.15, 0.2), side_yaw)
	add_box("sign_back", base + side * 0.08, Vector3(1.3, sh, 0.12), side_yaw)
	var lab := label("\n".join(chars), base + side * 0.16, side_yaw, col, 0.011, _rng.randf() < 0.15)
	lab.line_spacing = -10.0
	add_box("pole", face + tangent * off + normal * 0.4 + Vector3(0, y + sh * 0.5 + 0.05, 0), Vector3(0.1, 0.1, 0.9), face_yaw)


func _roof_sign(o: Transform3D, w: float, d: float, h: float) -> void:
	var front := o.basis * Vector3.BACK
	var lz := d * 0.5 - 0.6
	var yaw := _yaw_of(front)
	if not _visible(front):
		lz = -lz
		yaw += PI
	var ci := _rng.randi() % NEON.size()
	var col: Color = NEON[ci]
	var bw := minf(w * 0.8, 14.0)
	var bh := _rng.randf_range(2.6, 4.5)
	var pos := o * Vector3(0, h + 0.8 + bh * 0.5, lz)
	var n := Basis(Vector3.UP, yaw) * Vector3.BACK
	add_box("pole", o * Vector3(0, h + 0.4, lz * 1.05), Vector3(bw * 0.9, 0.8, 0.3), yaw)
	if _rng.randf() < 0.5:
		add_led(0, pos + n * 0.1, Vector2(bw, bh), yaw, col, NEON[_rng.randi() % NEON.size()], 0.15)
		add_box("sign_back", pos, Vector3(bw + 0.3, bh + 0.3, 0.2), yaw)
	else:
		var word: String = WORDS[_rng.randi() % WORDS.size()]
		add_box("neon%d" % ci, pos, Vector3(bw + 0.2, bh + 0.2, 0.2), yaw)
		add_box("sign_back", pos + n * 0.12, Vector3(bw, bh, 0.1), yaw)
		label(word, pos + n * 0.2, yaw, col, minf(0.03, bw / maxf(word.length(), 1.0) / 72.0 * 0.9), _rng.randf() < 0.2)
	omni(pos + n * 2.5, col, 2.0, 12.0)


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


# --- fillers ----------------------------------------------------------------

func _park(o: Transform3D, size: float) -> void:
	_lb(o, "grass", Vector3(0, 0.03, 0), Vector3(size, 0.06, size))
	_lb(o, "stone", Vector3(0, 0.07, 0), Vector3(2.4, 0.04, size))
	_lb(o, "stone", Vector3(0, 0.07, 0), Vector3(size, 0.04, 2.4))
	for k in int(size * 0.6):
		var p := Vector3(_rng.randf_range(-size * 0.45, size * 0.45), 0.06, _rng.randf_range(-size * 0.45, size * 0.45))
		if absf(p.x) < 2.5 or absf(p.z) < 2.5:
			continue
		tree(o * p, random_tree_type(true), _rng.randf_range(0.8, 1.1))
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		var bp := Vector3(cos(a) * 4.0, 0, sin(a) * 4.0)
		_lb(o, "bench", bp + Vector3(0, 0.25, 0), Vector3(1.6, 0.5, 0.5))
		spectators.append([o * (bp * 1.3), o.basis.get_euler().y + a])
	_lb(o, "lantern", Vector3(0, 2.6, 0), Vector3(0.5, 0.4, 0.5))
	_lb(o, "pole", Vector3(0, 1.2, 0), Vector3(0.15, 2.4, 0.15))
	omni(o * Vector3(0, 2.6, 0), Color(1.0, 0.75, 0.45), 2.0, 10.0)
	walk_rings.append(Rect2(o.origin.x - size * 0.3, o.origin.z - size * 0.3, size * 0.6, size * 0.6))


func _parking_lot(o: Transform3D, size: float) -> void:
	_lb(o, "lot", Vector3(0, 0.005, 0), Vector3(size, 0.01, size))
	var yaw := o.basis.get_euler().y
	for row: float in [-1.0, 1.0]:
		var x := -size * 0.5 + 2.0
		while x <= size * 0.5 - 2.0:
			add_plane("mark", o * Vector3(x, 0.02, row * (size * 0.5 - 3.0)), Vector2(0.15, 5.0), yaw)
			if _rng.randf() < 0.35 and x < size * 0.5 - 4.0:
				var m := CarModel.new()
				add_child(m)
				_parked_car(m)
				var cp := o * Vector3(x + 1.45, 0.0, row * (size * 0.5 - 3.0))
				m.position = cp
				m.rotation.y = yaw + (0.0 if _rng.randf() < 0.5 else PI)
				collide(cp + Vector3(0, 0.6, 0), Vector3(1.8, 1.2, 4.4), yaw)
			x += 2.9
	_lb(o, "pole", Vector3(0, 3.5, 0), Vector3(0.25, 7.0, 0.25))
	_lb(o, "lamp_cool", Vector3(0, 7.0, 0), Vector3(1.2, 0.18, 1.2))
	spot(o * Vector3(0, 6.85, 0), Color(0.78, 0.88, 1.0), 6.0, 20.0, 75.0)
	_lcol(o, Vector3(0, 1.0, 0), Vector3(0.4, 2.0, 0.4))
	_lb(o, "stripe0", Vector3(size * 0.5 - 1.5, 3.0, size * 0.5 - 1.5), Vector3(1.6, 1.6, 0.15))
	label("P", o * Vector3(size * 0.5 - 1.5, 3.0, size * 0.5 - 1.4), yaw, Color(1, 1, 1), 0.018)


func _shrine(o: Transform3D, size: float) -> void:
	_lb(o, "grass", Vector3(0, 0.03, 0), Vector3(size, 0.06, size))
	_lb(o, "stone", Vector3(0, 0.07, size * 0.2), Vector3(3.0, 0.04, size * 0.6))
	var hall := Vector3(0, 0, -size * 0.2)
	_lb(o, "wood", hall + Vector3(0, 1.8, 0), Vector3(8, 3.6, 6))
	_lb(o, "roof", hall + Vector3(0, 4.0, 0), Vector3(10, 0.7, 8))
	_lb(o, "roof", hall + Vector3(0, 4.6, 0), Vector3(7, 0.6, 5))
	_lcol(o, hall + Vector3(0, 2, 0), Vector3(8, 4, 6))
	var tz := size * 0.5 - 1.5
	for sx: float in [-2.7, 2.7]:
		_lb(o, "torii", Vector3(sx, 2.8, tz), Vector3(0.45, 5.6, 0.45))
		_lcol(o, Vector3(sx, 1, tz), Vector3(0.5, 2, 0.5))
	_lb(o, "torii", Vector3(0, 4.7, tz), Vector3(6.4, 0.32, 0.36))
	_lb(o, "torii", Vector3(0, 5.75, tz), Vector3(8.0, 0.45, 0.6))
	_lb(o, "sign_back", Vector3(0, 6.05, tz), Vector3(8.6, 0.2, 0.75))
	for sx: float in [-4.5, 4.5]:
		var lp := Vector3(sx, 0, tz - 4.0)
		_lb(o, "stone", lp + Vector3(0, 0.6, 0), Vector3(0.5, 1.2, 0.5))
		_lb(o, "lantern", lp + Vector3(0, 1.4, 0), Vector3(0.6, 0.45, 0.6))
		_lb(o, "stone", lp + Vector3(0, 1.75, 0), Vector3(0.8, 0.2, 0.8))
		omni(o * (lp + Vector3(0, 1.4, 0)), Color(1.0, 0.6, 0.3), 1.5, 6.0)
		_lcol(o, lp + Vector3(0, 1, 0), Vector3(0.6, 2, 0.6))
	for n in int(size * 0.5):
		var p := Vector3(_rng.randf_range(-size * 0.45, size * 0.45), 0.06, _rng.randf_range(-size * 0.45, size * 0.45))
		if absf(p.x) < 6.0 and p.z > -size * 0.35:
			continue
		tree(o * p, ["sakura", "maple", "pine", "round"][_rng.randi() % 4], _rng.randf_range(0.8, 1.15))


func _yokocho(o: Transform3D, size: float) -> void:
	var lane := 5.0
	var depth := (size - lane) * 0.5 - 0.5
	var n := 3
	var lw := size / n
	for side: float in [-1.0, 1.0]:
		for i in n:
			var lc := Vector3(-size * 0.5 + (i + 0.5) * lw, 0, side * (lane * 0.5 + depth * 0.5))
			var facing := Vector3(0, 0, -side)
			var lo := Transform3D(o.basis * Basis(Vector3.UP, atan2(facing.x, facing.z)), o * lc)
			_izakaya(lo, lw - 0.6, depth)
	_lb(o, "lot", Vector3(0, 0.01, 0), Vector3(size, 0.02, lane))
	var x := -size * 0.5 + 2.0
	while x < size * 0.5 - 1.0:
		_lb(o, "pole", Vector3(x, 4.2, 0), Vector3(0.03, 0.03, lane))
		for k in 3:
			var lz := -lane * 0.33 + k * lane * 0.33
			add_sphere("chochin" if (k + int(x)) % 2 == 0 else "lantern", o * Vector3(x, 3.9, lz), Vector3(0.35, 0.5, 0.35))
		x += 4.0
	omni(o * Vector3(0, 3.6, 0), Color(1.0, 0.45, 0.2), 2.5, 12.0)
	steam(o * Vector3(size * 0.2, 0.05, 0))
	var yaw := o.basis.get_euler().y
	label("横丁", o * Vector3(size * 0.5 - 0.5, 5.2, 0), yaw + PI * 0.5, Color(1.0, 0.85, 0.4), 0.014)
	walk_paths.append(PackedVector3Array([o * Vector3(-size * 0.5, 0, 0), o * Vector3(size * 0.5, 0, 0)]))


# ===========================================================================
# Runtime

func set_night(n: float) -> void:
	if absf(n - _night) < 0.01:
		return
	_night = n
	_lights_on = n > 0.03
	for l in _lamps:
		l.light_energy = float(l.get_meta("energy")) * n
	for l in _night_lights:
		l.light_energy = float(l.get_meta("energy")) * n
	cull_lights(_light_focus)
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


## Only lights near the camera are switched on (hundreds of lamps exist on the island).
func cull_lights(focus: Vector3, radius: float = 80.0) -> void:
	_light_focus = focus
	var r2 := radius * radius
	for l in _lamps:
		l.visible = _lights_on and l.position.distance_squared_to(focus) < r2
	for l in _night_lights:
		l.visible = _lights_on and l.position.distance_squared_to(focus) < r2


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
			(m["label"] as Label3D).text = (text + text).substr(i, w)
	_blink_t += delta
	var on := fmod(_blink_t, 1.6) < 0.5
	for b in _blinkers:
		b.emission_energy_multiplier = 6.0 if on else 0.2
