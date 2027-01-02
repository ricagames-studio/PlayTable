extends RefCounted

## ENSAIO, não produção: um servidor de mentira com campeonatos de exemplo.
##
## Serve às capturas de tela e à régua de layout, que precisam de cada estado
## sem rede e sem conta. A tela só chega aqui por `rehearse()`. As respostas
## seguem o contrato de `/api/v1/championships`, com o relógio parado em `NOW`.

const NOW := 1800000000
const HOUR := 3600
const DAY := 86400
const CUP := "copa-quatro-em-linha"
const LEAGUE := "liga-jogo-da-velha"
const MATCH := "01jensaio0confronto0000004"
const RULES := "1. A inscrição é gratuita e vale para uma conta Rica Games.\n\n" \
	+ "2. A presença é confirmada no aplicativo, dentro da janela publicada. Quem não confirma perde a vaga.\n\n" \
	+ "3. Cada confronto é uma série melhor de três. Partida empatada não conta e é jogada de novo com a abertura trocada.\n\n" \
	+ "4. A tolerância para entrar na mesa é de dez minutos depois do horário marcado. A reconexão vale por até 90 segundos.\n\n" \
	+ "5. O resultado sai do registro da partida. Quem discorda abre um recurso com o motivo, e a arbitragem decide.\n\n" \
	+ "6. Na classificação valem pontos, saldo de partidas, partidas vencidas e confronto direto, nessa ordem."

var state := "can_register"
var view := "list"


func _init(my_state := "can_register", shown := "list") -> void:
	state = my_state
	view = shown


func clock() -> float:
	return float(NOW)


## O caminho de vistas que a tela abre para mostrar `shown`.
func route(shown: String) -> Array:
	var list := {"view": "list", "slug": "", "division": "", "tab": "mine" if shown in ["mine", "guest"] else "open"}
	match shown:
		"detail":
			return [list, _at("detail", CUP, "principal")]
		"bracket":
			return [list, _at("detail", CUP, "principal"), _at("stage", CUP, "principal", "bracket")]
		"standings":
			return [list, _at("detail", LEAGUE, "ouro"), _at("stage", LEAGUE, "ouro", "table")]
		"rounds":
			return [list, _at("detail", LEAGUE, "ouro"), _at("stage", LEAGUE, "ouro", "rounds")]
		"match":
			return [list, _at("detail", CUP, "principal"), _at("match", CUP, "principal")]
	return [list]


static func _at(shown: String, slug: String, division: String, mode := "") -> Dictionary:
	var out := {"view": shown, "slug": slug, "division": division}
	if mode != "":
		out["mode"] = mode
	return out


## O transporte de mentira: `func(method, url, headers, body) -> [status, texto]`.
func answer(method: int, url: String, _headers: PackedStringArray, _body: String) -> Array:
	if view == "offline":
		return [0, ""]
	var path := url.get_slice("/championships", 1).get_slice("?", 0)
	var parts := path.split("/", false)
	if method != HTTPClient.METHOD_GET:
		return _ok(_write(method, path))
	if parts.is_empty():
		return _ok({"championships": [] if view == "empty" else [_cup(), _league(), _summer()]})
	if parts[0] == "me":
		var mine: Array = []
		if view != "empty":
			if _my().has("registration"):
				mine.append({"championship": {"slug": CUP, "name": _cup()["name"]}, "division": _cup()["divisions"][0]})
			mine.append({"championship": {"slug": LEAGUE, "name": _league()["name"]}, "division": _league()["divisions"][0]})
		return _ok({"registrations": mine})
	if parts.size() == 4 and parts[3] == "stage":
		return _ok(_bracket() if parts[0] == CUP else _league_rounds())
	if parts.size() == 4 and parts[3] == "standings":
		return _ok({"standings": _standings()})
	for event: Dictionary in [_cup(), _league(), _summer()]:
		if event["slug"] == parts[0]:
			return _ok({"event": event, "regulation": {"version": 2, "body": RULES}, "divisions": event["divisions"]})
	return [404, JSON.stringify({"erro": {"codigo": "nao_encontrado", "mensagem": ""}})]


func _ok(data: Dictionary) -> Array:
	return [200, JSON.stringify({"status": "success", "server_time": NOW, "data": data})]


## As escritas andam o estado do exemplo, para o ensaio poder ser tocado.
func _write(method: int, path: String) -> Dictionary:
	if path.ends_with("/access"):
		return {"game_id": "01jensaio0partida000000002", "game": "quatro_em_linha", "number": 2, "seat": 1,
			"rooms_url": "wss://ensaio.invalid/api/v2/rooms/play", "ticket": "ensaio.ensaio",
			"expires_at": NOW + 120, "deadline_at": NOW + 8 * 60,
			"opponent": {"handle": "Coruja 2718", "avatar": "torre"}}
	if path.ends_with("/presence"):
		state = "present"
	elif path.ends_with("/registration"):
		if method == HTTPClient.METHOD_DELETE:
			state = "withdrawn"
		else:
			state = "waitlisted" if state == "can_join_waitlist" else "registered"
	elif path.ends_with("/record") or path.ends_with("/appeal"):
		state = "under_review"
	return {}


