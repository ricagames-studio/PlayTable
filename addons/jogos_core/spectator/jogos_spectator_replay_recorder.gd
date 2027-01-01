class_name JogosSpectatorReplayRecorder
extends RefCounted

## Grava em arquivo local as mensagens públicas de uma transmissão.
##
## Recebe só o texto do envelope, nunca objetos do jogo, e o passa pelo mesmo
## leitor da transmissão antes de escrever. Falha aqui nunca deve parar a
## partida: o jogo pode ignorar os retornos.
##
##   var grant := JogosSpectatorReplayGrant.new(
##           JogosSpectatorReplayFormat.new_id(), JogosSpectatorConnectFour.GAME_ID,
##           ["record"])
##   var store := JogosSpectatorReplayStore.new("user://replays")
##   store.prepare()
##   var recorder := JogosSpectatorReplayRecorder.new(JogosSpectatorConnectFour.new())
##   recorder.start(store.path_for(grant.id()), grant,
##           {"rules": "1", "viewer": "1", "resources": "1"},
##           int(Time.get_unix_time_from_system()))
##   # Para cada texto obtido de `session.poll()`:
##   recorder.record(text, Time.get_ticks_msec())
##   # No fim da partida, ou ao abandoná-la:
##   recorder.finish(Time.get_ticks_msec())

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ProtocolScript := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")
const ReaderScript := preload("res://addons/jogos_core/spectator/jogos_spectator_reader.gd")
const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const GrantScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_grant.gd")
const FileScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_file.gd")

## `FAILED`: a escrita falhou, por exemplo sem espaço. O que já estava gravado
## continua legível como gravação interrompida.
enum Phase { IDLE, RECORDING, ENDED, FAILED, DISCARDED }

## Motivo da última recusa; vazio quando a última operação foi aceita.
var last_error: String = ""

var _schema: SchemaScript
var _protocol: ProtocolScript
var _reader: ReaderScript
var _file: FileScript
var _grant: GrantScript = null
var _phase: Phase = Phase.IDLE
var _max_bytes: int
var _count: int = 0
var _origin_msec: int = 0
var _last_msec: int = 0


## `file` e `max_bytes` são injetáveis para teste e para aparelhos com menos
## espaço; o teto do formato nunca é ultrapassado.
func _init(
		schema: SchemaScript, file: FileScript = null,
		max_bytes: int = FormatScript.MAX_FILE_BYTES) -> void:
	_schema = schema
	_protocol = ProtocolScript.new(schema)
	_reader = ReaderScript.new(schema)
	_file = FileScript.new() if file == null else file
	_max_bytes = mini(max_bytes, FormatScript.MAX_FILE_BYTES)


## Cria o arquivo. Exige autorização de gravação para este jogo. Um gravador
## vale uma gravação; em erro ele segue `IDLE` e nada fica no disco.
func start(path: String, grant: GrantScript, versions: Dictionary, now_unix: int) -> Error:
	last_error = ""
	if _phase != Phase.IDLE:
		return _fail("closed", ERR_UNAVAILABLE)
	if grant == null or grant.game() != _schema.game_id() \
			or not grant.allows(FormatScript.SCOPE_RECORD, now_unix):
		return _fail("grant", ERR_UNAUTHORIZED)
	if not FormatScript.are_versions(versions):
		return _fail("versions", ERR_INVALID_PARAMETER)
	var header: String = FormatScript.header_line(
			grant.id(), "", grant.game(), versions, grant.scopes(), grant.expires())
	if header.is_empty():
		return _fail("header", ERR_INVALID_PARAMETER)
	var error: Error = _file.create(path)
	if error != OK:
		return _fail("open", error)
	error = _file.append_line(header)
	if error != OK:
		_file.discard()
		return _fail("write", error)
	_grant = grant
	_phase = Phase.RECORDING
	return OK


## Mensagem ao vivo. `now_msec` vem de relógio monotônico.
## - `OK`: gravada, ou repetida/antiga e ignorada.
## - `ERR_BUSY`: há lacuna; entregar um estado completo em `record_base()`.
## - `ERR_INVALID_DATA` / `ERR_INVALID_PARAMETER`: recusada; nada foi escrito.
## - `ERR_FILE_CANT_WRITE`: gravação encerrada em `FAILED`.
## - `ERR_UNAVAILABLE`: gravação já encerrada, ou encerrada agora por limite.
func record(text: String, now_msec: int) -> Error:
	return _accept(text, now_msec, false)


