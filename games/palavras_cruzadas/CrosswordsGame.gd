extends BaseGame

const Board := preload("res://games/palavras_cruzadas/CrosswordBoard.gd")
const Wheel := preload("res://games/palavras_cruzadas/LetterWheel.gd")
const Track := preload("res://games/palavras_cruzadas/BonusTrack.gd")
const Preview := preload("res://games/palavras_cruzadas/PracticePreview.gd")
const PaceSheet := preload("res://games/palavras_cruzadas/PaceSheet.gd")
const Sheet := preload("res://core/telas/HubSheet.gd")
const UI := preload("res://core/telas/HubUI.gd")
const SAVE := "crosswords_pt_v1"
const TIPS := [
	["caca_palavras", "RULES_WORD_SEARCH_GOAL", "RULES_WORD_SEARCH_TIP"],
	["sudoku", "RULES_SUDOKU_GOAL", "RULES_SUDOKU_TIP"],
	["memoria", "RULES_MEMORIA_SOLO_GOAL", "RULES_MEMORIA_SOLO_TIP"],
]

var state := {}
var _engine: RefCounted
var _sheet: Sheet
var _coins: Button
var _book: Button
var _pace: Button
var _hint: Button
var _watching := false
var _watch_bar: ProgressBar
var _watch_line: Label
var _demo: Preview
var _tip_index := 0
var _suspended := false
var _carry_ms := 0.0
var _clue := -1

@onready var board := Board.new()
@onready var wheel := Wheel.new()
@onready var track := Track.new()
@onready var _row := HBoxContainer.new()
@onready var _banner := Panel.new()
@onready var _message := Label.new()
@onready var _feedback := Timer.new()
@onready var _summary := UIKit.vbox(10)
@onready var _ending := UI.label("", 36, TableStyle.GOLD)
@onready var _meaning := UI.paragraph("", 26, TableStyle.CREAM)
@onready var _score := UI.label("", 26, TableStyle.CREAM)
@onready var _training := UI.label("", 28, TableStyle.GREEN)


func _ready() -> void:
	uses_result_panel = false
	use_room(TableRoom.FELT_TEAL)
	if not ClassDB.class_exists("PlayTableCrosswords"):
		var error := UI.paragraph(tr("WS_UNAVAILABLE"), 30)
		error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		error.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(error)
		error.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		return
	_engine = ClassDB.instantiate("PlayTableCrosswords")
	_build()
	var saved: Variant = SaveManager.get_setting(SAVE, "")
	if not saved is String or not _engine.start(saved):
		_engine.start("")
	_refresh()
	if state.finished:
		# A fase gravada já pagou o resultado. Reabrir nunca publica outra vitória.
		if state.progress.level < state.total:
			_start_new_game()
		else:
			game_over = true
			_show_summary()
	elif saved is String and not saved.is_empty() and not state.progress.found.is_empty():
		_notice(tr("CW_PREVIOUS"))
	if not game_over:
		begin_match()


func _build() -> void:
	for node in [board, wheel, _row, _banner, _summary, _feedback]:
		add_child(node)
	board.name = "Grade"
	wheel.name = "Roda"
	_row.name = "Acoes"
	_banner.name = "Palavra"
	_summary.name = "Resultado"
	board.picked.connect(_show_clue)
	wheel.changed.connect(_preview)
	wheel.submitted.connect(_play)
	wheel.shuffle_requested.connect(_shuffle)
	track.caught.connect(_catch)
	_row.add_theme_constant_override("separation", 10)
	_pace = _button("Ritmo", "", _settings)
	TableGlyph.apply(_pace, TableGlyph.Kind.FILTER, PaceSheet.caption("title"))
	_book = _button("Dicionario", tr("CW_BOOK"), _dictionary)
	track.custom_minimum_size = Vector2(100, UIKit.TOQUE_MIN)
	track.size_flags_horizontal = SIZE_EXPAND_FILL
	_row.add_child(track)
	_coins = _button("Moedas", "", _refill)
	_coins.icon = Track.piece(3)
	_coins.add_theme_constant_override("icon_max_width", 45)
	_coins.accessibility_name = tr("CW_COINS")
	_hint = _button("Dica", "", _give_hint, true)
	_hint.accessibility_name = tr("CW_HINT")
	_banner.add_theme_stylebox_override("panel", TableStyle.plate(Color("152227f5")))
	_banner.add_child(_message)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.clip_text = true
	_feedback.one_shot = true
	_feedback.timeout.connect(_instruction)
	_summary.alignment = BoxContainer.ALIGNMENT_CENTER
	_meaning.text_overrun_behavior = TextServer.OVERRUN_TRIM_WORD_ELLIPSIS
	for label: Label in [_ending, _meaning, _score, _training]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_summary.add_child(label)
	btn_restart = UI.button(tr("CW_NEXT"), restart_game, UI.Look.PRIMARY)
	_summary.add_child(btn_restart)
	_summary.hide()
	resized.connect(_arrange.call_deferred)
	top_bar.help_pressed.connect(wheel.cancel)
	register_mobile_band(board, &"content", 0)


