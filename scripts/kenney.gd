extends RefCounted
## Kenney asset packs (CC0) in assets/kenney/: loads the GLB scenes once and hands out
## either whole scenes (cars) or their meshes with local transforms (for MultiMesh batches).

const ROOT := "res://assets/kenney/"

const TRAFFIC := ["sedan", "sedan", "sedan-sports", "hatchback-sports", "suv", "suv-luxury", "van", "delivery", "truck", "police", "garbage-truck", "ambulance"]
const PARKED := ["sedan", "sedan-sports", "hatchback-sports", "suv", "suv-luxury", "van", "taxi", "delivery"]
const TREES_LOW := ["tree_default", "tree_oak", "tree_detailed", "tree_fat", "tree_simple", "tree_small", "tree_tall", "tree_thin", "tree_blocks"]
const TREES_FALL := ["tree_default_fall", "tree_oak_fall", "tree_detailed_fall", "tree_fat_fall", "tree_simple_fall", "tree_tall_fall"]
const TREES_HIGH := ["tree_pineRoundA", "tree_pineRoundB", "tree_pineRoundC", "tree_pineRoundD", "tree_pineRoundE", "tree_pineRoundF",
	"tree_pineTallA", "tree_pineTallB", "tree_pineTallC", "tree_pineTallD", "tree_pineDefaultA", "tree_pineDefaultB", "tree_cone", "tree_cone_dark"]
const BUSHES := ["plant_bush", "plant_bushLarge", "plant_bushDetailed", "plant_bushTriangle", "plant_bushLargeTriangle"]
const ROCKS := ["rock_largeA", "rock_largeB", "rock_largeC", "rock_largeD", "rock_largeE", "rock_largeF",
	"rock_tallA", "rock_tallB", "rock_tallC", "rock_tallD", "rock_tallE", "rock_tallF"]
const BUILDINGS := ["building-a", "building-b", "building-c", "building-d", "building-e", "building-f", "building-g",
	"building-h", "building-i", "building-j", "building-k", "building-l", "building-m", "building-n"]

static var _scenes := {}
static var _meshes := {}


static func path_of(kit: String, model: String) -> String:
	return ROOT + kit + "/" + model + ".glb"


static func available(kit: String, model: String) -> bool:
	return ResourceLoader.exists(path_of(kit, model))


static func scene(kit: String, model: String) -> PackedScene:
	var p := path_of(kit, model)
	if not _scenes.has(p):
		_scenes[p] = load(p) if ResourceLoader.exists(p) else null
	return _scenes[p]


## [[Mesh, Transform3D local to the model root], ...]
static func meshes(kit: String, model: String) -> Array:
	var p := path_of(kit, model)
	if _meshes.has(p):
		return _meshes[p]
	var out := []
	var sc := scene(kit, model)
	if sc:
		var inst := sc.instantiate()
		_collect(inst, Transform3D.IDENTITY, out, true)
		inst.free()
	_meshes[p] = out
	return out


static func _collect(n: Node, parent: Transform3D, out: Array, is_root: bool) -> void:
	var xf := parent
	if n is Node3D and not is_root:
		xf = parent * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		out.append([(n as MeshInstance3D).mesh, xf])
	for ch in n.get_children():
		_collect(ch, xf, out, false)
