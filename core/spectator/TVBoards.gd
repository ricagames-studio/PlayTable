extends RefCounted

## O que o público pode ver de cada mesa, no formato `view` do perfil v1.
##
## Só lê a cena. Os lados são os da regra, e não "eu" e "o outro": o mesmo
## tabuleiro sai igual de qualquer aparelho. `turn` é 1 para o primeiro lado,
## 2 para o segundo, e 0 quando ninguém tem a vez.

const View := preload("res://core/spectator/TVBoardView.gd")
const Tracks := preload("res://core/spectator/TVBoardTracks.gd")

## Os jogos publicáveis e os campos que a cena precisa ter. Fora desta lista a
## resposta é vazia: jogo com segredo não entra por engano.
const NEEDS := {
	"jogo_da_velha": ["board", "is_player_turn", "score_x", "score_o"],
	"damas": ["grid_data", "is_player_turn", "vs_ai", "em_rede", "_lado_local"],
	"xadrez": ["estado"],
	"reversi": ["grid_data", "is_player_turn", "vs_ai", "em_rede", "_lado_local"],
	"nim": ["heaps", "preset_name", "is_misere", "current_turn", "move_history"],
	"mancala": ["pits", "is_player_turn", "vs_ai", "em_rede", "_lado_local"],
	"ludo": ["players_pawns", "current_turn", "last_roll"],
	"gamao": ["game_state", "current_player", "dice_roll_result", "available_moves", "dice_nodes"],
	"senet": ["board", "is_player_turn", "player_borne_off", "ai_borne_off", "can_throw",
		"current_throw", "board_3d"],
	"batalha_dados": ["state", "_rolling"],
}


## A `view` da mesa, ou `{}` se o jogo não é publicável, a cena é de outro jogo
## ou o estado ainda não está montado.
static func project(game_id: String, table: Node) -> Dictionary:
	if not is_instance_valid(table) or not NEEDS.has(game_id):
		return {}
	var own: Variant = table.get("game_id")
	if own is String and own not in ["", game_id]:
		return {}
	if table.get("game_over") == null:
		return {}
	for property: String in NEEDS[game_id]:
		if table.get(property) == null:
			return {}
	var view := {}
	match game_id:
		"jogo_da_velha": view = _jogo_da_velha(table)
		"damas": view = _damas(table)
		"xadrez": view = _xadrez(table)
		"reversi": view = _reversi(table)
		"nim": view = _nim(table)
		"mancala": view = Tracks.mancala(table)
		"ludo": view = Tracks.ludo(table)
		"gamao": view = Tracks.gamao(table)
		"senet": view = Tracks.senet(table)
		"batalha_dados": view = Tracks.batalha_dados(table)
	return view if View.is_valid(view) else {}


## X é 1 e O é 2. O placar são as vitórias de cada símbolo.
static func _jogo_da_velha(table: Node) -> Dictionary:
	var board: Grid2D = table.board
	var cells := View.ints(board.cells, 9, 0, 2)
	if cells.is_empty():
		return {}
	var finished: bool = table.game_over or not cells.has(0) \
		or TicTacToeRules.check_win(board, 1) or TicTacToeRules.check_win(board, 2)
	return View.make("grid", 3, 3, cells, 1 if table.is_player_turn else 2,
		[table.score_x, table.score_o], finished)


## Marfim positivo e ébano negativo, 2 na dama. O placar são as peças na mesa.
static func _damas(table: Node) -> Dictionary:
	var board: Grid2D = table.grid_data
	var cells := View.ints(board.cells, 64, -2, 2)
	if cells.is_empty():
		return {}
	var side: int = 1 if table.is_player_turn else -1
	if table.em_rede or not table.vs_ai:
		side = table._lado_local
	var light := cells.filter(func(v: int) -> bool: return v > 0).size()
	var dark := cells.filter(func(v: int) -> bool: return v < 0).size()
	return View.make("grid", 8, 8, cells, 1 if side > 0 else 2, [light, dark],
		table.game_over or CheckersRules.check_game_over(board, side) != 0)


## Brancas positivas: peão 1, cavalo 2, bispo 3, torre 4, dama 5 e rei 6. O
## placar é o valor capturado por cada lado.
static func _xadrez(table: Node) -> Dictionary:
	var state: Dictionary = table.estado
	var cells := View.ints(state.get("b"), 64, -6, 6)
	if cells.is_empty():
		return {}
	var finished: bool = table.game_over or ChessRules.game_state(state) != ChessRules.Result.PLAYING
	return View.make("grid", 8, 8, cells, 1 if state.turn == ChessRules.WHITE else 2,
		[state.get("white_score", 0), state.get("black_score", 0)], finished)


## Pretas 1 e brancas 2. O placar são os discos.
static func _reversi(table: Node) -> Dictionary:
	var board: Grid2D = table.grid_data
	var cells := View.ints(board.cells, 64, 0, 2)
	if cells.is_empty():
		return {}
	var turn: int = 1 if table.is_player_turn else 2
	if table.em_rede:
		# Aqui a cena só guarda se a vez é deste aparelho; `_meu()` diz o lado.
		var mine: int = table._meu()
		turn = mine if table.is_player_turn else 3 - mine
	elif not table.vs_ai:
		turn = table._lado_local
	var finished: bool = table.game_over or (ReversiRules.get_valid_moves(board, 1).is_empty()
		and ReversiRules.get_valid_moves(board, 2).is_empty())
	return View.make("grid", 8, 8, cells, turn, [cells.count(1), cells.count(2)], finished)


## Uma linha por pilha e 1 em cada palito que resta, a partir da esquerda. A
## largura é a da maior pilha inicial, para a mesa não encolher. Nim não tem
## placar: os dois ficam em 0 e quem vence termina com 1.
static func _nim(table: Node) -> Dictionary:
	var heaps: Array = table.heaps
	if heaps.is_empty():
		return {}
	var cols: int = maxi(heaps.max(), NimRules.create_heaps(table.preset_name).max())
	var cells: Array = []
	for heap: int in heaps:
		for i in cols:
			cells.append(1 if i < heap else 0)
	# Com os palitos ainda no ar as pilhas já mudaram e `current_turn` não.
	var history: Array = table.move_history
	var turn: int = table.current_turn if history.is_empty() else 3 - int(history.back().player)
	var empty := NimRules.is_game_over(heaps)
	var scores: Array = [0, 0]
	if empty and not history.is_empty():
		scores[NimRules.get_winner(history.back().player, table.is_misere) - 1] = 1
	return View.make("grid", heaps.size(), cols, cells, turn, scores, table.game_over or empty)
