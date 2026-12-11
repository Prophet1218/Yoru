extends AudioStreamPlayer
## Procedural 4-cylinder engine + tyre screech, synthesized in real time.

const RATE := 22050.0

var rpm := 900.0
var throttle := 0.0
var screech := 0.0

var _pb: AudioStreamGeneratorPlayback
var _phase := 0.0
var _sub := 0.0
var _sq := 0.0
var _lp := 0.0
var _nz := 0.0
var _rpm_s := 900.0
var _thr_s := 0.0
var _scr_s := 0.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.1
	stream = gen
	volume_db = -4.0
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback


func _process(delta: float) -> void:
	if _pb == null:
		return
	var n := _pb.get_frames_available()
	if n <= 0:
		return
	var k := 1.0 - exp(-12.0 * delta)
	_rpm_s = lerpf(_rpm_s, rpm, k)
	_thr_s = lerpf(_thr_s, throttle, k)
	_scr_s = lerpf(_scr_s, screech, 1.0 - exp(-10.0 * delta))

	var inc := (_rpm_s / 30.0) / RATE # firing frequency of a 4-cylinder 4-stroke
	var amp := 0.16 + 0.2 * _thr_s
	var cut := clampf(0.12 + _rpm_s / 12000.0 + _thr_s * 0.15, 0.1, 0.9)
	var sub_amp := 0.25 + 0.25 * _thr_s
	var noise_amp := 0.12 * _thr_s
	var scr_amp := _scr_s * 0.18
	for i in n:
		_phase += inc
		if _phase >= 1.0:
			_phase -= 1.0
		_sub += inc * 0.5
		if _sub >= 1.0:
			_sub -= 1.0
		var s := (_phase * 2.0 - 1.0) * 0.5 + sin(_phase * TAU * 2.0) * 0.22 + sin(_sub * TAU) * sub_amp
		s += (randf() - 0.5) * noise_amp
		_lp += (s - _lp) * cut
		var out := _lp * amp
		if scr_amp > 0.002:
			_sq += (880.0 + randf() * 120.0) / RATE
			if _sq >= 1.0:
				_sq -= 1.0
			_nz += ((randf() - 0.5) - _nz) * 0.45
			out += (sin(_sq * TAU) * 0.55 + _nz * 0.9) * scr_amp
		_pb.push_frame(Vector2(out, out))
