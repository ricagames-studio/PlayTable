extends Node

## Campeonatos: catálogo, inscrição, presença, confronto e mesa oficial.
##
## O RicaGames é o dono do estado (`/api/v1/championships`). Aqui fica só a
## última resposta de cada consulta e a diferença entre o relógio do servidor e
## o deste aparelho. Não é autoload: a tela cria o serviço.
##
## A conta é a do `FriendsService`. Um 401 daqui não apaga nada; quem decide se
## a conta ainda existe é o dono dela.

signal changed
signal failed(reason_key: String)

const WIRE := preload("res://core/net/RoomWire.gd")
const API_BASE := "https://games.ricasolucoes.com.br/api/v1/championships"
const SITE := "https://games.ricasolucoes.com.br/campeonatos/"
const TIMEOUT := 10.0
const STATES := ["abertos", "andamento", "encerrados"]

const ERRORS := {
	"conta_necessaria": "CHAMP_ERR_ACCOUNT",
	"sem_permissao": "CHAMP_ERR_FORBIDDEN",
	"mesa_indisponivel": "CHAMP_ERR_TABLE",
	"partida_encerrada": "CHAMP_ERR_GAME_OVER",
	"campeonatos_indisponiveis": "CHAMP_ERR_OFF",
	"divisao_lotada": "CHAMP_ERR_FULL",
	"regulamento_desatualizado": "CHAMP_ERR_REGULATION",
	"outra_divisao": "CHAMP_ERR_OTHER_DIVISION",
	"revisao_desatualizada": "CHAMP_ERR_STALE",
}
const BY_STATUS := {
	401: "CHAMP_ERR_SESSION",
	403: "CHAMP_ERR_FORBIDDEN",
	404: "CHAMP_ERR_NOT_FOUND",
	409: "CHAMP_ERR_STALE",
	422: "CHAMP_ERR_INVALID",
	429: "CHAMP_ERR_RATE",
}

## O registro assinado de uma partida que ainda não chegou ao RicaGames. Fica
## na memória do processo: a cena da mesa troca a tela, e o registro não pode
## se perder junto. Forma: `{"game_id", "record"}`.
static var pending_record: Dictionary = {}

## estado do catálogo -> lista de eventos.
var catalog: Dictionary = {}
## Minhas inscrições: `{"slug", "name", "division": {..., "my": {...}}}`.
var mine: Array = []
var mine_loaded := false
## slug -> `{"slug", "name", ..., "regulation": {...}, "divisions": [...]}`.
var details: Dictionary = {}
## "slug/divisão" -> `{"format", "rounds": [...]}`.
var stages: Dictionary = {}
## "slug/divisão" -> linhas da classificação.
var standings: Dictionary = {}
## id -> confronto.
var matches: Dictionary = {}
## A resposta do último registro entregue.
var last_record: Dictionary = {}
var busy := false
## A última chamada não chegou ao servidor.
var unreachable := false
var last_error := ""
## Uma escrita saiu e a resposta não voltou. O estado daqui pode estar velho:
## a tela oferece `reload_official()` em vez de repetir o pedido.
var uncertain := false

## Só a suíte troca: `func(method, url, headers, body) -> [status, texto]`.
var transport: Callable = Callable()
## Só a suíte troca: o relógio deste aparelho, em segundos Unix.
var clock: Callable = Callable()
## Só a suíte e o ensaio de tela trocam: uma conta de mentira, sem mexer na real.
var bearer_override := ""

var _flights := 0
var _writing := false
var _offset := 0.0


static func enabled() -> bool:
	var forced := OS.get_environment("PLAYTABLE_CHAMPIONSHIPS")
	return forced == "1" if forced != "" else LiveOpsManager.is_feature_enabled("championships")


static func api_base() -> String:
	var chosen := OS.get_environment("PLAYTABLE_CHAMPIONSHIPS_API")
	return chosen if chosen != "" else API_BASE


static func share_url(slug: String) -> String:
	return SITE + slug.uri_encode()


static func key(slug: String, division: String) -> String:
	return "%s/%s" % [slug, division]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func has_account() -> bool:
	return bearer_override != "" or FriendsService.has_account()


func _bearer() -> String:
	return bearer_override if bearer_override != "" else FriendsService.bearer()


# ------------------------------------------------------------------ relógio

## Agora, no relógio do servidor.
func now() -> int:
	return floori(_local() + _offset)


## Segundos que faltam para `until`, nunca negativo.
func remaining(until: int) -> int:
	return maxi(0, until - now())


func _local() -> float:
	return float(clock.call()) if clock.is_valid() else Time.get_unix_time_from_system()


