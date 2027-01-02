extends RefCounted

## O que o público pode ver de uma tentativa individual ou de um desafio, no
## formato `view` do perfil v1. Cobre os onze jogos solo do catálogo, sem os
## simuladores.
##
## Só lê a cena, e nada aqui liga transmissão ou mexe em progresso. Cada jogo
## copia os valores públicos um a um: solução, minas, estoque, faces fechadas,
## anotações e dicas nunca saem. Na dúvida a resposta é vazia.
##
## `turn` é 1 enquanto a pessoa joga e 0 no fim. Sem adversário, `scores` são os
## contadores da tentativa, na ordem descrita em cada função. O relógio vai em
## segundos inteiros.

const View := preload("res://core/spectator/TVBoardView.gd")
const Cards := preload("res://core/spectator/TVSoloCards.gd")

## Os jogos daqui e os campos que a cena precisa ter.
const NEEDS := {
	"solitario": ["grid_data", "shell"],
	"campo_minado": ["grid_data", "game_won", "total_minas", "game_timer", "_origin"],
	"sudoku": ["cells_2d", "shell"],
	"caca_palavras": ["state"],
	"palavras_cruzadas": ["state"],
	"cruzadinha_express": ["state"],
	"hanoi": ["pegs", "disk_count", "move_count", "is_auto_solving", "_manual_pegs", "shell"],
	"caminho_numerico": ["num_board", "current_puzzle", "total_score", "time_remaining"],
	"paciencia": ["stock", "waste", "foundations", "tableau", "moves_count"],
	"paciencia_spider": ["stock", "tableau", "completed_runs", "moves_count", "shell"],
	"onde_esta_as": ["state", "_cards", "_history", "_swap_step", "_choosing"],
}

const CLOSED := -1
const FLAG := -2
const WRONG_FLAG := -3
const MINE := 9
const HIT_MINE := 10

## Cada dono de uma letra soma 32: 1 da pessoa, 2 da Clara.
const OWNER_STEP := 32
const LETTERS := 27

## Giro de Palavras: o passo entre linhas nos índices do motor, e os códigos.
const CROSS_SIDE := 11
const CROSS_OUTSIDE := -1
const CROSS_CLOSED := 0
const CROSS_HINT := 1
const CROSS_FOUND := 2

const OBSTACLE := -1
const PORTAL := -2
const FEATURE_STEP := 16
const STAR := 1
const BRIDGE := 2
const ARROWS := {Vector2i.UP: 3, Vector2i.RIGHT: 4, Vector2i.DOWN: 5, Vector2i.LEFT: 6}


## A `view` da tentativa, ou `{}` se o jogo não é daqui, a cena é de outro jogo
## ou o estado ainda não está montado.
static func project(game_id: String, table: Node) -> Dictionary:
	if not is_instance_valid(table) or not NEEDS.has(game_id) or table.get("game_id") != game_id:
		return {}
	if not table.get("game_over") is bool:
		return {}
	for property: String in NEEDS[game_id]:
		if table.get(property) == null:
			return {}
	var view := {}
	match game_id:
		"solitario": view = _solitario(table)
		"campo_minado": view = _campo_minado(table)
		"sudoku": view = _sudoku(table)
		"caca_palavras": view = _caca_palavras(table)
		"palavras_cruzadas": view = _palavras_cruzadas(table)
		"cruzadinha_express": view = _express(table)
		"hanoi": view = _hanoi(table)
		"caminho_numerico": view = _caminho_numerico(table)
		"paciencia": view = Cards.paciencia(table)
		"paciencia_spider": view = Cards.paciencia_spider(table)
		"onde_esta_as": view = Cards.onde_esta_as(table)
	return view if View.is_valid(view) else {}


## Os valores representam casas e marcas públicas. Letras, pistas, soluções,
## pacote, calendário e histórico pessoal nunca saem do aparelho.
static func _express(table: Node) -> Dictionary:
	var state: Variant = table.state
	if not state is Dictionary or not state.get("finished") is bool:
		return {}
	var rows := _whole(state.get("height"), 9)
	var cols := _whole(state.get("width"), 9)
	if not ((rows == 5 and cols == 6) or (rows >= 7 and rows == cols)):
		return {}
	var letters: Variant = state.get("letters")
	var marks: Variant = state.get("marks")
	var words: Variant = state.get("words")
	var size := rows * cols
	if not letters is String or not marks is String or letters.length() != size or marks.length() != size:
		return {}
	if not words is Array or words.is_empty() or words.size() > size:
		return {}
	var solved := _whole(state.get("solved"), words.size())
	var score := _whole(state.get("score"), 100)
	if solved < 0 or score < 0 or state.finished != (solved == words.size()):
		return {}
	var cells: Array = []
	cells.resize(size)
	cells.fill(CROSS_OUTSIDE)
	for word: Variant in words:
		if not word is Dictionary:
			return {}
		var places: Variant = _wholes(word.get("cells"), size - 1)
		if places == null or places.size() < 2:
			return {}
		for at: int in places:
			match marks[at]:
				" ": cells[at] = CROSS_CLOSED if letters[at] == " " else 3
				"?": cells[at] = CROSS_HINT
				"+": cells[at] = CROSS_FOUND
				"!": cells[at] = 4
				_: return {}
	return View.make("grid", rows, cols, cells, 1, [solved, words.size(), score], state.finished)


