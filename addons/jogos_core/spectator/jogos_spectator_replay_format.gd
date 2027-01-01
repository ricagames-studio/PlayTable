class_name JogosSpectatorReplayFormat
extends RefCounted

## Formato do arquivo de replay, versão 1. Texto UTF-8, um JSON compacto por
## linha, terminada em `\n`:
##
##   {"format":"ricagames-replay","v":1,"id":..,"source":..,"game":..,
##    "versions":{"rules":..,"viewer":..,"resources":..},"scopes":[..],"expires":0}
##   {"t":0,"base":false,"envelope":{envelope público do protocolo}}
##   {"end":"finished","count":8,"duration":4200}
##
## `t` é o tempo em ms desde o primeiro estado. `base` marca estado completo
## obtido após lacuna ou entrada tardia. Sem a linha `end`, a gravação foi
## interrompida e vale até a última linha inteira.
##
## A leitura exige a forma canônica: linha que o gravador não produziria é
## recusada, então campo extra nunca passa.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")

const FORMAT: String = "ricagames-replay"
const VERSION: int = 1
const VERSION_NAMES: Array[String] = ["rules", "viewer", "resources"]
const EXTENSION: String = "rgreplay"

const SCOPE_RECORD: String = "record"
const SCOPE_CLIP: String = "clip"
const SCOPE_PUBLISH: String = "publish"
const SCOPES: Array[String] = [SCOPE_RECORD, SCOPE_CLIP, SCOPE_PUBLISH]

const END_FINISHED: String = "finished"
const END_INTERRUPTED: String = "interrupted"
const END_LIMIT: String = "limit"
const END_CLIP: String = "clip"
const END_REASONS: Array[String] = [END_FINISHED, END_INTERRUPTED, END_LIMIT, END_CLIP]

const MAX_FILE_BYTES: int = 2097152
const MAX_HEADER_BYTES: int = 1024
## Espaço sempre guardado para a linha final e para o cabeçalho de um recorte.
const RESERVED_BYTES: int = 256
const MAX_RECORDS: int = 2048
## Seis horas.
const MAX_DURATION_MSEC: int = 21600000
## Fim do ano 9999, em segundos Unix.
const MAX_EXPIRES: int = 253402300799

const HEADER_FIELDS: Array[String] = [
	"format", "v", "id", "source", "game", "versions", "scopes", "expires",
]


## Identificador opaco de 128 bits; não deriva de sala, conta nem partida.
static func new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func is_id(value: Variant) -> bool:
	return _matches(value, "\\A[0-9a-f]{32}\\z")


static func is_version(value: Variant) -> bool:
	return _matches(value, "\\A[A-Za-z0-9._+-]{1,32}\\z")


static func is_game(value: Variant) -> bool:
	return _matches(value, "\\A[a-z0-9_-]{1,64}/[a-z0-9_-]{1,64}\\z")


static func are_versions(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	var versions: Dictionary = value
	if versions.size() != VERSION_NAMES.size() or not versions.has_all(VERSION_NAMES):
		return false
	for name: String in VERSION_NAMES:
		if not is_version(versions[name]):
			return false
	return true


## Lista não vazia, sem repetição, só com escopos conhecidos.
static func are_scopes(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY:
		return false
	var scopes: Array = value
	if scopes.is_empty():
		return false
	for index: int in range(scopes.size()):
		if typeof(scopes[index]) != TYPE_STRING or not SCOPES.has(scopes[index]) \
				or scopes.find(scopes[index]) != index:
			return false
	return true


## Monta a linha de cabeçalho, ou vazio se algum campo for inválido.
static func header_line(
		id: String, source: String, game: String, versions: Dictionary,
		scopes: Array[String], expires: int) -> String:
	if not is_id(id) or not (source.is_empty() or is_id(source)) or not is_game(game) \
			or not are_versions(versions) or not are_scopes(scopes) \
			or expires < 0 or expires > MAX_EXPIRES:
		return ""
	var ordered: Dictionary = {}
	for name: String in VERSION_NAMES:
		ordered[name] = versions[name]
	return JSON.stringify({
		"format": FORMAT, "v": VERSION, "id": id, "source": source, "game": game,
		"versions": ordered, "scopes": scopes, "expires": expires,
	}, "", false)


## Devolve os campos normalizados, ou só `{"error": codigo}`.
static func parse_header(line: String) -> Dictionary:
	if line.length() > MAX_HEADER_BYTES:
		return {"error": "header"}
	var parser: JSON = JSON.new()
	if parser.parse(line) != OK or typeof(parser.data) != TYPE_DICTIONARY:
		return {"error": "header"}
	var raw: Dictionary = parser.data
	if typeof(raw.get("format")) != TYPE_STRING or raw["format"] != FORMAT:
		return {"error": "header"}
	# A versão vem antes dos campos: um formato futuro pode ter outros.
	if SchemaScript.read_int(raw.get("v"), VERSION, VERSION) != VERSION:
		return {"error": "format"}
	if raw.size() != HEADER_FIELDS.size() or not raw.has_all(HEADER_FIELDS):
		return {"error": "header"}
	if typeof(raw["id"]) != TYPE_STRING or typeof(raw["source"]) != TYPE_STRING \
			or typeof(raw["game"]) != TYPE_STRING or not are_versions(raw["versions"]) \
			or not are_scopes(raw["scopes"]):
		return {"error": "header"}
	var scopes: Array[String] = []
	scopes.assign(raw["scopes"])
	var expires: int = SchemaScript.read_int(raw["expires"], 0, MAX_EXPIRES)
	if header_line(raw["id"], raw["source"], raw["game"], raw["versions"], scopes, expires) != line:
		return {"error": "header"}
	return {
		"id": raw["id"], "source": raw["source"], "game": raw["game"],
		"versions": raw["versions"], "scopes": scopes, "expires": expires,
	}


static func record_line(time_msec: int, base: bool, envelope_text: String) -> String:
	return "{\"t\":" + str(time_msec) + ",\"base\":" + ("true" if base else "false") \
			+ ",\"envelope\":" + envelope_text + "}"


## Separa tempo, base e texto do envelope. O envelope não é validado aqui: sai
## como texto para o leitor da transmissão aplicar as mesmas regras do ao vivo.
static func parse_record(line: String) -> Dictionary:
	var found: RegExMatch = RegEx.create_from_string(
			"\\A\\{\"t\":(0|[1-9][0-9]{0,7}),\"base\":(true|false),\"envelope\":(\\{.*\\})\\}\\z"
			).search(line)
	if found == null:
		return {}
	return {
		"t": found.get_string(1).to_int(),
		"base": found.get_string(2) == "true",
		"envelope": found.get_string(3),
	}


static func footer_line(reason: String, count: int, duration: int) -> String:
	return JSON.stringify({"end": reason, "count": count, "duration": duration}, "", false)


static func parse_footer(line: String) -> Dictionary:
	var found: RegExMatch = RegEx.create_from_string(
			"\\A\\{\"end\":\"([a-z]+)\",\"count\":([1-9][0-9]{0,3}),\"duration\":(0|[1-9][0-9]{0,7})\\}\\z"
			).search(line)
	if found == null or not END_REASONS.has(found.get_string(1)):
		return {}
	return {
		"end": found.get_string(1),
		"count": found.get_string(2).to_int(),
		"duration": found.get_string(3).to_int(),
	}


static func _matches(value: Variant, pattern: String) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var text: String = value
	return RegEx.create_from_string(pattern).search(text) != null
