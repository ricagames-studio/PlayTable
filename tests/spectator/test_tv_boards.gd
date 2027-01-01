extends SceneTree

## As projeções públicas da TV, lidas das cenas de verdade.
##
##   godot --headless --path . -s tests/spectator/test_tv_boards.gd
##
## As posições finais são postas direto no estado, sem `finish_game()`: o teste
## não mexe no progresso de quem o roda.

const SCENES := {
	"jogo_da_velha": "res://games/jogo_da_velha/TicTacToeGame.tscn",
	"damas": "res://games/damas/CheckersGame.tscn",
	"xadrez": "res://games/xadrez/ChessGame.tscn",
	"reversi": "res://games/reversi/ReversiGame.tscn",
	"nim": "res://games/nim/NimGame.tscn",
	"mancala": "res://games/mancala/MancalaGame.tscn",
	"ludo": "res://games/ludo/LudoGame.tscn",
	"gamao": "res://games/gamao/BackgammonGame.tscn",
	"senet": "res://games/senet/SenetGame.tscn",
}
const LIMIT := 180.0


## A vista do `SocialMatch` sem depender da biblioteca nativa.
class DiceTable extends Node:
	var state := {}
	var game_over := false
	var _rolling := false
	var seat := 0

	func net_seat() -> int:
		return seat


## Sem tipo: `project` é estática do script carregado.
var _boards
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(LIMIT).timeout.connect(func() -> void:
		printerr("FALHA: o teste não terminou")
		quit(1))
	# Os autoloads só existem depois do primeiro quadro.
	await process_frame
	_boards = load("res://core/spectator/TVBoards.gd")
	for game_id: String in SCENES:
		var table: Node = load(SCENES[game_id]).instantiate()
		root.add_child(table)
		await process_frame
		var view := _project(game_id, table)
		_same(_project("damas" if game_id != "damas" else "nim", table), {}, "%s: cena de outro jogo" % game_id)
		if not view.is_empty():
			view.cells.fill(99)
			_that(_project(game_id, table).cells != view.cells, "%s: a view é uma cópia" % game_id)
		call("_" + game_id, table)
		table.game_over = true
		var over := _project(game_id, table)
		_same([over.get("finished"), over.get("turn")], [true, 0], "%s: encerrada" % game_id)
		table.queue_free()
		await process_frame
	_batalha_dados()
	_refusals()
	print("TV: %d verificações, %d falhas" % [_checks, _failures])
	quit(1 if _failures else 0)


func _jogo_da_velha(table: Node) -> void:
	table.vs_ai = false
	table.is_player_turn = true
	table.board.fill(0)
	_expect("jogo_da_velha", table, ["grid", 3, 3], 1, [0, 0], false, _zeros(9))
	table.board.cells[4] = 1
	table.is_player_turn = false
	_expect("jogo_da_velha", table, ["grid", 3, 3], 2, [0, 0], false, [0, 0, 0, 0, 1, 0, 0, 0, 0])
	table.board.cells.assign([1, 1, 1, 2, 2, 0, 0, 0, 0])
	table.score_x = 1
	_expect("jogo_da_velha", table, ["grid", 3, 3], 0, [1, 0], true, [1, 1, 1, 2, 2, 0, 0, 0, 0])
	table.board.cells.assign([1, 2, 1, 1, 2, 2, 2, 1, 1])
	_expect("jogo_da_velha", table, ["grid", 3, 3], 0, [1, 0], true, [1, 2, 1, 1, 2, 2, 2, 1, 1])


func _damas(table: Node) -> void:
	var start := [
		0, -1, 0, -1, 0, -1, 0, -1,
		-1, 0, -1, 0, -1, 0, -1, 0,
		0, -1, 0, -1, 0, -1, 0, -1,
		0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0,
		1, 0, 1, 0, 1, 0, 1, 0,
		0, 1, 0, 1, 0, 1, 0, 1,
		1, 0, 1, 0, 1, 0, 1, 0]
	_expect("damas", table, ["grid", 8, 8], 1, [12, 12], false, start)
	table.is_player_turn = false
	_expect("damas", table, ["grid", 8, 8], 2, [12, 12], false, start)
	# Em rede `is_player_turn` é "a vez daqui": vale o lado da mesa.
	table.em_rede = true
	table._lado_local = 1
	_expect("damas", table, ["grid", 8, 8], 1, [12, 12], false, start)
	table.grid_data.fill(0)
	table.grid_data.set_cell(0, 1, 2)
	var last := _zeros(64)
	last[1] = 2
	table._lado_local = -1
	_expect("damas", table, ["grid", 8, 8], 0, [1, 0], true, last)


