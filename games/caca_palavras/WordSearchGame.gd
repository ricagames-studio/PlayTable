extends BaseGame

const Board := preload("res://games/caca_palavras/WordSearchBoard.gd")
const List := preload("res://games/caca_palavras/WordList.gd")
const Sheet := preload("res://core/telas/HubSheet.gd")
const UI := preload("res://core/telas/HubUI.gd")
const SAVE := "word_search_v1_"

var state := {}
var duel := false
var _language := 0
var _engine: RefCounted
var _themes := []
var _topic := -1
var _next_topic := -1
var _hint: Button
var _mode: Button
var _topics: Button
var _sheet: Sheet

# A navegação pode descartar a cena antes de inseri-la na árvore.
@onready var board := Board.new()
@onready var words := List.new()
@onready var _header := Panel.new()
@onready var _title := Label.new()
@onready var _message := Label.new()
@onready var _seat := TableSeat.new()
@onready var _controls := HBoxContainer.new()
@onready var _feedback := Timer.new()
@onready var _thinking := Timer.new()


func _ready() -> void:
	use_room(TableRoom.FELT_TEAL)
	_language = maxi(0, ["pt", "en", "es"].find(TranslationServer.get_locale().left(2)))
	_build()
	if not ClassDB.class_exists("PlayTableWordSearch"):
		_unavailable(false)
		return
	_engine = ClassDB.instantiate("PlayTableWordSearch")
	_themes = JSON.parse_string(_engine.themes(_language))
	duel = bool(SaveManager.get_setting("word_search_duel", false))
	if _resume():
		_notice(tr("WS_RESUME"))
	else:
		_start_new_game()
	begin_match()


func _build() -> void:
	_header.add_theme_stylebox_override("panel", TableStyle.plate())
	for node in [board, _header, words, _controls, _seat, _feedback, _thinking]:
		add_child(node)
	board.name = "Grade"
	board.traced.connect(_select)
	board.preview.connect(_preview)
	words.name = "Palavras"
	_header.name = "Tema"
	_seat.custom_minimum_size = Vector2.ZERO
	_seat.persona = TableSeat.Persona.CLARA
	_seat.title = "Clara"
	_seat.hide()
	for label: Label in [_title, _message]:
		_header.add_child(label)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.add_theme_color_override("font_color", TableStyle.GOLD if label == _title else TableStyle.CREAM)
		label.add_theme_font_size_override("font_size", 32 if label == _title else 28)
	_controls.add_theme_constant_override("separation", 12)
	_topics = _button("Temas", _choose_theme)
	_topics.text = tr("WS_THEME")
	_mode = _button("Modo", _change_mode)
	_hint = _button("Dica", _give_hint, true)
	btn_restart = _button("Nova", restart_game, true)
	btn_restart.text = tr("WS_NEXT")
	btn_restart.hide()
	_thinking.one_shot = true
	_thinking.timeout.connect(_opponent)
	_feedback.one_shot = true
	_feedback.timeout.connect(_preview.bind(""))
	register_mobile_band(board, &"content", 0)
	resized.connect(_arrange.call_deferred)
	top_bar.help_pressed.connect(board.cancel)


func _button(id: String, action: Callable, primary := false) -> Button:
	var button := UIKit.botao("")
	button.name = id
	button.custom_minimum_size.y = UIKit.TOQUE_MIN
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UIKit.conectar_toque(button, action)
	TableStyle.style_button(button, primary)
	_controls.add_child(button)
	return button


func _key() -> String:
	return SAVE + str(_language) + ("_duel" if duel else "_solo")


func _resume() -> bool:
	var saved: Variant = SaveManager.get_setting(_key(), "")
	if not saved is String or saved.is_empty() or not _engine.resume(saved, _language):
		return false
	_reset()
	_refresh()
	return true


func _reset() -> void:
	board.cancel()
	_feedback.stop()
	_thinking.stop()
	game_over = false
	board.show()
	words.show()
	_controls.show()
	_mode.show()
	_topics.show()
	_hint.show()
	btn_restart.text = tr("WS_NEXT")
	btn_restart.hide()
	_seat.winner = false
	_seat.visible = duel
	_mode.text = tr("TAG_MODE_SOLO" if duel else "WS_DUEL")
	_mode.tooltip_text = tr("TAG_MODE_SOLO" if duel else "TAG_MODE_AI")


