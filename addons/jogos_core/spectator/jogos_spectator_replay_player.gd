class_name JogosSpectatorReplayPlayer
extends RefCounted

## Controle de reprodução: tocar, pausar, velocidade, busca e retomada.
##
## Não emite sinais nem toca no `GameEventBus`: assistir não conta como jogar.
## A tela chama `tick()` a cada quadro e redesenha com `state()` quando ele
## devolver verdadeiro, ou depois de uma busca.
##
##   var archive := JogosSpectatorReplayArchive.new(JogosSpectatorConnectFour.new())
##   if archive.open(path, {"rules": ["1"], "viewer": ["1"], "resources": ["1"]},
##           int(Time.get_unix_time_from_system())) == OK:
##       var player := JogosSpectatorReplayPlayer.new(archive)
##       player.play()
##   # Em _process():
##   if player.tick(Time.get_ticks_msec()):
##       board_view.show_state(player.state())

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const ArchiveScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_archive.gd")

const MIN_SPEED: float = 0.25
const MAX_SPEED: float = 8.0

var _archive: ArchiveScript
var _playing: bool = false
var _speed: float = 1.0
## Fracionária para que velocidade baixa não perca tempo no arredondamento.
var _position: float = 0.0
## Separado da posição: lances no mesmo milissegundo ainda são distintos.
var _index: int = 0
var _last_tick_msec: int = -1


func _init(archive: ArchiveScript) -> void:
	_archive = archive


## Toca de onde parou; no fim, recomeça.
func play() -> Error:
	if not _archive.is_open():
		return ERR_UNAVAILABLE
	if is_at_end():
		seek(0)
	if not _playing:
		_playing = true
		_last_tick_msec = -1
	return OK


func pause() -> void:
	_playing = false
	_last_tick_msec = -1


func set_speed(value: float) -> Error:
	if not is_finite(value) or value < MIN_SPEED or value > MAX_SPEED:
		return ERR_INVALID_PARAMETER
	_speed = value
	return OK


## Avança pelo relógio monotônico. Verdadeiro se o estado exibido mudou. O
## primeiro chamado depois de `play()` só marca o instante de partida.
func tick(now_msec: int) -> bool:
	if not _archive.is_open():
		pause()
		return false
	if not _playing:
		return false
	if _last_tick_msec < 0:
		_last_tick_msec = now_msec
		return false
	# Relógio que volta não rebobina a reprodução.
	if now_msec <= _last_tick_msec:
		return false
	_position += float(now_msec - _last_tick_msec) * _speed
	_last_tick_msec = now_msec
	if _position >= float(_archive.duration()):
		_position = float(_archive.duration())
		pause()
	var before: int = _index
	_index = maxi(_index, _archive.index_at(int(_position)))
	return _index != before


## Vai a um instante, limitado à duração. Mantém tocando ou pausado.
func seek(time_msec: int) -> Error:
	if not _archive.is_open():
		return ERR_UNAVAILABLE
	var target: int = clampi(time_msec, 0, _archive.duration())
	_position = float(target)
	_index = _archive.index_at(target)
	return OK


## Vai a um lance exato.
func seek_to(generation: int, sequence: int) -> Error:
	return _show(_archive.index_of(generation, sequence))


## Anda `amount` estados, para frente ou para trás, e pausa.
func step(amount: int) -> Error:
	if not _archive.is_open():
		return ERR_UNAVAILABLE
	pause()
	return _show(clampi(_index + amount, 0, _archive.count() - 1))


## Ponto de retomada que pode ser salvo como JSON. Vazio se fechado.
func checkpoint() -> Dictionary:
	if not _archive.is_open():
		return {}
	return {
		"id": _archive.id(),
		"generation": _archive.generation_at(_index),
		"seq": _archive.sequence_at(_index),
		"time": position(),
	}


## Volta a um ponto de `checkpoint()`. Recusa ponto de outro replay ou que não
## corresponda ao conteúdo, sem mudar a posição atual.
func restore(point: Dictionary) -> Error:
	if not _archive.is_open():
		return ERR_UNAVAILABLE
	if typeof(point.get("id")) != TYPE_STRING or point["id"] != _archive.id():
		return ERR_INVALID_PARAMETER
	var top: int = 2147483647
	var target: int = _archive.index_of(
			SchemaScript.read_int(point.get("generation"), 1, top),
			SchemaScript.read_int(point.get("seq"), 1, top))
	var time: int = SchemaScript.read_int(
			point.get("time"), 0, FormatScript.MAX_DURATION_MSEC)
	if target < 0 or time < _archive.time_at(target) or time > _archive.duration():
		return ERR_INVALID_PARAMETER
	if target + 1 < _archive.count() and time > _archive.time_at(target + 1):
		return ERR_INVALID_PARAMETER
	_index = target
	_position = float(time)
	return OK


func state() -> Dictionary:
	return _archive.state_at(_index)


func index() -> int:
	return _index


func position() -> int:
	return int(_position)


func speed() -> float:
	return _speed


func is_playing() -> bool:
	return _playing


func is_at_end() -> bool:
	return _archive.is_open() and _index == _archive.count() - 1 \
			and position() >= _archive.duration()


func _show(target: int) -> Error:
	if target < 0:
		return ERR_DOES_NOT_EXIST
	_index = target
	_position = float(_archive.time_at(target))
	return OK