## Estado completo, na entrada tardia ou depois de uma lacuna.
func record_base(text: String, now_msec: int) -> Error:
	return _accept(text, now_msec, true)


## Encerra o arquivo. Partida sem resultado fica marcada como interrompida, sem
## inventar vencedor. Idempotente.
func finish(now_msec: int) -> Error:
	last_error = ""
	if _phase == Phase.ENDED:
		return OK
	if _phase != Phase.RECORDING:
		return _fail("closed", ERR_UNAVAILABLE)
	if _grant.is_revoked():
		discard()
		return _fail("grant", ERR_UNAUTHORIZED)
	if _count == 0:
		discard()
		return _fail("empty", ERR_INVALID_DATA)
	_last_msec = maxi(_last_msec, now_msec)
	return _close_with(FormatScript.END_FINISHED if _reader.is_finished()
			else FormatScript.END_INTERRUPTED)


## Apaga a gravação, em qualquer fase. Terminal.
func discard() -> Error:
	var error: Error = _file.discard()
	_reader.clear()
	_phase = Phase.DISCARDED
	return error


func phase() -> Phase:
	return _phase


func count() -> int:
	return _count


func size() -> int:
	return _file.size()


func needs_base() -> bool:
	return _reader.needs_base()


func _accept(text: String, now_msec: int, base: bool) -> Error:
	last_error = ""
	if _phase != Phase.RECORDING:
		return _fail("closed", ERR_UNAVAILABLE)
	if _grant.is_revoked():
		discard()
		return _fail("grant", ERR_UNAUTHORIZED)
	# Conferido antes do leitor: tempo recusado não pode consumir a mensagem.
	if _count > 0 and now_msec < _last_msec:
		return _fail("clock", ERR_INVALID_PARAMETER)
	var outcome: int = _reader.apply_base(text) if base else _reader.receive(text)
	match outcome:
		ReaderScript.Outcome.DUPLICATE:
			return OK
		ReaderScript.Outcome.STALE:
			# Base velha demais não fecha a lacuna; quem chama precisa saber.
			return _fail("base", ERR_BUSY) if _reader.needs_base() else OK
		ReaderScript.Outcome.NEEDS_BASE:
			return _fail("base", ERR_BUSY)
		ReaderScript.Outcome.INVALID:
			return _fail(_reader.last_error, ERR_INVALID_DATA)
	return _write(now_msec, base)


func _write(now_msec: int, base: bool) -> Error:
	if _count == 0:
		_origin_msec = now_msec
		_last_msec = now_msec
	var time: int = now_msec - _origin_msec
	# Reescrito a partir do estado validado, sempre na forma compacta.
	var line: String = FormatScript.record_line(time, base, _protocol.encode_state(
			_reader.generation(), _reader.sequence(), _reader.state()))
	var needed: int = _file.size() + line.to_utf8_buffer().size() + 1
	if _count >= FormatScript.MAX_RECORDS or time > FormatScript.MAX_DURATION_MSEC \
			or needed + FormatScript.RESERVED_BYTES > _max_bytes:
		if _count == 0:
			discard()
		elif _close_with(FormatScript.END_LIMIT) != OK:
			return ERR_FILE_CANT_WRITE
		return _fail("limit", ERR_UNAVAILABLE)
	if _file.append_line(line) != OK:
		return _fail_write()
	_last_msec = now_msec
	_count += 1
	return OK


func _close_with(reason: String) -> Error:
	var duration: int = mini(_last_msec - _origin_msec, FormatScript.MAX_DURATION_MSEC)
	if _file.append_line(FormatScript.footer_line(reason, _count, duration)) != OK:
		return _fail_write()
	_file.close()
	_phase = Phase.ENDED
	return OK


## Não tenta de novo: outra escrita emendaria na linha cortada.
func _fail_write() -> Error:
	_file.close()
	_phase = Phase.FAILED
	return _fail("write", ERR_FILE_CANT_WRITE)


func _fail(reason: String, error: Error) -> Error:
	last_error = reason
	return error
