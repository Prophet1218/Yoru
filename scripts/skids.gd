extends MultiMeshInstance3D
## Ring buffer of tyre marks on the asphalt.

const MAX_MARKS := 3000

var _next := 0
var _count := 0
var _last: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _has_last: Array[bool] = [false, false, false, false]


func _ready() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.24, 1.0)
	mm.mesh = pm
	mm.instance_count = MAX_MARKS
	mm.visible_instance_count = 0
	multimesh = mm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.albedo_color = Color(0.0, 0.0, 0.0, 0.55)
	material_override = m
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-3000, -50, -3500), Vector3(6000, 450, 5500))


func mark(wheel: int, pos: Vector3, active: bool) -> void:
	if not active:
		_has_last[wheel] = false
		return
	if not _has_last[wheel]:
		_last[wheel] = pos
		_has_last[wheel] = true
		return
	var d := pos - _last[wheel]
	d.y = 0.0
	var length := d.length()
	if length < 0.45:
		return
	var mid := (pos + _last[wheel]) * 0.5
	var yaw := atan2(d.x, d.z)
	var xf := Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(1.0, 1.0, length + 0.05)), Vector3(mid.x, mid.y + 0.035, mid.z))
	multimesh.set_instance_transform(_next, xf)
	_next = (_next + 1) % MAX_MARKS
	_count = mini(_count + 1, MAX_MARKS)
	multimesh.visible_instance_count = _count
	_last[wheel] = pos