func _xadrez(table: Node) -> void:
	var start := [-4, -2, -3, -5, -6, -3, -2, -4, -1, -1, -1, -1, -1, -1, -1, -1]
	start += _zeros(32) + [1, 1, 1, 1, 1, 1, 1, 1, 4, 2, 3, 5, 6, 3, 2, 4]
	table.estado = ChessRules.new_game()
	_expect("xadrez", table, ["grid", 8, 8], 1, [0, 0], false, start)
	# Mate do louco, com a dama preta em h4.
	var turn := 2
	for move: Array in [["f2", "f3"], ["e7", "e5"], ["g2", "g4"], ["d8", "h4"]]:
		table.estado = ChessRules.apply_move(table.estado,
			ChessRules.find_move(table.estado, ChessRules.sq(move[0]), ChessRules.sq(move[1])))
		var view := _project("xadrez", table)
		var mate: bool = move[1] == "h4"
		_same([view.get("turn"), view.get("finished")], [0 if mate else turn, mate], "xadrez: %s" % move[1])
		turn = 3 - turn
	_same(_project("xadrez", table).cells[ChessRules.sq("h4")], -5, "xadrez: dama em h4")


func _reversi(table: Node) -> void:
	var start := _zeros(64)
	start[27] = 2
	start[28] = 1
	start[35] = 1
	start[36] = 2
	_expect("reversi", table, ["grid", 8, 8], 1, [2, 2], false, start)
	table.is_player_turn = false
	_expect("reversi", table, ["grid", 8, 8], 2, [2, 2], false, start)
	table.vs_ai = false
	table.is_player_turn = true
	table._lado_local = 2
	_expect("reversi", table, ["grid", 8, 8], 2, [2, 2], false, start)
	table.grid_data.fill(1)
	table.grid_data.set_cell(7, 7, 2)
	var full := _zeros(64)
	full.fill(1)
	full[63] = 2
	_expect("reversi", table, ["grid", 8, 8], 0, [63, 1], true, full)


func _nim(table: Node) -> void:
	_expect("nim", table, ["grid", 3, 5], 1, [0, 0], false,
		[1, 1, 1, 0, 0, 1, 1, 1, 1, 0, 1, 1, 1, 1, 1])
	# Palitos no ar: a pilha já mudou e a vez da cena ainda não.
	table.heaps.assign([3, 4, 2])
	table.move_history.append({"heap": 2, "take": 3, "player": 1})
	table.current_turn = 1
	_expect("nim", table, ["grid", 3, 5], 2, [0, 0], false,
		[1, 1, 1, 0, 0, 1, 1, 1, 1, 0, 1, 1, 0, 0, 0])
	table.heaps.assign([0, 0, 0])
	table.is_misere = true
	_expect("nim", table, ["grid", 3, 5], 0, [0, 1], true, _zeros(15))
	table.is_misere = false
	_expect("nim", table, ["grid", 3, 5], 0, [1, 0], true, _zeros(15))


func _mancala(table: Node) -> void:
	_expect("mancala", table, ["track", 2, 8], 1, [0, 0], false,
		[0, 4, 4, 4, 4, 4, 4, 0, 0, 4, 4, 4, 4, 4, 4, 0])
	table.pits.assign([1, 2, 3, 4, 5, 6, 7, 8, 1, 2, 3, 4, 0, 2])
	table.is_player_turn = false
	_expect("mancala", table, ["track", 2, 8], 2, [7, 2], false,
		[2, 0, 4, 3, 2, 1, 8, 0, 0, 1, 2, 3, 4, 5, 6, 7])
	table.em_rede = true
	table._lado_local = 0
	_same(_project("mancala", table).get("turn"), 1, "mancala: em rede vale o lado da mesa")
	table.pits.assign([0, 0, 0, 0, 0, 0, 25, 0, 0, 0, 0, 0, 0, 23])
	_expect("mancala", table, ["track", 2, 8], 0, [25, 23], true,
		[23, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25])


