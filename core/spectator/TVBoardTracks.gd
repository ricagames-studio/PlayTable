extends RefCounted

## Projeções de percurso e de dados. Nos jogos com sorteio a última linha traz
## só o que já parou na mesa, nunca o valor que ainda está rolando.

const View := preload("res://core/spectator/TVBoardView.gd")
const PAWNS := 4
const LUDO_GOAL := 32
const SENET_GOAL := 5


## 2 × 8, com o lado 1 embaixo. O depósito do lado 2 fica no canto de cima à
## esquerda e o do lado 1 no de baixo à direita; os outros dois cantos são 0.
static func mancala(table: Node) -> Dictionary:
	var pits := View.ints(table.pits, 14, 0, 48)
	if pits.is_empty():
		return {}
	var top := pits.slice(7, 14)
	top.reverse()
	var cells: Array = top + [0, 0] + pits.slice(0, 7)
	var turn: int = 1 if table.is_player_turn else 2
	if table.em_rede or not table.vs_ai:
		turn = int(table._lado_local) + 1
	var finished: bool = table.game_over or MancalaAI.acabou(MancalaAI.achatar(pits))
	return View.make("track", 2, 8, cells, turn, [pits[6], pits[13]], finished)


## 5 × 4. Uma linha por cor, na ordem da vez, com o passo de cada peão: -1 na
## base, 0 a 27 na volta, 28 a 31 na reta final e 32 no centro. A última linha
## começa com o último dado que parou.
static func ludo(table: Node) -> Dictionary:
	var pawns: Array = table.players_pawns
	if pawns.size() != 4:
		return {}
	var cells: Array = []
	var home: Array = []
	for color in 4:
		var row := View.ints(pawns[color], PAWNS, -1, LUDO_GOAL)
		if row.is_empty():
			return {}
		cells.append_array(row)
		home.append(row.count(LUDO_GOAL))
	cells.append_array([table.last_roll, 0, 0, 0])
	return View.make("track", 5, PAWNS, cells, int(table.current_turn) + 1, home,
		table.game_over or home.has(PAWNS))


## 3 × 14, brancas positivas e pretas negativas. Em cima as pontas 13 a 18, a
## barra das pretas, 19 a 24 e as pretas retiradas; embaixo as pontas 12 a 7, a
## barra das brancas, 6 a 1 e as brancas retiradas. A última linha traz os
## dados da vez, negativos depois de gastos. O placar são as peças retiradas.
static func gamao(table: Node) -> Dictionary:
	var state: Dictionary = table.game_state
	var points := View.ints(state.get("board"), 25, -15, 15)
	var loose := View.ints([state.get("bar_white"), state.get("bar_black"),
		state.get("borne_white"), state.get("borne_black")], 4, 0, 15)
	if points.is_empty() or loose.is_empty():
		return {}
	var low := points.slice(1, 13)
	low.reverse()
	var cells: Array = points.slice(13, 19) + [-loose[1]] + points.slice(19, 25) + [-loose[3]]
	cells += low.slice(0, 6) + [loose[0]] + low.slice(6, 12) + [loose[2]]
	cells += _backgammon_dice(table)
	return View.make("track", 3, 14, cells, table.current_player, [loose[2], loose[3]],
		table.game_over or BackgammonRules.is_game_over(state))


static func _backgammon_dice(table: Node) -> Array:
	var row: Array = []
	row.resize(14)
	row.fill(0)
	for die: Variant in table.dice_nodes:
		if is_instance_valid(die) and die.is_rolling:
			return row
	var moves: Array = table.dice_roll_result.get("moves", [])
	var left: Array = table.available_moves.duplicate()
	for i in mini(moves.size(), 4):
		var spent := not left.has(moves[i])
		left.erase(moves[i])
		row[i] = -moves[i] if spent else moves[i]
	return row


## 4 × 10. As três fileiras da caixa na ordem em que se veem, com a do meio
## correndo ao contrário: 1 a 10, 20 a 11, 21 a 30. A última linha começa com o
## último lance das varetas. O placar são as peças que já saíram.
static func senet(table: Node) -> Dictionary:
	var squares: Array = []
	for square in range(1, 31):
		squares.append(table.board.get(square))
	squares = View.ints(squares, 30, 0, 2)
	if squares.is_empty():
		return {}
	var middle := squares.slice(10, 20)
	middle.reverse()
	var scores: Array = [table.player_borne_off, table.ai_borne_off]
	var finished: bool = table.game_over or scores.max() >= SENET_GOAL
	var in_air: bool = not finished and not table.can_throw and table.board_3d.settle_left() > 0.0
	var throw_row: Array = [0 if in_air else table.current_throw, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	return View.make("track", 4, 10, squares.slice(0, 10) + middle + squares.slice(20, 30) + throw_row,
		1 if table.is_player_turn else 2, scores, finished)


## Uma linha por cadeira e 7 colunas: a face revelada, negativa se foi anulada,
## e as faces de 1 a 6 que restam (0 na que já saiu). A última linha traz os
## dois dados e o número da rodada. Todos escolhem ao mesmo tempo, então `turn`
## é sempre 0.
##
## `state` é a vista de quem está neste aparelho e contém a escolha secreta em
## `pick`. Só entram aqui os campos iguais para todos, na ordem das cadeiras da
## sala, para outro anfitrião publicar exatamente a mesma mesa.
static func batalha_dados(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if not state.has_all(["score", "available", "dice", "round", "picks", "finished"]):
		return {}
	var seats: int = state.score.size()
	if seats < 2 or seats > View.MAX_SEATS or state.available.size() != seats or state.dice.size() != 2:
		return {}
	var me := maxi(0, int(table.net_seat()) - 1)
	var cells: Array = []
	var scores: Array = []
	for seat in seats:
		var at := posmod(seat - me, seats)
		scores.append(state.score[at])
		var face := 0
		if state.picks != null:
			face = state.picks[at]
			if state.picks.count(face) > 1:
				face = -face
		cells.append(face)
		for n in range(1, 7):
			cells.append(n if state.available[at].has(n) else 0)
	var dice: Array = [0, 0] if table._rolling else state.dice
	cells.append_array([dice[0], dice[1], state.round, 0, 0, 0, 0])
	return View.make("dice", seats + 1, 7, cells, 0, scores, table.game_over or state.finished)
