extends RefCounted

## O que o público pode ver das mesas com segredo, no formato `view` da TV, e a
## fila que atrasa essas vistas.
##
## Cada jogo copia só os valores públicos, um a um. Mão, frota, monte, semente,
## nome, texto e resposta nunca são copiados, nem para decidir se algo mudou.
## Na dúvida a resposta é vazia: quem publica não envia nada.
##
## Cartas de baralho, nos trucos e no Poker: (naipe - 1) * 13 + valor, de 1 a 52,
## com os naipes de `Card.Suit` e ás = 1. Zero é lugar vazio e -1, carta fechada.

const View := preload("res://core/spectator/TVBoardView.gd")

## Os jogos daqui e os campos que a cena precisa ter.
const NEEDS := {
	"domino": ["board_chain", "is_player_turn", "em_rede", "player_hand", "ai_hand"],
	"batalha_naval": ["player_grid", "ai_grid", "player_ships", "ai_ships", "fase",
		"is_player_turn", "em_rede"],
	"memoria": ["cards", "grid_container", "pairs_found", "pairs_by_seat", "current_player",
		"mesa", "em_rede", "is_local_multiplayer"],
	"unolike": ["discard_pile", "active_color", "is_player_turn", "waiting_color_pick",
		"em_rede", "player_hand", "ai_hand"],
	"poker": ["holdem"],
	"truco_paulista": ["state"],
	"truco_mineiro": ["state"],
	"dados_blefe": ["state", "_online", "_playing"],
	"stop": ["state"],
}

const DOMINO_ROWS := 7
const DOMINO_COLS := 8
const NAVAL_SIDE := 10
const NAVAL_BATTLE := 1
const DICE_EACH := 5
## Fora de qualquer faixa permitida: o valor que não é inteiro derruba a vista.
const INVALID := -1000000
const RANKS := {"A": 1, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7, "J": 11, "Q": 12, "K": 13}
const SUITS := {"♥": Card.Suit.HEARTS, "♦": Card.Suit.DIAMONDS, "♣": Card.Suit.CLUBS, "♠": Card.Suit.SPADES}


static func project(game_id: String, table: Node) -> Dictionary:
	if not is_instance_valid(table) or not NEEDS.has(game_id) or table.get("game_id") != game_id:
		return {}
	if not table.get("game_over") is bool:
		return {}
	for property: String in NEEDS[game_id]:
		if table.get(property) == null:
			return {}
	match game_id:
		"domino": return _domino(table)
		"batalha_naval": return _batalha_naval(table)
		"memoria": return _memoria(table)
		"unolike": return _unolike(table)
		"poker": return _poker(table)
		"truco_paulista", "truco_mineiro": return _truco(table)
		"dados_blefe": return _dados_blefe(table)
		"stop": return _stop(table)
	return {}


## A corrente em ordem, da ponta esquerda à direita: cada pedra são duas casas
## seguidas, e -1 é casa livre. O placar são as pedras em cada mão. O monte é o
## que falta para 28.
static func _domino(table: Node) -> Dictionary:
	var hands: Array = [table.player_hand, table.ai_hand]
	var turn: int = 1 if table.is_player_turn else 2
	if table.em_rede:
		if table.get("mesa") == null:
			return {}
		hands = table.mesa.hands
		turn = table.mesa.turn + 1
	var cells: Array = []
	for tile: Dictionary in table.board_chain:
		cells.append(_whole(tile.get("a")))
		cells.append(_whole(tile.get("b")))
	if cells.is_empty() or cells.has(-1):
		return {}
	while cells.size() < DOMINO_ROWS * DOMINO_COLS:
		cells.append(-1)
	return _seal("domino", DOMINO_ROWS, DOMINO_COLS, cells, -1, 6, turn, _sizes(hands), table.game_over)


## Os dois mapas numa grade só: tiros na frota do lado 1 + 4 * tiros na frota do
## lado 2. Cada parte é 0 sem tiro, 1 água, 2 acerto e 3 navio afundado. O placar
## são os navios que cada lado afundou. Navio inteiro e casa sem tiro são ambos
## 0, também durante o posicionamento e no fim.
static func _batalha_naval(table: Node) -> Dictionary:
	var me := 1
	if table.em_rede:
		me = table.net_side()
		if me not in [1, 2]:
			return {}
	var mine := _shots(table.player_grid, table.player_ships)
	var theirs := _shots(table.ai_grid, table.ai_ships)
	if mine.is_empty() or theirs.is_empty():
		return {}
	var lost := _sunk(table.player_ships)
	var won := _sunk(table.ai_ships)
	var first := mine if me == 1 else theirs
	var second := theirs if me == 1 else mine
	var cells: Array = []
	for i in NAVAL_SIDE * NAVAL_SIDE:
		cells.append(first[i] + 4 * second[i])
	var turn := 0
	if table.fase == NAVAL_BATTLE:
		turn = me if table.is_player_turn else 3 - me
	return _seal("grid", NAVAL_SIDE, NAVAL_SIDE, cells, 0, 15, turn,
		[won, lost] if me == 1 else [lost, won], table.game_over)


