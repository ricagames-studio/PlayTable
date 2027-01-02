extends RefCounted

## Textos dos Campeonatos: o rótulo que cada estado do servidor vira, o formato
## da disputa, data e hora no fuso do aparelho e contagem regressiva.
##
## Toda chave aparece por extenso em `tr("...")`: o teste de tradução só confere
## chave escrita assim.

const Glyph := TableGlyph.Kind

## Acima disto a contagem vira data: "120:00:00" não ajuda ninguém.
const COUNTDOWN_LIMIT := 100 * 3600

## Minutos a somar ao UTC. Só a suíte fixa; `null` usa o fuso do aparelho.
var bias_override: Variant = null


# --------------------------------------------------------------- data e hora

func bias_minutes() -> int:
	if bias_override != null:
		return int(bias_override)
	return int(Time.get_time_zone_from_system().get("bias", 0))


func local(unix: int) -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(unix + bias_minutes() * 60)


## "19:30"
func clock(unix: int) -> String:
	var at := local(unix)
	return "%02d:%02d" % [at["hour"], at["minute"]]


## "20 jan, 19:30". O ano só aparece quando não é o de agora.
func day_time(unix: int, now: int) -> String:
	if unix <= 0:
		return tr("CHAMP_DATE_OPEN")
	var at := local(unix)
	var day := "%d %s" % [at["day"], month(int(at["month"]))]
	if at["year"] != local(now)["year"]:
		day += " %d" % at["year"]
	return "%s, %s" % [day, clock(unix)]


## Só a hora quando é hoje; senão dia e hora.
func until(unix: int, now: int) -> String:
	return clock(unix) if unix > 0 and same_day(unix, now) else day_time(unix, now)


## "10 jan, 09:00 – 20 jan, 19:30"; no mesmo dia a segunda parte é só a hora.
func span(from: int, to: int, now: int) -> String:
	if from <= 0 or to <= 0:
		return day_time(maxi(from, to), now)
	return "%s – %s" % [day_time(from, now), clock(to) if same_day(from, to) else day_time(to, now)]


func same_day(a: int, b: int) -> bool:
	var x := local(a)
	var y := local(b)
	return x["year"] == y["year"] and x["month"] == y["month"] and x["day"] == y["day"]


## "HH:MM:SS"; nunca negativo.
static func countdown(seconds: int) -> String:
	var left := maxi(0, seconds)
	@warning_ignore("integer_division")
	return "%02d:%02d:%02d" % [left / 3600, left / 60 % 60, left % 60]


## Contagem enquanto falta pouco; data quando falta muito.
func wait(instant: int, now: int) -> String:
	return countdown(instant - now) if instant - now < COUNTDOWN_LIMIT else day_time(instant, now)


func month(number: int) -> String:
	var names := [tr("CHAMP_MONTH_1"), tr("CHAMP_MONTH_2"), tr("CHAMP_MONTH_3"), tr("CHAMP_MONTH_4"),
		tr("CHAMP_MONTH_5"), tr("CHAMP_MONTH_6"), tr("CHAMP_MONTH_7"), tr("CHAMP_MONTH_8"),
		tr("CHAMP_MONTH_9"), tr("CHAMP_MONTH_10"), tr("CHAMP_MONTH_11"), tr("CHAMP_MONTH_12")]
	return names[clampi(number, 1, 12) - 1]


# ------------------------------------------------------------------ divisão

func game_of(division: Dictionary) -> String:
	var game := GameCatalog.find_by_id(str(division.get("game", "")))
	return game.display_name() if game != null else str(division.get("game", ""))


## "Mata-mata melhor de 3", "Pontos corridos".
func format_of(division: Dictionary) -> String:
	var best := int(division.get("best_of", 1))
	if division.get("format", "") == "league":
		return tr("CHAMP_FORMAT_LEAGUE") if best <= 1 else tr("CHAMP_FORMAT_LEAGUE_SERIES") % best
	return tr("CHAMP_FORMAT_KNOCKOUT_SINGLE") if best <= 1 else tr("CHAMP_FORMAT_KNOCKOUT") % best


## "9 de 16", com a fila quando há gente nela.
func seats_of(division: Dictionary) -> String:
	var out := tr("CHAMP_SEATS") % [division.get("registered", 0), division.get("capacity", 0)]
	if int(division.get("waitlisted", 0)) > 0:
		out += " · " + tr("CHAMP_SEATS_QUEUE") % division["waitlisted"]
	return out


