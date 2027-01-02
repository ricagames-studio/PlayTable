extends VBoxContainer

## Minha próxima partida e o que veio depois dela: adversário, rodada, horário
## no fuso do aparelho, placar da série e a entrada na mesa. Depois da partida
## a mesma vista mostra "Em análise" e, homologado o resultado, o próximo
## adversário ou a posição final.

const UI := preload("res://core/telas/HubUI.gd")
const TEXT := preload("res://core/telas/ChampionshipText.gd")
const SERVICE := preload("res://core/services/ChampionshipService.gd")
const SHEETS := preload("res://core/telas/ChampionshipSheets.gd")
const AVATAR := preload("res://core/telas/AvatarBadge.gd")
const SIDE_COLUMN := 480.0
## Com resultado em jogo dá para contestar o confronto que acabei de jogar.
const AFTER := ["under_review", "awaiting_opponent", "present", "eliminated", "finished"]

var screen: Control
var at: Dictionary
var first: Control


func _init(host: Control, place: Dictionary) -> void:
	screen = host
	at = place
	add_theme_constant_override("separation", 24)
	mouse_filter = MOUSE_FILTER_PASS
	size_flags_horizontal = SIZE_EXPAND_FILL
	_build()


func title() -> String:
	return tr("CHAMP_MATCH_TITLE")


func _build() -> void:
	var slug := str(at["slug"])
	var event: Dictionary = screen.service.details.get(slug, {})
	var division: Dictionary = screen.division_of(slug, at["division"])
	if event.is_empty() or division.is_empty():
		var panel: Control = screen.pending_panel()
		add_child(panel)
		first = panel.find_child("BtnTentarDeNovo", true, false) as Control
		return
	var about := _about(event, division)
	var actions := _actions(slug, division)
	if screen._page.wide:
		var row := UIKit.hbox(40)
		about.size_flags_horizontal = SIZE_EXPAND_FILL
		actions.custom_minimum_size.x = SIDE_COLUMN
		row.add_child(about)
		row.add_child(actions)
		add_child(row)
	else:
		add_child(about)
		add_child(actions)


func _about(event: Dictionary, division: Dictionary) -> Control:
	var column := UIKit.vbox(20)
	var heading := event["name"] as String
	if division["name"] != "":
		heading += " · " + division["name"]
	column.add_child(UI.paragraph("%s · %s" % [heading, screen.text.format_of(division)]))
	var next: Dictionary = division["my"].get("next", {})
	if next.is_empty():
		return column
	var now: int = screen.service.now()
	var rival: Dictionary = next["opponent"]
	var panel := UI.surface(20)
	var row := UIKit.hbox(18)
	panel.add_child(row)
	var face := AVATAR.new(96)
	face.avatar = str(rival.get("avatar", ""))
	row.add_child(face)
	var texts := UIKit.vbox(2)
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.size_flags_vertical = SIZE_SHRINK_CENTER
	texts.add_child(UI.trimmed(tr("CHAMP_OPPONENT"), UIKit.FONTE_MIUDA, UI.MUTED))
	var who := UI.trimmed(str(rival.get("handle", "")) if not rival.is_empty() else tr("CHAMP_SLOT_OPEN"), UI.FONT_SECTION)
	who.name = "NomeAdversario"
	texts.add_child(who)
	row.add_child(texts)
	column.add_child(panel)

	var facts := UI.grid(2, 12)
	var score: String = tr("CHAMP_SERIES_SCORE") % [next["wins_me"], next["wins_opponent"]]
	if next["draws"] > 0:
		score += " · " + (tr("CHAMP_DRAW_ONE") if next["draws"] == 1 else tr("CHAMP_DRAW_MANY") % next["draws"])
	for fact: Array in [
		["Rodada", tr("CHAMP_FACT_ROUND"), next["round"]],
		["Horario", tr("CHAMP_FACT_TIME"), screen.text.day_time(next["scheduled_at"], now)],
		["Serie", tr("CHAMP_FACT_SERIES"), tr("CHAMP_BEST_OF") % next["best_of"]],
		["Placar", tr("CHAMP_FACT_SCORE"), score],
	]:
		if fact[2] != "":
			var cell := UI.surface(16)
			cell.size_flags_horizontal = SIZE_EXPAND_FILL
			var inside := UIKit.vbox(2)
			cell.add_child(inside)
			inside.add_child(UI.trimmed(fact[1], UIKit.FONTE_MIUDA, UI.MUTED))
			var words := UI.paragraph(fact[2], UIKit.FONTE_CORPO, UI.TEXT)
			words.name = "Fato" + str(fact[0])
			inside.add_child(words)
			facts.add_child(cell)
	column.add_child(facts)
	column.add_child(UI.paragraph(tr("CHAMP_TIME_NOTE")))
	return column