func _button(id: String, text: String, action: Callable, primary := false) -> Button:
	var button := UIKit.botao(text)
	button.name = id
	UIKit.conectar_toque(button, action)
	TableStyle.style_button(button, primary)
	button.add_theme_font_size_override("font_size", 26)
	_row.add_child(button)
	return button


func _start_new_game() -> void:
	if _engine == null or not _engine.advance():
		return
	_feedback.stop()
	_clue = -1
	game_over = false
	_summary.hide()
	state = {}
	_refresh()


func _save() -> void:
	if _engine != null and not state.is_empty():
		SaveManager.set_setting(SAVE, _engine.checkpoint())


func _exit_tree() -> void:
	if not state.is_empty() and state.progress.bonus_left > 0:
		_save()
	super._exit_tree()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_suspended = true
		if is_node_ready():
			_save()
	elif what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_suspended = false


func _refresh(reveal := false, spin := false) -> void:
	# A grade e os verbetes só mudam na troca de fase. Nas jogadas, basta
	# ler o mesmo progresso que vai para o salvamento.
	var initial := state.is_empty()
	var checkpoint: String = _engine.checkpoint()
	var score_changed := initial
	var hint_changed := false
	if initial:
		state = JSON.parse_string(_engine.snapshot())
	else:
		var progress: Dictionary = JSON.parse_string(checkpoint)
		score_changed = state.progress.score != progress.score
		hint_changed = state.progress.revealed.size() != progress.revealed.size()
		state.progress = progress
		state.finished = progress.found.size() == state.board.words.size()
	state.price = _engine.hint_price()
	SaveManager.set_setting(SAVE, checkpoint)
	var p: Dictionary = state.progress
	if initial:
		board.load_state(state)
	elif reveal:
		board.show_answer()
	elif hint_changed:
		board.queue_redraw()
	track.set_progress(state)
	if wheel.letters != p.order:
		wheel.set_letters(p.order, spin)
	wheel.visible = not state.finished
	_pace.accessibility_name = PaceSheet.caption("title") + " · " + PaceSheet.caption(p.pace.mode)
	_pace.tooltip_text = _pace.accessibility_name
	_hint.text = PaceSheet.caption("free") if state.price == 0 else "%s  %d" % [tr("BTN_HINT_ICON"), state.price]
	_hint.accessibility_name = PaceSheet.caption("offer") if state.price == 0 else tr("CW_HINT") + " " + str(state.price)
	_hint.disabled = state.finished
	_coins.text = "%d +" % p.coins if not state.finished else str(int(p.coins))
	_coins.add_theme_font_size_override("font_size", 20 if p.coins >= 10000 else 26)
	_coins.disabled = state.finished
	_coins.accessibility_name = "%s %d" % [tr("CW_COINS"), p.coins]
	if score_changed:
		set_counters([{"value": int(p.level), "label": "CW_STAGE"},
			{"value": int(p.score), "label": "SCORE_POINTS"}])
	if initial:
		_arrange()
	_instruction()


func _show_text(value: String, color := TableStyle.CREAM, px := 30) -> void:
	_message.add_theme_color_override("font_color", color)
	_message.text = value
	_message.set_meta("font_px", px)
	_fit_message()


