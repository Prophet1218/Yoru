extends CharacterBody3D
## Top-down rear-wheel-drive car physics with a simplified Pacejka tyre model,
## weight transfer, friction circle, wheelspin and handbrake. The car moves on
## the XZ plane; forward is -Z (heading = rotation.y).

signal crashed(impact: float)
signal backfire
signal blow_off
signal shifted

const CarModel := preload("res://scripts/car_model.gd")
const Fx := preload("res://scripts/fx.gd")

const MASS := 1240.0
const INERTIA := 1450.0
const CG_FRONT := 1.30
const CG_REAR := 1.37
const CG_HEIGHT := 0.6
const GRAVITY := 9.81
const MU_FRONT := 1.2
const MU_REAR := 1.24
const TIRE_B := 9.5
const TIRE_C := 1.18
const WHEEL_RADIUS := 0.32
const GEARS := [3.25, 2.10, 1.52, 1.18, 0.95, 0.80]
const REVERSE_RATIO := 3.3
const FINAL_DRIVE := 4.1
const EFFICIENCY := 0.85
const IDLE_RPM := 900.0
const REDLINE := 8000.0
const MAX_STEER := 0.66
const BRAKE_FORCE := 12000.0
const AIR_DRAG := 0.3
const ROLL_RESIST := 260.0
## Engine braking torque (N·m at the crank) when off the throttle
const ENGINE_BRAKE := 110.0
const HANDBRAKE_GRIP := 0.55
const STEER_ASSIST := 0.4
## Body slip angle (rad) beyond which the car is gently turned back (no spin-outs)
const MAX_SLIP := 0.85
## Arcade power multiplier and drift helper
const POWER := 1.6
const DRIFT_HELP := 0.0
## Arcade drift model (tuned in a simulation of this file):
const YAW_K := 3.0 # how strongly the yaw rate follows the steering input
const YAW_MAX := 2.4 # rad/s at full lock
const GRIP_YAW := 11.5 # yaw target limited to what the tyres can hold (m/s^2)
const DRIFT_YAW := 0.8 # extra rotation allowed while drifting
const VEL_ALIGN := 0.6 # rad/s the velocity turns towards the nose while drifting (keeps momentum)
const DRIFT_GRIP_THROTTLE := 0.55 # rear side grip in a drift on full throttle
const DRIFT_GRIP_LIFT := 0.8 # ...and off the throttle
const SUBSTEPS := 4
# Suspension
const SPRING_K := 25000.0
const DAMPER := 2300.0
const SAG := MASS * GRAVITY / 4.0 / SPRING_K
const PITCH_INERTIA := 1900.0
const ROLL_INERTIA := 650.0
const WHEELS := [Vector2(-0.8, -1.3), Vector2(0.8, -1.3), Vector2(-0.8, 1.37), Vector2(0.8, 1.37)]

var skids: Node = null
## Callable(x, z) -> ground height (sidewalks, bumps, ramps)
var height_func: Callable
## Callable(x, z) -> smooth road/terrain height (hills); the car body rides on it
## kinematically, bumps and ramps on top are simulated by the suspension.
var base_func: Callable
var base_y := 0.0
var airborne := false
var grip_scale := 1.0 # lowered on wet roads
var lights_on := true
var wind := Vector3.ZERO

# Inputs (set by main.gd every physics frame)
var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0 # -1 = left, +1 = right
var in_handbrake := false

# State
var heading := 0.0
var vel2 := Vector2.ZERO
var yaw_rate := 0.0
var steer_angle := 0.0
var gear := 1 # 1..6, -1 = reverse
var rpm := IDLE_RPM
var speed := 0.0
var body_slip := 0.0
var throttle_effective := 0.0
var braking := false
var rear_slip := 0.0
var front_slip := 0.0
var wheelspin := false
var boost := 0.0 # turbo boost 0..1
var drift_amount := 0.0 # 0..1, ramps up while the car is sliding
## 0 = Yoru (tyre model + arcade drift layer), 1 = classic (Marco Monster /
## spacejack carphysics2d, MIT licence, adapted)
var physics_mode := 0

