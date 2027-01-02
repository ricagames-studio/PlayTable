extends BaseGame

const UI := preload("res://core/telas/HubUI.gd")
const Sheet := preload("res://core/telas/HubSheet.gd")
const Board := preload("res://games/cruzadinha_express/ExpressBoard.gd")
const Controls := preload("res://games/cruzadinha_express/ExpressControls.gd")
const SAVE := "cruzadinha_pt_v1"
const PACKS := ["dia", "futebol", "comida", "cinema", "brasil", "mini"]

var state := {}
var _engine: RefCounted
var _sheet: Sheet
var _hint: Button
var _clues: Button
var _reset: Button

@onready var board := Board.new()
@onready var _toolbar := UIKit.hbox(10)
@onready var _heading := UI.trimmed("", 30)
@onready var _streak := UI.trimmed("", 26, Color("b9dfcf"))
@onready var _ribbon := PanelContainer.new()
@onready var _index := UI.label("", 26, TableStyle.GOLD)
@onready var _clue := UI.paragraph("", 26, TableStyle.CREAM)
@onready var _actions := UIKit.hbox(10)
@onready var _keys := Control.new()
@onready var _scroll := UIKit.rolagem()
@onready var _list := UIKit.vbox(8)
@onready var _feedback := Timer.new()
@onready var _summary := UIKit.vbox(10)
@onready var _result := UI.label("", 31, TableStyle.CREAM)
@onready var _gain := UI.label("", 27, TableStyle.GREEN)
@onready var _note := UI.label("", 26, Controls.LIGHT)
@onready var _continue := UI.button("", _more, UI.Look.PRIMARY)


func _ready() -> void:
	uses_result_panel = false
	use_room(Color("123f38")).room_share = 0.0
	if not ClassDB.class_exists("PlayTableExpress"):
		var error := UI.paragraph(tr("WS_UNAVAILABLE"), 30)
		add_child(error)
		error.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		error.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return
	_engine = ClassDB.instantiate("PlayTableExpress")
	_build()
	var saved: Variant = SaveManager.get_setting(SAVE, "")
	_engine.start(_today(), saved if saved is String else "")
	_open_board()
	if not game_over:
		begin_match()
	var calendar := Timer.new()
	add_child(calendar)
	calendar.timeout.connect(_rollover)
	calendar.start(15.0)


func _today() -> int:
	# O calendário segue a data local, inclusive na mudança do horário de verão.
	return floori(Time.get_unix_time_from_datetime_string(Time.get_date_string_from_system()) / 86400.0)


func _rollover() -> bool:
	if state.is_empty() or int(state.day) == _today():
		return false
	var previous: String = state.pack
	_engine.start(_today(), _engine.checkpoint())
	if previous != "dia":
		_engine.select_pack(previous, false)
	Sheet.dismiss(self)
	restart_game()
	return true


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color("07242073")
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	room.add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for node in [board, _toolbar, _ribbon, _actions, _keys, _scroll, _feedback, _summary]:
		add_child(node)
	board.name = "Grade"
	board.picked.connect(func(p: int) -> void: _play("cell", p))
	_toolbar.name = "Rodada"
	var caption := UIKit.vbox(-5)
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	caption.size_flags_stretch_ratio = 1.72
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	caption.add_child(_heading)
	caption.add_child(_streak)
	_toolbar.add_child(caption)
	var packs := Controls.button(tr("CE_THEMES"), _themes, Controls.PURPLE)
	packs.name = "Temas"
	_toolbar.add_child(packs)
	_clues = Controls.button("", _all_clues)
	_clues.name = "Pistas"
	_clues.size_flags_stretch_ratio = 1.22
	_toolbar.add_child(_clues)
	_ribbon.name = "PistaAtual"
	_ribbon.add_theme_stylebox_override("panel", UI.ring(UI.box(Color("102f2f"), 18, 6), Color("377669"), 2))
	var row := UIKit.hbox(6)
	_ribbon.add_child(row)
	for direction in [-1, 1]:
		var arrow := Controls.button("", _step.bind(direction))
		arrow.custom_minimum_size.x = 72
		arrow.size_flags_horizontal = SIZE_FILL
		TableGlyph.apply(arrow, TableGlyph.Kind.BACK if direction < 0 else TableGlyph.Kind.NEXT,
			tr("CE_PREV") if direction < 0 else tr("CE_NEXT"))
		row.add_child(arrow)
		if direction < 0:
			var text := UIKit.vbox(0)
			text.size_flags_horizontal = SIZE_EXPAND_FILL
			text.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_child(text)
			for label: Label in [_index, _clue]:
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				text.add_child(label)
	_keys.name = "Teclado"
	Controls.keyboard(_keys, _play)
	_actions.name = "Acoes"
	var check := Controls.button(tr("CE_CHECK"), _play.bind("check"), TableStyle.AMBER, TableStyle.DARK)
	check.name = "Conferir"
	_actions.add_child(check)
	_hint = Controls.button("", _play.bind("hint"))
	_hint.size_flags_stretch_ratio = 1.52
	_hint.name = "Revelar"
	_actions.add_child(_hint)
	_reset = Controls.button(tr("CE_CLEAR"), _confirm_clear)
	_reset.name = "Limpar"
	_reset.size_flags_stretch_ratio = 0.84
	_actions.add_child(_reset)
	_scroll.name = "Lista"
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_feedback.one_shot = true
	_feedback.timeout.connect(_show_clue)
	_summary.name = "Resultado"
	_summary.alignment = BoxContainer.ALIGNMENT_CENTER
	for line: Label in [_result, _gain, _note]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_summary.add_child(line)
	_summary.add_child(_continue)
	resized.connect(_arrange.call_deferred)
	register_mobile_band(board, &"content", 0)


