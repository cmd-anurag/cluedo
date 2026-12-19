extends Node

const SAMPLE_RATE: int = 22050

var muted: bool = false
var _player: AudioStreamPlayer
var _streams: Dictionary = {}


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.volume_db = -8.0
	add_child(_player)

	_streams["click"] = _make_tone_sequence([{"freq": 680.0, "dur": 0.035, "vol": 0.35}])
	_streams["step"] = _make_tone_sequence([{"freq": 320.0, "dur": 0.04, "vol": 0.30}])
	_streams["dice"] = _make_tone_sequence([
		{"freq": 520.0, "dur": 0.035, "vol": 0.30},
		{"freq": 410.0, "dur": 0.035, "vol": 0.25},
		{"freq": 610.0, "dur": 0.045, "vol": 0.32},
	])
	_streams["door"] = _make_tone_sequence([
		{"freq": 392.0, "dur": 0.08, "vol": 0.35},
		{"freq": 523.25, "dur": 0.14, "vol": 0.38},
	])
	_streams["suggest"] = _make_tone_sequence([
		{"freq": 330.0, "dur": 0.09, "vol": 0.30},
		{"freq": 392.0, "dur": 0.09, "vol": 0.30},
		{"freq": 493.88, "dur": 0.16, "vol": 0.32},
	])
	_streams["disprove"] = _make_tone_sequence([
		{"freq": 587.33, "dur": 0.08, "vol": 0.32},
		{"freq": 880.0, "dur": 0.15, "vol": 0.30},
	])
	_streams["eliminated"] = _make_tone_sequence([
		{"freq": 293.66, "dur": 0.14, "vol": 0.38},
		{"freq": 220.0, "dur": 0.22, "vol": 0.40},
	])
	_streams["win"] = _make_tone_sequence([
		{"freq": 523.25, "dur": 0.10, "vol": 0.35},
		{"freq": 659.25, "dur": 0.10, "vol": 0.35},
		{"freq": 783.99, "dur": 0.10, "vol": 0.35},
		{"freq": 1046.5, "dur": 0.28, "vol": 0.40},
	])


func set_muted(value: bool) -> void:
	muted = value


func toggle_muted() -> bool:
	muted = not muted
	return muted


func play(sfx_name: String) -> void:
	if muted or _player == null or not _streams.has(sfx_name):
		return
	if DisplayServer.get_name() == "headless":
		return
	_player.stream = _streams[sfx_name]
	_player.play()


func _make_tone_sequence(notes: Array) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	for note in notes:
		var freq: float = float(note["freq"])
		var dur: float = float(note["dur"])
		var vol: float = float(note["vol"])
		var sample_count: int = int(SAMPLE_RATE * dur)
		for i in range(sample_count):
			var t: float = float(i) / float(SAMPLE_RATE)
			var env: float = 1.0 - (float(i) / float(maxi(sample_count, 1)))
			# Soft attack over first 10% so tones don't click.
			var attack: float = minf(1.0, float(i) / maxf(1.0, float(sample_count) * 0.1))
			var sample_f: float = sin(TAU * freq * t) * env * attack * vol
			var sample_i: int = clampi(int(sample_f * 32767.0), -32768, 32767)
			pcm.append(sample_i & 0xFF)
			pcm.append((sample_i >> 8) & 0xFF)

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	return stream