static func _shots(grid: Grid2D, fleet: Array) -> Array:
	if grid.rows != NAVAL_SIDE or grid.cols != NAVAL_SIDE:
		return []
	var out: Array = []
	for value: Variant in grid.cells:
		out.append({2: 1, 3: 2}.get(value, 0))
	for ship: Dictionary in fleet:
		if ship.sunk:
			for cell: Vector2i in ship.cells:
				var i := grid.get_index(cell.x, cell.y)
				if out[i] == 2:
					out[i] = 3
	return out


static func _sunk(fleet: Array) -> int:
	return fleet.filter(func(ship: Dictionary) -> bool: return ship.sunk).size()


## Carta fechada é 0, aberta é o símbolo + 1, e a de um par já feito é o mesmo
## número negativo. O placar são os pares de cada cadeira.
static func _memoria(table: Node) -> Dictionary:
	var cols: int = table.grid_container.columns
	var count: int = table.cards.size()
	if cols < 1 or count == 0 or count % cols != 0:
		return {}
	var cells: Array = []
	var matched := 0
	for card: Variant in table.cards:
		if not is_instance_valid(card):
			return {}
		if card.is_matched:
			matched += 1
			cells.append(-1 - int(card.symbol_type))
		elif card.is_face_up:
			cells.append(1 + int(card.symbol_type))
		else:
			cells.append(0)
	var dispute: bool = table.em_rede or table.is_local_multiplayer
	var seat: int = table.current_player if dispute else 1
	var scores: Array = [table.pairs_found]
	if dispute:
		scores = table.pairs_by_seat.slice(0, table.mesa.count)
	if seat < 1 or seat > scores.size():
		return {}
	# A cena soma o par antes de a segunda carta virar. O placar espera a mesa.
	@warning_ignore("integer_division")
	scores[seat - 1] -= maxi(0, table.pairs_found - matched / 2)
	@warning_ignore("integer_division")
	var rows := count / cols
	return _seal("cards", rows, cols, cells, -28, 28, seat, scores, table.game_over)


## A carta de cima do descarte e a cor que vale. A cor é 1 vermelho, 2 azul,
## 3 verde, 4 amarelo e 0 enquanto quem baixou o curinga escolhe. A carta é
## 1 + (cor - 1) * 13 + número, com 10 pular, 11 inverter e 12 comprar duas;
## 53 é o curinga e 54 o que compra quatro. O placar são as cartas em cada mão.
static func _unolike(table: Node) -> Dictionary:
	var hands: Array = [table.player_hand, table.ai_hand]
	var turn: int = 1 if table.is_player_turn else 2
	var color := _uno_color(table.active_color)
	if table.em_rede:
		# Aqui o curinga ainda está na mão: que a pessoa pensa na cor é segredo.
		if table.get("mesa") == null:
			return {}
		hands = table.mesa.hands
		turn = table.mesa.turn + 1
		color = _uno_color(table.mesa.active_color)
	elif table.waiting_color_pick:
		color = 0
	var top: Card = table.discard_pile.peek()
	if top == null:
		return {}
	var code := INVALID
	match top.special_type:
		Card.SpecialType.WILD: code = 53
		Card.SpecialType.WILD_DRAW_FOUR: code = 54
		_:
			if top.value in range(13) and _uno_color(top.color_type) > 0:
				code = 1 + (_uno_color(top.color_type) - 1) * 13 + top.value
	return _seal("cards", 1, 2, [code, color], 0, 54, turn, _sizes(hands), table.game_over)


static func _uno_color(color: int) -> int:
	return [Card.ColorType.RED, Card.ColorType.BLUE, Card.ColorType.GREEN, Card.ColorType.YELLOW].find(color) + 1


