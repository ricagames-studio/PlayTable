class_name JogosSpectatorReplayArchive
extends RefCounted

## Replay aberto para leitura: valida o arquivo inteiro e indexa os estados.
##
## Cada registro é um estado completo, então todo registro serve de ponto de
## busca: ir direto a um lance dá o mesmo estado que assistir desde o começo.
## Qualquer registro inválido recusa o arquivo. A única tolerância é a última
## linha cortada, própria de gravação interrompida.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")
const ReaderScript := preload("res://addons/jogos_core/spectator/jogos_spectator_reader.gd")
const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const GrantScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_grant.gd")


class Entry:
	extends RefCounted

	var time: int
	var base: bool
	var generation: int
	var sequence: int
	var state: Dictionary


## Motivo da última recusa; `version_rules`, `version_viewer` e
## `version_resources` indicam replay íntegro que este leitor não sabe exibir.
var last_error: String = ""

var _schema: SchemaScript
var _grant: GrantScript = null
var _source: String = ""
var _versions: Dictionary = {}
var _entries: Array[Entry] = []
var _end: String = ""
var _complete: bool = false
var _duration: int = 0


func _init(schema: SchemaScript) -> void:
	_schema = schema


## `supported` lista as versões que este visualizador sabe reproduzir:
## `{"rules": ["1"], "viewer": ["1", "2"], "resources": ["1"]}`.
func open(path: String, supported: Dictionary, now_unix: int) -> Error:
	close()
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _fail("open", FileAccess.get_open_error())
	if file.get_length() > FormatScript.MAX_FILE_BYTES:
		return _fail("size", ERR_INVALID_DATA)
	var text: String = file.get_buffer(file.get_length()).get_string_from_utf8()
	file.close()
	return open_text(text, supported, now_unix)


## O mesmo que `open()`, a partir do conteúdo já lido.
func open_text(text: String, supported: Dictionary, now_unix: int) -> Error:
	close()
	if text.length() > FormatScript.MAX_FILE_BYTES:
		return _fail("size", ERR_INVALID_DATA)
	if text.is_empty():
		return _fail("header", ERR_INVALID_DATA)
	var lines: PackedStringArray = text.split("\n")
	# O que sobra depois da última quebra é linha cortada, ou vazio.
	var tail: String = lines[lines.size() - 1]
	lines.remove_at(lines.size() - 1)
	if lines.is_empty():
		return _fail("header", ERR_INVALID_DATA)
	var error: Error = _read_header(lines[0], supported, now_unix)
	if error != OK:
		return error
	var problem: String = _read_entries(lines)
	if problem.is_empty() and _complete and not tail.is_empty():
		problem = "trailing"
	return OK if problem.is_empty() else _fail(problem, ERR_INVALID_DATA)


## Esquece tudo. O arquivo no disco não é tocado.
func close() -> void:
	last_error = ""
	_grant = null
	_source = ""
	_versions = {}
	_entries.clear()
	_end = ""
	_complete = false
	_duration = 0


## Confere revogação e prazo, fechando se a leitura não for mais permitida.
## Chamar periodicamente enquanto o replay estiver na tela.
func enforce(now_unix: int) -> bool:
	if _grant == null:
		return false
	if _grant.allows(FormatScript.SCOPE_RECORD, now_unix):
		return true
	close()
	last_error = "grant"
	return false


func is_open() -> bool:
	return not _entries.is_empty()


## Falso quando a gravação foi cortada antes da linha final.
func is_complete() -> bool:
	return _complete


## Um de `JogosSpectatorReplayFormat.END_REASONS`.
func end_reason() -> String:
	return _end


## Autorização declarada no arquivo, ou nulo se fechado.
func grant() -> GrantScript:
	return _grant


func id() -> String:
	return "" if _grant == null else _grant.id()


## Id do replay original quando este é um recorte; vazio se não for.
func source() -> String:
	return _source


func versions() -> Dictionary:
	return _versions.duplicate()


func duration() -> int:
	return _duration


func count() -> int:
	return _entries.size()


## Tempo do registro em ms, ou -1 fora da faixa.
func time_at(index: int) -> int:
	return _entries[index].time if _has(index) else -1


func generation_at(index: int) -> int:
	return _entries[index].generation if _has(index) else 0