func _start_new_game() -> void:
	_open_board()


func _open_board() -> void:
	_read()
	game_over = state.finished
	top_bar.mark_win(game_over)
	UI.clear(_list)
	for i in state.words.size():
		_list.add_child(Controls.clue(state.words[i], _play.bind("word", i), i == state.word))
	_refresh(true)
	_arrange.call_deferred()


func _read() -> void:
	state = JSON.parse_string(_engine.snapshot())
	SaveManager.set_setting(SAVE, _engine.checkpoint())


func _play(action: String, index := 0) -> void:
	if _rollover() or (game_over and action not in ["cell", "word", "duo"]):
		return
	var before := state
	# O toque em um cruzamento já confirmado serve para escolher a pista.
	# A primeira tecla digitada vai para a próxima casa livre dessa palavra.
	if action == "type" and state.marks[int(state.cursor)] in ["+", "?"]:
		_engine.play("word", int(state.word))
	_engine.play(action, index)
	_read()
	if state.finished and not before.finished:
		_complete()
	elif state.solved > before.solved:
		AudioManager.play_card_match()
	elif state.hints > before.hints:
		AudioManager.play_piece_place()
	_refresh(before.solved != state.solved or before.word != state.word, action in ["hint", "type"])
	if action == "check":
		var wrong: bool = "!" in state.marks
		_clue.text = tr("CE_WRONG" if wrong else ("CE_BLANK" if state.letters.strip_edges().is_empty() else "CE_OK"))
		_clue.add_theme_color_override("font_color", TableStyle.RED if wrong else TableStyle.GREEN)
		_feedback.start(1.6)