func _actions(slug: String, division: Dictionary) -> Control:
	var state := TEXT.state_of(division)
	var column := UIKit.vbox(14)
	var next: Dictionary = division["my"].get("next", {})
	var seated: bool = str(next.get("match_id", "")) != "" and screen.at_table(next["match_id"])
	column.add_child(_waiting(next) if seated else screen.main_block(slug, division))
	var chain: Array = [column.find_child("BtnSairDaMesa" if seated else "BtnPrincipal", true, false)]
	if not SERVICE.pending_record.is_empty():
		var again := UI.button(tr("CHAMP_RESEND_RECORD"), screen.resend_record, UI.Look.PRIMARY)
		again.name = "BtnReenviarRegistro"
		again.disabled = screen.service.busy
		column.add_child(again)
		chain.append(again)
	var contested := _played(slug, division)
	if contested != "" and state in AFTER:
		var appeal := UI.button(tr("CHAMP_APPEAL"), func() -> void: SHEETS.appeal(screen, slug, contested))
		appeal.name = "BtnContestar"
		column.add_child(appeal)
		chain.append(appeal)
	var league: bool = division["format"] == "league"
	var stage := UI.button(tr("CHAMP_STANDINGS") if league else tr("CHAMP_BRACKET"),
		screen.open.bind("stage", slug, division["id"], {"mode": "table" if league else "bracket"}))
	stage.name = "BtnFase"
	column.add_child(stage)
	chain.append(stage)
	first = screen.link_column(chain)
	return column


## Na mesa, antes do começo. A partida abre sozinha quando os dois estiverem
## nela; até lá a pessoa espera aqui, com o prazo do adversário à vista.
func _waiting(next: Dictionary) -> Control:
	var column := UIKit.vbox(14)
	column.name = "EsperaNaMesa"
	var row := UIKit.hbox(14)
	row.add_child(UI.icon(screen.text.glyph_of("awaiting_opponent"), 44, UI.ACCENT))
	var rival: Dictionary = next.get("opponent", {})
	var line := UI.paragraph(tr("CHAMP_TABLE_WAITING") % str(rival.get("handle", tr("CHAMP_OPPONENT"))),
		UIKit.FONTE_CORPO, UI.TEXT)
	line.name = "LinhaDaMesa"
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	column.add_child(row)
	var clock := UI.paragraph(screen.table_line(), UIKit.FONTE_CORPO, UI.TEXT)
	clock.name = "PrazoDaMesa"
	column.add_child(clock)
	screen.watch_table(clock)
	column.add_child(UI.paragraph(tr("CHAMP_TABLE_STAY_HINT")))
	var leave := UI.button(tr("CHAMP_TABLE_LEAVE"), screen.ask_to_leave_table)
	leave.name = "BtnSairDaMesa"
	column.add_child(leave)
	return column


## O confronto que dá para contestar: o que acabei de jogar nesta sessão ou,
## em análise, o que o servidor aponta.
func _played(slug: String, division: Dictionary) -> String:
	var table: Dictionary = screen.last_table()
	if table.get("slug", "") == slug and table.get("division", "") == division["id"]:
		return str(table.get("match_id", ""))
	if TEXT.state_of(division) == "under_review":
		return str(division["my"].get("next", {}).get("match_id", ""))
	return ""