func _start_new_game() -> void:
	if _engine == null:
		return
	_reset()
	var level := DifficultyManager.get_level(game_id)
	if _next_topic < 0:
		_next_topic = (_topic + 1) % _themes.size() if _topic >= 0 else randi_range(0, _themes.size() - 1)
	SaveManager.erase_setting(_key())
	for attempt in 3:
		if _engine.start(_language, _next_topic, level, duel, randi()):
			_next_topic = -1
			_refresh()
			_preview("")
			return
	_unavailable(true)


func _unavailable(retry: bool) -> void:
	board.hide()
	words.hide()
	_seat.hide()
	_topics.hide()
	_mode.hide()
	_hint.hide()
	btn_restart.text = tr("WS_RETRY")
	btn_restart.visible = retry
	var area := get_mobile_hud_metrics().content_rect.grow(-20)
	_header.position = Vector2(area.position.x, area.get_center().y - 108)
	_header.size = Vector2(area.size.x, 92)
	_title.text = ""
	_message.position = Vector2.ZERO
	_message.size = _header.size
	_message.text = tr("WS_UNAVAILABLE")
	_controls.position = area.get_center() - Vector2(180, 0)
	_controls.size = Vector2(360, UIKit.TOQUE_MIN)


func _change_mode() -> void:
	duel = not duel
	SaveManager.set_setting("word_search_duel", duel)
	_begin_round()
	result_panel.dismiss()
	top_bar.mark_win(false)
	if _resume():
		_notice(tr("WS_RESUME"))
	else:
		_next_topic = _topic
		_start_new_game()
	begin_match()


func _choose_theme() -> void:
	board.cancel()
	_preview("")
	_sheet = Sheet.new()
	_sheet.title = tr("WS_PICK")
	var grid := UI.grid(2, 12)
	_sheet.content.add_child(grid)
	for i in _themes.size():
		var item := UI.button(_themes[i], _pick.bind(i), UI.Look.PRIMARY if i == _topic else UI.Look.PLAIN)
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(item)
	_sheet.open(self)


func _pick(topic: int) -> void:
	_sheet.close_sheet()
	var start := func() -> void:
		_next_topic = topic
		restart_game()
	if not game_over and (state.found > 0 or state.hints < 3):
		_confirm_restart(start)
	else:
		start.call()


func voltar_do_aparelho() -> bool:
	return Sheet.dismiss(self) or super.voltar_do_aparelho()


func _refresh(animate := false) -> void:
	state = JSON.parse_string(_engine.snapshot())
	_topic = int(state.save.recipe.topic)
	if state.finished:
		SaveManager.erase_setting(_key())
	else:
		# Preserva a semente inteira e o histórico para reproduzir os lances.
		SaveManager.set_setting(_key(), _engine.checkpoint())
	board.load_state(state, animate)
	words.state = state
	words.queue_redraw()
	var found := "%d/%d" % [state.found, state.words.size()]
	_title.text = "%s   ·   %s   ·   %s %d" % [_themes[_topic], found, tr("LEVEL"), state.save.recipe.level]
	_hint.text = "%s  ·  %d" % [tr("BTN_HINT_ICON"), state.hints]
	for button: Button in [_hint, _topics, _mode, btn_restart]:
		button.accessibility_name = button.text
	_hint.disabled = state.cpu or state.hint != null or state.hints <= 0
	_topics.disabled = state.cpu
	if duel:
		set_duel_score(int(state.scores[0]), int(state.scores[1]), "SCORE_YOU", "Clara")
		set_active_side(not state.cpu)
		_seat.active = state.cpu
	else:
		var best := int(PlayerProfile.per_game.get(game_id, {}).get("best_score", 0))
		if state.finished:
			best = maxi(best, int(state.scores[0]))
		set_counters([{"value": int(state.scores[0]), "label": "SCORE_POINTS"},
			{"value": best, "label": "SCORE_RECORD"}])
	if state.cpu:
		_thinking.start(0.95)
	_arrange()


func _give_hint() -> void:
	if _engine.hint():
		board.cancel()
		play_click()
		_refresh()
		_preview("")


func _preview(text: String) -> void:
	if state.is_empty() or game_over:
		return
	_feedback.stop()
	_message.add_theme_color_override("font_color", TableStyle.CREAM)
	_message.text = text if text else tr("WS_HINT" if state.hint != null else "WS_TRACE")
	_fit_label(_message)


func _notice(text: String, color := TableStyle.CREAM) -> void:
	_message.add_theme_color_override("font_color", color)
	_message.text = text
	_fit_label(_message)
	_feedback.start(1.8)