## Primeira linha: as cinco cartas da mesa. As outras duas são a primeira e a
## segunda carta de cada cadeira, uma coluna por cadeira, abertas só para quem
## chegou ao confronto. Quem desistiu fica com 0 e nunca mostra. O placar são as
## fichas; o que falta para 500 está no pote.
static func _poker(table: Node) -> Dictionary:
	var game: RefCounted = table.holdem.game
	var felt: Control = table.holdem.felt
	var seats: int = game.seats.size()
	if seats != 5:
		return {}
	var cells: Array = []
	# As regras viram a rua inteira de uma vez; o público espera a crupiê.
	for i in 5:
		cells.append(_code(game.board[i]) if i < mini(felt.visible_board, game.board.size()) else 0)
	var open: bool = game.finished and game.showdown
	for k in 2:
		for i in seats:
			var seat: RefCounted = game.seats[i]
			if seat.folded or k >= seat.hand.size() or k >= felt.visible_hands[posmod(i - felt.me, seats)]:
				cells.append(0)
			else:
				cells.append(_code(seat.hand[k]) if open else -1)
	var stacks: Array = []
	for seat: RefCounted in game.seats:
		stacks.append(seat.stack)
	return _seal("cards", 3, 5, cells, -1, 52, game.actor + 1, stacks,
		table.game_over or (game.number > 0 and game.table_over()))


static func _code(card: Card) -> int:
	if card.suit == Card.Suit.NONE or card.value < 1 or card.value > 14:
		return INVALID
	return (card.suit - 1) * 13 + (1 if card.value == 14 else card.value)


