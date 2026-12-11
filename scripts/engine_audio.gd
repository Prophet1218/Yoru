extends AudioStreamPlayer
## Engine sound from real recordings (straight-six loops, pitch-normalised and
## crossfaded by rpm and throttle), plus synthesized turbo whistle, blow-off
## valve, backfire pops, tyre squeal, wind, rain, thunder and train rumble.

const RATE := 24000.0
const PIPE_DELAY := 140 # samples (~5.8 ms exhaust pipe resonance)
const CYL_GAIN := [1.0, 0.86, 0.95, 0.8] # uneven pulses give character

# Inputs (set every frame by main.gd)
var rpm := 900.0
var throttle := 0.0
var boost := 0.0
var speed := 0.0
var screech := 0.0
var wind_amb := 0.0
var rain_amb := 0.0
var train_amb := 0.0

var _pb: AudioStreamGeneratorPlayback
var _pipe := PackedFloat32Array()
var _pipe_i := 0

# smoothed params
var _rpm_s := 900.0
var _thr_s := 0.0
var _boost_s := 0.0
var _scr_s := 0.0

# synth state
var _crank := 0.0
var _cyl := 0
var _env := 0.0
var _r1 := Vector2.ZERO
var _r2 := Vector2.ZERO
var _r3 := Vector2.ZERO
var _ri := Vector2.ZERO
var _rb := Vector2.ZERO
var _rp := Vector2.ZERO
var _lp := 0.0
var _turbo_ph := 0.0
var _sq_ph := 0.0
var _sq_jit := 0.0
var _wind_lp := 0.0
var _wind_lp2 := 0.0
var _rain_lp := 0.0
var _thunder_lp := 0.0
var _thunder_lp2 := 0.0
var _train_lp := 0.0
var _train_ph := 0.0

# one-shot envelopes
var _bov := 0.0
var _pop := 0.0
var _thunder := 0.0
var _thunder_delay := 0.0


const LOOPS := [
	["res://audio/r34_low_on.wav", 3000.0],
	["res://audio/r34_high_on.wav", 8130.0],
	["res://audio/r34_mid_off.wav", 4820.0],
]

var _players: Array[AudioStreamPlayer] = []


func _ready() -> void:
	for l in LOOPS:
		var st := load(l[0]) as AudioStreamWAV
		if st:
			st.loop_mode = AudioStreamWAV.LOOP_FORWARD
			st.loop_begin = 0
			st.loop_end = int(st.get_length() * st.mix_rate) - 1
		var pl := AudioStreamPlayer.new()
		pl.stream = st
		pl.volume_db = -80.0
		add_child(pl)
		pl.play()
		_players.append(pl)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.08
	stream = gen
	volume_db = -3.0
	_pipe.resize(PIPE_DELAY)
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback


func backfire() -> void:
	_pop = 1.0


func blow_off() -> void:
	_bov = 1.0


func thunder(delay: float) -> void:
	_thunder_delay = delay


func _mix_loops() -> void:
	if _players.size() < 3:
		return
	var r := _rpm_s
	var on := clampf(_thr_s * 1.3, 0.0, 1.0)
	var hi := smoothstep(3600.0, 6600.0, r)
	var level := clampf(0.45 + r / 9000.0, 0.45, 1.0)
	var w_low := (1.0 - hi) * (0.35 + 0.65 * on) * level
	var w_high := hi * (0.3 + 0.7 * on) * level
	var w_off := (1.0 - on) * 0.75 * smoothstep(1500.0, 3200.0, r) * level
	var ws := [w_low, w_high, w_off]
	for i in 3:
		var ref: float = LOOPS[i][1]
		_players[i].pitch_scale = clampf(r / ref, 0.25, 3.0)
		_players[i].volume_db = linear_to_db(maxf(float(ws[i]), 0.0001)) + 2.0


## Two-pole resonator coefficients: returns (a1, a2, gain)
static func _reso(freq: float, bandwidth: float) -> Vector3:
	var r := exp(-PI * bandwidth / RATE)
	var a1 := 2.0 * r * cos(TAU * freq / RATE)
	var a2 := -r * r
	var w := TAU * freq / RATE
	var g := (1.0 - r) * sqrt(1.0 - 2.0 * r * cos(2.0 * w) + r * r)
	return Vector3(a1, a2, g)


