extends RefCounted

## O endereço da TV e a última conferência antes de um link sair do aparelho.
##
## O link vem do `NetworkManager`, que também guarda o código da sala, a
## credencial do lugar e a chave de quem publica. Qualquer um deles num link
## compartilhado daria a mesa a quem só devia olhar; na dúvida, não há link.

const ENV := "PLAYTABLE_TV_BASE"
const DEFAULT_BASE := "https://games.ricasolucoes.com.br"
const MAX_LENGTH := 512
const PORTAL := "/tv"

## Só a origem. HTTP sem cifra vale apenas neste aparelho, para teste.
const ORIGIN := "^(https://[A-Za-z0-9.-]+(:[0-9]{1,5})?|http://(127\\.0\\.0\\.1|localhost)(:[0-9]{1,5})?)$"
const TAIL := "^[/?#][A-Za-z0-9_./~?=&#-]*[A-Za-z0-9_~-][A-Za-z0-9_./~?=&#-]*\\z"
const PRIVATE_FIELD := "(?i)(token|secret|publisher|credential|password|(^|[/?&#])(key|code|room|seat|resume)=)"
## A transmissão tem 32 dígitos hexadecimais; a chave de publicação tem 64.
const LONG_HEX := "[0-9A-Fa-f]{33,}"


static func base() -> String:
	var chosen := OS.get_environment(ENV).strip_edges().trim_suffix("/")
	return chosen if _matches(ORIGIN, chosen) else DEFAULT_BASE


static func portal() -> String:
	return base() + PORTAL


## O link pronto para compartilhar, ou "" quando não é claramente só de
## espectador. `secrets` são os valores que nunca podem aparecer nele.
static func viewer(raw: String, secrets: Array[String] = []) -> String:
	var url := raw.strip_edges()
	if url.begins_with("/"):
		url = base() + url
	if url.length() > MAX_LENGTH or not url.begins_with(portal()):
		return ""
	var tail := url.substr(portal().length()).uri_decode()
	if not _matches(TAIL, tail) or tail.contains("..") or tail.contains("//"):
		return ""
	if _matches(PRIVATE_FIELD, tail) or _matches(LONG_HEX, tail):
		return ""
	var words := _words(tail)
	for secret in secrets:
		var value := secret.strip_edges()
		if value == "":
			continue
		if words.has(value.to_upper()) or (value.length() >= 8 and tail.containsn(value)):
			return ""
	return url


static func _words(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for found in RegEx.create_from_string("[A-Za-z0-9]+").search_all(text):
		out.append(found.get_string().to_upper())
	return out


static func _matches(pattern: String, text: String) -> bool:
	return RegEx.create_from_string(pattern).search(text) != null
