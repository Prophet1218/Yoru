extends Node3D
## Day/night cycle and randomly changing, mixing weather:
## sun, clouds (moving cloud shadows), rain (wet roads, puddles, splashes),
## fog (ground fog volume), wind (slanted rain, flying debris, swaying trees)
## and lightning in storms.

signal lightning_struck

const HOUR_SECONDS := 45.0 # one in-game hour in real seconds

const SUN_COLORS := [
	[0.0, Color(0.5, 0.55, 1.0)], [5.0, Color(1.0, 0.4, 0.25)], [7.0, Color(1.0, 0.78, 0.58)],
	[12.0, Color(1.0, 0.96, 0.9)], [17.0, Color(1.0, 0.8, 0.6)], [19.0, Color(1.0, 0.42, 0.3)],
	[24.0, Color(0.5, 0.55, 1.0)],
]
const AMBIENT := [
	[0.0, Color(0.30, 0.27, 0.55)], [5.0, Color(0.42, 0.33, 0.52)], [7.5, Color(0.62, 0.62, 0.78)],
	[12.0, Color(0.68, 0.74, 0.9)], [17.5, Color(0.72, 0.6, 0.62)], [19.5, Color(0.42, 0.32, 0.58)],
	[24.0, Color(0.30, 0.27, 0.55)],
]
const SKY := [
	[0.0, Color(0.03, 0.025, 0.07)], [5.0, Color(0.2, 0.12, 0.2)], [7.0, Color(0.55, 0.45, 0.45)],
	[12.0, Color(0.55, 0.65, 0.8)], [17.5, Color(0.6, 0.45, 0.4)], [19.5, Color(0.12, 0.08, 0.18)],
	[24.0, Color(0.03, 0.025, 0.07)],
]

var hour := 21.5
var daylight := 0.0
var night := 1.0
var rain := 0.0
var fog := 0.0
var wind := 0.15
var cloud := 0.2
var wetness := 0.0
var wind_dir := Vector2(0.8, 0.6)

var env: Environment
var sun: DirectionalLight3D

var _t_rain := 0.0
var _t_fog := 0.0
var _t_wind := 0.15
var _t_cloud := 0.2
var _t_wind_dir := Vector2(0.8, 0.6)
var _next_change := 120.0
var _flash := 0.0
var _flash_t := 0.0
var _lightning_timer := 12.0
var _cloud_offset := Vector2.ZERO
var _rain_fx: GPUParticles3D
var _rain_pm: ParticleProcessMaterial
var _splash_fx: GPUParticles3D
var _debris_fx: GPUParticles3D
var _debris_pm: ParticleProcessMaterial
var _fog_volume: FogVolume
var _fog_mat: FogMaterial


func setup(environment: Environment) -> void:
	env = environment
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_blur = 1.5
	add_child(sun)

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sun_scatter = 0.0
	env.volumetric_fog_enabled = false
	env.volumetric_fog_density = 0.0
	env.volumetric_fog_length = 340.0
	env.volumetric_fog_detail_spread = 0.5
	env.volumetric_fog_anisotropy = 0.5

	_fog_volume = FogVolume.new()
	_fog_volume.size = Vector3(150, 16, 150)
	_fog_volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_fog_mat = FogMaterial.new()
	_fog_mat.density = 0.0
	_fog_mat.height_falloff = 0.12
	_fog_mat.edge_fade = 0.3
	_fog_volume.material = _fog_mat
	add_child(_fog_volume)

	_make_rain()
	_make_splashes()
	_make_debris()


# ---------------------------------------------------------------------------

func skip_hour() -> void:
	hour = fmod(hour + 1.0, 24.0)


## Jump straight to a new random weather (testing).
func next_weather() -> void:
	_pick_weather()
	rain = _t_rain
	fog = _t_fog
	wind = _t_wind
	cloud = maxf(_t_cloud, rain)
	wind_dir = _t_wind_dir
	if rain > 0.2:
		wetness = maxf(wetness, 0.7)


