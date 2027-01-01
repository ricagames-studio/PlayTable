extends RefCounted

## As gravações deste aparelho: listar, abrir, excluir e apagar as vencidas.
##
## A lista lê só o cabeçalho e o fim de cada arquivo. A validação completa, lance
## a lance, acontece em `open()`, antes de qualquer posição aparecer.

const Schema := preload("res://addons/jogos_core/spectator/jogos_spectator_connect_four.gd")
const Protocol := preload("res://addons/jogos_core/spectator/jogos_spectator_protocol.gd")
const Format := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const Store := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_store.gd")
const Archive := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_archive.gd")

const DIRECTORY := "user://tv_replays"
const LIMIT := 50
## Prazos oferecidos. Não há gravação sem prazo.
const DAYS: Array[int] = [7, 30]
const DAY_SECONDS := 86400
const VERSIONS := {"rules": "1", "viewer": "1", "resources": "1"}
const SUPPORTED := {"rules": ["1"], "viewer": ["1"], "resources": ["1"]}
## Cabem com folga a linha final, o último lance e uma linha cortada.
const TAIL_BYTES := 2048

## Trocáveis pela suíte: segundos Unix e milissegundos monotônicos.
var clock: Callable = func() -> int: return int(Time.get_unix_time_from_system())
var ticks: Callable = func() -> int: return Time.get_ticks_msec()

## Motivo da última recusa de `open()`.
var last_error := ""
## O id em gravação, que ainda não aparece na lista.
var busy := ""
## Onde a pessoa parou em cada gravação, enquanto o aplicativo está aberto.
var points := {}

var _store: Store


func _init(directory := DIRECTORY) -> void:
	_store = Store.new(directory)


func now() -> int:
	return clock.call()


func prepare() -> Error:
	return _store.prepare()


func path_for(id: String) -> String:
	return _store.path_for(id)


func is_full() -> bool:
	return _store.ids().size() >= LIMIT


func purge() -> int:
	return _store.purge_expired(now())


## Da mais nova para a mais antiga: `id`, `saved`, `expires`, `moves`, `result`,
## `finished` e `problem`, que é vazio quando a gravação parece legível.
func items() -> Array[Dictionary]:
	purge()
	var out: Array[Dictionary] = []
	for id in _store.ids():
		if id != busy:
			out.append(_summary(id))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.saved > b.saved)
	return out


## A gravação inteira conferida, ou nulo com o motivo em `last_error`.
func open(id: String) -> Archive:
	last_error = ""
	var path := path_for(id)
	if path == "" or id == busy:
		last_error = "open"
		return null
	var archive := Archive.new(Schema.new())
	if archive.open(path, SUPPORTED, now()) != OK:
		last_error = archive.last_error
		return null
	if archive.id() != id:
		last_error = "id"
		return null
	return archive


func remove(id: String) -> Error:
	if id == busy:
		return ERR_BUSY
	points.erase(id)
	return _store.discard(id)


## Quantas fichas há na posição, que é o número do lance.
static func moves_of(state: Dictionary) -> int:
	var board: Array = state.get("board", [])
	return board.size() - board.count(0)


func _summary(id: String) -> Dictionary:
	var path := path_for(id)
	var out := {"id": id, "saved": FileAccess.get_modified_time(path), "expires": 0,
		"moves": 0, "result": "", "finished": false, "problem": "damaged"}
	var header := _store.peek(id)
	if header.is_empty() or header.game != Schema.GAME_ID:
		return out
	out.expires = header.expires
	if out.expires > 0 and now() >= out.expires:
		out.problem = "grant"
		return out
	var lines := _last_lines(path)
	if lines.is_empty():
		return out
	var footer := Format.parse_footer(lines[-1])
	if not footer.is_empty():
		lines.remove_at(lines.size() - 1)
	var record := Format.parse_record(lines[-1]) if not lines.is_empty() else {}
	if record.is_empty():
		return out
	var state := Protocol.new(Schema.new()).decode(record.envelope)
	if state.is_empty():
		return out
	out.moves = moves_of(state)
	out.result = state.result
	out.finished = footer.get("end", "") == Format.END_FINISHED
	out.problem = ""
	return out


## As linhas inteiras do fim do arquivo. A que ficou cortada não entra.
func _last_lines(path: String) -> PackedStringArray:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedStringArray()
	file.seek(maxi(0, file.get_length() - TAIL_BYTES))
	var lines := file.get_buffer(TAIL_BYTES).get_string_from_ascii().split("\n")
	lines.remove_at(lines.size() - 1)
	return lines