func sequence_at(index: int) -> int:
	return _entries[index].sequence if _has(index) else 0


## Houve lacuna antes deste registro.
func is_base_at(index: int) -> bool:
	return _has(index) and _entries[index].base


## Cópia do estado público; alterar não afeta o arquivo aberto.
func state_at(index: int) -> Dictionary:
	return _entries[index].state.duplicate(true) if _has(index) else {}


## Último registro com tempo menor ou igual a `time_msec`, ou -1 se fechado.
func index_at(time_msec: int) -> int:
	var low: int = 0
	var high: int = _entries.size()
	while low < high:
		var middle: int = (low + high) >> 1
		if _entries[middle].time <= time_msec:
			low = middle + 1
		else:
			high = middle
	return maxi(low - 1, 0) if is_open() else -1


## Registro exato de um lance, ou -1.
func index_of(generation: int, sequence: int) -> int:
	for index: int in range(_entries.size()):
		if _entries[index].generation == generation and _entries[index].sequence == sequence:
			return index
	return -1


func _read_header(line: String, supported: Dictionary, now_unix: int) -> Error:
	var header: Dictionary = FormatScript.parse_header(line)
	if header.has("error"):
		return _fail(header["error"], ERR_INVALID_DATA)
	if header["game"] != _schema.game_id():
		return _fail("game", ERR_INVALID_DATA)
	var declared: GrantScript = GrantScript.new(
			header["id"], header["game"], header["scopes"], header["expires"])
	if not declared.allows(FormatScript.SCOPE_RECORD, now_unix):
		return _fail("grant", ERR_UNAUTHORIZED)
	for name: String in FormatScript.VERSION_NAMES:
		var known: Variant = supported.get(name)
		if typeof(known) != TYPE_ARRAY or not (known as Array).has(header["versions"][name]):
			return _fail("version_" + name, ERR_UNAVAILABLE)
	_grant = declared
	_source = header["source"]
	_versions = header["versions"]
	return OK


## Devolve o motivo da recusa, ou vazio.
func _read_entries(lines: PackedStringArray) -> String:
	var reader: ReaderScript = ReaderScript.new(_schema)
	for line_index: int in range(1, lines.size()):
		if _complete:
			return "trailing"
		var record: Dictionary = FormatScript.parse_record(lines[line_index])
		var problem: String = _read_footer(lines[line_index], reader) if record.is_empty() \
				else _read_record(record, reader)
		if not problem.is_empty():
			return problem
	if _entries.is_empty():
		return "empty"
	if not _complete:
		_end = FormatScript.END_INTERRUPTED
		_duration = _entries[-1].time
	return ""


func _read_record(record: Dictionary, reader: ReaderScript) -> String:
	if _entries.size() >= FormatScript.MAX_RECORDS:
		return "limit"
	var time: int = record["t"]
	var expected: int = 0 if _entries.is_empty() else _entries[-1].time
	if time < expected or (_entries.is_empty() and time != 0) \
			or time > FormatScript.MAX_DURATION_MSEC:
		return "clock"
	var text: String = record["envelope"]
	var outcome: int = reader.apply_base(text) if record["base"] else reader.receive(text)
	if outcome != ReaderScript.Outcome.APPLIED:
		return "sequence" if reader.last_error.is_empty() else reader.last_error
	var entry: Entry = Entry.new()
	entry.time = time
	entry.base = record["base"]
	entry.generation = reader.generation()
	entry.sequence = reader.sequence()
	entry.state = reader.state()
	_entries.append(entry)
	return ""


func _read_footer(line: String, reader: ReaderScript) -> String:
	var footer: Dictionary = FormatScript.parse_footer(line)
	if footer.is_empty():
		return "record"
	if _entries.is_empty() or footer["count"] != _entries.size() \
			or footer["duration"] < _entries[-1].time \
			or footer["duration"] > FormatScript.MAX_DURATION_MSEC \
			or (footer["end"] == FormatScript.END_FINISHED and not reader.is_finished()):
		return "footer"
	_end = footer["end"]
	_duration = footer["duration"]
	_complete = true
	return ""


func _has(index: int) -> bool:
	return index >= 0 and index < _entries.size()


func _fail(reason: String, error: Error) -> Error:
	close()
	last_error = reason
	return error
