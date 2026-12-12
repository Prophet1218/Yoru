@tool
extends EditorPlugin
## Yoru térképszerkesztő: adds the "Yoru térkép" dock and forwards the 3D viewport's
## mouse and keys to the map editor scene (editor/terkepszerkeszto.tscn).

const MapEditor := preload("res://addons/yoru_map/map_editor.gd")
const RoadNet := preload("res://scripts/roadnet.gd")
const SCENE := "res://editor/terkepszerkeszto.tscn"

const TOOLS := [
	["select", "Kijelölés / mozgatás"],
	["draw", "Út rajzolása"],
	["raise", "Emelés"],
	["lower", "Süllyesztés"],
	["flatten", "Lapítás"],
	["smooth", "Simítás"],
	["land", "Szárazföld"],
	["sea", "Tenger"],
]

var _dock: VBoxContainer
var _ed: MapEditor = null
var _status: Label
var _sel_label: Label
var _type: OptionButton
var _radius_box: HBoxContainer
var _radius: SpinBox
var _brush_size: HSlider
var _brush_strength: HSlider
var _tool_buttons := {}
var _group := ButtonGroup.new()
var _updating := false


func _enter_tree() -> void:
	_dock = _build_dock()
	_dock.name = "Yoru térkép"
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)
	scene_changed.connect(_on_scene_changed)
	_on_scene_changed(EditorInterface.get_edited_scene_root())
	print("Yoru térképszerkesztő betöltve")


func _exit_tree() -> void:
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)
	remove_control_from_docks(_dock)
	_dock.queue_free()


func _handles(object: Object) -> bool:
	return object is Node and (object as Node).get_script() == MapEditor


func _edit(object: Object) -> void:
	if object != null and _handles(object):
		_attach(object as MapEditor)


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if _ed == null or not is_instance_valid(_ed):
		return AFTER_GUI_INPUT_PASS
	if _ed.handle_input(camera, event):
		_sync_selection()
		return AFTER_GUI_INPUT_STOP
	return AFTER_GUI_INPUT_PASS


func _on_scene_changed(root: Node) -> void:
	if root != null and _handles(root):
		_attach(root as MapEditor)
		EditorInterface.edit_node(root)
	else:
		_ed = null
		_set_status("Nyisd meg az editor/terkepszerkeszto.tscn jelenetet (vagy kattints a gombra fent).")


func _attach(ed: MapEditor) -> void:
	if _ed == ed:
		return
	_ed = ed
	if not _ed.changed.is_connected(_on_changed):
		_ed.changed.connect(_on_changed)
	_ed.set_tool(_current_tool())
	_ed.road_type = RoadNet.TYPE_ORDER[_type.selected]
	_ed.brush_radius = _brush_size.value
	_ed.brush_strength = _brush_strength.value / 100.0
	if _ed.m.is_empty():
		_ed.reload()
	_set_status("Szerkesztő kész. Bal klikk: eszköz, jobb gomb + WASD vagy középső gomb: kamera.")


func _on_changed(status: String) -> void:
	if status != "":
		_set_status(status)
	_sync_selection()


func _set_status(t: String) -> void:
	if _status != null:
		_status.text = t


func _current_tool() -> String:
	for key in _tool_buttons:
		if (_tool_buttons[key] as Button).button_pressed:
			return key
	return "select"


func _sync_selection() -> void:
	if _ed == null or not is_instance_valid(_ed):
		return
	_updating = true
	_sel_label.text = _ed._selection_text() if not _ed.selection.is_empty() else "Nincs kijelölés."
	var r: float = _ed.selected_node_radius()
	_radius_box.visible = r >= 0.0
	if r >= 0.0:
		_radius.value = r
	if _ed.selection.has("road"):
		var t: String = _ed.m["roads"][int(_ed.selection["road"])]["type"]
		_type.selected = RoadNet.TYPE_ORDER.find(t)
	_updating = false


# ---------------------------------------------------------------------------
# Dock UI