# ----------------------------------------------------------------- consultas

func load_catalog(state := "abertos") -> bool:
	var answer := await _call(HTTPClient.METHOD_GET, "/?estado=" + state.uri_encode())
	if answer["ok"]:
		catalog[state] = _events(answer["data"])
		changed.emit()
	return answer["ok"]


func load_mine() -> bool:
	var answer := await _call(HTTPClient.METHOD_GET, "/me", null, true)
	if answer["ok"]:
		mine = _mine(answer["data"])
		mine_loaded = true
		changed.emit()
	return answer["ok"]


## `access_key` é a chave de um campeonato privado, quando a pessoa a tem.
func load_detail(slug: String, access_key := "") -> bool:
	var path := "/" + slug.uri_encode()
	if access_key != "":
		path += "?k=" + access_key.uri_encode()
	var answer := await _call(HTTPClient.METHOD_GET, path)
	if answer["ok"] and answer["data"] is Dictionary:
		details[slug] = _detail(answer["data"], slug)
		changed.emit()
	return answer["ok"]


func load_stage(slug: String, division: String) -> bool:
	var answer := await _call(HTTPClient.METHOD_GET, _division_path(slug, division) + "/stage")
	if answer["ok"]:
		stages[key(slug, division)] = _stage(answer["data"])
		changed.emit()
	return answer["ok"]


func load_standings(slug: String, division: String) -> bool:
	var answer := await _call(HTTPClient.METHOD_GET, _division_path(slug, division) + "/standings")
	if answer["ok"]:
		standings[key(slug, division)] = _rows(answer["data"])
		changed.emit()
	return answer["ok"]


func load_match(match_id: String) -> bool:
	var answer := await _call(HTTPClient.METHOD_GET, "/matches/" + match_id.uri_encode(), null, true)
	if answer["ok"] and answer["data"] is Dictionary:
		matches[match_id] = answer["data"].get("match", answer["data"])
		changed.emit()
	return answer["ok"]


# ------------------------------------------------------------------ escritas

func register(slug: String, division: String, regulation_version: int, broadcast := false, listed := false) -> bool:
	return await _write(HTTPClient.METHOD_POST, _division_path(slug, division) + "/registration",
		{"regulation_version": regulation_version, "accept": true,
			"tv": {"broadcast": broadcast, "listed": listed}}, slug)


func withdraw(slug: String, division: String) -> bool:
	return await _write(HTTPClient.METHOD_DELETE, _division_path(slug, division) + "/registration", null, slug)


func set_tv(slug: String, division: String, broadcast: bool, listed: bool) -> bool:
	return await _write(HTTPClient.METHOD_PUT, _division_path(slug, division) + "/registration/tv",
		{"broadcast": broadcast, "listed": listed}, slug)


func confirm_presence(slug: String, division: String) -> bool:
	return await _write(HTTPClient.METHOD_POST, _division_path(slug, division) + "/presence", null, slug)


## O bilhete da mesa da partida corrente, ou vazio. Pedir de novo devolve a
## mesma mesa e o mesmo lugar, por isso falhar aqui não deixa dúvida.
func request_access(match_id: String) -> Dictionary:
	if _writing:
		return {}
	_writing = true
	# A divisão exige uma versão do protocolo das mesas de campeonato; o
	# servidor compara com a daqui.
	var answer := await _call(HTTPClient.METHOD_POST, "/matches/%s/access" % match_id.uri_encode(),
		{"v": WIRE.CHAMPIONSHIP_PROTOCOL}, true)
	_writing = false
	return answer["data"] if answer["ok"] and answer["data"] is Dictionary else {}


## Entrega o registro assinado pelo servidor de salas e lê o estado oficial.
## Enquanto a entrega não for confirmada o registro fica em `pending_record`,
## para a pessoa reenviar; o serviço não repete sozinho.
func submit_record(game_id: String, record: String, slug := "") -> bool:
	var answer := await deliver_record(game_id, record, slug)
	if answer["ok"]:
		await reload_official(slug)
	return answer["ok"]


## Só a entrega, sem reler o estado: é o que a mesa oficial repete até o
## servidor responder. Devolve `{"ok", "status", "data", "final"}`; `final` diz
## que repetir o mesmo registro não muda a resposta.
func deliver_record(game_id: String, record: String, slug := "") -> Dictionary:
	pending_record = {"game_id": game_id, "record": record, "slug": slug}
	var answer := await _call(HTTPClient.METHOD_POST, "/games/%s/record" % game_id.uri_encode(),
		{"record": record}, true, true)
	var status := int(answer["status"])
	# Recusado pelo servidor não adianta reenviar; sem resposta, sim. O 429 é
	# pressa, e passa.
	answer["final"] = answer["ok"] or (status >= 400 and status < 500 and status != 429)
	# Outro registro pode ter entrado na fila enquanto este viajava.
	if answer["final"] and pending_record.get("record", "") == record:
		pending_record = {}
	if answer["ok"]:
		last_record = answer["data"] if answer["data"] is Dictionary else {}
	return answer