func weather_text() -> String:
	var parts := PackedStringArray()
	if rain > 0.75:
		parts.append("ZIVATAR")
	elif rain > 0.25:
		parts.append("ESŐ")
	elif rain > 0.08:
		parts.append("SZEMERKÉL")
	elif cloud > 0.6:
		parts.append("FELHŐS")
	else:
		parts.append("NAPOS" if daylight > 0.4 else "DERÜLT")
	if fog > 0.35:
		parts.append("KÖD")
	if wind > 0.55:
		parts.append("SZÉL")
	return " · ".join(parts)


func clock_text() -> String:
	var h := int(hour)
	var m := int((hour - h) * 60.0)
	return "%02d:%02d" % [h, m]


func _pick_weather() -> void:
	var r := randf()
	_t_cloud = randf_range(0.0, 0.35)
	_t_rain = 0.0
	_t_fog = 0.0
	if r < 0.32:
		pass # clear
	elif r < 0.52:
		_t_cloud = randf_range(0.5, 0.9)
	elif r < 0.72:
		_t_rain = randf_range(0.3, 0.7)
		_t_cloud = 0.85
	elif r < 0.84:
		_t_rain = randf_range(0.78, 1.0)
		_t_cloud = 1.0
	else:
		_t_fog = randf_range(0.55, 1.0)
		_t_cloud = randf_range(0.3, 0.8)
	# Mixing: extra fog (more likely at dawn), random gusts
	var morning := hour > 4.0 and hour < 9.5
	if randf() < (0.45 if morning else 0.2):
		_t_fog = maxf(_t_fog, randf_range(0.25, 0.7))
	_t_wind = clampf(randf_range(0.0, 0.35) + (randf_range(0.3, 0.6) if randf() < 0.35 else 0.0) + _t_rain * 0.3, 0.0, 1.0)
	var a := randf() * TAU
	_t_wind_dir = Vector2(cos(a), sin(a))
	_next_change = randf_range(90.0, 240.0)


func update(delta: float, focus: Vector3) -> void:
	hour = fmod(hour + delta / HOUR_SECONDS, 24.0)
	var e := sin((hour - 6.0) / 12.0 * PI)
	daylight = smoothstep(-0.12, 0.3, e)
	night = 1.0 - smoothstep(-0.15, 0.12, e)

	_next_change -= delta
	if _next_change <= 0.0:
		_pick_weather()
	var k := delta / 35.0
	rain = move_toward(rain, _t_rain, k)
	fog = move_toward(fog, _t_fog, k)
	wind = move_toward(wind, _t_wind, k)
	cloud = move_toward(cloud, maxf(_t_cloud, rain), k)
	wind_dir = wind_dir.slerp(_t_wind_dir, 1.0 - exp(-delta * 0.08)).normalized()

	if rain > 0.05:
		wetness = minf(wetness + rain * delta * 0.08, 1.0)
	else:
		wetness = maxf(wetness - delta * (0.003 + 0.012 * daylight * (1.0 - cloud)), 0.0)
	_cloud_offset += wind_dir * (1.5 + wind * 10.0) * delta

	_update_lightning(delta)
	_apply(e, focus)


func _update_lightning(delta: float) -> void:
	if rain > 0.75:
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			_lightning_timer = randf_range(7.0, 22.0)
			_flash_t = 0.45
			lightning_struck.emit()
	if _flash_t > 0.0:
		_flash_t -= delta
		# double flicker
		var t := 0.45 - _flash_t
		_flash = 1.0 if (t < 0.06 or (t > 0.14 and t < 0.24)) else 0.0
	else:
		_flash = 0.0