func _build_dock() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(250, 0)
	var title := Label.new()
	title.text = "Yoru térképszerkesztő"
	title.add_theme_font_size_override("font_size", 18)
	v.add_child(title)
	var open := Button.new()
	open.text = "Térkép megnyitása"
	open.pressed.connect(_do_open)
	v.add_child(open)
	var row := HBoxContainer.new()
	var save := Button.new()
	save.text = "Mentés"
	save.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save.pressed.connect(_do_save)
	row.add_child(save)
	var bake := Button.new()
	bake.text = "Világ generálása"
	bake.tooltip_text = "Elmenti a térképet, és legenerálja belőle a játék világát (terep, utak, kereszteződések). Utána F5."
	bake.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bake.pressed.connect(_on_bake)
	row.add_child(bake)
	v.add_child(row)
	var row2 := HBoxContainer.new()
	var undo := Button.new()
	undo.text = "Visszavonás"
	undo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	undo.pressed.connect(_do_undo)
	row2.add_child(undo)
	var redo := Button.new()
	redo.text = "Újra"
	redo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	redo.pressed.connect(_do_redo)
	row2.add_child(redo)
	v.add_child(row2)
	v.add_child(HSeparator.new())
	v.add_child(_label("Utak"))
	var g1 := GridContainer.new()
	g1.columns = 2
	v.add_child(g1)
	v.add_child(_label("Domborzat"))
	var g2 := GridContainer.new()
	g2.columns = 2
	v.add_child(g2)
	for t in TOOLS:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.button_group = _group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = t[0] == "select"
		var key: String = t[0]
		b.pressed.connect(_on_tool.bind(key))
		_tool_buttons[key] = b
		(g1 if key in ["select", "draw"] else g2).add_child(b)
	v.add_child(_label("Útfajta (új utakhoz és a kijelölt úthoz)"))
	_type = OptionButton.new()
	for t in RoadNet.TYPE_ORDER:
		_type.add_item(RoadNet.TYPES[t]["label"])
	_type.item_selected.connect(_on_type)
	v.add_child(_type)
	v.add_child(_label("Ecset mérete (m)"))
	_brush_size = HSlider.new()
	_brush_size.min_value = 16
	_brush_size.max_value = 400
	_brush_size.value = 80
	_brush_size.value_changed.connect(_on_brush_size)
	v.add_child(_brush_size)
	v.add_child(_label("Ecset erőssége"))
	_brush_strength = HSlider.new()
	_brush_strength.min_value = 5
	_brush_strength.max_value = 100
	_brush_strength.value = 50
	_brush_strength.value_changed.connect(_on_brush_strength)
	v.add_child(_brush_strength)
	v.add_child(HSeparator.new())
	v.add_child(_label("Kijelölés"))
	_sel_label = Label.new()
	_sel_label.text = "Nincs kijelölés."
	_sel_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sel_label)
	_radius_box = HBoxContainer.new()
	var rl := Label.new()
	rl.text = "Sugár (0 = auto)"
	_radius_box.add_child(rl)
	_radius = SpinBox.new()
	_radius.min_value = 0
	_radius.max_value = 60
	_radius.step = 1
	_radius.suffix = "m"
	_radius.value_changed.connect(_on_radius)
	_radius_box.add_child(_radius)
	_radius_box.visible = false
	v.add_child(_radius_box)
	var row3 := HBoxContainer.new()
	var delp := Button.new()
	delp.text = "Kijelölt törlése"
	delp.tooltip_text = "Töréspont, vagy két út közötti kereszteződés törlése (Delete)"
	delp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delp.pressed.connect(_do_delete)
	row3.add_child(delp)
	var delr := Button.new()
	delr.text = "Út törlése"
	delr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	delr.pressed.connect(_do_delete_road)
	row3.add_child(delr)
	v.add_child(row3)
	var fin := Button.new()
	fin.text = "Út kész (Enter)"
	fin.pressed.connect(_do_finish)
	v.add_child(fin)
	v.add_child(HSeparator.new())
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 60)
	v.add_child(_status)
	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	help.text = """Kamera: jobb egérgomb + WASD, görgő = zoom, felülnézet: Num 7.
Út rajzolása: kattints pontonként. Ha egy másik útra vagy kereszteződésre kattintasz, oda csatlakozik (kereszteződés jön létre), és kész. Enter = kész szabad véggel, Esc = mégse.
Kijelölés: húzd a pontokat és kereszteződéseket. Dupla klikk egy úton = új töréspont. Delete = törlés.
Ha a sziget távoli része nem látszik: a 3D nézet Nézet (Perspective) menüjében a Beállítások alatt növeld a Z-Far értékét (pl. 20000).
Ha kész: Világ generálása, aztán F5."""
	v.add_child(help)
	return v


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color(0.85, 0.75, 1.0))
	return l


func _on_bake() -> void:
	if _ed == null:
		_set_status("Előbb nyisd meg a térképet.")
		return
	_set_status("Generálás…")
	await get_tree().process_frame
	_ed.bake()
	EditorInterface.get_resource_filesystem().scan()


func _do_open() -> void:
	EditorInterface.open_scene_from_path(SCENE)


func _do_save() -> void:
	if _ed != null:
		_ed.save()


func _do_undo() -> void:
	if _ed != null:
		_ed.undo()
		_sync_selection()


func _do_redo() -> void:
	if _ed != null:
		_ed.redo()
		_sync_selection()


func _on_tool(key: String) -> void:
	if _ed != null:
		_ed.set_tool(key)


func _on_type(i: int) -> void:
	if _ed != null and not _updating:
		_ed.set_road_type(RoadNet.TYPE_ORDER[i])


func _on_brush_size(x: float) -> void:
	if _ed != null:
		_ed.brush_radius = x


func _on_brush_strength(x: float) -> void:
	if _ed != null:
		_ed.brush_strength = x / 100.0


func _on_radius(x: float) -> void:
	if _ed != null and not _updating:
		_ed.set_node_radius(x)


func _do_delete() -> void:
	if _ed != null:
		_ed.delete_selected()
		_sync_selection()


func _do_delete_road() -> void:
	if _ed != null:
		_ed.delete_road()
		_sync_selection()


func _do_finish() -> void:
	if _ed != null:
		_ed.finish_drawing()