func open_appeal(match_id: String, reason: String, slug := "") -> bool:
	var answer := await _call(HTTPClient.METHOD_POST, "/matches/%s/appeal" % match_id.uri_encode(),
		{"reason": reason.strip_edges()}, true, true)
	if answer["ok"]:
		await reload_official(slug)
	return answer["ok"]


## Lê de novo o que o servidor tem: minhas inscrições e, com `slug`, o evento.
func reload_official(slug := "") -> bool:
	var ok := true
	if has_account():
		ok = await load_mine()
	if slug != "":
		ok = await load_detail(slug) and ok
	if ok:
		uncertain = false
		changed.emit()
	return ok


func _write(method: int, path: String, body: Variant, slug: String) -> bool:
	var answer := await _call(method, path, body, true, true)
	if answer["ok"]:
		# A resposta da escrita não precisa trazer o evento: o estado oficial
		# vem da leitura.
		await load_detail(slug)
		if mine_loaded:
			await load_mine()
	return answer["ok"]


static func _division_path(slug: String, division: String) -> String:
	return "/%s/divisions/%s" % [slug.uri_encode(), division.uri_encode()]


# ------------------------------------------------------------------ chamada

## Devolve `{"ok", "status", "data"}`. Escrita não se repete sozinha, e duas
## escritas não saem ao mesmo tempo.
func _call(method: int, path: String, body: Variant = null, account := false, write := false) -> Dictionary:
	var refused := {"ok": false, "status": -1, "data": null}
	if write:
		if _writing:
			return refused
		_writing = true
	if account and not has_account():
		if write:
			_writing = false
		_fail("CHAMP_ERR_ACCOUNT")
		return refused
	_flights += 1
	busy = true
	changed.emit()
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if has_account():
		headers.append("Authorization: Bearer " + _bearer())
	var sent := _local()
	var answer: Array = await _send(method, api_base() + path, headers, "" if body == null else JSON.stringify(body))
	_flights -= 1
	busy = _flights > 0
	if write:
		_writing = false
	var status := int(answer[0])
	var envelope := _envelope(str(answer[1]))
	unreachable = status == 0 or status >= 500
	if status >= 200 and status < 300 and (envelope.get("data") is Dictionary or envelope.get("data") is Array):
		var server_time: Variant = envelope.get("server_time")
		if server_time is float or server_time is int:
			# A resposta foi escrita entre a ida e a volta.
			_offset = float(server_time) - (sent + _local()) * 0.5
		last_error = ""
		changed.emit()
		return {"ok": true, "status": status, "data": envelope["data"]}
	var error: Variant = envelope.get("erro")
	var slug := str(error.get("codigo", "")) if error is Dictionary else ""
	if write and slug == "" and unreachable:
		uncertain = true
	if status == 401 and FriendsService.has_account() and FriendsService.enabled() and not FriendsService.busy:
		# O dono da conta confere se ela ainda existe.
		FriendsService.refresh.call_deferred()
	_fail(ERRORS.get(slug, BY_STATUS.get(status, "CHAMP_ERR_SERVER")))
	return {"ok": false, "status": status, "data": envelope.get("data")}


## Página de erro de um proxy não é JSON, e isso não é caso para o log.
static func _envelope(text: String) -> Dictionary:
	var json := JSON.new()
	if text == "" or json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


func _fail(reason_key: String) -> void:
	last_error = reason_key
	changed.emit()
	failed.emit(reason_key)


func _send(method: int, url: String, headers: PackedStringArray, body: String) -> Array:
	if transport.is_valid():
		return await transport.call(method, url, headers, body)
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
	add_child(http)
	if http.request(url, headers, method, body) != OK:
		http.queue_free()
		return [0, ""]
	var result: Array = await http.request_completed
	http.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS:
		return [0, ""]
	return [result[1], (result[3] as PackedByteArray).get_string_from_utf8()]


# ----------------------------------------------------------- forma dos dados
#
# O servidor manda; aqui só se garante tipo e presença de cada campo que a tela
# lê, para uma resposta incompleta virar traço na tela e não erro.