func _select(a: int, b: int) -> void:
	match _engine.select_word(a, b):
		"found":
			_scored()
		"miss":
			_refresh()
			AudioManager.play_error()
			_notice(tr("WS_MISS"), TableStyle.RED)
		"repeat":
			_notice(tr("WS_REPEAT"), TableStyle.GOLD)


func _opponent() -> void:
	if rules_panel.is_open() or (is_instance_valid(_sheet) and _sheet.visible):
		_thinking.start(0.25)
	elif _engine.opponent():
		_scored()


func _scored() -> void:
	_refresh(true)
	var word: Dictionary = state.words[int(state.last)]
	var mine: bool = word.owner == 1
	if mine:
		AudioManager.play_card_match()
	else:
		AudioManager.play_piece_place()
	_notice(tr("WS_FOUND" if mine else "WS_RIVAL") % [word.text, word.points], Board.MINE if mine else Board.RIVAL)
	if not state.finished:
		return
	_feedback.stop()
	_hint.hide()
	var score := int(state.scores[0])
	var other := int(state.scores[1])
	var won := score > other
	var summary := tr("WS_DUEL_RESULT") % [score, other] if duel else tr("WS_RESULT") % [state.found, score]
	if duel:
		_seat.react(signi(other - score))
	if won:
		AudioManager.play_win()
	finish_game(summary, won, {
		"mode": "ai" if duel else "solo", "draw": score == other, "score": score,
		"training_level": int(state.save.recipe.level),
		"errors": int(state.save.errors), "perfect": won and state.hints == 3 and state.save.errors == 0,
		"close_call": duel and absi(score - other) <= 2,
	})


func _layout_mobile_bands() -> void:
	super._layout_mobile_bands()
	_arrange()


func _fit_label(label: Label) -> void:
	var measured := label.get_theme_default_font().get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
	var px := floori(32 * (label.size.x - 8) / maxf(1.0, measured))
	label.add_theme_font_size_override("font_size", clampi(px, 20, 32 if label == _title else 28))


func _arrange() -> void:
	if not is_node_ready() or mobile_hud_metrics == null or state.is_empty():
		return
	var area := mobile_hud_metrics.content_rect.grow(-16)
	var wide := area.size.x > area.size.y * 1.08
	var foot := _controls.get_combined_minimum_size().y
	var gap := 14.0
	var col := area
	var side := minf(area.size.y, area.size.x * 0.56) if wide else area.size.x
	if wide:
		col.position.x += side + 24
		col.size.x -= side + 24
	words.columns = 2 if col.size.x < 650 or state.words.size() == 8 else 3
	var rows := ceili(float(state.words.size()) / words.columns)
	var list_height := rows * 46.0 + 20
	if not wide:
		side = minf(side, area.size.y - 96 - list_height - foot - 3 * gap)
	var free := area.size.y - foot - list_height - 2 * gap - (0.0 if wide else side + gap)
	var head := minf(free, 172.0 if duel else 122.0)
	var spare := maxf(0, free - head)
	var top := col.position.y + spare * 0.5
	var seat_width := minf(180, head) if duel else 0.0
	var width := col.size.x - seat_width
	_header.position = Vector2(col.position.x, top + (head - minf(head, 112)) * 0.5)
	_header.size = Vector2(width, minf(head, 112))
	for label: Label in [_title, _message]:
		label.position = Vector2(8, 4 if label == _title else _header.size.y * 0.5 - 2)
		label.size = Vector2(width - 16, _header.size.y * 0.5 - 4)
		_fit_label(label)
	_seat.position = Vector2(col.end.x - seat_width + 8, top)
	_seat.size = Vector2(maxf(0, seat_width - 8), head)
	board.position = Vector2(area.position.x + (area.size.x - side) * 0.5, top + head + gap)
	if wide:
		board.position = Vector2(area.position.x, area.get_center().y - side * 0.5)
	board.size = Vector2.ONE * side
	var list_top := top + head + gap if wide else board.position.y + side + gap
	words.position = Vector2(col.position.x, list_top)
	words.size = Vector2(col.size.x, list_height + minf(spare * 0.25, rows * 18.0))
	_controls.position = Vector2(col.position.x, words.position.y + words.size.y + gap)
	_controls.size = Vector2(col.size.x, foot)
	room.room_share = clampf((top + head - area.position.y) / area.size.y, 0.10, 0.30)
