extends Node3D
## Detailed low-poly fictional 90s JDM fastback coupe, built from code:
## lofted body and greenhouse, pop-up headlights, quad round taillights,
## bronze wheels, wing, mirrors, skirts, diffuser, exhaust with flame.

const Fx := preload("res://scripts/fx.gd")

# Body stations: [z, half width, bottom y, top y]  (front is -Z)
const HULL := [
	[-2.25, 0.74, 0.32, 0.58],
	[-2.18, 0.83, 0.26, 0.66],
	[-1.95, 0.86, 0.23, 0.71],
	[-1.35, 0.87, 0.22, 0.75],
	[-0.70, 0.875, 0.22, 0.80],
	[0.40, 0.88, 0.22, 0.83],
	[1.40, 0.885, 0.23, 0.85],
	[1.95, 0.87, 0.25, 0.86],
	[2.20, 0.82, 0.30, 0.84],
	[2.27, 0.76, 0.34, 0.78],
]
# Greenhouse stations: [z, half width, base y, top y]
const CABIN := [
	[-0.74, 0.80, 0.80, 0.81],
	[-0.02, 0.70, 0.83, 1.24],
	[0.95, 0.69, 0.84, 1.23],
	[1.96, 0.80, 0.86, 0.875],
]

var body: Node3D
var wheels: Array[Node3D] = []
var tail_material: StandardMaterial3D
var head_material: StandardMaterial3D
var popups: Array[Node3D] = []
var flame: MeshInstance3D
var _tail_idle := 1.6
var _popup_angle := 0.0
var _lights_on := false


