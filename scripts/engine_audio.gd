extends Node
## Engine sound from real recordings (straight-six loops, pitch-normalised and
## crossfaded by rpm and throttle), plus pre-rendered loops for the turbo, intake,
## tyre squeal, wind, rain and train, and one-shots for the blow-off valve,
## backfire pops and thunder. Everything is sample playback: no per-sample script work.

# Inputs (set every frame by main.gd)
var rpm := 900.0
var throttle := 0.0
var boost := 0.0
var speed := 0.0
var screech := 0.0
var wind_amb := 0.0
var rain_amb := 0.0
var train_amb := 0.0

var _rpm_s := 900.0
var _thr_s := 0.0
var _boost_s := 0.0
var _scr_s := 0.0
var _thunder_delay := 0.0

const LOOPS := [
	["res://audio/r34_low_on.wav", 3000.0],
	["res://audio/r34_high_on.wav", 8130.0],
	["res://audio/r34_mid_off.wav", 4820.0],
]

var _players: Array[AudioStreamPlayer] = []
var _fx := {}
var _bov: AudioStreamPlayer
var _pop: AudioStreamPlayer
var _thunder: AudioStreamPlayer


func _player(path: String, looping: bool, db: float = -80.0) -> AudioStreamPlayer:
	var st := load(path) as AudioStreamWAV
	if st and looping:
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = int(st.get_length() * st.mix_rate) - 1
	var pl := AudioStreamPlayer.new()
	pl.stream = st
	pl.volume_db = db
	add_child(pl)
	if looping:
		pl.play()
	return pl


func _ready() -> void:
	for l in LOOPS:
		_players.append(_player(l[0], true))
	for k in ["turbo", "intake", "screech", "wind", "rain", "train"]:
		_fx[k] = _player("res://audio/sfx_%s.wav" % k, true)
	_bov = _player("res://audio/sfx_bov.wav", false, -9.0)
	_pop = _player("res://audio/sfx_pop.wav", false, -4.0)
	_thunder = _player("res://audio/sfx_thunder.wav", false, -2.0)


func backfire() -> void:
	_pop.pitch_scale = randf_range(0.8, 1.25)
	_pop.play()


func blow_off() -> void:
	_bov.pitch_scale = randf_range(0.92, 1.08)
	_bov.play()


func thunder(delay: float) -> void:
	_thunder_delay = delay


static func _db(amp: float) -> float:
	return linear_to_db(maxf(amp, 0.0001))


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
		_players[i].volume_db = linear_to_db(maxf(float(ws[i]), 0.0001)) + 4.0


func _process(delta: float) -> void:
	var k := 1.0 - exp(-14.0 * delta)
	_rpm_s = lerpf(_rpm_s, rpm, k)
	_thr_s = lerpf(_thr_s, throttle, k)
	_boost_s = lerpf(_boost_s, boost, k)
	_scr_s = lerpf(_scr_s, screech, 1.0 - exp(-10.0 * delta))
	if _thunder_delay > 0.0:
		_thunder_delay -= delta
		if _thunder_delay <= 0.0:
			_thunder.pitch_scale = randf_range(0.8, 1.1)
			_thunder.play()
	_mix_loops()
	var rpm_n := clampf(_rpm_s / 7600.0, 0.0, 1.0)
	var turbo: AudioStreamPlayer = _fx["turbo"]
	turbo.pitch_scale = 0.65 + _boost_s * 0.9
	turbo.volume_db = _db(_boost_s * _boost_s * 0.18) - 15.0
	var intake: AudioStreamPlayer = _fx["intake"]
	intake.pitch_scale = 0.7 + rpm_n * 0.8
	intake.volume_db = _db((0.03 + 0.12 * _thr_s) * rpm_n * 2.0) - 20.0
	var sq: AudioStreamPlayer = _fx["screech"]
	var slide := clampf((_scr_s - 0.3) / 0.7, 0.0, 1.0)
	sq.pitch_scale = 0.9 + slide * 0.35
	sq.volume_db = _db(slide * slide * 0.6) - 10.0
	var wind: AudioStreamPlayer = _fx["wind"]
	wind.volume_db = _db(minf(pow(speed / 60.0, 2.0) * 0.4 + wind_amb * 0.2, 0.7)) - 16.0
	wind.pitch_scale = 0.8 + clampf(speed / 60.0, 0.0, 0.6)
	var rain: AudioStreamPlayer = _fx["rain"]
	rain.volume_db = _db(rain_amb * 0.7) - 6.0
	var train: AudioStreamPlayer = _fx["train"]
	train.volume_db = _db(train_amb * train_amb) - 4.0