## A vira (0 no Mineiro) e a carta que cada cadeira pôs na vaza, da 1 à 4. O
## placar são os pontos das duplas, a das cadeiras 1 e 3 primeiro. A mão, a mão
## do parceiro na mão especial, os nomes e as frases ficam de fora.
static func _truco(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if not state.get("rows") is Array or state.rows.size() < 2 or _dropped(table, state.get("over")):
		return {}
	var tally := RegEx.create_from_string("^Nós (\\d+) × (\\d+) Elas").search(str(state.get("score")))
	var plays: Array = state.rows[1].cards
	if tally == null or plays.size() > 4:
		return {}
	var me := _seat_index(table)
	var turn: int = -1 if state.get("turn") == null else _whole(state.turn)
	var cells: Array = [0, 0, 0, 0, 0]
	var turned := RegEx.create_from_string("^Vira (\\S+)").search(str(state.rows[0].title))
	if turned:
		cells[0] = _face(turned.get_string(1))
	if not plays.is_empty():
		var leader := posmod(turn - plays.size(), 4) if turn >= 0 else _truco_leader(state, plays.size())
		if leader < 0:
			return {}
		for i in plays.size():
			cells[1 + (me + leader + i) % 4] = _face(str(plays[i].face))
	var scores: Array = [int(tally.get_string(1)), int(tally.get_string(2))]
	if me % 2 == 1:
		scores.reverse()
	return _seal("cards", 1, 5, cells, 0, 52, (me + turn) % 4 + 1 if turn >= 0 else 0, scores, state.over)


## Sem a vez, só o título da vaza diz quem abriu. Os nomes servem para achar a
## cadeira e não saem daqui; se dois iguais deixam dúvida, -1.
static func _truco_leader(state: Dictionary, plays: int) -> int:
	var names: Array = state.get("names", [])
	if names.size() != 4:
		return -1
	var found := -1
	for leader in 4:
		var order := PackedStringArray()
		for i in plays:
			order.append(str(names[(leader + i) % 4]))
		if " → ".join(order) == str(state.rows[1].title):
			if found >= 0:
				return -1
			found = leader
	return found


static func _face(face: String) -> int:
	var rank := face.left(-1)
	var suit := face.right(1)
	return (SUITS[suit] - 1) * 13 + RANKS[rank] if SUITS.has(suit) and RANKS.has(rank) else INVALID


## Primeira linha: a declaração, em quantidade, face e cadeira. Depois uma linha
## por cadeira: -1 é dado no copo, 1 a 6 dado aberto e 0 dado perdido. O placar
## são os dados de cada um. A vista da cena traz os dados da pessoa daqui antes
## da hora: só depois do desafio eles são lidos. A mesa do servidor próprio, em
## que os lugares giram, não passa por aqui.
static func _dados_blefe(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if table._online or not table._playing or not state.get("hands") is Array \
			or _dropped(table, state.get("over")):
		return {}
	var cells: Array = [0, 0, 0, 0, 0]
	if state.get("bid") != null:
		cells[0] = _whole(state.bid[0])
		cells[1] = _whole(state.bid[1])
		cells[2] = _whole(state.bid[2]) + 1
	var open: bool = state.get("result") != null
	var counts: Array = []
	for hand: Dictionary in state.hands:
		var count := _whole(hand.get("count"))
		if count < 0 or count > DICE_EACH or (open and hand.get("dice", []).size() != count):
			return {}
		counts.append(count)
		for i in DICE_EACH:
			if i >= count:
				cells.append(0)
			else:
				cells.append(_whole(hand.dice[i]) if open else -1)
	return _seal("dice", 1 + counts.size(), DICE_EACH, cells, -1, 30,
		0 if open else _whole(state.get("turn")) + 1, counts, state.over)


## Só a rodada e os totais, que mudam quando a rodada fecha. Letra, respostas e
## correção não têm moderação e não saem.
static func _stop(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	if state.get("stage") not in ["pass", "write", "review", "result"] or _dropped(table, state.get("finished")):
		return {}
	var around: Array = state.scores
	var me := _seat_index(table)
	var scores: Array = []
	for i in around.size():
		scores.append(_whole(around[posmod(i - me, around.size())]))
	return _seal("score", 1, 1, [_whole(state.get("round"))], 1, 3, 0, scores, state.finished)


# ---------------------------------------------------------------------- comum

## A sala caiu no meio: o lugar deste aparelho já se perdeu, e a vista giraria.
static func _dropped(table: Node, over: Variant) -> bool:
	return not over is bool or (table.game_over and not over)


## A cadeira de quem lê, a partir de 0. As vistas do motor começam nela.
static func _seat_index(table: Node) -> int:
	return maxi(0, int(table.net_seat()) - 1)


static func _sizes(hands: Array) -> Array:
	var out: Array = []
	for hand: Variant in hands:
		out.append(hand.size())
	return out


## O JSON do motor pode chegar com 3.0 no lugar de 3.
static func _whole(value: Variant) -> int:
	if value is int or (value is float and value == floorf(value)):
		return int(value)
	return INVALID


## A última porta: só sai a vista completa, com cada casa na faixa do jogo.
static func _seal(family: String, rows: int, cols: int, cells: Array, low: int, high: int,
		turn: int, scores: Array, finished: bool) -> Dictionary:
	var clean := View.ints(cells, rows * cols, low, high)
	if clean.is_empty():
		return {}
	var view := View.make(family, rows, cols, clean, turn, scores.duplicate(), finished)
	return view if View.is_valid(view) else {}


## As vistas de uma transmissão, presas até o atraso passar. Conta do instante
## em que cada uma entrou, no relógio recebido, em milissegundos.
##
## Quem chega tarde recebe a última já liberada. Pedir uma sequência futura
## devolve o mesmo que não haver novidade. A revogação apaga tudo e é definitiva:
## outra autorização pede outra fila.
class Timeline extends RefCounted:
	const MAX_ITEMS := 64

	var _clock: Callable
	var _delay: int
	var _retention: int
	var _items: Array[Dictionary] = []
	var _seq := 0
	var _now := 0
	var _revoked := false

	## Sem atraso ou sem relógio a fila já nasce fechada.
	func _init(clock: Callable, delay_ms: int, retention_ms: int = 30_000) -> void:
		_clock = clock
		_delay = delay_ms
		_retention = maxi(0, retention_ms)
		_revoked = delay_ms <= 0 or not clock.is_valid()

	## Aceita só a `view` do contrato e guarda uma cópia. Vista repetida não entra.
	func publish(view: Dictionary) -> bool:
		if _revoked or not View.is_valid(view):
			return false
		var released := _refresh()
		if not _items.is_empty() and _items.back().view == view:
			return true
		_seq += 1
		var item := {"at": _now, "seq": _seq, "view": view.duplicate(true)}
		if _items.size() < MAX_ITEMS:
			_items.append(item)
		elif released > 0:
			_items.pop_front()
			_items.append(item)
		else:
			# Tudo ainda preso: a mais nova dá lugar a esta, que espera o atraso
			# inteiro. Liberar uma antes da hora nunca é a saída.
			_items[-1] = item
		return true

	## `{"seq", "view"}` da última liberada, ou `{}`.
	func latest() -> Dictionary:
		var released := _refresh()
		return _copy(_items[released]) if released >= 0 else {}

	## As liberadas depois de `seq`, em ordem.
	func since(seq: int) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for i in _refresh() + 1:
			if _items[i].seq > seq:
				out.append(_copy(_items[i]))
		return out

	func revoke() -> void:
		_revoked = true
		_items.clear()

	func is_revoked() -> bool:
		return _revoked

	## Avança o relógio, que nunca volta, e larga o passado. A última liberada
	## fica, por mais antiga que seja: é a posição de uma mesa parada. Devolve o
	## índice dela, ou -1.
	func _refresh() -> int:
		if _revoked:
			return -1
		_now = maxi(_now, int(_clock.call()))
		var released := -1
		while released + 1 < _items.size() and _items[released + 1].at + _delay <= _now:
			released += 1
		while released > 0 and _items[0].at + _delay + _retention < _now:
			_items.pop_front()
			released -= 1
		return released

	func _copy(item: Dictionary) -> Dictionary:
		return {"seq": item.seq, "view": item.view.duplicate(true)}