func _ludo(table: Node) -> void:
	var start := _zeros(20)
	for i in 16:
		start[i] = -1
	_expect("ludo", table, ["track", 5, 4], 1, [0, 0, 0, 0], false, start)
	table.players_pawns = [[0, 5, -1, 32], [-1, -1, -1, -1], [27, 31, 32, 32], [-1, 3, -1, -1]]
	table.current_turn = 2
	table.last_roll = 6
	_expect("ludo", table, ["track", 5, 4], 3, [1, 0, 2, 0], false,
		[0, 5, -1, 32, -1, -1, -1, -1, 27, 31, 32, 32, -1, 3, -1, -1, 6, 0, 0, 0])
	table.players_pawns[2] = [32, 32, 32, 32]
	_expect("ludo", table, ["track", 5, 4], 0, [1, 0, 4, 0], true,
		[0, 5, -1, 32, -1, -1, -1, -1, 32, 32, 32, 32, -1, 3, -1, -1, 6, 0, 0, 0])


func _gamao(table: Node) -> void:
	var start := [
		5, 0, 0, 0, -3, 0, 0, -5, 0, 0, 0, 0, 2, 0,
		-5, 0, 0, 0, 3, 0, 0, 5, 0, 0, 0, 0, -2, 0]
	_expect("gamao", table, ["track", 3, 14], 1, [0, 0], false, start + _zeros(14))
	# Dado gasto fica negativo. A dupla vale quatro.
	table.current_player = 2
	table.dice_roll_result = BackgammonRules.roll_of(3, 5)
	table.available_moves.assign([5])
	_expect("gamao", table, ["track", 3, 14], 2, [0, 0], false, start + [-3, 5] + _zeros(12))
	table.dice_roll_result = BackgammonRules.roll_of(4, 4)
	table.available_moves.assign([4, 4])
	_same(_project("gamao", table).cells.slice(28, 33), [4, 4, -4, -4, 0], "gamao: dupla")
	table.dice_nodes[0].is_rolling = true
	_same(_project("gamao", table).cells.slice(28), _zeros(14), "gamao: dado no ar não aparece")
	table.dice_nodes[0].is_rolling = false
	table.dice_roll_result = {}
	table.available_moves.clear()
	var board: Array[int] = []
	board.resize(25)
	board.fill(0)
	board[1] = 2
	board[19] = -3
	table.game_state = {"board": board, "bar_white": 1, "bar_black": 2, "borne_white": 12, "borne_black": 10}
	var middle := _zeros(42)
	middle[6] = -2
	middle[7] = -3
	middle[13] = -10
	middle[20] = 1
	middle[26] = 2
	middle[27] = 12
	_expect("gamao", table, ["track", 3, 14], 2, [12, 10], false, middle)
	board[1] = 0
	table.game_state.bar_white = 0
	table.game_state.borne_white = 15
	middle[20] = 0
	middle[26] = 0
	middle[27] = 15
	_expect("gamao", table, ["track", 3, 14], 0, [15, 10], true, middle)


func _senet(table: Node) -> void:
	var start := [1, 2, 1, 2, 1, 2, 1, 2, 1, 2] + _zeros(30)
	_expect("senet", table, ["track", 4, 10], 1, [0, 0], false, start)
	for square in range(1, 31):
		table.board[square] = 0
	table.board[11] = 1
	table.board[20] = 2
	table.board[30] = 2
	table.player_borne_off = 4
	table.ai_borne_off = 3
	table.current_throw = 5
	table.is_player_turn = false
	var middle := _zeros(40)
	middle[10] = 2
	middle[19] = 1
	middle[29] = 2
	middle[30] = 5
	_expect("senet", table, ["track", 4, 10], 2, [4, 3], false, middle)
	table.board[11] = 0
	table.player_borne_off = 5
	middle[19] = 0
	_expect("senet", table, ["track", 4, 10], 0, [5, 3], true, middle)


