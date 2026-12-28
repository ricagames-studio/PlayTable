extends Node

## Transientes curtos e ressonâncias distintas de resina, borracha e madeira.
## Só o impacto mais forte de cada tipo dispara por quadro.
var sounds: Array[AudioStreamWAV] = []
var players: Array[AudioStreamPlayer] = []
var cursor := 0

func _ready() -> void:
	for params in [[1930., 0.049], [340., 0.093], [163., 0.21], [830., 0.073]]:
		sounds.append(_impact(params[0], params[1]))
	for i in 8:
		var player := AudioStreamPlayer.new()
		add_child(player)
		players.append(player)


func _impact(hz: float, duration: float) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 24000
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := int(wave.mix_rate * duration)
	var bytes := PackedByteArray()
	bytes.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 83
	for i in samples:
		var t := float(i) / wave.mix_rate
		var phase := TAU * hz * t
		var noise := rng.randf_range(-1, 1) * exp(-380.0 * t)
		var pulse := sin(phase) + 0.55 * sin(phase * 1.61) + 0.32 * sin(phase * 3.39)
		var value := (pulse + noise) * exp(-6.2 * t / duration)
		bytes.encode_s16(2 * i, int(value * 10500))
	wave.data = bytes
	return wave


func play(kind: int, strength: float) -> void:
	if strength < 0.055 or not AudioManager.sound_enabled:
		return
	var player := players[cursor]
	cursor = (cursor + 1) % players.size()
	player.stream = sounds[kind]
	player.pitch_scale = 0.94 + minf(strength, 2.0) * 0.065
	player.volume_db = linear_to_db(clampf(sqrt(strength) * 0.60, 0.07, 0.9))
	player.play()