# ------------------------------------------------------------------ exemplos

func _cup() -> Dictionary:
	var full := state in ["can_join_waitlist", "waitlisted"]
	var started := state in ["awaiting_opponent", "table_ready", "under_review", "eliminated", "finished"]
	var window := "open"
	if full:
		window = "full"
	elif state not in ["can_register", "withdrawn"]:
		window = "closed"
	return {"slug": CUP, "name": "Copa de Quatro em Linha", "edition": "Verão 2027", "timezone": "America/Sao_Paulo",
		"summary": "Chave única com dezesseis vagas. As partidas valem pelo registro do servidor de salas.",
		"status": "published",
		"divisions": [{"id": "principal", "name": "Principal", "game": "quatro_em_linha", "format": "knockout",
			"best_of": 3, "level": "Aberto", "capacity": 16, "registered": 16 if full or started else 11,
			"waitlisted": 3 if full else 0, "waitlist": true, "window": window,
			"status": "playing" if started else "open", "tolerance_minutes": 10,
			"registration_opens_at": NOW - 5 * DAY, "registration_closes_at": NOW + 2 * DAY + 11 * HOUR,
			"checkin_opens_at": NOW + 2 * DAY + 12 * HOUR, "checkin_closes_at": NOW + 2 * DAY + 13 * HOUR,
			"starts_at": NOW + 2 * DAY + 14 * HOUR, "my": _my()}]}


func _my() -> Dictionary:
	var out := {"state": state}
	if state not in ["none", "can_register", "can_join_waitlist"]:
		out["registration"] = {"id": "01jensaio0inscricao0000001", "status": "waitlisted" if state == "waitlisted" else "active",
			"queue_position": 2 if state == "waitlisted" else null, "regulation_version": 2,
			"tv": {"broadcast": true, "listed": false}, "checked_in_at": null}
	if state == "registered":
		out["presence"] = {"opens_at": NOW + HOUR + 23 * 60 + 45, "closes_at": NOW + 2 * HOUR + 23 * 60 + 45}
	elif state == "presence_open":
		out["presence"] = {"opens_at": NOW - 20 * 60, "closes_at": NOW + 25 * 60}
	if state in ["awaiting_opponent", "table_ready", "under_review"]:
		var waiting := state == "awaiting_opponent"
		out["next"] = {"match_id": MATCH, "game_id": null if waiting else "01jensaio0partida000000002",
			"round": "Semifinal" if waiting else "Quartas de final",
			"scheduled_at": NOW + 2 * HOUR if waiting else NOW - 2 * 60,
			"deadline_at": NOW + 2 * HOUR + 600 if waiting else NOW + 8 * 60,
			"opponent": null if waiting else {"handle": "Coruja 2718", "avatar": "torre"},
			"series": {"best_of": 3, "wins_me": 0 if waiting else 1, "wins_opponent": 0, "draws": 0 if waiting else 1}}
	if state == "eliminated":
		out["final_rank"] = 5
	elif state == "finished":
		out["final_rank"] = 1
	return out


func _league() -> Dictionary:
	var shape := {"game": "jogo_da_velha", "format": "league", "best_of": 1, "capacity": 6, "registered": 6,
		"waitlisted": 0, "waitlist": false, "window": "closed", "status": "playing", "tolerance_minutes": 5,
		"registration_opens_at": NOW - 12 * DAY, "registration_closes_at": NOW - 3 * DAY,
		"checkin_opens_at": NOW - 3 * DAY + HOUR, "checkin_closes_at": NOW - 3 * DAY + 2 * HOUR,
		"starts_at": NOW - 3 * DAY + 3 * HOUR}
	var gold := shape.duplicate()
	gold.merge({"id": "ouro", "name": "Ouro", "level": "Experiente", "my": {"state": "awaiting_opponent",
		"registration": {"id": "01jensaio0inscricao0000002", "status": "active", "queue_position": null,
			"regulation_version": 2, "tv": {"broadcast": false, "listed": false}, "checked_in_at": NOW - 3 * DAY + HOUR},
		"next": {"match_id": "01jensaio0confronto0000009", "game_id": null, "round": "Rodada 3",
			"scheduled_at": NOW + DAY, "deadline_at": NOW + DAY + 300,
			"opponent": {"handle": "Falcão 1111", "avatar": "dama"},
			"series": {"best_of": 1, "wins_me": 0, "wins_opponent": 0, "draws": 0}}}})
	var silver := shape.duplicate()
	silver.merge({"id": "prata", "name": "Prata", "level": "Iniciante", "my": {"state": "none"}})
	return {"slug": LEAGUE, "name": "Liga do Jogo da Velha", "edition": "", "timezone": "America/Sao_Paulo",
		"summary": "Todos contra todos em turno único, com duas divisões.", "status": "published",
		"divisions": [gold, silver]}