func _refresh(changed := false, typed := false) -> void:
	board.refresh(state, typed)
	set_counter(int(state.score), "SCORE_POINTS")
	_streak.text = "%d %s" % [state.streak, tr("CE_ONE_DAY" if state.streak == 1 else "CE_DAYS").to_lower()]
	var title := tr("CE_" + state.pack.to_upper())
	if state.pack == "dia":
		var date := Time.get_date_dict_from_system()
		title += "  ·  %02d/%02d" % [date.day, date.month]
	elif state.pack != "mini":
		title += "  ·  %d/%d" % state.levels[state.pack]
	_heading.text = title
	_clues.text = "%s  %d/%d" % [tr("CE_CLUES"), state.solved, state.words.size()]
	_clues.accessibility_name = _clues.text
	_hint.text = "%s  −%d" % [tr("CE_REVEAL"), state.price] if state.price > 0 else tr("CE_REVEAL")
	_hint.accessibility_name = _hint.text
	_hint.disabled = state.marks[int(state.cursor)] in ["+", "?"]
	_reset.disabled = state.letters.strip_edges().is_empty()
	_feedback.stop()
	_show_clue()
	if changed:
		for i in state.words.size():
			var row := _list.get_child(i) as Button
			row.visible = i != state.word
			Controls.update_clue(row, state.words[i], false)
	_actions.visible = not game_over
	_keys.visible = not game_over
	_summary.visible = game_over
	if game_over:
		_result.text = tr("CE_RESULT_ONE") % state.score if state.hints == 1 else tr("CE_RESULT") % [state.score, state.hints]
		_gain.visible = _training_points > 0
		_gain.text = tr("TRAINING_GAIN") % _training_points
		var levels: Array = state.levels[state.pack]
		_note.text = ""
		if state.pack == "dia":
			_note.text = tr("CE_TOMORROW")
		elif state.pack == "mini":
			_note.text = tr("CE_TRAIN")
		elif levels[0] == levels[1]:
			_note.text = tr("CE_FINISH_PACK")
		_note.visible = not _note.text.is_empty()
		_continue.text = tr("CE_THEMES" if state.pack == "dia" else ("CE_REPLAY" if levels[0] == levels[1] else "CE_MORE"))
	_arrange()


func _show_clue() -> void:
	var word: Dictionary = state.words[int(state.word)]
	var text := Controls.code(word) + "   ·   " + tr("CE_LENGTH") % word.cells.size()
	if state.duo and not game_over:
		text += "   ·   " + tr("CE_TURN") % (int(state.solved) % 2 + 1)
	if word.answer != "":
		text = Controls.code(word) + "   ·   " + word.answer
	_index.text = tr("CE_DONE") + "   ·   " + text if game_over else text
	_clue.text = word.clue
	_clue.add_theme_color_override("font_color", TableStyle.CREAM)


func _complete() -> void:
	AudioManager.play_win()
	if state.pack == "mini" or state.score == 0:
		game_over = true
		top_bar.mark_win(true)
		return
	finish_game(tr("CE_DONE"), true, {
		"mode": "versus" if state.duo else "solo",
		"score": int(state.score), "training_level": state.words.size() - 7,
		"errors": int(state.errors), "perfect": state.errors == 0 and state.hints == 0,
	})


func _step(delta: int) -> void:
	_play("word", posmod(int(state.word) + delta, state.words.size()))


func _choose(pack: String, next := false) -> void:
	Sheet.dismiss(self)
	if not _rollover() and _engine.select_pack(pack, next):
		restart_game()


func _more() -> void:
	if state.pack == "dia":
		_themes()
	else:
		_choose(state.pack, true)


func _new_sheet(title: String) -> void:
	_sheet = Sheet.new()
	_sheet.title = title
	_sheet.content.add_theme_constant_override("separation", 10)


func _themes() -> void:
	_new_sheet(tr("CE_MENU"))
	for pack in PACKS:
		var text := tr("CE_" + pack.to_upper())
		match pack:
			"dia": text = tr("CE_DAILY")
			"mini": text += "   ·   " + tr("CE_TRAIN")
			_: text += "   ·   %d/%d" % state.levels[pack]
		var b := UI.button(text, _choose.bind(pack), UI.Look.PRIMARY if pack == state.pack else UI.Look.PLAIN)
		b.name = pack
		_sheet.content.add_child(b)
	_sheet.content.add_child(UI.paragraph(tr("CE_SWITCH")))
	for duo in [false, true]:
		var b := UI.button(tr("CE_DUO" if duo else "CE_SOLO"), _mode.bind(duo),
			UI.Look.PRIMARY if state.duo == duo else UI.Look.PLAIN)
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 2.4 if duo else 1.0
		_sheet.footer.add_child(b)
	_sheet.open(self)


func _mode(duo: bool) -> void:
	_sheet.close_sheet()
	if state.duo != duo:
		_play("duo")


func _all_clues() -> void:
	_new_sheet(tr("CE_CLUES"))
	for i in state.words.size():
		_sheet.content.add_child(Controls.clue(state.words[i], _select_clue.bind(i), i == state.word))
	_sheet.open(self)