## 7 × 7: -1 fora da cruz, 0 furo vazio e 1 esfera. Desfazer volta a posição.
## Contadores: esferas e relógio.
static func _solitario(table: Node) -> Dictionary:
	var cells := View.ints(table.grid_data.cells, 49, -1, 1)
	return View.make("grid", 7, 7, cells, 1, [cells.count(1), table.shell.timer.get_time()], table.game_over)


## Casa fechada é -1, bandeira -2 e aberta o número de minas em volta. Que há
## mina numa casa só se sabe na derrota, quando a mesa também as mostra: 9, 10
## na que estourou e -3 na bandeira errada. Contadores: bandeiras, minas do
## campo e relógio.
static func _campo_minado(table: Node) -> Dictionary:
	var grid: Grid2D = table.grid_data
	var lost: bool = table.game_over and not table.game_won
	var cells: Array = []
	var flags := 0
	for i in grid.cells.size():
		var cell: Dictionary = grid.cells[i]
		if cell.is_flagged:
			flags += 1
			cells.append(WRONG_FLAG if lost and not cell.is_mine else FLAG)
		elif cell.is_revealed:
			cells.append(cell.adjacent_mines)
		elif lost and cell.is_mine:
			cells.append(HIT_MINE if grid.get_coord(i) == table._origin else MINE)
		else:
			cells.append(CLOSED)
	return View.make("grid", grid.rows, grid.cols, cells, 1,
		[flags, table.total_minas, table.game_timer.get_time()], table.game_over)


## Pista impressa positiva, número da pessoa negativo e 0 em branco. Anotação
## conta como branco. Contadores: casas preenchidas e relógio.
static func _sudoku(table: Node) -> Dictionary:
	var cells: Array = []
	for row: Array in table.cells_2d:
		for cell: Variant in row:
			if not is_instance_valid(cell):
				return {}
			cells.append(cell.value if cell.is_fixed else -cell.value)
	cells = View.ints(cells, 81, -9, 9)
	return View.make("grid", 9, 9, cells, 1,
		[81 - cells.count(0), table.shell.timer.get_time()], table.game_over)


