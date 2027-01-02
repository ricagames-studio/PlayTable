extends VBoxContainer

## Resumo do treino individual. As partidas continuam usando as cenas do catálogo.
const UI := preload("res://core/telas/HubUI.gd")
const CARD := preload("res://core/telas/GameCard.gd")
const SHEET := preload("res://core/telas/HubSheet.gd")
const Glyph := TableGlyph.Kind

var _menu: Control
var _day: String
var _skills_sheet: SHEET
var _check := 0.0


func setup(menu: Control, play: Callable, wide: bool) -> void:
	_menu = menu
	name = "TrainingPanel"
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_constant_override("separation", UI.GAP)
	_day = Time.get_date_string_from_system()
	add_child(UI.section(tr("TRAINING_TITLE")))
	var today := GamificationManager.training_today()
	var goal := GamificationManager.DAILY_TRAINING_GOAL
	var row := UIKit.hbox(18)
	add_child(row)
	var progress := UIKit.vbox(8)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(progress)
	progress.add_child(UI.label(tr("TRAINING_GOAL") % [today, goal], UI.FONT_SECTION))
	progress.add_child(UI.bar(mini(today, goal), goal, UI.ACCENT, 12))
	var streak := GamificationManager.training_streak()
	progress.add_child(UI.paragraph(UI.counted("TRAINING_STREAK_ONE", "TRAINING_STREAK", streak)))
	var skills := UI.button(tr("TRAINING_SKILLS"), _show_skills)
	skills.name = "BtnHabilidades"
	skills.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(skills)

	var challenge := GamificationManager.training_challenge()
	var last := str(PlayerProfile.get_stat("last_training_game", ""))
	var resume := last != challenge and last in GamificationManager.TRAINING_GAMES
	var cards := UI.grid(2 if wide and resume else 1)
	add_child(cards)
	var done := GamificationManager.training_completed()
	var game := GameCatalog.find_by_id(challenge)
	cards.add_child(_shortcut(game, tr("TRAINING_DONE" if done else "TRAINING_CHALLENGE"),
		game.display_name() if done else tr("TRAINING_WIN") % game.display_name(),
		play, "BtnDesafio", done))
	if resume:
		game = GameCatalog.find_by_id(last)
		cards.add_child(_shortcut(game, tr("TRAINING_LAST"), game.display_name(), play, "BtnUltimoTreino", false))


func _shortcut(game: GameDefinition, caption: String, text: String, play: Callable,
		id: String, done: bool) -> Button:
	var host := UI.pressable(play.bind(game), 14)
	host.name = id
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := UIKit.hbox(16)
	row.add_child(UI.thumb(CARD.art_of(game)))
	var lines := UIKit.vbox(4)
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_child(UI.label(caption, UIKit.FONTE_MIUDA, UI.ACCENT if id == "BtnDesafio" else UI.MUTED))
	lines.add_child(UI.paragraph(text, UIKit.FONTE_CORPO, UI.TEXT))
	row.add_child(lines)
	row.add_child(UI.icon(Glyph.CHECK if done else Glyph.PLAY, 32, UI.ACCENT))
	UI.fill(host, row, "%s. %s" % [caption, text])
	return host


func _show_skills() -> void:
	_skills_sheet = SHEET.new()
	_skills_sheet.name = "TrainingSkills"
	_skills_sheet.title = tr("TRAINING_SKILLS")
	for section in GameCatalog.sections(GameCatalog.get_training_games()):
		var data := GamificationManager.training_skill(section.title)
		var block := UIKit.vbox(6)
		block.add_child(UI.label(tr(section.title), UI.FONT_SECTION))
		block.add_child(UI.paragraph(tr("TRAINING_SKILL_TOTAL") % [data.points, data.today]))
		_skills_sheet.content.add_child(block)
	_skills_sheet.content.add_child(UI.paragraph(tr("TRAINING_STATS") % [
		PlayerProfile.get_stat("training_points"), PlayerProfile.get_stat("training_best"),
		PlayerProfile.get_stat("training_days")]))
	_skills_sheet.content.add_child(UI.paragraph(tr("TRAINING_INFO")))
	_skills_sheet.open(_menu)


func _process(delta: float) -> void:
	_check += delta
	if _check < 1.0:
		return
	_check = 0
	if _day != Time.get_date_string_from_system():
		if is_instance_valid(_skills_sheet):
			_skills_sheet.close_sheet()
		_menu.call_deferred("_montar_lista")