func _select_clue(i: int) -> void:
	_sheet.close_sheet()
	_play("word", i)


func _confirm_clear() -> void:
	_new_sheet(tr("CE_CONFIRM"))
	_sheet.content.add_child(UI.paragraph(tr("CE_WARNING")))
	var yes := UI.button(tr("CE_CLEAR"), func() -> void:
		_sheet.close_sheet()
		_play("clear"), UI.Look.PRIMARY)
	yes.size_flags_horizontal = SIZE_EXPAND_FILL
	_sheet.footer.add_child(yes)
	_sheet.open(self)


func voltar_do_aparelho() -> bool:
	return Sheet.dismiss(self) or super.voltar_do_aparelho()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or state.is_empty() or game_over:
		return
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return
	if (is_instance_valid(_sheet) and _sheet.visible) or (rules_panel and rules_panel.is_open()):
		return
	match event.keycode:
		KEY_BACKSPACE, KEY_DELETE: _play("erase")
		KEY_ENTER, KEY_KP_ENTER: _play("check")
		KEY_SPACE: _play("cell", int(state.cursor))
		KEY_TAB: _step(-1 if event.shift_pressed else 1)
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			var p := int(state.cursor)
			var dx := int(event.keycode == KEY_RIGHT) - int(event.keycode == KEY_LEFT)
			var dy := int(event.keycode == KEY_DOWN) - int(event.keycode == KEY_UP)
			if dx == 0 or (p % int(state.width) + dx) in range(int(state.width)):
				_play("cell", p + dx + dy * int(state.width))
		_:
			var letter := String.chr(event.unicode).to_upper()
			var accent := "ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ".find(letter)
			if accent >= 0:
				letter = "AAAAAEEEEIIIIOOOOOUUUUC"[accent]
			if letter.length() != 1 or letter < "A" or letter > "Z":
				return
			_play("type", letter.unicode_at(0))
	get_viewport().set_input_as_handled()


func _layout_mobile_bands() -> void:
	super._layout_mobile_bands()
	_arrange()


func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size


func _arrange() -> void:
	if not is_node_ready() or state.is_empty() or mobile_hud_metrics == null:
		return
	var area := mobile_hud_metrics.content_rect.grow(-14)
	area.size.y -= 12
	var wide := area.size.x > area.size.y * 1.08
	var gap := 10.0
	var panel := area
	var grid := area
	if wide:
		var span := minf(area.size.x, area.size.y * 2.48)
		grid.position.x += (area.size.x - span) * 0.5
		grid.size.x = minf(area.size.y * state.width / state.height, span * 0.49)
		panel.position.x = grid.end.x + gap * 2
		panel.size.x = span - grid.size.x - gap * 2
	var height := panel.size.y
	var toolbar := clampf(height * 0.065, 74, 88)
	var ribbon := 126.0
	var actions := clampf(height * 0.068, 72, 88)
	var keyboard := clampf(height * (0.27 if wide else 0.19), 180, 288)
	var bottom := maxf(220, _summary.get_combined_minimum_size().y) if game_over else keyboard + actions + gap
	_place(_toolbar, Rect2(panel.position, Vector2(panel.size.x, toolbar)))
	var start := _toolbar.position.y + toolbar + gap
	var stop := panel.end.y - bottom
	if not wide:
		grid.position.y = start
		grid.size.y = minf(area.size.x * state.height / state.width, stop - start - ribbon - gap * 2)
		start = grid.end.y + gap
	_place(board, grid)
	var extra := stop - start - ribbon - gap * 2
	_scroll.visible = extra >= 172
	if _scroll.visible:
		_place(_scroll, Rect2(panel.position.x, start + ribbon + gap, panel.size.x, extra))
	else:
		start += maxf(0, extra * 0.5)
	_place(_ribbon, Rect2(panel.position.x, start, panel.size.x, ribbon))
	if game_over:
		_place(_summary, Rect2(panel.position.x, stop, panel.size.x, bottom))
	else:
		_place(_actions, Rect2(panel.position.x, stop, panel.size.x, actions))
		_place(_keys, Rect2(panel.position.x, stop + actions + gap, panel.size.x, keyboard))
		Controls.fit_keys(_keys)
