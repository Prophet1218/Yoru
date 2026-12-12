extends RefCounted
## The island: heightmap and road layout baked from world/map.json by
## scripts/world_bake.gd (world/terrain.bin + world/world.json).
## Builds the terrain as chunked meshes (so the camera only draws nearby
## chunks) and answers height queries for the car and object placement.

const CHUNK := 16 # quads per chunk side

var x0 := 0.0
var z0 := 0.0
var step := 8.0
var nx := 0
var nz := 0
var heights := PackedFloat32Array()
var beach := PackedByteArray()
var roads: Array = []
## Junctions from the map editor: {id, pos: Vector3, r}
var nodes: Array = []
var volcano := Vector4.ZERO # x, z, height, sigma


func load_world() -> bool:
	if not FileAccess.file_exists("res://world/world.json") or not FileAccess.file_exists("res://world/terrain.bin"):
		return false
	var info = JSON.parse_string(FileAccess.get_file_as_string("res://world/world.json"))
	if typeof(info) != TYPE_DICTIONARY:
		return false
	x0 = float(info["x0"])
	z0 = float(info["z0"])
	step = float(info["step"])
	nx = int(info["nx"])
	nz = int(info["nz"])
	var v: Array = info["volcano"]
	volcano = Vector4(float(v[0]), float(v[1]), float(v[2]), float(v[3]))
	heights = FileAccess.get_file_as_bytes("res://world/terrain.bin").to_float32_array()
	if heights.size() != nx * nz:
		return false
	if FileAccess.file_exists("res://world/beach.bin"):
		beach = FileAccess.get_file_as_bytes("res://world/beach.bin")
	if beach.size() != nx * nz:
		beach = PackedByteArray()
		beach.resize(nx * nz)
	for r in info["roads"]:
		var flat: Array = r["pts"]
		var pts := PackedVector3Array()
		pts.resize(flat.size() / 3)
		for i in pts.size():
			pts[i] = Vector3(float(flat[i * 3]), float(flat[i * 3 + 1]), float(flat[i * 3 + 2]))
		var br: Array = []
		for b in r.get("bridges", []):
			br.append([int(b[0]), int(b[1]), int(b[2])])
		roads.append({
			"name": str(r["name"]), "mode": int(r["mode"]), "width": float(r["width"]),
			"rails": str(r["rails"]), "lamps": str(r["lamps"]), "s": pts, "bridges": br,
			"a": int(r.get("a", -1)), "b": int(r.get("b", -1)), "type": str(r.get("type", "")),
		})
	for n in info.get("nodes", []):
		nodes.append({"id": int(n["id"]), "pos": Vector3(float(n["x"]), float(n["y"]), float(n["z"])), "r": float(n["r"])})
	return true


func bounds() -> Rect2:
	return Rect2(x0, z0, (nx - 1) * step, (nz - 1) * step)


func _h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, nz - 1) * nx + clampi(ix, 0, nx - 1)]


## Bilinear terrain height (matches the mesh closely).
func height(x: float, z: float) -> float:
	var fx := (x - x0) / step
	var fz := (z - z0) / step
	var ix := int(floor(fx))
	var iz := int(floor(fz))
	var tx := fx - ix
	var tz := fz - iz
	var a := _h(ix, iz)
	var b := _h(ix + 1, iz)
	var c := _h(ix, iz + 1)
	var d := _h(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## Surface normal from the heightmap.
func normal(x: float, z: float) -> Vector3:
	var hx := height(x + step, z) - height(x - step, z)
	var hz := height(x, z + step) - height(x, z - step)
	return Vector3(-hx, 2.0 * step, -hz).normalized()


func build(parent: Node3D, mat: Material) -> void:
	var cz := 0
	while cz < nz - 1:
		var cx := 0
		while cx < nx - 1:
			_chunk(parent, mat, cx, cz, mini(CHUNK, nx - 1 - cx), mini(CHUNK, nz - 1 - cz))
			cx += CHUNK
		cz += CHUNK


func _chunk(parent: Node3D, mat: Material, cx: int, cz: int, w: int, d: int) -> void:
	var hmax := -INF
	for j in d + 1:
		for i in w + 1:
			hmax = maxf(hmax, _h(cx + i, cz + j))
	if hmax < -1.4:
		return # open sea: the water plane covers it
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize((w + 1) * (d + 1))
	norms.resize(verts.size())
	cols.resize(verts.size())
	var k := 0
	for j in d + 1:
		for i in w + 1:
			var gx := cx + i
			var gz := cz + j
			verts[k] = Vector3(x0 + gx * step, _h(gx, gz), z0 + gz * step)
			var hx := _h(gx + 1, gz) - _h(gx - 1, gz)
			var hz := _h(gx, gz + 1) - _h(gx, gz - 1)
			norms[k] = Vector3(-hx, 2.0 * step, -hz).normalized()
			cols[k] = Color(beach[clampi(gz, 0, nz - 1) * nx + clampi(gx, 0, nx - 1)] / 255.0, 0.0, 0.0)
			k += 1
	for j in d:
		for i in w:
			var a := j * (w + 1) + i
			var b := a + 1
			var c := a + w + 1
			var e := c + 1
			idx.append_array([a, b, e, a, e, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
