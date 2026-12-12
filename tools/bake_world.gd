extends SceneTree
## CI / command line: bakes world/map.json into the playable world files.
## godot --headless --path . --script res://tools/bake_world.gd
## Exits with code 1 if a junction is not level.

func _initialize() -> void:
	var RoadNet = load("res://scripts/roadnet.gd")
	var Bake = load("res://scripts/world_bake.gd")
	var m: Dictionary = RoadNet.load_map()
	if m.is_empty():
		print("BAKE: world/map.json hiányzik vagy hibás")
		quit(1)
		return
	var res: Dictionary = Bake.bake(m)
	if int(res["crossings"]) > 0:
		# crossings became junctions: keep them in the map file too
		RoadNet.save_map(res["map"])
		print("BAKE: map.json frissítve (%d új kereszteződés)" % res["crossings"])
	for line in res["log"]:
		print("BAKE: ", line)
	print("BAKE_RESULT ok=%s errors=%d" % [res["ok"], res["errors"]])
	quit(0 if res["ok"] else 1)