func _apply(e: float, focus: Vector3) -> void:
	var sun_col := _sample(SUN_COLORS, hour)
	var amb := _sample(AMBIENT, hour)
	var sky := _sample(SKY, hour)
	var overcast := Color(0.5, 0.52, 0.56) * lerpf(0.5, 1.0, daylight)
	amb = amb.lerp(overcast, cloud * 0.45 * daylight)
	var fog_col := Color(0.5, 0.55, 0.62).lerp(Color(0.16, 0.13, 0.26), 1.0 - daylight)

	# Sun by day, moon by night (one shadowed light, crossfaded at the horizon)
	var s: Vector3
	var energy: float
	if e > -0.04:
		var az := (hour - 6.0) / 12.0 * PI
		var el := clampf(e, 0.0, 1.0) * deg_to_rad(62.0) + deg_to_rad(4.0)
		s = Vector3(cos(az) * cos(el), sin(el), 0.45 * cos(el))
		energy = 2.1 * daylight
		sun.light_color = sun_col
	else:
		var maz := fposmod(hour - 18.0, 24.0) / 12.0 * PI
		var mel := deg_to_rad(48.0)
		s = Vector3(cos(maz) * cos(mel), sin(mel), -0.4 * cos(mel))
		energy = 0.45 * (1.0 - daylight)
		sun.light_color = Color(0.55, 0.62, 1.0)
	energy *= clampf(absf(e + 0.04) / 0.08, 0.0, 1.0)
	energy *= 1.0 - cloud * (0.75 if daylight > 0.3 else 0.5)
	sun.light_energy = energy + _flash * 2.5
	sun.shadow_opacity = 1.0 - cloud * 0.55
	sun.global_transform = Transform3D(Basis.looking_at(-s.normalized(), Vector3.UP), Vector3.ZERO)

	env.ambient_light_color = amb
	env.ambient_light_energy = lerpf(0.85, 0.55, daylight) * (1.0 - 0.15 * cloud * daylight) + _flash * 4.0
	env.background_color = sky.lerp(fog_col, fog * 0.7)
	env.fog_light_color = fog_col
	env.fog_density = fog * lerpf(0.003, 0.0015, daylight) + rain * 0.001
	env.glow_intensity = lerpf(0.9, 0.2, daylight)
	env.glow_hdr_threshold = lerpf(0.95, 2.5, daylight)
	env.tonemap_exposure = lerpf(1.0, 0.85, daylight)

	var fog_amount := fog + rain * 0.25
	env.volumetric_fog_enabled = fog_amount > 0.06
	_fog_mat.density = fog * lerpf(0.07, 0.03, daylight) + rain * 0.01
	_fog_mat.albedo = fog_col
	_fog_volume.global_position = Vector3(focus.x, 8.0, focus.z)

	RenderingServer.global_shader_parameter_set("daylight", daylight)
	RenderingServer.global_shader_parameter_set("wetness", wetness)
	RenderingServer.global_shader_parameter_set("cloud_shadow", cloud * daylight * 0.55)
	RenderingServer.global_shader_parameter_set("cloud_offset", _cloud_offset)
	RenderingServer.global_shader_parameter_set("wind", Vector3(wind_dir.x, wind_dir.y, wind))

	# Particles follow the camera focus
	_rain_fx.amount_ratio = rain
	_rain_fx.emitting = rain > 0.02
	_rain_fx.global_position = focus + Vector3(-wind_dir.x * wind * 8.0, 24.0, -wind_dir.y * wind * 8.0)
	var slant := wind * 0.55
	_rain_pm.direction = Vector3(wind_dir.x * slant, -1.0, wind_dir.y * slant).normalized()
	_splash_fx.amount_ratio = rain
	_splash_fx.emitting = rain > 0.05
	_splash_fx.global_position = focus + Vector3(0, 0.15, 0)
	var debris := clampf((wind - 0.35) * 1.6, 0.0, 1.0) * (1.0 - rain * 0.7)
	_debris_fx.amount_ratio = debris
	_debris_fx.emitting = debris > 0.02
	_debris_fx.global_position = focus + Vector3(0, 1.0, 0)
	_debris_pm.direction = Vector3(wind_dir.x, 0.15, wind_dir.y)
	_debris_pm.initial_velocity_min = 3.0 + wind * 5.0
	_debris_pm.initial_velocity_max = 6.0 + wind * 9.0