## A letra de cada casa, A = 1 a Z = 26 e Ñ = 27, mais 32 se a pessoa já a
## marcou e mais 64 se foi a Clara. Onde estão as palavras que faltam não sai,
## nem a casa acesa pela dica. O placar são os pontos, e no duelo a Clara é o
## lado 2.
static func _caca_palavras(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if not state.has_all(["side", "letters", "words", "scores", "cpu", "finished", "save"]):
		return {}
	var side := int(state.side)
	var letters := str(state.letters)
	if side < 1 or side > View.MAX_SIDE or letters.length() != side * side:
		return {}
	var owners: Array = []
	owners.resize(letters.length())
	owners.fill(0)
	for word: Dictionary in state.words:
		var owner := int(word.owner)
		if owner == 0:
			continue
		for at: Variant in word.cells:
			owners[int(at)] |= owner
	var cells: Array = []
	for i in letters.length():
		var code := LETTERS if letters[i] == "Ñ" else letters.unicode_at(i) - 64
		if code < 1 or code > LETTERS:
			return {}
		cells.append(code + OWNER_STEP * int(owners[i]))
	var scores: Array = [int(state.scores[0])]
	if state.save.recipe.duel:
		scores.append(int(state.scores[1]))
	return View.make("grid", side, side, cells, 2 if state.cpu else 1, scores, state.finished)


## Só a forma da cruzada: -1 fora dela, 0 casa fechada, 1 aberta por dica e 2 de
## palavra achada. Nenhuma letra sai, nem das casas abertas, e o texto das
## palavras nem é lido. Fase, moedas e palavras extras também ficam de fora.
## Contadores: palavras achadas, total de palavras e pontos.
static func _palavras_cruzadas(table: Node) -> Dictionary:
	var state: Variant = table.state
	if not state is Dictionary or not state.get("finished") is bool:
		return {}
	var board: Variant = state.get("board")
	var progress: Variant = state.get("progress")
	if not board is Dictionary or not progress is Dictionary:
		return {}
	var words: Variant = board.get("words")
	if not words is Array or words.is_empty():
		return {}
	var cols := _whole(board.get("width"), CROSS_SIDE)
	var rows := _whole(board.get("height"), CROSS_SIDE)
	var score := _whole(progress.get("score"), View.MAX_SCORE)
	var last_cell := CROSS_SIDE * CROSS_SIDE - 1
	var found: Variant = _wholes(progress.get("found"), words.size() - 1)
	var revealed: Variant = _wholes(progress.get("revealed"), last_cell)
	if cols < 1 or rows < 1 or score < 0 or found == null or revealed == null:
		return {}
	if state.finished != (found.size() == words.size()):
		return {}

	var cells: Array = []
	cells.resize(rows * cols)
	cells.fill(CROSS_OUTSIDE)
	for i: int in words.size():
		if not words[i] is Dictionary:
			return {}
		var places: Variant = _wholes(words[i].get("cells"), last_cell)
		if places == null or not _is_line(places):
			return {}
		var code := CROSS_FOUND if i in found else CROSS_CLOSED
		for at: int in places:
			var index := _cross_index(at, rows, cols)
			if index < 0:
				return {}
			cells[index] = maxi(cells[index], code)
	for at: int in revealed:
		var index := _cross_index(at, rows, cols)
		if index < 0 or cells[index] == CROSS_OUTSIDE:
			return {}
		cells[index] = maxi(cells[index], CROSS_HINT)
	return View.make("grid", rows, cols, cells, 1,
		[found.size(), words.size(), score], state.finished or table.game_over)


## Da casa do motor, com 11 por linha, para a da vista. -1 se não cabe nela.
static func _cross_index(at: int, rows: int, cols: int) -> int:
	var x := at % CROSS_SIDE
	var y := floori(float(at) / CROSS_SIDE)
	return y * cols + x if x < cols and y < rows else -1


## Casas seguidas para a direita, sem virar a linha, ou para baixo.
static func _is_line(places: Array) -> bool:
	if places.size() < 2:
		return false
	var step: int = places[1] - places[0]
	if step != 1 and step != CROSS_SIDE:
		return false
	for k in places.size():
		if places[k] != places[0] + k * step:
			return false
	return step == CROSS_SIDE or places[0] % CROSS_SIDE + places.size() <= CROSS_SIDE


## Inteiro de 0 a `high`, ou -1. O JSON do motor chega com os números em float.
static func _whole(value: Variant, high: int) -> int:
	if not (value is int or value is float) or value < 0 or value > high:
		return -1
	return int(value) if value == int(value) else -1


## Lista de inteiros de 0 a `high` sem repetição, ou nulo.
static func _wholes(source: Variant, high: int) -> Variant:
	if not source is Array:
		return null
	var out: Array = []
	for value: Variant in source:
		var number := _whole(value, high)
		if number < 0 or number in out:
			return null
		out.append(number)
	return out


## Uma coluna por pino e uma linha por altura, com a base embaixo: 1 é o menor
## disco e 0 é vazio. A demonstração automática não é a tentativa da pessoa e
## entregaria a solução: enquanto ela roda, vale a torre deixada. Contadores:
## jogadas e relógio.
static func _hanoi(table: Node) -> Dictionary:
	var pegs: Array = table._manual_pegs if table.is_auto_solving else table.pegs
	var height: int = table.disk_count
	if pegs.size() != 3:
		return {}
	var cells: Array = []
	for level in range(height - 1, -1, -1):
		for peg: Array in pegs:
			cells.append(peg[level] if level < peg.size() else 0)
	return View.make("grid", height, 3, cells, 1,
		[table.move_count, table.shell.timer.get_time()], table.game_over)


## Duas grades do mesmo tamanho, uma sobre a outra. Em cima a prancha: -1
## obstáculo, -2 portal, ou o número impresso mais 16 vezes a marca da casa,
## que é 1 estrela, 2 ponte e 3 a 6 seta para cima, direita, baixo e esquerda.
## Embaixo o caminho feito: o passo em que cada casa foi pisada, 0 se não foi.
## Na ponte cruzada duas vezes fica o segundo passo, e o que falta na sequência
## é o primeiro. Contadores: pontos somados, fase e segundos que restam.
static func _caminho_numerico(table: Node) -> Dictionary:
	var model: RefCounted = table.num_board.model
	if model == null or not table.current_puzzle.has("level"):
		return {}
	var cols: int = model.grid_w
	var rows: int = model.grid_h
	if cols < 1 or rows < 1 or model.player_path.is_empty():
		return {}
	var board: Array = []
	for y in rows:
		for x in cols:
			var code := _path_cell(model, Vector2i(x, y))
			if code < PORTAL:
				return {}
			board.append(code)
	var walked: Array = []
	walked.resize(rows * cols)
	walked.fill(0)
	for step in model.player_path.size():
		var cell: Vector2i = model.player_path[step]
		walked[cell.y * cols + cell.x] = step + 1
	return View.make("grid", rows * 2, cols, board + walked, 1,
		[table.total_score, int(table.current_puzzle.level), ceili(table.time_remaining)], table.game_over)


## Abaixo de `PORTAL` quando o número impresso não cabe no código.
static func _path_cell(model: RefCounted, cell: Vector2i) -> int:
	if model.obstacles.has(cell):
		return OBSTACLE
	if model.portals.has(cell):
		return PORTAL
	var clue := int(model.clues.get(cell, 0))
	if clue < 0 or clue >= FEATURE_STEP:
		return PORTAL - 1
	var feature := 0
	if model.stars.has(cell):
		feature = STAR
	elif model.bridges.has(cell):
		feature = BRIDGE
	elif model.directional.has(cell):
		feature = ARROWS.get(model.directional[cell], 0)
	return clue + FEATURE_STEP * feature
