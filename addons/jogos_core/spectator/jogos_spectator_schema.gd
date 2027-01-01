class_name JogosSpectatorSchema
extends RefCounted

## Base do esquema público de uma modalidade transmitida (RicaGames TV).
##
## O protocolo comum só conhece versão, jogo, geração e sequência. O resto do
## envelope pertence ao esquema do jogo, que decide quais campos existem. Campo
## fora da lista recusa a mensagem inteira: é o que impede dado privado de
## vazar por engano.
##
## Os códigos de `last_error` são curtos e estáveis para que serviço e leitor
## em outra tecnologia possam comparar o motivo da recusa.

## Motivo da última recusa; vazio quando o último estado foi aceito.
var last_error: String = ""


## Lê inteiro não negativo dentro da faixa, ou -1. Existe porque o JSON da
## engine devolve todo número como float.
static func read_int(value: Variant, minimum: int, maximum: int) -> int:
	var number: int = -1
	if typeof(value) == TYPE_INT:
		number = value
	elif typeof(value) == TYPE_FLOAT:
		var real: float = value
		if not is_finite(real) or absf(real) > float(maximum) or floorf(real) != real:
			return -1
		number = int(real)
	if number < minimum or number > maximum:
		return -1
	return number


## Chave estável da modalidade, como `playtable/quatro_em_linha`.
func game_id() -> String:
	return ""


## Campos públicos do estado, na ordem em que são serializados.
func fields() -> PackedStringArray:
	return PackedStringArray()


## Recebe um estado que já tem exatamente os campos de `fields()`. Devolve uma
## cópia com tipos normalizados, ou `{}` e o motivo em `last_error`.
func normalize_state(_raw: Dictionary) -> Dictionary:
	last_error = "schema"
	return {}


## Diz se `next` é consequência direta de `previous`. Vazio = aceito.
func check_transition(_previous: Dictionary, _next: Dictionary) -> String:
	return "transition"


## Depois de um estado final nada mais é publicado na partida.
func is_terminal(_state: Dictionary) -> bool:
	return false