var _recent_load := 0.0
var _flame_t := 0.0
var _head_spot: SpotLight3D
var _tail_light: OmniLight3D
var _glow_light: OmniLight3D

var _brake_input := 0.0
var _long_accel := 0.0
var _lat_accel := 0.0
var _shift_timer := 0.0
var _model: CarModel
var _heave := 0.0
var _heave_v := 0.0
var _pitch := 0.0
var _pitch_v := 0.0
var _roll := 0.0
var _roll_v := 0.0
var _ground := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ground_s := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _comp := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _fz := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _smoke: Array[CPUParticles3D] = []
var _sparks: CPUParticles3D
var _wall_n := Vector2.ZERO
var _wall_t := 0.0


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	safe_margin = 0.02

	# A capsule along the car: rotating next to a wall doesn't wedge a corner into it
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.88
	cap.height = 4.5
	shape.shape = cap
	shape.position = Vector3(0, 0.75, 0)
	shape.rotation_degrees = Vector3(90, 0, 0)
	add_child(shape)
	_sparks = _make_sparks()

	_model = CarModel.new()
	add_child(_model)
	if not _model.build_gltf(Color(0.08, 0.3, 0.9)):
		_model.build(Color(0.08, 0.3, 0.9))
	for i in 4:
		_fz[i] = MASS * GRAVITY / 4.0

	_head_spot = SpotLight3D.new()
	_head_spot.position = Vector3(0, 0.75, -2.35)
	_head_spot.rotation_degrees = Vector3(-11.0, 0.0, 0.0)
	_head_spot.spot_angle = 34.0
	_head_spot.spot_range = 34.0
	_head_spot.light_energy = 6.0
	_head_spot.light_color = Color(1.0, 0.95, 0.85)
	_head_spot.shadow_enabled = true
	add_child(_head_spot)

	_tail_light = OmniLight3D.new()
	_tail_light.position = Vector3(0, 0.6, 2.7)
	_tail_light.omni_range = 4.0
	_tail_light.light_color = Color(1.0, 0.1, 0.1)
	_tail_light.light_energy = 0.6
	add_child(_tail_light)

	_glow_light = OmniLight3D.new()
	_glow_light.position = Vector3(0, 0.12, 0)
	_glow_light.omni_range = 4.2
	_glow_light.light_color = Color(0.2, 0.85, 1.0)
	_glow_light.light_energy = 2.0
	add_child(_glow_light)

	_smoke.append(_make_smoke(Vector3(-0.8, 0.25, 1.37)))
	_smoke.append(_make_smoke(Vector3(0.8, 0.25, 1.37)))


func reset_to(pos: Vector3, new_heading: float) -> void:
	heading = new_heading
	drift_amount = 0.0
	base_y = base_func.call(pos.x, pos.z, pos.y) if base_func.is_valid() else 0.0
	global_position = Vector3(pos.x, base_y, pos.z)
	rotation = Vector3(0.0, heading, 0.0)
	vel2 = Vector2.ZERO
	yaw_rate = 0.0
	_heave = 0.0
	_heave_v = 0.0
	_pitch = 0.0
	_pitch_v = 0.0
	_roll = 0.0
	_roll_v = 0.0
	steer_angle = 0.0
	gear = 1
	rpm = IDLE_RPM
	if skids:
		for i in 4:
			skids.mark(i, Vector3.ZERO, false)
	reset_physics_interpolation()


func _pop() -> void:
	_flame_t = 0.07
	_model.show_flame(true)
	backfire.emit()


