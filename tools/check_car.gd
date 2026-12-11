extends SceneTree
## Headless check: builds the player car from the GLB and prints its layout.

func _init() -> void:
	var CarModel = load("res://scripts/car_model.gd")
	var m = CarModel.new()
	root.add_child(m)
	var ok: bool = m.build_gltf(Color(0.1, 0.3, 0.9))
	print("CARCHECK gltf=", ok, " wheels=", m.wheels.size())
	for w in m.wheels:
		print("CARCHECK wheel ", w.position)
	var box := AABB()
	var first := true
	for ch in m.body.get_children():
		if ch is MeshInstance3D:
			var b: AABB = ch.transform * ch.get_aabb()
			box = b if first else box.merge(b)
			first = false
	print("CARCHECK body ", box.position, " size ", box.size)
	quit()