func build(paint: Color, lights_on: bool = true) -> void:
	_lights_on = lights_on
	body = Node3D.new()
	body.name = "Body"
	add_child(body)

	var paint_mat := StandardMaterial3D.new()
	paint_mat.albedo_color = paint
	paint_mat.metallic = 0.5
	paint_mat.roughness = 0.28
	paint_mat.clearcoat_enabled = true
	paint_mat.clearcoat = 1.0
	paint_mat.clearcoat_roughness = 0.05
	var black := Fx.lit(Color(0.025, 0.025, 0.03), 0.7)
	var trim := Fx.lit(Color(0.05, 0.05, 0.055), 0.4)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.045, 0.07)
	glass.metallic = 0.4
	glass.roughness = 0.04
	var chrome := StandardMaterial3D.new()
	chrome.albedo_color = Color(0.8, 0.8, 0.82)
	chrome.metallic = 1.0
	chrome.roughness = 0.18
	var plate := Fx.lit(Color(0.85, 0.85, 0.8), 0.5)

	# --- Lofted body + greenhouse
	var hull := MeshInstance3D.new()
	hull.mesh = _hull_mesh()
	hull.material_override = paint_mat
	body.add_child(hull)
	var cabin := MeshInstance3D.new()
	cabin.mesh = _cabin_mesh()
	cabin.set_surface_override_material(0, glass)
	cabin.set_surface_override_material(1, paint_mat)
	body.add_child(cabin)

	# --- Front
	_box(Vector3(1.66, 0.09, 0.22), Vector3(0, 0.25, -2.12), black) # splitter
	_box(Vector3(0.95, 0.13, 0.04), Vector3(0, 0.42, -2.255), black) # intake
	_box(Vector3(0.40, 0.11, 0.02), Vector3(0, 0.40, -2.275), plate) # plate
	var amber := Fx.emissive(Color(1.0, 0.55, 0.1), 1.0 if lights_on else 0.15)
	_box(Vector3(0.2, 0.05, 0.03), Vector3(-0.6, 0.47, -2.245), amber)
	_box(Vector3(0.2, 0.05, 0.03), Vector3(0.6, 0.47, -2.245), amber)
	# Pop-up headlights (hinged at the rear edge)
	head_material = Fx.emissive(Color(1.0, 0.96, 0.86), 4.0 if lights_on else 0.0)
	for sx: float in [-0.55, 0.55]:
		var pivot := Node3D.new()
		pivot.position = Vector3(sx, 0.715, -1.66)
		body.add_child(pivot)
		var pod := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.44, 0.09, 0.36)
		pod.mesh = pm
		pod.material_override = paint_mat
		pod.position = Vector3(0, 0, -0.18)
		pivot.add_child(pod)
		var lens := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.38, 0.02, 0.3)
		lens.mesh = lm
		lens.material_override = head_material
		lens.position = Vector3(0, 0.05, -0.18)
		pivot.add_child(lens)
		popups.append(pivot)
	# Mirrors
	_box(Vector3(0.13, 0.08, 0.16), Vector3(-0.9, 0.93, -0.55), paint_mat)
	_box(Vector3(0.13, 0.08, 0.16), Vector3(0.9, 0.93, -0.55), paint_mat)
	# Side skirts + rear diffuser
	_box(Vector3(0.06, 0.08, 2.5), Vector3(-0.88, 0.27, 0.1), black)
	_box(Vector3(0.06, 0.08, 2.5), Vector3(0.88, 0.27, 0.1), black)
	_box(Vector3(1.4, 0.08, 0.22), Vector3(0, 0.28, 2.2), black)
	# Rear: garnish, quad round taillights, plate
	_box(Vector3(1.38, 0.16, 0.02), Vector3(0, 0.66, 2.275), trim)
	_tail_idle = 1.6 if lights_on else 0.25
	tail_material = Fx.emissive(Color(1.0, 0.06, 0.08), _tail_idle)
	var tl := CylinderMesh.new()
	tl.top_radius = 0.085
	tl.bottom_radius = 0.085
	tl.height = 0.04
	tl.radial_segments = 10
	for tx: float in [-0.62, -0.38, 0.38, 0.62]:
		var t := MeshInstance3D.new()
		t.mesh = tl
		t.material_override = tail_material
		t.rotation.x = PI * 0.5
		t.position = Vector3(tx, 0.66, 2.29)
		body.add_child(t)
	_box(Vector3(0.40, 0.11, 0.02), Vector3(0, 0.47, 2.29), plate)
	# Wing with end plates
	_box(Vector3(1.62, 0.035, 0.32), Vector3(0, 1.06, 2.02), black)
	_box(Vector3(0.025, 0.16, 0.38), Vector3(-0.81, 1.03, 2.02), black)
	_box(Vector3(0.025, 0.16, 0.38), Vector3(0.81, 1.03, 2.02), black)
	_box(Vector3(0.05, 0.2, 0.1), Vector3(-0.55, 0.95, 2.02), black)
	_box(Vector3(0.05, 0.2, 0.1), Vector3(0.55, 0.95, 2.02), black)
	# Exhaust + flame
	var ex := MeshInstance3D.new()
	var em := CylinderMesh.new()
	em.top_radius = 0.055
	em.bottom_radius = 0.055
	em.height = 0.22
	em.radial_segments = 8
	ex.mesh = em
	ex.material_override = chrome
	ex.rotation.x = PI * 0.5
	ex.position = Vector3(0.5, 0.3, 2.3)
	body.add_child(ex)
	flame = MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.45, 0.45)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fmat.albedo_texture = Fx.radial_texture()
	fmat.albedo_color = Color(2.5, 1.2, 0.4)
	fq.material = fmat
	flame.mesh = fq
	flame.position = Vector3(0.5, 0.32, 2.55)
	flame.visible = false
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(flame)

	# --- Wheels (not tilted with the body)
	var tyre_mesh := CylinderMesh.new()
	tyre_mesh.top_radius = 0.31
	tyre_mesh.bottom_radius = 0.31
	tyre_mesh.height = 0.22
	tyre_mesh.radial_segments = 14
	tyre_mesh.rings = 1
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.21
	rim_mesh.bottom_radius = 0.21
	rim_mesh.height = 0.225
	rim_mesh.radial_segments = 10
	rim_mesh.rings = 1
	var tyre := Fx.lit(Color(0.02, 0.02, 0.02), 0.9)
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.55, 0.42, 0.2)
	rim.metallic = 0.9
	rim.roughness = 0.3
	var caliper := Fx.lit(Color(0.75, 0.05, 0.05), 0.5)
	for i in 4:
		var pivot := Node3D.new()
		var x := -0.79 if i % 2 == 0 else 0.79
		var z := -1.25 if i < 2 else 1.35
		pivot.position = Vector3(x, 0.31, z)
		add_child(pivot)
		var w := MeshInstance3D.new()
		w.mesh = tyre_mesh
		w.material_override = tyre
		w.rotation.z = PI * 0.5
		pivot.add_child(w)
		var r := MeshInstance3D.new()
		r.mesh = rim_mesh
		r.material_override = rim
		r.rotation.z = PI * 0.5
		pivot.add_child(r)
		var c := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.06, 0.12, 0.16)
		c.mesh = cm
		c.material_override = caliper
		c.position = Vector3(-0.06 if x < 0.0 else 0.06, 0.12, 0.0)
		pivot.add_child(c)
		wheels.append(pivot)


