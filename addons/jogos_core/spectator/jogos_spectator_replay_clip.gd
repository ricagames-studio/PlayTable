class_name JogosSpectatorReplayClip
extends RefCounted

## Extrai um trecho autorizado para um replay novo e independente.
##
## O recorte tem id próprio, aponta para o original (para ser apagado junto) e
## herda versões e prazo. Não herda a permissão de recortar.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ProtocolScript := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")
const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const GrantScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_grant.gd")
const ArchiveScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_archive.gd")
const FileScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_file.gd")

var last_error: String = ""

var _protocol: ProtocolScript
var _file: FileScript


## Um objeto por recorte. `file` é injetável para teste.
func _init(schema: SchemaScript, file: FileScript = null) -> void:
	_protocol = ProtocolScript.new(schema)
	_file = FileScript.new() if file == null else file


## Grava em `path` o trecho entre `from_msec` e `to_msec`, inclusive. Começa com
## o estado que estava na tela em `from_msec`. Em erro, nada fica no disco.
func save(
		archive: ArchiveScript, path: String, clip_id: String,
		from_msec: int, to_msec: int, now_unix: int) -> Error:
	last_error = ""
	var grant: GrantScript = archive.grant()
	if grant == null or not grant.allows_clip(now_unix):
		return _fail("grant", ERR_UNAUTHORIZED)
	if from_msec < 0 or to_msec <= from_msec or to_msec > archive.duration():
		return _fail("range", ERR_INVALID_PARAMETER)
	var origin: String = archive.id() if archive.source().is_empty() else archive.source()
	var header: String = FormatScript.header_line(
			clip_id, origin, grant.game(), archive.versions(),
			[FormatScript.SCOPE_RECORD, FormatScript.SCOPE_PUBLISH], grant.expires())
	if header.is_empty() or clip_id == archive.id() or clip_id == origin:
		return _fail("id", ERR_INVALID_PARAMETER)
	var lines: Array[String] = [header]
	lines.append_array(_records(archive, from_msec, to_msec))
	lines.append(FormatScript.footer_line(
			FormatScript.END_CLIP, lines.size() - 1, to_msec - from_msec))
	return _store(path, lines)


## Renumera a partir de geração 1 e seq 1, para o recorte ser válido sozinho.
## Onde havia lacuna começa outra geração, pois a continuidade não existe.
func _records(archive: ArchiveScript, from_msec: int, to_msec: int) -> Array[String]:
	var lines: Array[String] = []
	var first: int = archive.index_at(from_msec)
	var generation: int = 1
	var sequence: int = 0
	for index: int in range(first, archive.index_at(to_msec) + 1):
		if index > first and (archive.is_base_at(index)
				or archive.generation_at(index) != archive.generation_at(index - 1)):
			generation += 1
			sequence = 0
		sequence += 1
		lines.append(FormatScript.record_line(
				maxi(archive.time_at(index) - from_msec, 0), false,
				_protocol.encode_state(generation, sequence, archive.state_at(index))))
	return lines


func _store(path: String, lines: Array[String]) -> Error:
	var error: Error = _file.create(path)
	if error != OK:
		return _fail("open", error)
	for line: String in lines:
		error = _file.append_line(line)
		if error != OK:
			_file.discard()
			return _fail("write", error)
	_file.close()
	return OK


func _fail(reason: String, error: Error) -> Error:
	last_error = reason
	return error