static func _events(data: Variant) -> Array:
	var raw: Variant = data
	if data is Dictionary:
		raw = data.get("championships", data.get("events", []))
	var out: Array = []
	for entry: Variant in raw if raw is Array else []:
		if entry is Dictionary and str(entry.get("slug", "")) != "":
			out.append(_event(entry))
	return out


static func _event(raw: Dictionary) -> Dictionary:
	var divisions: Array = []
	for entry: Variant in raw.get("divisions") if raw.get("divisions") is Array else []:
		if entry is Dictionary:
			divisions.append(_division(entry))
	return {
		"slug": str(raw.get("slug", "")),
		"name": str(raw.get("name", "")).left(120),
		"summary": str(raw.get("summary", "")).left(600),
		"edition": str(raw.get("edition", "")).left(60),
		"timezone": str(raw.get("timezone", "")),
		"status": str(raw.get("status", "")),
		"divisions": divisions,
	}


static func _detail(data: Dictionary, slug: String) -> Dictionary:
	var head: Variant = data.get("event", data.get("championship", data))
	var out := _event(head if head is Dictionary else {})
	if out["slug"] == "":
		out["slug"] = slug
	if out["divisions"].is_empty() and data.get("divisions") is Array:
		out["divisions"] = _event({"slug": slug, "divisions": data["divisions"]})["divisions"]
	var rule: Variant = data.get("regulation", head.get("regulation") if head is Dictionary else null)
	out["regulation"] = {
		"version": int(rule.get("version", 0)) if rule is Dictionary else 0,
		"body": str(rule.get("body", "")) if rule is Dictionary else "",
	}
	return out


static func _division(raw: Dictionary) -> Dictionary:
	var capacity := int(raw.get("capacity", 0))
	var taken := int(raw.get("registered", raw.get("taken", capacity - int(raw.get("free", capacity)))))
	var out := {
		"id": str(raw.get("id", "")),
		"name": str(raw.get("name", "")).left(80),
		"game": str(raw.get("game", "")),
		"format": str(raw.get("format", "")),
		"best_of": maxi(1, int(raw.get("best_of", 1))),
		"level": str(raw.get("level", "")).left(60),
		"capacity": capacity,
		"registered": clampi(taken, 0, maxi(capacity, 0)),
		"waitlisted": int(raw.get("waitlisted", 0)),
		"waitlist": bool(raw.get("waitlist", false)),
		"window": str(raw.get("window", "")),
		"status": str(raw.get("status", "")),
		"tolerance_minutes": int(raw.get("tolerance_minutes", 0)),
		"my": _my(raw.get("my")),
	}
	if not raw.get("my") is Dictionary:
		# Sem conta o servidor não manda o bloco `my`. A porta de entrada sai
		# da janela de inscrição; a conta é pedida no toque.
		if out["window"] == "open":
			out["my"]["state"] = "can_register"
		elif out["window"] == "full" and out["waitlist"]:
			out["my"]["state"] = "can_join_waitlist"
	for field in ["registration_opens_at", "registration_closes_at", "checkin_opens_at", "checkin_closes_at", "starts_at"]:
		out[field] = int(raw.get(field, 0)) if raw.get(field) != null else 0
	return out


static func _my(raw: Variant) -> Dictionary:
	var source: Dictionary = raw if raw is Dictionary else {}
	var out := {"state": str(source.get("state", "none")), "final_rank": 0, "known": raw is Dictionary}
	if source.get("final_rank") != null:
		out["final_rank"] = int(source["final_rank"])
	var registration: Variant = source.get("registration")
	if registration is Dictionary:
		var tv: Variant = registration.get("tv")
		out["registration"] = {
			"id": str(registration.get("id", "")),
			"status": str(registration.get("status", "")),
			"queue_position": int(registration.get("queue_position", 0)) if registration.get("queue_position") != null else 0,
			"regulation_version": int(registration.get("regulation_version", 0)),
			"broadcast": bool(tv.get("broadcast", false)) if tv is Dictionary else false,
			"listed": bool(tv.get("listed", false)) if tv is Dictionary else false,
		}
	var presence: Variant = source.get("presence")
	if presence is Dictionary:
		out["presence"] = {"opens_at": _instant(presence.get("opens_at")), "closes_at": _instant(presence.get("closes_at"))}
	var next: Variant = source.get("next")
	if next is Dictionary:
		var opponent: Variant = next.get("opponent")
		var series: Variant = next.get("series")
		out["next"] = {
			"match_id": str(next.get("match_id", "")),
			"game_id": str(next.get("game_id", "")) if next.get("game_id") != null else "",
			"round": str(next.get("round", "")).left(60),
			"scheduled_at": _instant(next.get("scheduled_at")),
			"deadline_at": _instant(next.get("deadline_at")),
			"opponent": _player(opponent),
			"best_of": maxi(1, int(series.get("best_of", 1))) if series is Dictionary else 1,
			"wins_me": int(series.get("wins_me", 0)) if series is Dictionary else 0,
			"wins_opponent": int(series.get("wins_opponent", 0)) if series is Dictionary else 0,
			"draws": int(series.get("draws", 0)) if series is Dictionary else 0,
		}
	return out


