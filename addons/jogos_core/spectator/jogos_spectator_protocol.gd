class_name JogosSpectatorProtocol
extends RefCounted

## Envelope comum da transmissão, versão 1: valida, codifica e decodifica.
##
## Não conhece rede nem regras. A modalidade entra por injeção de um
## `JogosSpectatorSchema`. A recusa é sempre da mensagem inteira.

const SchemaScript := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")

const VERSION: int = 1
const MAX_COUNTER: int = 2147483647
const MAX_BYTES: int = 4096
## 10 Hz.
const MIN_INTERVAL_MSEC: int = 100
const MAX_HISTORY: int = 128
const MAX_PENDING: int = 32
const COMMON_FIELDS: Array[String] = ["v", "game", "generation", "seq"]

## Motivo da última recusa; vazio quando a última operação foi aceita.
var last_error: String = ""

var _schema: SchemaScript
var _strings: RegEx = RegEx.create_from_string("\"[^\"]*\"")
var _loose_number: RegEx = RegEx.create_from_string("[0-9][.eE]")


func _init(schema: SchemaScript) -> void:
	_schema = schema


## Aceita só os campos do esquema, sem faltas nem sobras. `{}` = recusado.
func normalize_state(raw: Dictionary) -> Dictionary:
	last_error = ""
	var names: PackedStringArray = _schema.fields()
	if raw.size() != names.size() or not raw.has_all(Array(names)):
		return _reject("fields")
	var state: Dictionary = _schema.normalize_state(raw)
	if state.is_empty():
		return _reject(_schema.last_error)
	return state


## Valida um envelope já lido e devolve cópia normalizada. `{}` = recusado.
func normalize(raw: Variant) -> Dictionary:
	last_error = ""
	if typeof(raw) != TYPE_DICTIONARY:
		return _reject("fields")
	var source: Dictionary = raw
	# A versão vem antes dos campos: outra versão pode ter outro formato.
	if source.has("v") and SchemaScript.read_int(source["v"], VERSION, VERSION) != VERSION:
		return _reject("version")
	var names: PackedStringArray = _schema.fields()
	if source.size() != COMMON_FIELDS.size() + names.size() \
			or not source.has_all(COMMON_FIELDS) or not source.has_all(Array(names)):
		return _reject("fields")
	if typeof(source["game"]) != TYPE_STRING or source["game"] != _schema.game_id():
		return _reject("game")
	var generation: int = SchemaScript.read_int(source["generation"], 1, MAX_COUNTER)
	if generation < 0:
		return _reject("generation")
	var sequence: int = SchemaScript.read_int(source["seq"], 1, MAX_COUNTER)
	if sequence < 0:
		return _reject("seq")
	var state: Dictionary = normalize_state(_pick(source, names))
	if state.is_empty():
		return {}
	return _assemble(generation, sequence, state)


## Codifica um estado como mensagem publicável. Vazio = recusado.
func encode_state(generation: int, sequence: int, state: Dictionary) -> String:
	var clean: Dictionary = normalize_state(state)
	if clean.is_empty():
		return ""
	return encode(_assemble(generation, sequence, clean))


## Codifica um envelope completo em JSON compacto. Vazio = recusado.
func encode(envelope: Dictionary) -> String:
	var clean: Dictionary = normalize(envelope)
	if clean.is_empty():
		return ""
	var text: String = JSON.stringify(clean, "", false)
	if text.to_utf8_buffer().size() > MAX_BYTES:
		last_error = "size"
		return ""
	return text


## Lê uma mensagem recebida. `{}` = recusada, com motivo em `last_error`.
func decode(text: String) -> Dictionary:
	last_error = ""
	if text.length() > MAX_BYTES or text.to_utf8_buffer().size() > MAX_BYTES:
		return _reject("size")
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK:
		return _reject("json")
	var envelope: Dictionary = normalize(parser.data)
	if envelope.is_empty():
		return {}
	if not _is_strict_text(text, envelope):
		return _reject("encoding")
	return envelope


## Só a parte da modalidade, sem versão, jogo, geração e sequência.
func state_of(envelope: Dictionary) -> Dictionary:
	return _pick(envelope, _schema.fields()).duplicate(true)


## O leitor JSON da engine tolera chave repetida, vírgula sobrando e `1.0`
## onde se espera inteiro; um leitor estrito em outra tecnologia recusa. Como a
## forma compacta é a menor possível, qualquer sobra aparece no comprimento.
## Notação com ponto ou expoente é vetada à parte por poder encurtar o número.
func _is_strict_text(text: String, envelope: Dictionary) -> bool:
	# `\/` é o único escape aceito: codificadores comuns o emitem por padrão.
	var plain: String = text.replace("\\/", "/")
	if plain.contains("\\"):
		return false
	var structure: String = _strings.sub(plain, "", true)
	var string_length: int = plain.length() - structure.length()
	for blank: String in [" ", "\t", "\n", "\r"]:
		structure = structure.replace(blank, "")
	if _loose_number.search(structure) != null:
		return false
	var compact: String = JSON.stringify(envelope, "", false)
	return string_length + structure.length() == compact.length()


func _assemble(generation: int, sequence: int, state: Dictionary) -> Dictionary:
	var envelope: Dictionary = {
		"v": VERSION,
		"game": _schema.game_id(),
		"generation": generation,
		"seq": sequence,
	}
	for name: String in _schema.fields():
		envelope[name] = state[name]
	return envelope


func _pick(source: Dictionary, names: PackedStringArray) -> Dictionary:
	var picked: Dictionary = {}
	for name: String in names:
		picked[name] = source[name]
	return picked


func _reject(reason: String) -> Dictionary:
	last_error = reason
	return {}
