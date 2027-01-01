extends RefCounted

## A gravação da partida em curso, só contra a IA e só depois do sim.
##
## O jogo entrega cada posição confirmada em `observe()`. Sem autorização fica na
## memória apenas a última, para a gravação poder começar no meio da partida, e
## nada vai ao disco. Tabuleiro vazio é partida nova: encerra a gravação anterior
## e o sim dela. Mesa em rede ou de duas pessoas nunca é aceita.
##
## Nenhuma falha daqui chega ao jogo.

signal changed

const Library := preload("res://core/spectator/TVReplayLibrary.gd")
const Grant := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_grant.gd")
const Recorder := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_recorder.gd")

enum Phase { NONE, READY, RECORDING, SAVED, FAILED }

const GAME := "quatro_em_linha"
const PLAYING := "playing"
## Uma posição só não é uma partida para rever.
const MIN_STATES := 2

var phase: Phase = Phase.NONE

var _library: Library
var _protocol := Library.Protocol.new(Library.Schema.new())
var _recorder: Recorder = null
var _table: Node = null
var _state := {}
var _sequence := 0
## Instante do último lance: o tempo parado antes de sair não entra na duração.
var _last := 0


func _init(library: Library) -> void:
	_library = library


## Quatro em Linha contra a IA, fora da rede. Na dúvida, não.
static func is_solo(table: Node) -> bool:
	if not is_instance_valid(table) or str(table.get("game_id")) != GAME:
		return false
	if not _flag(table, "vs_ai", true) or not _flag(table, "em_rede", false):
		return false
	return not (table.has_method("net_active") and table.call("net_active"))


## `state` é `{board, turn, result}` depois de a regra aceitar o lance.
func observe(table: Node, state: Dictionary) -> void:
	if not is_solo(table):
		leave()
		return
	_follow(table)
	var clean := _protocol.normalize_state(state)
	if clean.is_empty():
		var was_recording := phase == Phase.RECORDING
		_close()
		_state = {}
		_set_phase(Phase.FAILED if was_recording else Phase.NONE)
		return
	_state = clean
	if Library.moves_of(clean) == 0:
		_close()
		_set_phase(Phase.READY)
	elif phase == Phase.RECORDING:
		_write()
	elif phase == Phase.NONE:
		_set_phase(Phase.READY)


func can_allow() -> bool:
	return phase == Phase.READY and _state.get("result", "") == PLAYING \
		and is_solo(_table) and not _flag(_table, "game_over", true)


## O sim da pessoa para esta partida, com um dos prazos oferecidos.
func allow(days: int) -> Error:
	if not can_allow():
		return ERR_UNAVAILABLE
	if not Library.DAYS.has(days):
		return ERR_INVALID_PARAMETER
	if _library.is_full():
		return ERR_OUT_OF_MEMORY
	var error := _library.prepare()
	if error != OK:
		return error
	var id := Library.Format.new_id()
	var now := _library.now()
	# Só gravar: sem os escopos de recorte e publicação.
	var scopes: Array[String] = [Library.Format.SCOPE_RECORD]
	var grant := Grant.new(id, Library.Schema.GAME_ID, scopes, now + days * Library.DAY_SECONDS)
	var recorder := Recorder.new(Library.Schema.new())
	error = recorder.start(_library.path_for(id), grant, Library.VERSIONS, now)
	if error != OK:
		return error
	_recorder = recorder
	_library.busy = id
	_sequence = 0
	_set_phase(Phase.RECORDING)
	_write()
	return OK if phase == Phase.RECORDING else ERR_FILE_CANT_WRITE


## Para a pedido da pessoa. Gravação sem nenhum lance não é guardada.
func stop(keep: bool) -> void:
	if phase != Phase.RECORDING:
		return
	var kept := _close(keep)
	_set_phase(Phase.SAVED if kept else Phase.READY)


## A mesa saiu da tela ou deixou de ser contra a IA.
func leave() -> void:
	_close()
	_follow(null)
	_state = {}
	_set_phase(Phase.NONE)


func _write() -> void:
	_sequence += 1
	var now: int = _library.ticks.call()
	var text := _protocol.encode_state(1, _sequence, _state)
	if text == "" or _recorder.record(text, now) != OK:
		_close()
		_set_phase(Phase.FAILED)
		return
	_last = now
	if _state.result != PLAYING:
		_set_phase(Phase.SAVED if _close() else Phase.FAILED)


## Encerra o arquivo aberto. Verdadeiro se ficou completo no disco.
func _close(keep := true) -> bool:
	if _recorder == null:
		return false
	var kept := false
	if keep and _recorder.count() >= MIN_STATES:
		kept = _recorder.finish(_last) == OK
	else:
		_recorder.discard()
	_recorder = null
	_library.busy = ""
	return kept


func _follow(table: Node) -> void:
	if table == _table:
		return
	if is_instance_valid(_table) and _table.tree_exiting.is_connected(leave):
		_table.tree_exiting.disconnect(leave)
	_close()
	_state = {}
	_table = table
	if table != null:
		table.tree_exiting.connect(leave)
		_set_phase(Phase.NONE)


func _set_phase(next: Phase) -> void:
	if next != phase:
		phase = next
		changed.emit()


static func _flag(table: Node, property: String, wanted: bool) -> bool:
	var value: Variant = table.get(property)
	return value is bool and value == wanted