func set_steer(angle: float) -> void:
	wheels[0].rotation.y = angle
	wheels[1].rotation.y = angle


func set_lean(roll: float, pitch: float, delta: float) -> void:
	var k := 1.0 - exp(-8.0 * delta)
	body.rotation.z = lerpf(body.rotation.z, roll, k)
	body.rotation.x = lerpf(body.rotation.x, pitch, k)


func set_brake(on: bool) -> void:
	tail_material.emission_energy_multiplier = 5.0 if on else _tail_idle


func set_headlights(on: bool, delta: float) -> void:
	if popups.is_empty():
		_popup_angle = 1.3 if on else 0.0
		if head_material:
			head_material.emission_energy_multiplier = 4.0 if on else 0.0
		return
	var target := 1.3 if on else 0.0
	_popup_angle = move_toward(_popup_angle, target, delta * 2.6)
	for p in popups:
		p.rotation.x = _popup_angle
	head_material.emission_energy_multiplier = 4.0 * clampf(_popup_angle / 1.3, 0.0, 1.0)


## Boxy kei van (AI traffic).
func build_van(paint: Color, lights_on: bool = true) -> void:
	_lights_on = lights_on
	body = Node3D.new()
	add_child(body)
	var paint_mat := StandardMaterial3D.new()
	paint_mat.albedo_color = paint
	paint_mat.roughness = 0.35
	paint_mat.metallic = 0.2
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.045, 0.07)
	glass.roughness = 0.05
	var black := Fx.lit(Color(0.03, 0.03, 0.035), 0.7)
	_box(Vector3(1.48, 0.75, 3.4), Vector3(0, 0.62, 0), paint_mat)
	_box(Vector3(1.44, 0.6, 2.95), Vector3(0, 1.28, 0.2), glass)
	_box(Vector3(1.46, 0.12, 2.95), Vector3(0, 1.62, 0.2), paint_mat)
	_box(Vector3(1.42, 0.62, 0.06), Vector3(0, 1.28, 1.66), paint_mat)
	_box(Vector3(1.5, 0.12, 0.2), Vector3(0, 0.3, -1.68), black)
	head_material = Fx.emissive(Color(1.0, 0.96, 0.86), 4.0 if lights_on else 0.0)
	_box(Vector3(0.32, 0.16, 0.04), Vector3(-0.5, 0.78, -1.71), head_material)
	_box(Vector3(0.32, 0.16, 0.04), Vector3(0.5, 0.78, -1.71), head_material)
	_tail_idle = 1.6 if lights_on else 0.25
	tail_material = Fx.emissive(Color(1.0, 0.06, 0.08), _tail_idle)
	_box(Vector3(0.14, 0.4, 0.04), Vector3(-0.66, 0.8, 1.71), tail_material)
	_box(Vector3(0.14, 0.4, 0.04), Vector3(0.66, 0.8, 1.71), tail_material)
	var tyre_mesh := CylinderMesh.new()
	tyre_mesh.top_radius = 0.27
	tyre_mesh.bottom_radius = 0.27
	tyre_mesh.height = 0.18
	tyre_mesh.radial_segments = 10
	tyre_mesh.rings = 1
	var tyre := Fx.lit(Color(0.02, 0.02, 0.02), 0.9)
	for i in 4:
		var pivot := Node3D.new()
		pivot.position = Vector3(-0.66 if i % 2 == 0 else 0.66, 0.27, -1.1 if i < 2 else 1.1)
		add_child(pivot)
		var w := MeshInstance3D.new()
		w.mesh = tyre_mesh
		w.material_override = tyre
		w.rotation.z = PI * 0.5
		pivot.add_child(w)
		wheels.append(pivot)