static func _sample(keys: Array, h: float) -> Color:
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		var ha: float = a[0]
		var hb: float = b[0]
		if h >= ha and h <= hb:
			var ca: Color = a[1]
			var cb: Color = b[1]
			return ca.lerp(cb, (h - ha) / (hb - ha))
	var last: Array = keys[keys.size() - 1]
	return last[1]


# ---------------------------------------------------------------------------
# Particle systems

func _particle_material(color: Color, billboard: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	return m


func _make_rain() -> void:
	_rain_fx = GPUParticles3D.new()
	_rain_fx.amount = 2600
	_rain_fx.lifetime = 0.95
	_rain_fx.local_coords = false
	_rain_fx.emitting = false
	_rain_fx.visibility_aabb = AABB(Vector3(-70, -40, -70), Vector3(140, 60, 140))
	_rain_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_pm = ParticleProcessMaterial.new()
	_rain_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_pm.emission_box_extents = Vector3(50, 1, 40)
	_rain_pm.direction = Vector3(0, -1, 0)
	_rain_pm.spread = 2.0
	_rain_pm.initial_velocity_min = 26.0
	_rain_pm.initial_velocity_max = 32.0
	_rain_pm.gravity = Vector3(0, -9.8, 0)
	_rain_pm.particle_flag_align_y = true
	_rain_fx.process_material = _rain_pm
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 1.2)
	q.material = _particle_material(Color(0.75, 0.82, 1.0, 0.32), false)
	_rain_fx.draw_pass_1 = q
	add_child(_rain_fx)


func _make_splashes() -> void:
	_splash_fx = GPUParticles3D.new()
	_splash_fx.amount = 700
	_splash_fx.lifetime = 0.22
	_splash_fx.local_coords = false
	_splash_fx.emitting = false
	_splash_fx.visibility_aabb = AABB(Vector3(-60, -5, -60), Vector3(120, 10, 120))
	_splash_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45, 0.0, 32)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 50.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	_splash_fx.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.14)
	q.material = _particle_material(Color(0.8, 0.85, 1.0, 0.5), true)
	_splash_fx.draw_pass_1 = q
	add_child(_splash_fx)


func _make_debris() -> void:
	_debris_fx = GPUParticles3D.new()
	_debris_fx.amount = 140
	_debris_fx.lifetime = 4.0
	_debris_fx.local_coords = false
	_debris_fx.emitting = false
	_debris_fx.visibility_aabb = AABB(Vector3(-80, -5, -80), Vector3(160, 20, 160))
	_debris_pm = ParticleProcessMaterial.new()
	_debris_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_debris_pm.emission_box_extents = Vector3(50, 1.2, 40)
	_debris_pm.direction = Vector3(1, 0.15, 0)
	_debris_pm.spread = 25.0
	_debris_pm.initial_velocity_min = 3.0
	_debris_pm.initial_velocity_max = 8.0
	_debris_pm.gravity = Vector3(0, -0.4, 0)
	_debris_pm.angular_velocity_min = -360.0
	_debris_pm.angular_velocity_max = 360.0
	_debris_pm.angle_min = -180.0
	_debris_pm.angle_max = 180.0
	var g := Gradient.new()
	g.set_color(0, Color(0.35, 0.42, 0.18))
	g.set_color(1, Color(0.85, 0.85, 0.8))
	g.add_point(0.5, Color(0.5, 0.33, 0.15))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	_debris_pm.color_initial_ramp = gt
	_debris_fx.process_material = _debris_pm
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.16)
	q.material = _particle_material(Color(1, 1, 1, 0.95), true)
	_debris_fx.draw_pass_1 = q
	add_child(_debris_fx)