func _fit_message() -> void:
	var px := int(_message.get_meta("font_px", 30))
	var width := _message.get_theme_default_font().get_string_size(_message.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_message.add_theme_font_size_override("font_size", clampi(floori(px * (_message.size.x - 14) / maxf(width, 1.0)), 21, px))


func _instruction() -> void:
	if state.is_empty() or state.finished or not wheel.path.is_empty():
		return
	var p: Dictionary = state.progress
	if p.bonus_left > 0:
		match state.bonus:
			"ufo": _show_text(tr("CW_UFO"), TableStyle.GOLD)
			"monster": _show_text(tr("CW_AGAIN" if p.caught else "CW_MONSTER"), TableStyle.GOLD)
			"fuse": _show_text(tr("CW_FUSE") % p.bonus_left if p.bonus_left > 1 else tr("CW_FUSE_LAST"), TableStyle.GOLD)
	elif p.level == 1 and 1.0 not in p.found:
		_show_text(tr("CW_FIRST"))
	elif state.price == 0:
		_show_text(PaceSheet.caption("offer"), TableStyle.GOLD)
	elif p.found.is_empty():
		_show_text(tr("CW_TRACE"))
	else:
		_show_text(tr("CW_TRY"))


func _notice(value: String, color := TableStyle.GOLD, seconds := 1.6) -> void:
	_show_text(value, color)
	_feedback.start(seconds)


func _preview(value: String) -> void:
	_feedback.stop()
	if value.is_empty():
		_instruction()
	else:
		_show_text(value, TableStyle.GOLD, 41)


func _shuffle() -> void:
	_engine.shuffle_letters()
	AudioManager.play_shuffle()
	_refresh(false, true)


func _play(path: PackedInt32Array) -> void:
	if game_over:
		return
	var before := int(state.progress.coins)
	var fuse: bool = state.bonus == "fuse" and state.progress.bonus_left > 0
	var result: String = _engine.submit(path)
	if result == "ignored":
		return
	if result == "repeat":
		_notice(tr("CW_REPEAT"))
		return
	_refresh(result == "found")
	var p: Dictionary = state.progress
	if state.finished:
		_complete()
		return
	if result == "miss":
		AudioManager.play_error()
		if state.price == 0:
			_notice(PaceSheet.caption("offer"))
		else:
			_notice(tr("CW_EXPIRED" if fuse and not p.bonus_left else "CW_MISS"), TableStyle.RED)
		return
	var label: String
	if result == "extra":
		label = "%s  ·  %s" % [tr("CW_EXTRA"), _lookup(p.extras[-1]).text]
		AudioManager.play_chip_drop()
	else:
		label = state.board.words[int(p.found[-1])].entry.text
		_clue = -1
		AudioManager.play_card_match()
	if p.streak > 1:
		label += "  ·  " + tr("CW_STREAK") % p.streak
	_notice(tr("CW_DEFUSED") if fuse and result == "found" else "%s  +%d" % [label, p.coins - before], TableStyle.GREEN, 1.05)


func _give_hint() -> void:
	wheel.cancel()
	match _engine.hint(_clue):
		"empty": _refill()
		"shown": _notice(tr("CW_SHOWN"))
		"hint":
			AudioManager.play_piece_place()
			_refresh()


func _catch() -> void:
	var before := int(state.progress.coins)
	var result: String = _engine.bonus_tap()
	if result != "ignored":
		AudioManager.play_capture()
		_refresh()
		if result == "caught":
			_notice(tr("CW_CAUGHT") % (state.progress.coins - before), TableStyle.GREEN)


func _process(delta: float) -> void:
	if _suspended or state.is_empty() or game_over or rules_panel.is_open():
		return
	if not _watching and (track.kind not in ["ufo", "monster"] or (is_instance_valid(_sheet) and _sheet.visible)):
		return
	_carry_ms += minf(0.25, delta) * 1000
	var ms := floori(_carry_ms)
	_carry_ms -= ms
	var result: String = _engine.tick(ms)
	if _watching:
		_watch_bar.value += ms
		_demo.advance(_watch_bar.value / 1000.0)
		if _watch_bar.value >= state.preview_ms * 0.5:
			_watch_line.text = tr(TIPS[_tip_index][2])
		if result == "reward":
			_sheet.close_sheet()
			_refresh()
			AudioManager.play_chip_drop()
			_notice(tr("CW_CREDITED") % state.preview_coins, TableStyle.GREEN)
	else:
		track.remaining = maxi(0, track.remaining - ms)
		track.queue_redraw()
		if result == "escaped":
			_refresh()
			if wheel.path.is_empty():
				_notice(tr("CW_EXPIRED"))


func _complete() -> void:
	_feedback.stop()
	var p: Dictionary = state.progress
	AudioManager.play_win()
	finish_game(tr("CW_SOLVED") % p.level, true, {
		"score": int(p.score), "training_level": state.board.words.size() - 2,
		"errors": int(p.mistakes), "perfect": p.mistakes == 0 and p.revealed.is_empty(),
	})
	_show_summary()


func _show_summary() -> void:
	var p: Dictionary = state.progress
	var last: bool = p.level == state.total
	_show_text(tr("CW_FINISH") % state.total if last else tr("CW_SOLVED") % p.level, TableStyle.GREEN)
	var entry: Dictionary = state.board.words[int(p.found[-1])].entry
	_ending.text = entry.text
	_meaning.text = entry.meaning
	_score.text = tr("CW_TOTALS") % [p.score, p.extras.size(), p.earned]
	_training.visible = _training_points > 0
	_training.text = tr("TRAINING_GAIN") % _training_points
	btn_restart.text = tr("CW_REPLAY" if last else "CW_NEXT")
	btn_restart.show()
	_summary.show()
	_arrange()


func _new_sheet(title: String) -> void:
	wheel.cancel()
	_sheet = Sheet.new()
	_sheet.title = title


func _settings() -> void:
	wheel.cancel()
	var panel := PaceSheet.new()
	_sheet = panel
	panel.applied.connect(_set_pace)
	panel.display(self, state)


func _set_pace(mode: String, support: bool, bonuses: bool) -> void:
	if _engine.configure(mode, support, bonuses):
		_refresh()
		if not state.finished:
			_notice(PaceSheet.caption("title") + " · " + PaceSheet.caption(mode))


func _lookup(value: String) -> Dictionary:
	var key := GameMenu._plain(value).to_upper()
	var data: Variant = JSON.parse_string(_engine.lookup(key))
	return data if data is Dictionary else {}


func _definition(entry: Dictionary, prefix := "") -> void:
	_sheet.content.add_child(UI.label(prefix + entry.text, 30, TableStyle.GOLD))
	_sheet.content.add_child(UI.paragraph(entry.meaning, 27, TableStyle.CREAM))


func _dictionary() -> void:
	_new_sheet(tr("CW_BOOK_TITLE"))
	var p: Dictionary = state.progress
	_sheet.content.add_child(UI.label(tr("CW_HITS") % [p.level, state.total, p.extras.size()], 27))
	var search := UI.field("Buscar", tr("CW_SEARCH"))
	search.max_length = 9
	_sheet.content.add_child(search)
	var answer := UI.paragraph(tr("CW_SPELLING"), 26)
	_sheet.content.add_child(answer)
	search.text_changed.connect(func(value: String) -> void:
		var entry := _lookup(value)
		answer.text = tr("CW_SPELLING") if value.is_empty() else (tr("CW_MISS") if entry.is_empty() else "%s\n%s" % [entry.text, entry.meaning])
	)
	var found: Array = p.found.duplicate()
	found.reverse()
	for i in found:
		_definition(state.board.words[int(i)].entry)
	for extra in p.extras:
		_definition(_lookup(extra), tr("CW_EXTRA") + "  ·  ")
	_sheet.content.add_child(UI.paragraph("Wikcionário · pt.wiktionary.org · Wiktextract / Kaikki.org\nPlayTable · CC BY-SA 4.0 · creativecommons.org/licenses/by-sa/4.0/", 26))
	_sheet.open(self)


func _show_clue(indices: Array) -> void:
	_new_sheet(tr("CW_BOOK_TITLE"))
	_clue = -1
	for i in indices:
		var word: Dictionary = state.board.words[i]
		if float(i) in state.progress.found:
			_definition(word.entry)
		else:
			if _clue == -1:
				_clue = i
			_sheet.content.add_child(UI.label(tr("CW_CLUE") % word.cells.size(), 30, TableStyle.GOLD))
			_sheet.content.add_child(UI.paragraph(word.entry.meaning, 27, TableStyle.CREAM))
	_sheet.open(self)


func _refill() -> void:
	_new_sheet(tr("CW_COINS"))
	_sheet.content.add_child(UI.paragraph(tr("CW_EARN"), 28, TableStyle.CREAM))
	var watch := UI.button(tr("CW_WATCH") % [state.preview_ms / 1000, state.preview_coins], _watch, UI.Look.PRIMARY)
	watch.size_flags_horizontal = SIZE_EXPAND_FILL
	_sheet.footer.add_child(watch)
	_sheet.open(self)


func _watch() -> void:
	_sheet.close_sheet()
	_tip_index = (int(state.progress.level) - 1) % TIPS.size()
	var tip: Array = TIPS[_tip_index]
	_new_sheet(GameCatalog.bar_title(tip[0]))
	_demo = Preview.new()
	_sheet.content.add_child(_demo)
	_watch_line = UI.paragraph(tr(tip[1]), 27, TableStyle.CREAM)
	_sheet.content.add_child(_watch_line)
	_sheet.content.add_child(UI.paragraph(tr("CW_WATCHING") % state.preview_coins, 26))
	_watch_bar = UI.bar(0, int(state.preview_ms), UI.ACCENT, 16)
	_watch_bar.size_flags_horizontal = SIZE_EXPAND_FILL
	_sheet.footer.add_child(_watch_bar)
	_sheet.closed.connect(func() -> void:
		_watching = false
		_engine.preview(false)
	)
	_sheet.open(self)
	_demo.show_game(tip[0])
	_engine.preview(true)
	_watching = true


func voltar_do_aparelho() -> bool:
	return Sheet.dismiss(self) or super.voltar_do_aparelho()


func _layout_mobile_bands() -> void:
	super._layout_mobile_bands()
	_arrange()


func _arrange() -> void:
	if not is_node_ready() or state.is_empty() or mobile_hud_metrics == null:
		return
	var area := mobile_hud_metrics.content_rect.grow(-14)
	area.size.y -= maxf(18, area.size.y * 0.032)
	var gap := 14.0
	var height := _row.get_combined_minimum_size().y
	var wide := area.size.x > area.size.y * 1.06
	var head_width := minf(area.size.x, maxf(930.0, area.size.y * 1.5))
	_row.position = Vector2(area.get_center().x - head_width * 0.5, area.position.y)
	_row.size = Vector2(head_width, height)
	area.position.y += height + gap
	area.size.y -= height + gap
	var ribbon := 68.0
	var right := area
	var left := area
	if wide:
		left.size.x = (area.size.x - gap) * 0.51
		right.position.x = left.end.x + gap
		right.size.x = area.end.x - right.position.x
		var column_limit := maxf(486, area.size.y * 1.13)
		if left.size.x > column_limit:
			left.position.x += left.size.x - column_limit
			left.size.x = column_limit
			right.size.x = minf(right.size.x, column_limit)
	else:
		var desired := minf(area.size.x, (area.size.y - ribbon - 2 * gap) * 0.48)
		left.size.y = area.size.y - desired - 2 * gap - ribbon
		right.position.y = left.end.y + gap
		right.size.y = area.end.y - right.position.y
	board.position = left.position
	board.size = left.size
	_banner.position = right.position
	_banner.size = Vector2(right.size.x, ribbon)
	_message.position = Vector2(4, 0)
	_message.size = _banner.size - Vector2(8, 0)
	_fit_message()
	right.position.y += ribbon + gap
	right.size.y -= ribbon + gap
	var side := minf(right.size.x, right.size.y)
	wheel.size = Vector2.ONE * side
	wheel.position = right.get_center() - wheel.size * 0.5
	_meaning.visible = right.size.y >= 300
	_meaning.max_lines_visible = clampi(floori((right.size.y - 258) / 36), 1, 4)
	_summary.add_theme_constant_override("separation", 4 if right.size.y < 320 else 10)
	_summary.position = right.position
	_summary.size = right.size
	room.room_share = clampf((height + 24) / mobile_hud_metrics.content_rect.size.y, 0.10, 0.24)
