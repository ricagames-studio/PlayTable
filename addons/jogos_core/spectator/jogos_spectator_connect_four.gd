class_name JogosSpectatorConnectFour
extends "res://addons/jogos_core/spectator/jogos_spectator_schema.gd"

## Validador de referência do piloto: `playtable/quatro_em_linha`.
##
## Grade 7x6 linha a linha, de cima para baixo (índice = linha * 7 + coluna).
## 0 vazio, 1 vermelho, 2 amarelo; o vermelho começa. Turno e resultado são
## conferidos contra a grade, nunca aceitos só porque o produtor afirmou.

const GAME_ID: String = "playtable/quatro_em_linha"
const COLUMNS: int = 7
const ROWS: int = 6
const CELLS: int = 42
const RED: int = 1
const YELLOW: int = 2

const PLAYING: String = "playing"
const RED_WON: String = "red"
const YELLOW_WON: String = "yellow"
const DRAW: String = "draw"

## Horizontal, vertical e as duas diagonais (x = coluna, y = linha).
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1),
]


## Monta o estado público a partir de uma grade confirmada pela regra do jogo.
## Devolve `{}` se a grade for impossível. O produtor deve comparar `result`
## com o desfecho da própria regra antes de publicar.
static func describe(board: Array[int]) -> Dictionary:
	if board.size() != CELLS or not _find_problem(board).is_empty():
		return {}
	var result: String = _result_of(board)
	var turn: int = 0
	if result == PLAYING:
		turn = RED if board.count(RED) == board.count(YELLOW) else YELLOW
	return {"board": board.duplicate(), "turn": turn, "result": result}


func game_id() -> String:
	return GAME_ID


func fields() -> PackedStringArray:
	return PackedStringArray(["board", "turn", "result"])


func normalize_state(raw: Dictionary) -> Dictionary:
	last_error = ""
	var board: Array[int] = _read_board(raw["board"])
	if board.is_empty():
		last_error = "board"
		return {}
	last_error = _find_problem(board)
	if not last_error.is_empty():
		return {}
	var expected: Dictionary = describe(board)
	if typeof(raw["result"]) != TYPE_STRING or raw["result"] != expected["result"]:
		last_error = "result"
		return {}
	if read_int(raw["turn"], 0, YELLOW) != expected["turn"]:
		last_error = "turn"
		return {}
	return expected


func check_transition(previous: Dictionary, next: Dictionary) -> String:
	if is_terminal(previous):
		return "transition"
	var before: Array[int] = previous["board"]
	var after: Array[int] = next["board"]
	var added: int = 0
	for index: int in range(CELLS):
		if before[index] == after[index]:
			continue
		if before[index] != 0 or after[index] != previous["turn"]:
			return "transition"
		added += 1
	return "" if added == 1 else "transition"


func is_terminal(state: Dictionary) -> bool:
	return state["result"] != PLAYING


static func _read_board(value: Variant) -> Array[int]:
	var board: Array[int] = []
	if typeof(value) != TYPE_ARRAY:
		return board
	var cells: Array = value
	if cells.size() != CELLS:
		return board
	for cell: Variant in cells:
		var piece: int = read_int(cell, 0, YELLOW)
		if piece < 0:
			board.clear()
			return board
		board.append(piece)
	return board


static func _find_problem(board: Array[int]) -> String:
	for index: int in range(CELLS - COLUMNS):
		if board[index] != 0 and board[index + COLUMNS] == 0:
			return "gravity"
	var lead: int = board.count(RED) - board.count(YELLOW)
	if lead != 0 and lead != 1:
		return "counts"
	var red_line: bool = _has_line(board, RED)
	var yellow_line: bool = _has_line(board, YELLOW)
	if red_line and yellow_line:
		return "victory"
	if red_line and (lead != 1 or not _ends_on_last_piece(board, RED)):
		return "victory"
	if yellow_line and (lead != 0 or not _ends_on_last_piece(board, YELLOW)):
		return "victory"
	return ""


static func _result_of(board: Array[int]) -> String:
	if _has_line(board, RED):
		return RED_WON
	if _has_line(board, YELLOW):
		return YELLOW_WON
	return PLAYING if board.has(0) else DRAW


## A partida para na primeira linha de quatro. Logo, alguma peça do topo do
## vencedor, se retirada, precisa desfazer todas as linhas dele.
static func _ends_on_last_piece(board: Array[int], player: int) -> bool:
	for column: int in range(COLUMNS):
		for row: int in range(ROWS):
			var index: int = row * COLUMNS + column
			if board[index] == 0:
				continue
			if board[index] == player:
				var before: Array[int] = board.duplicate()
				before[index] = 0
				if not _has_line(before, player):
					return true
			break
	return false


static func _has_line(board: Array[int], player: int) -> bool:
	for row: int in range(ROWS):
		for column: int in range(COLUMNS):
			for direction: Vector2i in DIRECTIONS:
				if _is_line(board, player, Vector2i(column, row), direction):
					return true
	return false


static func _is_line(
		board: Array[int], player: int, start: Vector2i, direction: Vector2i) -> bool:
	var end: Vector2i = start + direction * 3
	if end.x < 0 or end.x >= COLUMNS or end.y >= ROWS:
		return false
	for step: int in range(4):
		var cell: Vector2i = start + direction * step
		if board[cell.y * COLUMNS + cell.x] != player:
			return false
	return true