func _process(delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var k := 1.0 - exp(-14.0 * delta)
	_rpm_s = lerpf(_rpm_s, rpm, k)
	_thr_s = lerpf(_thr_s, throttle, k)
	_boost_s = lerpf(_boost_s, boost, k)
	_scr_s = lerpf(_scr_s, screech, 1.0 - exp(-10.0 * delta))
	if _thunder_delay > 0.0:
		_thunder_delay -= delta
		if _thunder_delay <= 0.0:
			_thunder = 1.0

	_mix_loops()
	var load := _thr_s
	var rpm_n := clampf(_rpm_s / 7600.0, 0.0, 1.0)
	var crank_inc := (_rpm_s / 120.0) / RATE * 4.0 # 4 firing events per 2 revolutions
	var pulse_amp := 0.45 + 0.75 * load
	var env_decay := exp(-1.0 / (0.0022 * RATE))
	var noise_mix := 0.25 + 0.45 * load
	var c1 := _reso(95.0 + rpm_n * 60.0, 55.0)
	var c2 := _reso(320.0 + rpm_n * 120.0, 140.0)
	var c3 := _reso(1100.0 + rpm_n * 500.0, 520.0)
	var g1 := 1.0
	var g2 := 0.6
	var g3 := 0.18 + 0.3 * load
	var ci := _reso(1700.0 + rpm_n * 900.0, 900.0)
	var gi := (0.04 + 0.16 * load) * rpm_n
	var cb := _reso(3200.0, 2400.0)
	var cp := _reso(180.0, 260.0)
	var bright := clampf(0.18 + rpm_n * 0.35 + load * 0.25, 0.1, 0.85)
	var turbo_inc := (2600.0 + _boost_s * 5200.0) / RATE
	var turbo_amp := _boost_s * _boost_s * 0.03
	var scr := _scr_s
	var sq_base := 650.0 + scr * 450.0
	var wind_amp := minf(pow(speed / 55.0, 2.0) * 0.22 + wind_amb * 0.1, 0.35)
	var rain_amp := rain_amb * 0.1
	var bov_decay := exp(-1.0 / (0.16 * RATE))
	var pop_decay := exp(-1.0 / (0.018 * RATE))
	var thunder_decay := exp(-1.0 / (1.6 * RATE))
	var train_amp := train_amb * train_amb * 0.5
	var train_inc := 2.2 / RATE
	var overrun := 1.0 if (load < 0.05 and _rpm_s > 2600.0) else 0.0

	# local copies for speed
	var crank := _crank
	var cyl := _cyl
	var env := _env
	var r1 := _r1
	var r2 := _r2
	var r3 := _r3
	var ri := _ri
	var rb := _rb
	var rp := _rp
	var lp := _lp
	var pipe := _pipe
	var pipe_i := _pipe_i
	var turbo_ph := _turbo_ph
	var sq_ph := _sq_ph
	var sq_jit := _sq_jit
	var wlp := _wind_lp
	var wlp2 := _wind_lp2
	var rlp := _rain_lp
	var tlp := _thunder_lp
	var tlp2 := _thunder_lp2
	var bov := _bov
	var pop := _pop
	var thun := _thunder
	var trl := _train_lp
	var trp := _train_ph

	for i in n:
		var wn := randf() * 2.0 - 1.0
		var out := 0.0
		# --- intake roar
		var yi := ci.z * wn + ci.x * ri.x + ci.y * ri.y
		ri = Vector2(yi, ri.x)
		out += yi * gi
		# --- turbo whistle + blow-off valve
		if turbo_amp > 0.0005:
			turbo_ph += turbo_inc
			if turbo_ph >= 1.0:
				turbo_ph -= 1.0
			out += sin(turbo_ph * TAU) * turbo_amp
		if bov > 0.002:
			var yb := cb.z * wn + cb.x * rb.x + cb.y * rb.y
			rb = Vector2(yb, rb.x)
			out += yb * bov * 0.9
			bov *= bov_decay
		# --- backfire pops
		if pop > 0.002:
			var yp := cp.z * wn + cp.x * rp.x + cp.y * rp.y
			rp = Vector2(yp, rp.x)
			out += (yp * 6.0 + wn * 0.25) * pop
			pop *= pop_decay
		# --- tyre squeal
		if scr > 0.01:
			sq_jit += (wn * 120.0 - sq_jit) * 0.002
			sq_ph += (sq_base + sq_jit) / RATE
			if sq_ph >= 1.0:
				sq_ph -= 1.0
			var tone := sin(sq_ph * TAU) * 0.6 + sin(sq_ph * TAU * 2.01) * 0.2
			out += (tone + wn * 0.25) * scr * 0.16
		# --- wind + rain + thunder
		wlp += (wn - wlp) * 0.02
		wlp2 += (wlp - wlp2) * 0.05
		out += wlp2 * wind_amp * 3.0
		if rain_amp > 0.001:
			rlp += (wn - rlp) * 0.3
			out += (wn - rlp) * rain_amp
		if thun > 0.002:
			tlp += (wn - tlp) * 0.004
			tlp2 += (tlp - tlp2) * 0.01
			out += tlp2 * thun * 9.0
			thun *= thunder_decay
		if train_amp > 0.001:
			trl += (wn - trl) * 0.03
			trp += train_inc
			if trp >= 1.0:
				trp -= 1.0
			var clack := 1.0 + 1.5 * maxf(0.0, 1.0 - fmod(trp * 4.0, 1.0) * 8.0)
			out += trl * train_amp * clack * 2.0
		# soft clip
		out = out / (1.0 + absf(out))
		_pb.push_frame(Vector2(out, out))

	_crank = crank
	_cyl = cyl
	_env = env
	_r1 = r1
	_r2 = r2
	_r3 = r3
	_ri = ri
	_rb = rb
	_rp = rp
	_lp = lp
	_pipe = pipe
	_pipe_i = pipe_i
	_turbo_ph = turbo_ph
	_sq_ph = sq_ph
	_sq_jit = sq_jit
	_wind_lp = wlp
	_wind_lp2 = wlp2
	_rain_lp = rlp
	_thunder_lp = tlp
	_thunder_lp2 = tlp2
	_bov = bov
	_pop = pop
	_thunder = thun
	_train_lp = trl
	_train_ph = trp
