extends Node
## Yoru – entry point. Sets up the low-resolution pixel render, the world,
## the car, camera, HUD, touch controls and audio.

const City := preload("res://scripts/city.gd")
const Car := preload("res://scripts/car.gd")
const Skids := preload("res://scripts/skids.gd")
const Drift := preload("res://scripts/drift.gd")
const Hud := preload("res://scripts/hud.gd")
const Touch := preload("res://scripts/touch.gd")
const EngineAudio := preload("res://scripts/engine_audio.gd")
const Atmosphere := preload("res://scripts/atmosphere.gd")
const Traffic := preload("res://scripts/traffic.gd")
const Pedestrians := preload("res://scripts/pedestrians.gd")
const Train := preload("res://scripts/train.gd")
const MapView := preload("res://scripts/map_view.gd")

const PIXEL_HEIGHT := 360 # 3D is rendered at 640x360-ish, then scaled up with sharp pixels
const CAM_PITCH := -50.0
const CAM_YAW := 30.0
const CAM_DIST := 200.0 # far away + narrow FOV = almost orthographic look
const SAVE_PATH := "user://yoru.cfg"

var viewport: SubViewport
var world: Node3D
var city: City
var car: Car
var cam: Camera3D
var drift: Drift
var hud: Hud
var touch: Touch
var engine: EngineAudio
var atmo: Atmosphere
var env: Environment
var traffic: Traffic
var peds: Pedestrians
var train: Train
var map_view: MapView
var _physics_mode := 0
var _view: TextureRect

var _cam_target := Vector3.ZERO
var _shake := 0.0
var _steer := 0.0
var _best := 0
var _cam_size := 28.0
var _shadow_timer := 0.0


func _ready() -> void:
	_setup_input()
	DisplayServer.screen_set_keep_on(true)
	if OS.has_feature("mobile"):
		# A steady 60 is smoother than a jumpy 60-80 on a 120 Hz screen
		Engine.max_fps = 60

	viewport = SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.positional_shadow_atlas_size = 2048 if OS.has_feature("mobile") else 4096
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	_view = TextureRect.new()
	_view.texture = viewport.get_texture()
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(_fit_view)
	_fit_view()

	world = Node3D.new()
	viewport.add_child(world)
	_setup_environment()

	city = City.new()
	world.add_child(city)
	city.build()

	var skids := Skids.new()
	world.add_child(skids)

	car = Car.new()
	world.add_child(car)
	car.skids = skids
	car.height_func = city.height_at
	car.base_func = city.base_height_at
	car.reset_to(city.spawn_position, city.spawn_heading)
	car.crashed.connect(_on_crash)

	traffic = Traffic.new()
	world.add_child(traffic)
	traffic.setup(city, car)
	peds = Pedestrians.new()
	world.add_child(peds)
	peds.setup(city, car)
	train = Train.new()
	world.add_child(train)
	train.setup(car)

	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = _fov_for(_cam_size)
	cam.near = 20.0
	cam.far = 520.0
	cam.rotation_degrees = Vector3(CAM_PITCH, CAM_YAW, 0.0)
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	world.add_child(cam)
	cam.current = true
	_cam_target = car.global_position

	drift = Drift.new()
	add_child(drift)
	engine = EngineAudio.new()
	add_child(engine)
	car.backfire.connect(engine.backfire)
	car.blow_off.connect(engine.blow_off)
	atmo.lightning_struck.connect(func(): engine.thunder(randf_range(0.4, 2.5)))

	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	ui.add_child(hud)
	touch = Touch.new()
	ui.add_child(touch)
	touch.reset_pressed.connect(_reset_car)
	map_view = MapView.new()
	ui.add_child(map_view)
	map_view.setup(city)
	touch.map_pressed.connect(map_view.toggle)
	touch.mode_pressed.connect(_toggle_physics)
	touch.set_mode_label(car.physics_mode == 1)
	drift.banked.connect(_on_banked)
	drift.failed.connect(hud.show_failed)
	_load_best()
	car.physics_mode = _physics_mode
	touch.set_mode_label(car.physics_mode == 1)


func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.012, 0.035)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.34, 0.30, 0.58)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.1
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.set_glow_level(0, 1.0)
	env.set_glow_level(1, 1.0)
	env.set_glow_level(2, 0.8)
	env.set_glow_level(3, 0.5)
	env.set_glow_level(4, 0.3)
	# Wet-road reflections + contact shadows
	env.ssr_enabled = not OS.has_feature("mobile")
	env.ssr_max_steps = 56
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 1.5
	env.ssr_depth_tolerance = 0.4
	env.ssao_enabled = not OS.has_feature("mobile")
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	atmo = Atmosphere.new()
	world.add_child(atmo)
	atmo.setup(env)


func _fov_for(visible_height: float) -> float:
	return rad_to_deg(2.0 * atan(visible_height * 0.5 / CAM_DIST))