func _batalha_dados() -> void:
	var table := DiceTable.new()
	var all := [1, 2, 3, 4, 5, 6]
	_same(_project("batalha_dados", table), {}, "batalha_dados: sem partida")
	table.state = {"names": ["Você", "Ana", "Léo"], "round": 1, "dice": [2, 5], "points": 7,
		"score": [0, 0, 0], "pick": null, "ready": [false, true, true], "picks": null, "winner": null,
		"available": [all, all, all], "finished": false}
	var start := all_faces(3) + [2, 5, 1, 0, 0, 0, 0]
	_expect("batalha_dados", table, ["dice", 4, 7], 0, [0, 0, 0], false, start)
	# Escolher em segredo não muda nada para o público.
	for secret in [1, 6]:
		table.state.pick = secret
		table.state.ready = [true, true, false]
		_expect("batalha_dados", table, ["dice", 4, 7], 0, [0, 0, 0], false, start)
	table._rolling = true
	_same(_project("batalha_dados", table).cells.slice(21, 23), [0, 0], "batalha_dados: dados no ar")
	table._rolling = false
	# A mesma rodada revelada, vista da cadeira 1 e da cadeira 2.
	var revealed := [
		-4, 1, 2, 3, 0, 5, 6,
		-4, 1, 2, 3, 0, 5, 6,
		3, 1, 2, 0, 4, 5, 6,
		2, 5, 1, 0, 0, 0, 0]
	var tied := [1, 2, 3, 5, 6]
	var alone := [1, 2, 4, 5, 6]
	table.seat = 1
	table.state.merge({"score": [0, 0, 7], "picks": [4, 4, 3], "available": [tied, tied, alone]}, true)
	_expect("batalha_dados", table, ["dice", 4, 7], 0, [0, 0, 7], false, revealed)
	table.seat = 2
	table.state.merge({"score": [0, 7, 0], "picks": [4, 3, 4], "available": [tied, alone, tied]}, true)
	_expect("batalha_dados", table, ["dice", 4, 7], 0, [0, 0, 7], false, revealed)
	table.seat = 0
	table.state.merge({"round": 6, "score": [20, 9, 7], "picks": [6, 1, 2],
		"available": [[], [], []], "finished": true}, true)
	_expect("batalha_dados", table, ["dice", 4, 7], 0, [20, 9, 7], true,
		[6, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 2, 5, 6, 0, 0, 0, 0])
	table.free()


func _refusals() -> void:
	var bare := Node.new()
	for game_id: String in ["damas", "batalha_dados", "domino", "poker", "sinuca", "quatro_em_linha", ""]:
		_same(_project(game_id, bare), {}, "recusa '%s'" % game_id)
	_same(_project("damas", null), {}, "recusa mesa nula")
	bare.free()


# --------------------------------------------------------------- auxiliares

func all_faces(seats: int) -> Array:
	var cells: Array = []
	for i in seats:
		cells.append_array([0, 1, 2, 3, 4, 5, 6])
	return cells


func _zeros(count: int) -> Array:
	var cells: Array = []
	cells.resize(count)
	cells.fill(0)
	return cells


func _project(game_id: String, table: Node) -> Dictionary:
	var projection: Dictionary = _boards.project(game_id, table)
	if not projection.is_empty() and OS.get_environment("TVTEST_EXPORT") == "1":
		print("VIEW ", JSON.stringify({"v": 1, "game": "playtable/" + game_id,
			"generation": 1, "seq": 1, "view": projection}))
	return projection


## `shape` é família, linhas e colunas. A comparação cobre as 7 chaves, então
## um campo a mais também reprova.
func _expect(game_id: String, table: Node, shape: Array, turn: int, scores: Array,
		finished: bool, cells: Array) -> void:
	_same(_project(game_id, table), {"family": shape[0], "rows": shape[1], "cols": shape[2],
		"cells": cells, "turn": turn, "scores": scores, "finished": finished}, game_id)


func _same(actual: Variant, expected: Variant, what: String) -> void:
	# Pelo JSON, que é como a mesa viaja: 1.0 no lugar de 1 também reprova.
	var got := JSON.stringify(actual, "", true)
	var want := JSON.stringify(expected, "", true)
	_that(got == want, "%s\n  veio     %s\n  esperado %s" % [what, got, want])


func _that(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FALHA: ", what)
