extends Node3D
## Low-poly fictional 90s JDM fastback coupe, built from code.

const Fx := preload("res://scripts/fx.gd")

var body: Node3D
var wheels: Array[Node3D] = []
var tail_material: StandardMaterial3D
var head_material: StandardMaterial3D
var _tail_idle := 1.6


func build(paint: Color, lights_on: bool = true) -> void:
	body = Node3D.new()
	body.name = "Body"
	add_child(body)

	var paint_mat := StandardMaterial3D.new()
	paint_mat.albedo_color = paint
	paint_mat.metallic = 0.35
	paint_mat.roughness = 0.35
	var black := Fx.lit(Color(0.03, 0.03, 0.035), 0.8)
	var glass := Fx.lit(Color(0.04, 0.06, 0.1), 0.15)
	glass.metallic = 0.6

	# Lower body + skirts
	_box(Vector3(1.72, 0.50, 4.46), Vector3(0, 0.47, 0), paint_mat)
	_box(Vector3(1.76, 0.10, 4.30), Vector3(0, 0.25, 0), black)
	# Slanted glass cabin (fastback) + roof
	var cabin := MeshInstance3D.new()
	cabin.mesh = _frustum(0.72, 1.20, 1.60, -0.55, 1.55, 1.30, 0.05, 1.05)
	cabin.material_override = glass
	body.add_child(cabin)
	_box(Vector3(1.28, 0.05, 0.98), Vector3(0, 1.215, 0.55), paint_mat)
	# Rear wing
	_box(Vector3(1.62, 0.05, 0.34), Vector3(0, 1.02, 2.02), black)
	_box(Vector3(0.06, 0.28, 0.12), Vector3(-0.6, 0.86, 2.02), black)
	_box(Vector3(0.06, 0.28, 0.12), Vector3(0.6, 0.86, 2.02), black)
	# Lights
	head_material = Fx.emissive(Color(1.0, 0.95, 0.85), 3.0 if lights_on else 0.0)
	_box(Vector3(0.46, 0.11, 0.06), Vector3(-0.58, 0.64, -2.24), head_material)
	_box(Vector3(0.46, 0.11, 0.06), Vector3(0.58, 0.64, -2.24), head_material)
	_tail_idle = 1.6 if lights_on else 0.25
	tail_material = Fx.emissive(Color(1.0, 0.08, 0.1), _tail_idle)
	_box(Vector3(1.50, 0.12, 0.06), Vector3(0, 0.66, 2.24), tail_material)

	# Wheels (not tilted with the body)
	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.32
	wheel_mesh.bottom_radius = 0.32
	wheel_mesh.height = 0.24
	wheel_mesh.radial_segments = 10
	wheel_mesh.rings = 1
	var tyre := Fx.lit(Color(0.02, 0.02, 0.02), 0.9)
	for i in 4:
		var pivot := Node3D.new()
		var x := -0.78 if i % 2 == 0 else 0.78
		var z := -1.25 if i < 2 else 1.35
		pivot.position = Vector3(x, 0.32, z)
		add_child(pivot)
		var w := MeshInstance3D.new()
		w.mesh = wheel_mesh
		w.material_override = tyre
		w.rotation.z = PI * 0.5
		pivot.add_child(w)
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


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	body.add_child(mi)


## Box with a smaller top face – for the slanted cabin. Front is -Z.
func _frustum(y0: float, y1: float, w0: float, zf0: float, zb0: float, w1: float, zf1: float, zb1: float) -> ArrayMesh:
	var a := w0 * 0.5
	var b := w1 * 0.5
	var p: Array[Vector3] = [
		Vector3(-a, y0, zf0), Vector3(a, y0, zf0), Vector3(a, y0, zb0), Vector3(-a, y0, zb0),
		Vector3(-b, y1, zf1), Vector3(b, y1, zf1), Vector3(b, y1, zb1), Vector3(-b, y1, zb1),
	]
	var faces := [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
	var center := Vector3(0, (y0 + y1) * 0.5, (zf0 + zb0 + zf1 + zb1) * 0.25)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		var q: Array[Vector3] = [p[f[0]], p[f[1]], p[f[2]], p[f[3]]]
		var fc := (q[0] + q[1] + q[2] + q[3]) * 0.25
		var outward := fc - center
		var n := (q[1] - q[0]).cross(q[2] - q[0])
		# Godot treats clockwise triangles as front faces.
		if n.dot(outward) > 0.0:
			q.reverse()
			n = -n
		var normal := -n.normalized()
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(normal)
			st.add_vertex(q[idx])
	return st.commit()