func _setup_input() -> void:
	_action("throttle", [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0), _btn(JOY_BUTTON_A)])
	_action("brake", [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0), _btn(JOY_BUTTON_X)])
	_action("steer_left", [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0), _btn(JOY_BUTTON_DPAD_LEFT)])
	_action("steer_right", [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0), _btn(JOY_BUTTON_DPAD_RIGHT)])
	_action("handbrake", [_key(KEY_SPACE), _btn(JOY_BUTTON_B), _btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_action("reset_car", [_key(KEY_R), _btn(JOY_BUTTON_Y), _btn(JOY_BUTTON_BACK)])
	_action("time_skip", [_key(KEY_T)])
	_action("weather_next", [_key(KEY_Y)])
	_action("map", [_key(KEY_M), _btn(JOY_BUTTON_START)])


func _action(action_name: String, events: Array) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, 0.15)
	for e in events:
		InputMap.action_add_event(action_name, e)


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _btn(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _axis(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e


func _physics_process(delta: float) -> void:
	var raw := Input.get_axis("steer_left", "steer_right")
	if touch.visible and touch.steer != 0.0:
		raw = touch.steer
	var rate := 16.0 if absf(raw) > absf(_steer) else 20.0
	_steer = move_toward(_steer, raw, rate * delta)
	car.in_steer = _steer
	car.in_throttle = maxf(Input.get_action_strength("throttle"), touch.gas)
	car.in_brake = maxf(Input.get_action_strength("brake"), touch.brake)
	car.in_handbrake = Input.is_action_pressed("handbrake") or touch.handbrake
	if Input.is_action_just_pressed("reset_car"):
		_reset_car()
	# Drove into the sea: back onto the nearest road
	if car.base_y < -0.9:
		_reset_car()
	if Input.is_action_just_pressed("time_skip"):
		atmo.skip_hour()
	if Input.is_action_just_pressed("weather_next"):
		atmo.next_weather()
	if Input.is_action_just_pressed("map"):
		map_view.toggle()
	car.grip_scale = lerpf(1.0, 0.74, atmo.wetness)
	car.lights_on = atmo.night > 0.3 or atmo.fog > 0.4 or atmo.rain > 0.45
	car.wind = Vector3(atmo.wind_dir.x, 0.0, atmo.wind_dir.y) * atmo.wind
	drift.update(delta, car)


func _process(delta: float) -> void:
	var p := car.get_global_transform_interpolated().origin
	var ahead := Vector3(car.vel2.x, 0.0, car.vel2.y) * 0.32
	if ahead.length() > 12.0:
		ahead = ahead.normalized() * 12.0
	_cam_target = _cam_target.lerp(p + ahead, 1.0 - exp(-5.0 * delta))
	var size_target := lerpf(19.0, 31.0, clampf(car.speed / 45.0, 0.0, 1.0))
	_cam_size = lerpf(_cam_size, size_target, 1.0 - exp(-2.2 * delta))
	cam.fov = _fov_for(_cam_size)

	var b := cam.global_transform.basis
	var pos := _cam_target + b.z * CAM_DIST
	if _shake > 0.0:
		pos += (b.x * randf_range(-1.0, 1.0) + b.y * randf_range(-1.0, 1.0)) * _shake
		_shake = maxf(_shake - delta * 1.5, 0.0)
	# Snap the camera to whole pixels so the pixel art doesn't shimmer.
	var texel := _cam_size / maxf(float(viewport.size.y), 1.0)
	var local := b.transposed() * pos
	local.x = roundf(local.x / texel) * texel
	local.y = roundf(local.y / texel) * texel
	cam.global_position = b * local

	RenderingServer.global_shader_parameter_set("car_pos", p + Vector3(0.0, 0.8, 0.0))

	atmo.update(delta, _cam_target)
	city.set_night(atmo.night)
	city.set_wetness(atmo.wetness)
	_shadow_timer -= delta
	if _shadow_timer <= 0.0:
		_shadow_timer = 0.3
		city.update_shadows(p, 2 if OS.has_feature("mobile") else 4)
		city.cull_lights(p)

	engine.rpm = car.rpm
	engine.throttle = car.throttle_effective
	engine.boost = car.boost
	engine.speed = car.speed
	engine.wind_amb = atmo.wind
	engine.rain_amb = atmo.rain
	engine.train_amb = train.proximity
	traffic.night = atmo.night
	peds.rain = atmo.rain
	train.night = atmo.night
	engine.screech = maxf(car.rear_slip, car.front_slip * 0.6) * clampf(car.speed / 8.0, 0.0, 1.0) * lerpf(1.0, 0.4, atmo.wetness)

	touch.visible = Input.get_connected_joypads().is_empty()
	hud.update_from(car, drift, maxi(_best, drift.total), delta, atmo)
	map_view.update_player(p, car.heading)


func _on_crash(impact: float) -> void:
	_shake = minf(maxf(_shake, impact * 0.04), 0.6)
	if impact > 5.0:
		drift.fail()


func _on_banked(points: int) -> void:
	hud.show_banked(points)
	if drift.total > _best:
		_best = drift.total
		_save_best()


## Put the car back on the nearest road, pointing along it.
func _reset_car() -> void:
	var r: Array = city.nearest_road(car.global_position)
	var pos: Vector3 = r[0]
	var dir: Vector3 = r[1]
	var fwd := Vector3(-sin(car.heading), 0.0, -cos(car.heading))
	if dir.dot(fwd) < 0.0:
		dir = -dir
	drift.fail()
	car.reset_to(pos, atan2(-dir.x, -dir.z))


func _fit_view() -> void:
	var s := get_viewport().get_visible_rect().size
	var aspect := s.x / maxf(s.y, 1.0)
	viewport.size = Vector2i(int(round(PIXEL_HEIGHT * aspect)), PIXEL_HEIGHT)


func _load_best() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		_best = int(cfg.get_value("score", "best", 0))
		_physics_mode = int(cfg.get_value("settings", "physics", 0))


func _save_best() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", _best)
	cfg.set_value("settings", "physics", car.physics_mode if car else _physics_mode)
	cfg.save(SAVE_PATH)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P:
		_toggle_physics()


## Switch between the Yoru physics and the classic (carphysics2d) model.
func _toggle_physics() -> void:
	car.physics_mode = 1 - car.physics_mode
	car.yaw_rate = 0.0
	touch.set_mode_label(car.physics_mode == 1)
	_save_best()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and touch:
		touch.release_all()