func _summer() -> Dictionary:
	return {"slug": "torneio-de-abertura", "name": "Torneio de Abertura", "edition": "", "timezone": "America/Sao_Paulo",
		"summary": "", "status": "published",
		"divisions": [{"id": "unica", "name": "", "game": "jogo_da_velha", "format": "knockout", "best_of": 1,
			"level": "", "capacity": 8, "registered": 3, "waitlisted": 0, "waitlist": false, "window": "open",
			"status": "open", "tolerance_minutes": 5,
			"registration_opens_at": NOW - DAY, "registration_closes_at": NOW + 6 * DAY,
			"checkin_opens_at": NOW + 6 * DAY, "checkin_closes_at": NOW + 6 * DAY + HOUR,
			"starts_at": NOW + 6 * DAY + HOUR}]}


static func _who(handle: String, avatar := "cavalo") -> Dictionary:
	return {"kind": "player", "handle": handle, "avatar": avatar}


func _bracket() -> Dictionary:
	var open := {"kind": "open"}
	return {"format": "knockout", "rounds": [
		{"number": 1, "name": "Quartas de final", "matches": [
			_pair("01", _who("Torre 1234"), _who("Lobo 4821", "tigre"), "official", 2, 0, "a", NOW - 3 * HOUR),
			_pair("02", _who("Coruja 2718", "torre"), _who("Dama 3141", "dama"), "official", 2, 1, "a", NOW - 3 * HOUR),
			_pair("03", _who("Falcão 1111", "dado"), _who("Tigre 5678", "tigre"), "live", 1, 0, "", NOW - HOUR),
			_pair("04", _who("Dragão 9090", "dragao"), _who("Cavalo 2468"), "review", 1, 1, "", NOW - HOUR)]},
		{"number": 2, "name": "Semifinal", "matches": [
			_pair("05", _who("Torre 1234"), _who("Coruja 2718", "torre"), "scheduled", 0, 0, "", NOW + 2 * HOUR),
			_pair("06", open, open, "waiting", 0, 0, "", NOW + 2 * HOUR)]},
		{"number": 3, "name": "Final", "matches": [
			_pair("07", open, open, "waiting", 0, 0, "", NOW + DAY)]}]}


func _league_rounds() -> Dictionary:
	var names := ["Torre 1234", "Falcão 1111", "Coruja 2718", "Lobo 4821", "Dama 3141", "Tigre 5678"]
	var rounds: Array = []
	for number in 3:
		var pairs: Array = []
		for i in 3:
			var a: String = names[(i + number) % 6]
			var b: String = names[(5 - i + number * 2) % 6]
			pairs.append(_pair("%d%d" % [number + 1, i], _who(a), _who(b if b != a else names[(i + 3) % 6]),
				"official" if number < 2 else "scheduled", 1 if number < 2 and i != 1 else 0, 0,
				"a" if number < 2 and i != 1 else "", NOW + (number - 2) * DAY))
		rounds.append({"number": number + 1, "name": "", "matches": pairs})
	return {"format": "league", "rounds": rounds}


static func _pair(id: String, a: Dictionary, b: Dictionary, status: String, wins_a: int, wins_b: int,
		winner: String, at: int) -> Dictionary:
	return {"id": "01jensaio0confronto00000" + id, "status": status, "scheduled_at": at, "a": a, "b": b,
		"wins_a": wins_a, "wins_b": wins_b, "draws": 0, "winner": winner if winner != "" else null, "walkover": null}


func _standings() -> Array:
	var out: Array = []
	for row: Array in [["Coruja 2718", 4, 3, 1, 0, 3, 10], ["Torre 1234", 4, 3, 0, 1, 2, 9],
			["Falcão 1111", 4, 2, 1, 1, 1, 7], ["Lobo 4821", 4, 1, 1, 2, -1, 4],
			["Dama 3141", 4, 1, 1, 2, -1, 4], ["Tigre 5678", 4, 0, 0, 4, -4, 0]]:
		out.append({"rank": 4 if out.size() == 4 else out.size() + 1, "handle": row[0], "avatar": "cavalo",
			"played": row[1], "wins": row[2], "draws": row[3], "losses": row[4], "balance": row[5],
			"points": row[6], "me": row[0] == "Torre 1234"})
	return out