## Nome da rodada. No mata-mata as últimas têm nome próprio.
func round_name(number: int, total: int, format: String) -> String:
	if format != "league":
		match total - number:
			0: return tr("CHAMP_ROUND_FINAL")
			1: return tr("CHAMP_ROUND_SEMI")
			2: return tr("CHAMP_ROUND_QUARTER")
			3: return tr("CHAMP_ROUND_16")
	return tr("CHAMP_ROUND_N") % number


func slot_name(slot: Dictionary) -> String:
	match slot.get("kind", "open"):
		"player": return str(slot.get("handle", ""))
		"bye": return tr("CHAMP_SLOT_BYE")
	return tr("CHAMP_SLOT_OPEN")


## O que se diz de um confronto que ainda não tem resultado oficial.
func pair_status(pair: Dictionary, now: int) -> String:
	if str(pair.get("walkover", "")) != "":
		return tr("CHAMP_PAIR_WALKOVER")
	match pair.get("status", ""):
		"official": return tr("CHAMP_PAIR_OFFICIAL")
		"bye": return tr("CHAMP_SLOT_BYE")
		"review", "disputed": return tr("CHAMP_MAIN_REVIEW")
		"live": return tr("CHAMP_PAIR_LIVE")
		"void": return tr("CHAMP_PAIR_VOID")
	return day_time(int(pair.get("scheduled_at", 0)), now)


# -------------------------------------------------------- o botão principal

## O que o toque no botão principal faz, ou "" quando o estado só informa.
func action_of(state: String) -> String:
	match state:
		"can_register": return "register"
		"can_join_waitlist": return "waitlist"
		"presence_open": return "presence"
		"table_ready": return "table"
	return ""


func label_of(division: Dictionary) -> String:
	match state_of(division):
		"can_register": return tr("CHAMP_MAIN_REGISTER")
		"can_join_waitlist": return tr("CHAMP_MAIN_WAITLIST")
		"waitlisted": return tr("CHAMP_MAIN_WAITLISTED")
		"registered": return tr("CHAMP_MAIN_REGISTERED")
		"presence_open": return tr("CHAMP_MAIN_PRESENCE")
		"present", "awaiting_opponent": return tr("CHAMP_MAIN_AWAITING")
		"table_ready": return tr("CHAMP_MAIN_TABLE")
		"under_review": return tr("CHAMP_MAIN_REVIEW")
		"eliminated", "finished": return tr("CHAMP_MAIN_OVER")
		"withdrawn": return tr("CHAMP_MAIN_WITHDRAWN")
		"removed": return tr("CHAMP_MAIN_REMOVED")
		"no_show": return tr("CHAMP_MAIN_NO_SHOW")
	return tr("CHAMP_MAIN_SOON") if division.get("window", "") in ["upcoming", "draft"] else tr("CHAMP_MAIN_CLOSED")


## O desenho ao lado da legenda: o estado não se distingue só pela cor.
func glyph_of(state: String) -> TableGlyph.Kind:
	match state:
		"can_register", "can_join_waitlist": return Glyph.EDIT
		"waitlisted": return Glyph.PERSON
		"registered": return Glyph.CHECK
		"presence_open": return Glyph.FLAG
		"present", "awaiting_opponent": return Glyph.PEOPLE
		"table_ready": return Glyph.PLAY
		"under_review": return Glyph.SEARCH
		"finished": return Glyph.CROWN
		"withdrawn", "removed", "no_show": return Glyph.CLOSE
	return Glyph.LOCK