func rpm_fraction() -> float:
	return clampf(rpm / REDLINE, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	_update_controls(delta)
	_sample_ground(delta)
	var h := delta / SUBSTEPS
	for i in SUBSTEPS:
		_suspension(h)
		_integrate(h)

	var before := vel2
	velocity = Vector3(vel2.x, 0.0, vel2.y)
	move_and_slide()
	vel2 = Vector2(velocity.x, velocity.z)
	position.y = base_y
	rotation = Vector3(0.0, heading, 0.0)
	_wall_t = maxf(_wall_t - delta, 0.0)
	var scraping := false
	var hits := get_slide_collision_count()
	if hits > 0:
		var n := Vector2.ZERO
		var cp := Vector3.ZERO
		for i in hits:
			var c := get_slide_collision(i)
			var cn := c.get_normal()
			n += Vector2(cn.x, cn.z)
			cp = c.get_position()
		if n.length() > 0.01:
			n = n.normalized()
			_wall_n = n
			_wall_t = 0.12
			var vin := before.dot(n) # < 0: moving into the wall
			var vt := before - n * vin
			if vin < -2.5:
				# real impact: lose speed, small bounce, settle the rotation
				var impact := -vin
				vel2 = vt * clampf(1.0 - impact * 0.05, 0.4, 0.95) + n * impact * 0.18
				yaw_rate *= 0.45
				if impact > 3.0:
					crashed.emit(impact)
			else:
				# scraping along: no bounce, friction along the wall
				vel2 = vt.move_toward(Vector2.ZERO, 6.0 * delta)
			if vt.length() > 3.0:
				scraping = true
				_sparks.global_position = cp + Vector3(0, 0.3, 0)
	_sparks.emitting = scraping
	speed = vel2.length()
	_update_effects(delta)


func _update_controls(delta: float) -> void:
	var fwd := Vector2(-sin(heading), -cos(heading))
	var right := Vector2(cos(heading), -sin(heading))
	var v_long := vel2.dot(fwd)
	var v_lat := vel2.dot(right)
	speed = vel2.length()
	body_slip = atan2(v_lat, v_long) if (speed > 2.0 and v_long > 0.5) else 0.0

	# Arcade gearbox: hold brake when stopped = reverse.
	if gear > 0 and in_brake > 0.2 and in_throttle < 0.1 and v_long < 0.8:
		gear = -1
	elif gear < 0 and in_throttle > 0.2 and v_long > -0.8:
		gear = 1
	var throttle := in_throttle
	var brake := in_brake
	if gear < 0:
		throttle = in_brake
		brake = in_throttle
	throttle_effective = throttle
	_brake_input = brake
	braking = brake > 0.05

	# Automatic shifting
	_shift_timer = maxf(_shift_timer - delta, 0.0)
	if gear > 0 and _shift_timer <= 0.0:
		if rpm > 7150.0 and gear < GEARS.size() and not wheelspin:
			gear += 1
			_shift_timer = 0.2
			shifted.emit()
			if throttle > 0.8 and randf() < 0.6:
				_pop()
		elif gear > 1 and rpm < 3200.0:
			var lower: float = GEARS[gear - 2]
			var current: float = GEARS[gear - 1]
			if rpm * lower / current < 6800.0:
				gear -= 1
				_shift_timer = 0.15

	# Turbo: spools with load and rpm, dumps through the blow-off valve on lift
	var boost_target := throttle * clampf((rpm - 2600.0) / 3000.0, 0.0, 1.0)
	if boost_target > boost:
		boost = move_toward(boost, boost_target, delta * 1.1)
	else:
		if boost > 0.55 and throttle < 0.1:
			blow_off.emit()
			boost = 0.0
		boost = move_toward(boost, boost_target, delta * 3.0)
	# Overrun pops after a hard pull
	_recent_load = maxf(_recent_load - delta * 0.7, throttle)
	if throttle < 0.05 and rpm > 3800.0 and _recent_load > 0.5 and randf() < delta * 7.0:
		_pop()

	if absf(body_slip) > 0.22 and speed > 8.0:
		drift_amount = minf(drift_amount + 4.0 * delta, 1.0)
	elif absf(body_slip) < 0.12 or speed < 6.0:
		drift_amount = maxf(drift_amount - 2.0 * delta, 0.0)

	# Steering: less lock at speed + automatic countersteer while sliding.
	var speed_factor := lerpf(1.0, 0.36, clampf(speed / 45.0, 0.0, 1.0))
	if physics_mode == 1:
		# carphysics2d "safe steering": less lock at speed, no assists
		var cl := -in_steer * CLASSIC_MAX_STEER * (1.0 - minf(speed, 250.0) / 280.0)
		steer_angle = move_toward(steer_angle, cl, 4.0 * delta)
		return
	var target := -in_steer * MAX_STEER * speed_factor
	if speed > 3.0 and v_long > 0.0:
		target += clampf(-body_slip, -MAX_STEER, MAX_STEER) * STEER_ASSIST * (1.0 - absf(in_steer) * 0.3)
	target = clampf(target, -MAX_STEER, MAX_STEER)
	steer_angle = move_toward(steer_angle, target, 10.0 * delta)


func _sample_ground(delta: float) -> void:
	var fwd := Vector3(-sin(heading), 0.0, -cos(heading))
	var right := Vector3(cos(heading), 0.0, -sin(heading))
	var rate := (1.5 + speed * 1.2) * delta
	var new_base := base_y
	if base_func.is_valid():
		var bf: float = base_func.call(global_position.x + fwd.x * 1.3, global_position.z + fwd.z * 1.3, base_y)
		var br: float = base_func.call(global_position.x - fwd.x * 1.37, global_position.z - fwd.z * 1.37, base_y)
		new_base = (bf + br) * 0.5
		# Gravity along the slope: climbing slows the car, descending speeds it up.
		var grade := clampf((bf - br) / 2.67, -0.4, 0.4)
		vel2 += Vector2(fwd.x, fwd.z) * (-GRAVITY * grade * delta)
	var shift := new_base - base_y
	base_y = new_base
	for i in 4:
		var w: Vector2 = WHEELS[i]
		var p := global_position + right * w.x - fwd * w.y
		var g := 0.0
		if height_func.is_valid():
			g = height_func.call(p.x, p.z, base_y)
		g -= base_y
		_ground[i] = g
		_ground_s[i] = move_toward(_ground_s[i] - shift, g, rate)


## Spring-damper per wheel; body heave, pitch and roll. Spring forces are the
## tyre loads used by the grip model (so jumps and bumps affect handling).
func _suspension(h: float) -> void:
	var total := 0.0
	var tp := 0.0
	var tr := 0.0
	for i in 4:
		var w: Vector2 = WHEELS[i]
		var mount := _heave + _pitch * (-w.y) + _roll * w.x
		var c := _ground_s[i] - mount
		var cdot := clampf((c - _comp[i]) / h, -2.5, 2.5)
		_comp[i] = c
		var f := 0.0
		if c + SAG > 0.0:
			f = SPRING_K * (c + SAG) + DAMPER * cdot
			if c > 0.16:
				f += SPRING_K * 8.0 * (c - 0.16)
			f = maxf(f, 0.0)
		_fz[i] = f
		total += f
		tp += f * (-w.y)
		tr += f * w.x
	airborne = total < 1.0
	tp += MASS * _long_accel * CG_HEIGHT
	tr += MASS * _lat_accel * CG_HEIGHT
	_heave_v += (total / MASS - GRAVITY) * h
	_heave += _heave_v * h
	_pitch_v += tp / PITCH_INERTIA * h
	_pitch_v -= _pitch_v * 1.5 * h
	_pitch += _pitch_v * h
	_roll_v += tr / ROLL_INERTIA * h
	_roll_v -= _roll_v * 1.5 * h
	_roll += _roll_v * h
	_pitch = clampf(_pitch, -0.5, 0.5)
	_roll = clampf(_roll, -0.5, 0.5)


func _tire(alpha: float) -> float:
	return sin(TIRE_C * atan(TIRE_B * alpha))


func _torque(r: float) -> float:
	if r < 3000.0:
		return lerpf(210.0, 320.0, (r - IDLE_RPM) / (3000.0 - IDLE_RPM))
	if r < 5600.0:
		return lerpf(320.0, 395.0, (r - 3000.0) / 2600.0)
	return lerpf(395.0, 300.0, (r - 5600.0) / (REDLINE - 5600.0))


# --- Classic mode (adapted from spacejack/carphysics2d, MIT) -----------------
const CLASSIC_MAX_STEER := 0.6
const CLASSIC_TIRE_GRIP := 2.0
const CLASSIC_LOCK_GRIP := 0.7
const CLASSIC_WEIGHT_TRANSFER := 0.2
const CLASSIC_CS_FRONT := 5.0
const CLASSIC_CS_REAR := 5.2
const CLASSIC_AIR := 1.6
const CLASSIC_ROLL := 8.0
const CLASSIC_EBRAKE := 12000.0 / 2.5


func _integrate_classic(h: float) -> void:
	var fwd := Vector2(-sin(heading), -cos(heading))
	var right := Vector2(cos(heading), -sin(heading))
	var vx := vel2.dot(fwd)
	var vy := vel2.dot(right)
	var yaw_r := -yaw_rate # positive = turning right (carphysics2d convention)
	var st := -steer_angle
	var wb := CG_FRONT + CG_REAR
	var wf := MASS * (CG_REAR / wb * GRAVITY - CLASSIC_WEIGHT_TRANSFER * _long_accel * CG_HEIGHT / wb)
	var wr := MASS * (CG_FRONT / wb * GRAVITY + CLASSIC_WEIGHT_TRANSFER * _long_accel * CG_HEIGHT / wb)
	if airborne:
		wf = 0.0
		wr = 0.0
	var ysf := CG_FRONT * yaw_r
	var ysr := -CG_REAR * yaw_r
	var slip_f := atan2(vy + ysf, absf(vx)) - signf(vx) * st
	var slip_r := atan2(vy + ysr, absf(vx))
	var eb := 1.0 if in_handbrake else 0.0
	var grip_f := CLASSIC_TIRE_GRIP * grip_scale
	var grip_r := CLASSIC_TIRE_GRIP * grip_scale * (1.0 - eb * (1.0 - CLASSIC_LOCK_GRIP))
	var ff := clampf(-CLASSIC_CS_FRONT * slip_f, -grip_f, grip_f) * wf
	var fr := clampf(-CLASSIC_CS_REAR * slip_r, -grip_r, grip_r) * wr
	# engine + gearbox from the Yoru model (same rpm, sound and shifting)
	var ratio: float = REVERSE_RATIO * FINAL_DRIVE
	if gear > 0:
		var g: float = GEARS[gear - 1]
		ratio = g * FINAL_DRIVE
	rpm = clampf(maxf(absf(vx) / WHEEL_RADIUS * ratio * 60.0 / TAU, IDLE_RPM + throttle_effective * 2600.0 * clampf(1.0 - speed / 7.0, 0.0, 1.0)), IDLE_RPM, REDLINE + 150.0)
	var torque := _torque(rpm) * throttle_effective * (0.72 + 0.28 * boost) * POWER
	if rpm >= REDLINE or _shift_timer > 0.0 or in_handbrake:
		torque = 0.0
	var drive := torque * ratio * EFFICIENCY / WHEEL_RADIUS
	if gear < 0:
		drive = -drive
	if throttle_effective < 0.05 and gear > 0:
		drive -= signf(vx) * ENGINE_BRAKE * 0.6 * ratio * EFFICIENCY / WHEEL_RADIUS * (0.35 + 0.65 * rpm / REDLINE)
	var brk := minf(_brake_input * BRAKE_FORCE + eb * CLASSIC_EBRAKE, BRAKE_FORCE)
	var tx := drive - brk * signf(vx)
	var dx := -CLASSIC_ROLL * vx - CLASSIC_AIR * vx * absf(vx)
	var dy := -CLASSIC_ROLL * vy - CLASSIC_AIR * vy * absf(vy)
	var ax := (dx + tx) / MASS
	var ay := (dy + cos(st) * ff + fr) / MASS
	var accel := fwd * ax + right * ay
	if _wall_t > 0.0:
		var an := accel.dot(_wall_n)
		if an < 0.0:
			accel -= _wall_n * an
	vel2 += accel * h
	var torque_yaw := ff * CG_FRONT - fr * CG_REAR
	var spd := vel2.length()
	if spd < 0.5 and throttle_effective < 0.05:
		vel2 = Vector2.ZERO
		torque_yaw = 0.0
		yaw_r = 0.0
	yaw_r += torque_yaw / (MASS * 1.0) * h
	yaw_rate = -yaw_r
	heading += yaw_rate * h
	var k := 1.0 - exp(-8.0 * h)
	_long_accel = lerpf(_long_accel, ax, k)
	_lat_accel = lerpf(_lat_accel, ay, k)
	wheelspin = absf(drive) > grip_r * wr * 0.95
	rear_slip = clampf((absf(vy + ysr) - 1.6) / 5.0, 0.0, 1.0)
	if in_handbrake and spd > 3.0:
		rear_slip = 1.0
	front_slip = clampf((absf(vy + ysf) - 2.5) / 6.0, 0.0, 1.0)


func _integrate(h: float) -> void:
	if physics_mode == 1:
		_integrate_classic(h)
		return
	var fwd := Vector2(-sin(heading), -cos(heading))
	var right := Vector2(cos(heading), -sin(heading))
	var sa := heading + steer_angle
	var wf := Vector2(-sin(sa), -cos(sa))
	var wr := Vector2(cos(sa), -sin(sa))

	var fz_f := minf(_fz[0] + _fz[1], MASS * GRAVITY * 1.6)
	var fz_r := minf(_fz[2] + _fz[3], MASS * GRAVITY * 1.6)

	# Contact point velocities (v + omega x r)
	var rel_f := fwd * CG_FRONT
	var rel_r := -fwd * CG_REAR
	var vf := vel2 + Vector2(yaw_rate * rel_f.y, -yaw_rate * rel_f.x)
	var vr := vel2 + Vector2(yaw_rate * rel_r.y, -yaw_rate * rel_r.x)
	var vf_long := vf.dot(wf)
	var vf_lat := vf.dot(wr)
	var vr_long := vr.dot(fwd)
	var vr_lat := vr.dot(right)
	var alpha_f := atan2(vf_lat, maxf(absf(vf_long), 3.0))
	var alpha_r := atan2(vr_lat, maxf(absf(vr_long), 3.0))

	# Engine
	var ratio: float = REVERSE_RATIO * FINAL_DRIVE
	if gear > 0:
		var g: float = GEARS[gear - 1]
		ratio = g * FINAL_DRIVE
	var wheel_rpm := absf(vr_long) / WHEEL_RADIUS * ratio * 60.0 / TAU
	if wheelspin or in_handbrake:
		var free_rpm := IDLE_RPM + throttle_effective * (REDLINE - IDLE_RPM)
		rpm = move_toward(rpm, maxf(wheel_rpm, free_rpm), 9000.0 * h)
	else:
		var launch := IDLE_RPM + throttle_effective * 2600.0 * clampf(1.0 - speed / 7.0, 0.0, 1.0)
		rpm = maxf(wheel_rpm, launch)
	rpm = clampf(rpm, IDLE_RPM, REDLINE + 150.0)

	var torque := _torque(rpm) * throttle_effective * (0.72 + 0.28 * boost) * POWER
	if rpm >= REDLINE or _shift_timer > 0.0 or in_handbrake:
		torque = 0.0
	var drive := torque * ratio * EFFICIENCY / WHEEL_RADIUS
	if gear < 0:
		drive = -drive

	var cap_f := MU_FRONT * grip_scale * fz_f
	var cap_r := MU_REAR * grip_scale * fz_r
	var fx_r := drive
	wheelspin = false
	if absf(drive) > cap_r * 0.92:
		wheelspin = true
		fx_r = signf(drive) * cap_r * 0.9

	# Brakes
	var fx_f := -clampf(vf_long * 1.5, -1.0, 1.0) * minf(_brake_input * BRAKE_FORCE * 0.62, cap_f)
	fx_r += -clampf(vr_long * 1.5, -1.0, 1.0) * minf(_brake_input * BRAKE_FORCE * 0.38, cap_r)
	# Engine braking off the throttle: stronger in low gears and at high revs
	if throttle_effective < 0.05 and gear > 0 and not in_handbrake and _shift_timer <= 0.0:
		var eb := ENGINE_BRAKE * (0.35 + 0.65 * rpm / REDLINE) * ratio * EFFICIENCY / WHEEL_RADIUS
		fx_r -= clampf(vr_long * 0.8, -1.0, 1.0) * minf(eb, cap_r * 0.6)
	if in_handbrake:
		# rear wheels locked: full sliding friction
		fx_r = -clampf(vr_long * 2.0, -1.0, 1.0) * cap_r * 0.95

	# Lateral forces limited by the friction circle
	var lat_cap_f := sqrt(maxf(cap_f * cap_f - fx_f * fx_f, 0.0))
	# Rear keeps most of its side grip under power, so a drift can be held on the throttle
	var lat_cap_r := maxf(sqrt(maxf(cap_r * cap_r - fx_r * fx_r, 0.0)), cap_r * 0.66)
	lat_cap_r *= 1.0 + (lerpf(DRIFT_GRIP_LIFT, DRIFT_GRIP_THROTTLE, throttle_effective) - 1.0) * drift_amount
	if in_handbrake:
		lat_cap_r = cap_r * HANDBRAKE_GRIP
	var fy_f := clampf(_tire(alpha_f) * cap_f, -lat_cap_f, lat_cap_f)
	var fy_r := clampf(_tire(alpha_r) * cap_r, -lat_cap_r, lat_cap_r)

	var f_front := wf * fx_f - wr * fy_f
	var f_rear := fwd * fx_r - right * fy_r
	var spd := vel2.length()
	var f_drag := -vel2 * spd * AIR_DRAG
	if spd > 0.05:
		f_drag -= vel2 / spd * minf(ROLL_RESIST, spd * 400.0)

	var accel := (f_front + f_rear + f_drag) / MASS
	# Pushing against a wall: the tyres can't drive the car through it (the engine just revs)
	if _wall_t > 0.0:
		var an := accel.dot(_wall_n)
		if an < 0.0:
			accel -= _wall_n * an
		if fwd.dot(_wall_n) < -0.5 and throttle_effective > 0.2:
			wheelspin = true
			accel -= fwd * maxf(accel.dot(fwd), 0.0) * clampf(-fwd.dot(_wall_n), 0.0, 1.0)
	vel2 += accel * h
	var yaw_torque := (rel_f.y * f_front.x - rel_f.x * f_front.y) + (rel_r.y * f_rear.x - rel_r.x * f_rear.y)
	yaw_rate += yaw_torque / INERTIA * h
	yaw_rate -= yaw_rate * 0.5 * h
	# Arcade yaw control: rotation follows the steering input, within what the tyres can hold
	if spd > 3.0:
		var ymax := minf(YAW_MAX * minf(spd / 10.0, 1.0) * (1.0 - 0.4 * minf(spd / 45.0, 1.0)), GRIP_YAW / maxf(spd, 1.0) * (1.0 + DRIFT_YAW * drift_amount))
		yaw_rate += (-in_steer * ymax - yaw_rate) * minf(YAW_K * h, 1.0)
	# Spin-out guard: past MAX_SLIP the car is turned back towards its direction of travel
	var v_long2 := vel2.dot(fwd)
	if spd > 4.0 and v_long2 > 0.0:
		var bs := atan2(vel2.dot(right), v_long2)
		var excess := absf(bs) - MAX_SLIP
		if excess > 0.0:
			yaw_rate -= signf(bs) * excess * 120.0 * h
			yaw_rate *= 1.0 - minf(excess * 3.0 * h, 0.5)
		elif absf(bs) > 0.2 and throttle_effective > 0.3 and not in_handbrake:
			# Drift helper: throttle holds/extends the slide angle
			yaw_rate += signf(bs) * DRIFT_HELP * throttle_effective * h * clampf(spd / 15.0, 0.0, 1.0)
	heading += yaw_rate * h
	# Drift momentum: the velocity follows the nose a little, so slides keep their speed
	if drift_amount > 0.0 and spd > 5.0 and throttle_effective > 0.2 and not in_handbrake:
		var fwd2 := Vector2(-sin(heading), -cos(heading))
		var dlt := vel2.angle_to(fwd2)
		if absf(dlt) < 1.6:
			var lim := VEL_ALIGN * drift_amount * minf(throttle_effective * 1.5, 1.0) * h
			vel2 = vel2.rotated(clampf(dlt, -lim, lim))

	var k := 1.0 - exp(-8.0 * h)
	_long_accel = lerpf(_long_accel, accel.dot(fwd), k)
	_lat_accel = lerpf(_lat_accel, accel.dot(right), k)

	rear_slip = clampf((absf(vr_lat) - 1.6) / 5.0, 0.0, 1.0)
	if wheelspin:
		rear_slip = maxf(rear_slip, 0.85)
	if in_handbrake and spd > 3.0:
		rear_slip = 1.0
	front_slip = clampf((absf(vf_lat) - 2.5) / 6.0, 0.0, 1.0)


func _update_effects(delta: float) -> void:
	_model.set_steer(steer_angle)
	var wy := PackedFloat32Array()
	for i in 4:
		var w: Vector2 = WHEELS[i]
		var mount := _heave + _pitch * (-w.y) + _roll * w.x
		wy.append(maxf(_ground_s[i], mount - SAG - 0.12) + 0.31)
	# body motion is shown exaggerated for a lively, readable top-down view
	_model.set_suspension(_heave, _pitch * 1.7, _roll * 1.7, wy)
	_model.set_brake(braking or in_handbrake)
	_model.set_headlights(lights_on, delta)
	var lamp := clampf(_model._popup_angle / 1.3, 0.0, 1.0)
	_head_spot.visible = lamp > 0.05
	_head_spot.light_energy = 6.0 * lamp
	_glow_light.visible = lights_on
	_tail_light.light_energy = 2.2 if (braking or in_handbrake) else (0.6 if lights_on else 0.0)
	if _flame_t > 0.0:
		_flame_t -= delta
		_model.show_flame(_flame_t > 0.0)
	for s in _smoke:
		s.gravity = Vector3(wind.x * 3.0, 0.5, wind.z * 3.0)
	var smoking := rear_slip > 0.35 and (speed > 2.0 or wheelspin) and not airborne
	for s in _smoke:
		s.emitting = smoking
	if skids:
		var rear_on := rear_slip > 0.3 and speed > 1.0 and _fz[2] + _fz[3] > 100.0
		var front_on := front_slip > 0.5 and _fz[0] + _fz[1] > 100.0
		skids.mark(0, to_global(Vector3(-0.8, 0, 1.37)), rear_on)
		skids.mark(1, to_global(Vector3(0.8, 0, 1.37)), rear_on)
		skids.mark(2, to_global(Vector3(-0.8, 0, -1.3)), front_on)
		skids.mark(3, to_global(Vector3(0.8, 0, -1.3)), front_on)


func _make_sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.35
	p.local_coords = false
	p.emitting = false
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(3.0, 1.6, 0.4)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	q.material = m
	p.mesh = q
	p.direction = Vector3(0, 1, 0)
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, -12, 0)
	p.top_level = true
	add_child(p)
	return p


func _make_smoke(pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 40
	p.lifetime = 1.4
	p.local_coords = false
	p.emitting = false
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Fx.radial_texture()
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = m
	p.mesh = q
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.6
	p.gravity = Vector3(0, 0.5, 0)
	p.damping_min = 0.5
	p.damping_max = 1.0
	p.scale_amount_min = 1.6
	p.scale_amount_max = 2.6
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35))
	curve.add_point(Vector2(1.0, 1.0))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(0.85, 0.8, 0.95, 0.5))
	grad.set_color(1, Color(0.6, 0.55, 0.75, 0.0))
	p.color_ramp = grad
	add_child(p)
	return p