static func _instant(raw: Variant) -> int:
	return int(raw) if raw is float or raw is int else 0


## Só o retrato público: apelido e avatar.
static func _player(raw: Variant) -> Dictionary:
	if not raw is Dictionary or str(raw.get("handle", "")) == "":
		return {}
	return {"handle": str(raw["handle"]).left(40), "avatar": str(raw.get("avatar", ""))}


static func _mine(data: Variant) -> Array:
	var raw: Variant = data
	if data is Dictionary:
		raw = data.get("registrations", data.get("championships", []))
	var out: Array = []
	for entry: Variant in raw if raw is Array else []:
		if not entry is Dictionary:
			continue
		var head: Variant = entry.get("championship", entry.get("event", entry))
		if not head is Dictionary or str(head.get("slug", "")) == "":
			continue
		var divisions: Array = []
		if entry.get("division") is Dictionary:
			var one: Dictionary = entry["division"].duplicate()
			if not one.has("my") and entry.has("my"):
				one["my"] = entry["my"]
			divisions.append(one)
		elif entry.get("divisions") is Array:
			divisions = entry["divisions"]
		for division: Variant in divisions:
			if division is Dictionary:
				var shaped := _division(division)
				if shaped["my"]["known"] and shaped["my"]["state"] != "none":
					out.append({"slug": str(head["slug"]), "name": str(head.get("name", "")).left(120), "division": shaped})
	return out


static func _stage(data: Variant) -> Dictionary:
	var source: Dictionary = data if data is Dictionary else {}
	var rounds: Array = []
	for entry: Variant in source.get("rounds") if source.get("rounds") is Array else []:
		if not entry is Dictionary:
			continue
		var pairs: Array = []
		for pair: Variant in entry.get("matches") if entry.get("matches") is Array else []:
			if pair is Dictionary:
				pairs.append({
					"id": str(pair.get("id", "")),
					"status": str(pair.get("status", "")),
					"scheduled_at": _instant(pair.get("scheduled_at")),
					"a": _slot(pair.get("a")),
					"b": _slot(pair.get("b")),
					"wins_a": int(pair.get("wins_a", 0)),
					"wins_b": int(pair.get("wins_b", 0)),
					"draws": int(pair.get("draws", 0)),
					"winner": str(pair.get("winner", "")) if pair.get("winner") != null else "",
					"walkover": str(pair.get("walkover", "")) if pair.get("walkover") != null else "",
				})
		rounds.append({"number": int(entry.get("number", rounds.size() + 1)),
			"name": str(entry.get("name", "")).left(60), "matches": pairs})
	return {"format": str(source.get("format", "")), "rounds": rounds}


## Lado de um confronto: `{"kind": "player|bye|open", "handle", "avatar"}`.
static func _slot(raw: Variant) -> Dictionary:
	var person := _player(raw)
	if not person.is_empty():
		person["kind"] = "player"
		return person
	var kind := str(raw.get("kind", "open")) if raw is Dictionary else "open"
	return {"kind": "bye" if kind == "bye" else "open", "handle": "", "avatar": ""}


static func _rows(data: Variant) -> Array:
	var raw: Variant = data
	if data is Dictionary:
		raw = data.get("standings", data.get("rows", []))
	var out: Array = []
	for entry: Variant in raw if raw is Array else []:
		if not entry is Dictionary:
			continue
		var wins := int(entry.get("wins", 0))
		var draws := int(entry.get("draws", 0))
		var losses := int(entry.get("losses", 0))
		out.append({
			"rank": int(entry.get("rank", entry.get("position", out.size() + 1))),
			"handle": str(entry.get("handle", "")).left(40),
			"avatar": str(entry.get("avatar", "")),
			"played": int(entry.get("played", wins + draws + losses)),
			"wins": wins,
			"draws": draws,
			"losses": losses,
			"balance": int(entry.get("balance", 0)),
			"points": int(entry.get("points", 0)),
			"me": bool(entry.get("me", false)),
		})
	return out