func add_taxi_sign() -> void:
	var sign_mat := Fx.emissive(Color(1.0, 0.85, 0.3), 2.5)
	_box(Vector3(0.55, 0.22, 0.28), Vector3(0, 1.36, 0.45), sign_mat)


func show_flame(on: bool) -> void:
	if flame == null:
		return
	flame.visible = on
	if on:
		flame.scale = Vector3.ONE * randf_range(0.7, 1.3)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	body.add_child(mi)


# ---------------------------------------------------------------------------
# Mesh building

func _hull_ring(s: Array) -> Array[Vector3]:
	var z: float = s[0]
	var hw: float = s[1]
	var y0: float = s[2]
	var y1: float = s[3]
	var hgt := y1 - y0
	return [
		Vector3(-hw * 0.93, y0, z),
		Vector3(-hw, y0 + hgt * 0.38, z),
		Vector3(-hw * 0.975, y1 - hgt * 0.12, z),
		Vector3(-hw * 0.84, y1, z),
		Vector3(hw * 0.84, y1, z),
		Vector3(hw * 0.975, y1 - hgt * 0.12, z),
		Vector3(hw, y0 + hgt * 0.38, z),
		Vector3(hw * 0.93, y0, z),
	]


func _hull_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for s in HULL:
		rings.append(_hull_ring(s))
	for i in range(rings.size() - 1):
		var a: Array[Vector3] = rings[i]
		var b: Array[Vector3] = rings[i + 1]
		var c := Vector3(0, 0.5, (a[0].z + b[0].z) * 0.5)
		for j in a.size():
			var k := (j + 1) % a.size()
			_quad(st, a[j], a[k], b[k], b[j], c)
	# End caps
	var front: Array[Vector3] = rings[0]
	var rear: Array[Vector3] = rings[rings.size() - 1]
	_cap(st, front, Vector3(0, 0, -1))
	_cap(st, rear, Vector3(0, 0, 1))
	return st.commit()


func _cabin_mesh() -> ArrayMesh:
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roof := SurfaceTool.new()
	roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for s in CABIN:
		var z: float = s[0]
		var hw: float = s[1]
		var yb: float = s[2]
		var yt: float = s[3]
		rings.append([
			Vector3(-hw, yb, z), Vector3(-hw * 0.8, yt, z),
			Vector3(hw * 0.8, yt, z), Vector3(hw, yb, z),
		])
	for i in range(rings.size() - 1):
		var a: Array = rings[i]
		var b: Array = rings[i + 1]
		var c := Vector3(0, 0.75, (a[0].z + b[0].z) * 0.5)
		for j in 3:
			# Middle top segment between the two roof stations is painted.
			var target := roof if (i == 1 and j == 1) else glass
			_quad(target, a[j], a[j + 1], b[j + 1], b[j], c)
	var mesh := glass.commit()
	roof.commit(mesh)
	return mesh


## Adds a quad with flat normal facing away from `inside`.
## Godot treats clockwise triangles as front faces.
func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, inside: Vector3) -> void:
	var q: Array[Vector3] = [p0, p1, p2, p3]
	var n := (q[1] - q[0]).cross(q[2] - q[0])
	if n.length_squared() < 1e-10:
		n = (q[2] - q[0]).cross(q[3] - q[0])
	if n.length_squared() < 1e-10:
		return
	var fc := (q[0] + q[1] + q[2] + q[3]) * 0.25
	if n.dot(fc - inside) > 0.0:
		q.reverse()
		n = -n
	var normal := -n.normalized()
	for idx in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.add_vertex(q[idx])


func _cap(st: SurfaceTool, ring: Array[Vector3], outward: Vector3) -> void:
	var center := Vector3.ZERO
	for p in ring:
		center += p
	center /= ring.size()
	for j in ring.size():
		var a := ring[j]
		var b := ring[(j + 1) % ring.size()]
		var n := (a - center).cross(b - center)
		var tri: Array[Vector3] = [center, a, b]
		if n.dot(outward) > 0.0:
			tri = [center, b, a]
		for p in tri:
			st.set_normal(outward)
			st.add_vertex(p)