## A linha ao lado do botão principal. Recalculada a cada segundo.
func caption_of(division: Dictionary, now: int) -> String:
	var my: Dictionary = division.get("my", {})
	var next: Dictionary = my.get("next", {})
	var rank := int(my.get("final_rank", 0))
	match state_of(division):
		"can_register":
			var closes := int(division.get("registration_closes_at", 0))
			return tr("CHAMP_REG_UNTIL") % day_time(closes, now) if closes > 0 else ""
		"can_join_waitlist":
			return tr("CHAMP_WAITLIST_HINT")
		"waitlisted":
			var place := int(my.get("registration", {}).get("queue_position", 0))
			return tr("CHAMP_QUEUE_POSITION") % place if place > 0 else tr("CHAMP_WAITLIST_HINT")
		"registered":
			var opens := presence_of(division)[0]
			return tr("CHAMP_PRESENCE_OPENS_IN") % wait(opens, now) if opens > 0 else ""
		"presence_open":
			var closes := presence_of(division)[1]
			return tr("CHAMP_PRESENCE_UNTIL") % until(closes, now) if closes > 0 else ""
		"present":
			return tr("CHAMP_PRESENT_HINT")
		"awaiting_opponent":
			if int(next.get("scheduled_at", 0)) > 0:
				return tr("CHAMP_NEXT_AT") % day_time(next["scheduled_at"], now)
			return tr("CHAMP_AWAITING_HINT")
		"table_ready":
			if int(next.get("scheduled_at", 0)) > now:
				return tr("CHAMP_STARTS_IN") % wait(next["scheduled_at"], now)
			if int(next.get("deadline_at", 0)) > 0:
				return tr("CHAMP_TOLERANCE") % countdown(next["deadline_at"] - now)
			return tr("CHAMP_TABLE_READY_HINT")
		"under_review":
			return tr("CHAMP_REVIEW_HINT")
		"eliminated":
			return tr("CHAMP_FINAL_RANK") % rank if rank > 0 else tr("CHAMP_ELIMINATED_HINT")
		"finished":
			return tr("CHAMP_FINAL_RANK") % rank if rank > 0 else tr("CHAMP_FINISHED_HINT")
		"withdrawn":
			return tr("CHAMP_WITHDRAWN_HINT")
		"removed":
			return tr("CHAMP_REMOVED_HINT")
		"no_show":
			return tr("CHAMP_NO_SHOW_HINT")
	var opens := int(division.get("registration_opens_at", 0))
	if division.get("window", "") in ["upcoming", "draft"] and opens > 0:
		return tr("CHAMP_REG_OPENS") % day_time(opens, now)
	return tr("CHAMP_REG_CLOSED_HINT")


static func state_of(division: Dictionary) -> String:
	return str(division.get("my", {}).get("state", "none"))


## `[abre, fecha]` da presença: a da inscrição, senão a da divisão.
static func presence_of(division: Dictionary) -> Array[int]:
	var mine: Dictionary = division.get("my", {}).get("presence", {})
	var opens := int(mine.get("opens_at", 0))
	var closes := int(mine.get("closes_at", 0))
	return [opens if opens > 0 else int(division.get("checkin_opens_at", 0)),
		closes if closes > 0 else int(division.get("checkin_closes_at", 0))]


## Os instantes em que o estado desta divisão pode virar.
static func turning_points(division: Dictionary) -> Array[int]:
	var next: Dictionary = division.get("my", {}).get("next", {})
	var out: Array[int] = []
	for instant: int in [int(division.get("registration_opens_at", 0)), int(division.get("registration_closes_at", 0)),
			presence_of(division)[0], presence_of(division)[1],
			int(next.get("scheduled_at", 0)), int(next.get("deadline_at", 0))]:
		if instant > 0:
			out.append(instant)
	return out


# -------------------------------------------------------------------- erros

func message(key: String) -> String:
	match key:
		"CHAMP_ERR_ACCOUNT": return tr("CHAMP_ERR_ACCOUNT")
		"CHAMP_ERR_FORBIDDEN": return tr("CHAMP_ERR_FORBIDDEN")
		"CHAMP_ERR_TABLE": return tr("CHAMP_ERR_TABLE")
		"CHAMP_ERR_GAME_OVER": return tr("CHAMP_ERR_GAME_OVER")
		"CHAMP_ERR_OFF": return tr("CHAMP_ERR_OFF")
		"CHAMP_ERR_FULL": return tr("CHAMP_ERR_FULL")
		"CHAMP_ERR_REGULATION": return tr("CHAMP_ERR_REGULATION")
		"CHAMP_ERR_OTHER_DIVISION": return tr("CHAMP_ERR_OTHER_DIVISION")
		"CHAMP_ERR_STALE": return tr("CHAMP_ERR_STALE")
		"CHAMP_ERR_SESSION": return tr("CHAMP_ERR_SESSION")
		"CHAMP_ERR_NOT_FOUND": return tr("CHAMP_ERR_NOT_FOUND")
		"CHAMP_ERR_INVALID": return tr("CHAMP_ERR_INVALID")
		"CHAMP_ERR_RATE": return tr("CHAMP_ERR_RATE")
		"CHAMP_ERR_SERVER": return tr("CHAMP_ERR_SERVER")
		"CHAMP_APPEAL_EMPTY": return tr("CHAMP_APPEAL_EMPTY")
		"CHAMP_APPEAL_SENT": return tr("CHAMP_APPEAL_SENT")
		"CHAMP_OPENING_TABLE": return tr("CHAMP_OPENING_TABLE")
		"CHAMP_RECORD_SENT": return tr("CHAMP_RECORD_SENT")
		"": return ""
	# O que o `FriendsService` diz ao ativar a conta já é uma chave do catálogo.
	return tr(key)
