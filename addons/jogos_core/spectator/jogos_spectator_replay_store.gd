class_name JogosSpectatorReplayStore
extends RefCounted

## Pasta local de replays: caminhos, listagem e descarte.
##
## Só enxerga arquivos `<id>.rgreplay`. Cópias que o usuário levou para fora
## desta pasta não são alcançadas.

const FormatScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_format.gd")
const GrantScript := preload("res://addons/jogos_core/spectator/jogos_spectator_replay_grant.gd")

var _directory: String


func _init(directory: String) -> void:
	_directory = directory


func prepare() -> Error:
	return DirAccess.make_dir_recursive_absolute(_directory)


## Vazio se o id for inválido, o que também impede sair da pasta.
func path_for(replay_id: String) -> String:
	if not FormatScript.is_id(replay_id):
		return ""
	return _directory.path_join(replay_id + "." + FormatScript.EXTENSION)


func ids() -> Array[String]:
	var found: Array[String] = []
	if not DirAccess.dir_exists_absolute(_directory):
		return found
	for name: String in DirAccess.get_files_at(_directory):
		if name.get_extension() == FormatScript.EXTENSION \
				and FormatScript.is_id(name.get_basename()):
			found.append(name.get_basename())
	return found


## Só o cabeçalho, sem ler a partida. `{}` se ilegível ou com nome trocado.
func peek(replay_id: String) -> Dictionary:
	var path: String = path_for(replay_id)
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_buffer(
			mini(file.get_length(), FormatScript.MAX_HEADER_BYTES)).get_string_from_utf8()
	var line_end: int = text.find("\n")
	if line_end < 0:
		return {}
	var header: Dictionary = FormatScript.parse_header(text.left(line_end))
	return {} if header.has("error") or header["id"] != replay_id else header


## Candidatos a publicação. Sem o escopo ou fora do prazo, o replay não aparece.
func publishable(now_unix: int) -> Array[String]:
	var allowed: Array[String] = []
	for replay_id: String in ids():
		var header: Dictionary = peek(replay_id)
		if header.is_empty():
			continue
		var grant: GrantScript = GrantScript.new(
				header["id"], header["game"], header["scopes"], header["expires"])
		if grant.allows(FormatScript.SCOPE_PUBLISH, now_unix):
			allowed.append(replay_id)
	return allowed


## Apaga o replay e todos os recortes feitos dele. Repetir é inofensivo. Se algo
## não puder ser apagado, segue com o resto e devolve o primeiro erro.
func discard(replay_id: String) -> Error:
	if not FormatScript.is_id(replay_id):
		return ERR_INVALID_PARAMETER
	var result: Error = OK
	for candidate: String in ids():
		if candidate == replay_id or peek(candidate).get("source", "") == replay_id:
			var error: Error = DirAccess.remove_absolute(path_for(candidate))
			if error != OK and result == OK:
				result = error
	return result


## Apaga os vencidos e devolve quantos saíram. Arquivo ilegível é preservado:
## sem cabeçalho não há como saber o prazo.
func purge_expired(now_unix: int) -> int:
	var removed: int = 0
	for replay_id: String in ids():
		var expires: int = peek(replay_id).get("expires", 0)
		if expires > 0 and now_unix >= expires \
				and DirAccess.remove_absolute(path_for(replay_id)) == OK:
			removed += 1
	return removed
