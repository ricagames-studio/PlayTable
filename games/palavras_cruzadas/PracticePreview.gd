extends CenterContainer

## Demonstrações locais. Só a roda controla o tempo e a recompensa.
## Reutilizar as peças sem abrir outra partida evita criar histórico ou XP.
const WordBoard := preload("res://games/caca_palavras/WordSearchBoard.gd")
const SudokuTile := preload("res://games/sudoku/SudokuCell.tscn")
const MemoryTile := preload("res://games/memoria/MemoryCard.gd")
const FLIPS := [[0.3, 0], [1.1, 1], [2.4, 0], [2.4, 1], [3.4, 2], [4.4, 0], [5.6, 1], [6.5, 3]]
var _search: RefCounted
var _board: WordBoard
var _targets: VBoxContainer
var _block: GridContainer
var _cards: Array[MemoryTile] = []
var _step := 0


func show_game(id: String) -> void:
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	match id:
		"caca_palavras":
			var row := UIKit.hbox(32)
			add_child(row)
			_board = WordBoard.new()
			_board.custom_minimum_size = Vector2.ONE * 296
			row.add_child(_board)
			_targets = UIKit.vbox(12)
			_targets.alignment = BoxContainer.ALIGNMENT_CENTER
			row.add_child(_targets)
			_search = ClassDB.instantiate("PlayTableWordSearch")
			var lang := maxi(0, ["pt", "en", "es"].find(TranslationServer.get_locale().left(2)))
			_search.start(lang, 0, 1, false, 128)
			_board.load_state(JSON.parse_string(_search.snapshot()))
			for i in 3:
				_targets.add_child(UIKit.rotulo(_board.state.words[i].text, 30, TableStyle.CREAM))
		"sudoku":
			var paper := PanelContainer.new()
			paper.add_theme_stylebox_override("panel", TableStyle.plate(Color("70543c")))
			add_child(paper)
			_block = GridContainer.new()
			_block.columns = 3
			paper.add_child(_block)
			for digit in [3, 5, 1, 8, 0, 6, 9, 2, 4]:
				var tile := PanelContainer.new()
				tile.add_theme_stylebox_override("panel", TableStyle.plate(Color("fff2cd"), Color.TRANSPARENT, 4))
				_block.add_child(tile)
				var cell := SudokuTile.instantiate() as SudokuCell
				tile.add_child(cell)
				cell.custom_minimum_size = Vector2.ONE * 72
				if digit > 0:
					cell.set_fixed_value(digit)
				else:
					cell.highlight(true)
		"memoria":
			var row := UIKit.hbox(18)
			add_child(row)
			var pair := [MemoryTile.CardSymbol.CROWN, MemoryTile.CardSymbol.RUBY]
			for symbol in pair + pair:
				var card := MemoryTile.new()
				card.symbol_type = symbol
				row.add_child(card)
				_cards.append(card)


func advance(seconds: float) -> void:
	if _board:
		if _step < 3 and seconds >= 1.2 + 2.3 * _step:
			var cells: Array = _board.state.words[_step].cells
			_search.select_word(int(cells[0]), int(cells[-1]))
			_board.load_state(JSON.parse_string(_search.snapshot()), true)
			_targets.get_child(_step).add_theme_color_override("font_color", WordBoard.HIGHLIGHTERS[_step])
			_step += 1
	elif _block:
		if _step == 0 and seconds >= 4.8:
			var missing: SudokuCell = _block.get_child(4).get_child(0)
			missing.set_user_value(7)
			missing.land()
			_step = 1
	elif not _cards.is_empty():
		while _step < FLIPS.size() and seconds >= FLIPS[_step][0]:
			var card := _cards[int(FLIPS[_step][1])]
			card.flip(_step not in [2, 3])
			_step += 1
