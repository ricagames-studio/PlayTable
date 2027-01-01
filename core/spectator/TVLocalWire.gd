extends RefCounted

## O contrato da TV na rede local, comum ao anfitrião e à tela.
##
## Tudo é texto. Controle é um JSON com `op`; sem `op`, é o envelope público do
## jogo, igual ao da internet. Depois de `{"op":"base"}` vem um envelope que pode
## começar em qualquer sequência.
##
##   anfitrião: hello{v,nonce}  pending{screen,proof}  ready{status,proof}
##              status{status}  base
##   tela:      pair{v,nonce,proof}  resume{v,nonce,screen,proof}
##              ack{generation,seq}  base  bye
##
## O código nunca viaja: os dois lados provam que o conhecem com HMAC sobre os
## números sorteados na ligação, e dele sai a chave que vale para as voltas. As
## posições vão em claro, como as jogadas da sala local.
##
## Não usa `LanBeacon`: ele carrega o catálogo inteiro, e a tela não precisa.

const Schema := preload("res://addons/jogos_core/spectator/jogos_spectator_schema.gd")

const VERSION := 1
## A sala usa de 47474 a 47481.
const PORT := 47490
const PORT_TRIES := 8
const MAX_CONTROL := 512
const MAX_TEXT := 4096
const LOOPBACK := "127.0.0.1"

## Fechamento definitivo, com o motivo. Outro código é queda, e dá para voltar.
const FINAL := 1008

const WAITING := "waiting"
const LIVE := "live"
const SUSPENDED := "suspended"
const STATUSES: Array[String] = [WAITING, LIVE, SUSPENDED]

## Sem I, O, 0 e 1. São 32 símbolos: cinco bits por letra, sem sobra.
const ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
const CODE_LENGTH := 10


static func new_code() -> String:
	var code := ""
	for value in Crypto.new().generate_random_bytes(CODE_LENGTH):
		code += ALPHABET[value & 31]
	return code


## Aceita minúsculas, espaços e o traço da apresentação. "" quando não serve.
static func clean_code(text: String) -> String:
	var code := text.to_upper().replace(" ", "").replace("-", "")
	if code.length() != CODE_LENGTH:
		return ""
	for letter in code:
		if not ALPHABET.contains(letter):
			return ""
	return code


static func show_code(code: String) -> String:
	return code.insert(CODE_LENGTH >> 1, "-") if code.length() == CODE_LENGTH else ""


static func nonce() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func digest(key: PackedByteArray, label: String, host_nonce: String, screen_nonce: String) -> PackedByteArray:
	var text := "|".join(["playtable-tv", str(VERSION), label, host_nonce, screen_nonce])
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key, text.to_utf8_buffer())


static func proof(key: PackedByteArray, label: String, host_nonce: String, screen_nonce: String) -> String:
	return digest(key, label, host_nonce, screen_nonce).hex_encode()


## Os quatro números que aparecem nos dois aparelhos antes da confirmação.
static func check_number(key: PackedByteArray) -> String:
	return "%04d" % (digest(key, "check", "", "").decode_u32(0) % 10000)


static func same(expected: String, received: String) -> bool:
	return expected.length() == received.length() \
		and Crypto.new().constant_time_compare(expected.to_utf8_buffer(), received.to_utf8_buffer())


static func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


static func text_of(info: Dictionary, key: String) -> String:
	var value: Variant = info.get(key)
	return value if value is String else ""


## Inteiro positivo do protocolo, ou -1.
static func number_of(info: Dictionary, key: String) -> int:
	return Schema.read_int(info.get(key), 1, 2147483647)


static func is_hex(text: String, length: int) -> bool:
	if text.length() != length:
		return false
	for c in text:
		if not c in "0123456789abcdef":
			return false
	return true


# ----------------------------------------------------------------- endereços

## Só IPv4 deste aparelho ou de rede privada: por aqui nada vai à internet.
static func is_local(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if not part.is_valid_int() or part.length() > 3 or int(part) < 0 or int(part) > 255:
			return false
	var first := int(parts[0])
	var second := int(parts[1])
	return first == 127 or first == 10 or (first == 192 and second == 168) \
		or (first == 172 and second >= 16 and second <= 31) or (first == 169 and second == 254)


## "192.168.1.5" ou "192.168.1.5:47491". Vazio quando não é um endereço local.
static func parse_address(text: String) -> Dictionary:
	var parts := text.strip_edges().split(":")
	if parts.size() > 2 or not is_local(parts[0]):
		return {}
	var port := PORT
	if parts.size() == 2:
		if not parts[1].is_valid_int():
			return {}
		port = int(parts[1])
	if port < 1 or port > 65535:
		return {}
	return {"ip": parts[0], "port": port}


## Os endereços deste aparelho que outra tela da casa alcança.
static func local_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for address in IP.get_local_addresses():
		if is_local(address) and not address.begins_with("127."):
			out.append(address)
	return out
