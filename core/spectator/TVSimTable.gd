extends RefCounted

## O que já está à vista nas sete mesas de simulação, no formato `view` da TV.
## Só para a sessão que a pessoa aceitou abrir.
##
## Cada valor sai do que a cena está desenhando: ângulo, bola pousada, carta
## virada. Recibo, sorteio, fila de bolas, fichas, escolhas e saldo nunca são
## lidos. -1 é lugar vazio ou ainda sem resultado.
##
## Cartas: (naipe - 1) * 13 + valor, de 1 a 52, com os naipes de `Card.Suit` e
## ás = 1. Zero é carta de verso para cima.

const View := preload("res://core/spectator/TVBoardView.gd")

## Os jogos daqui e os campos que a cena precisa ter.
const NEEDS := {
	"roleta_americana": ["wheel"],
	"keno": ["board"],
	"baccarat": ["board"],
	"dragon_tiger": ["board"],
	"caca_niqueis": ["board"],
	"roda_da_fortuna": ["board"],
	"video_poker": ["cards_3d"],
}
## O que o tabuleiro dentro da cena precisa ter.
const PARTS := {
	"keno": ["_drawn"],
	"baccarat": ["_stage"],
	"dragon_tiger": ["_stage"],
	"caca_niqueis": ["_phase", "_symbols", "_config"],
	"roda_da_fortuna": ["_rotor", "_segments", "_landed"],
}

const TURN_STEPS := 120
const DOUBLE_ZERO := 37
const KENO_ROWS := 8
const KENO_COLS := 10
const REELS := 3
const SUITS := {"H": Card.Suit.HEARTS, "D": Card.Suit.DIAMONDS, "C": Card.Suit.CLUBS, "S": Card.Suit.SPADES}
const RANKS := ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
const ABSENT := -1
## Fora de qualquer faixa permitida: derruba a vista.
const INVALID := -1000000


## `phase` é a fase genérica: 0 espera, 1 em andamento, 2 concluída. Vazio quando
## a cena não é a do jogo ou não está pronta.
static func project(game_id: String, table: Node, phase: int) -> Dictionary:
	if not NEEDS.has(game_id) or phase < 0 or phase > 2 or not is_instance_valid(table):
		return {}
	# A Roleta não tem `game_id`; nas outras ele tem de ser o pedido.
	var own: Variant = table.get("game_id")
	if own is String and own != game_id:
		return {}
	if not _has(table, NEEDS[game_id]):
		return {}
	if PARTS.has(game_id) and not _has(table.board, PARTS[game_id]):
		return {}
	match game_id:
		"roleta_americana": return _roulette(table.wheel, phase)
		"keno": return _keno(table.board, phase)
		"baccarat": return _hands(table.board._stage, 3, phase)
		"dragon_tiger": return _hands(table.board._stage, 1, phase)
		"caca_niqueis": return _slots(table.board, phase)
		"roda_da_fortuna": return _fortune(table.board, phase)
		"video_poker": return _video_poker(table.cards_3d, phase)
	return {}


## Ângulo da roda, ângulo da bola e a casa. A roda só guarda a casa depois do
## pouso; a mesa a conhece 3 s antes e não é consultada.
static func _roulette(wheel: Object, phase: int) -> Dictionary:
	if not _has(wheel, ["_rotor", "_ball", "_visible_ball", "_pocket"]):
		return {}
	var number := ABSENT
	var shown: String = wheel._pocket
	if shown == "00":
		number = DOUBLE_ZERO
	elif shown != "":
		number = int(shown) if shown.is_valid_int() and int(shown) in range(DOUBLE_ZERO) else INVALID
	return _seal("track", 1, 3, [_steps(wheel._rotor),
		_steps(wheel._ball) if wheel._visible_ball else ABSENT, number], TURN_STEPS - 1, phase)


## Uma casa por número, de 1 a 80: a ordem em que a bola pousou, ou 0. Os números
## que a pessoa marcou não saem.
static func _keno(board: Object, phase: int) -> Dictionary:
	var cells: Array = []
	cells.resize(KENO_ROWS * KENO_COLS)
	cells.fill(0)
	for i in board._drawn.size():
		var number: int = board._drawn[i]
		if number < 1 or number > cells.size() or cells[number - 1] != 0:
			return {}
		cells[number - 1] = i + 1
	return _seal("grid", KENO_ROWS, KENO_COLS, cells, cells.size(), phase)


## Baccarat: uma linha por mão. Dragão x Tigre: uma coluna por lado. O nó da
## carta já conhece o valor antes de virar, por isso ele só é lido depois.
static func _hands(stage: Object, each: int, phase: int) -> Dictionary:
	if not _has(stage, ["_hands"]) or stage._hands.size() != 2:
		return {}
	var cells: Array = []
	for hand: Array in stage._hands:
		if hand.size() != each:
			return {}
		for face: Control in hand:
			if not face.visible or face.modulate.a <= 0.0:
				cells.append(ABSENT)
			elif not face.revealed:
				cells.append(0)
			else:
				cells.append(_code(int(face.card.get("rank", 0)), str(face.card.get("suit", ""))))
	if each == 1:
		return _seal("cards", 1, 2, cells, 52, phase)
	return _seal("cards", 2, each, cells, 52, phase)


## O símbolo no centro de cada rolo, também durante o giro. As linhas vizinhas
## só contam se a máquina pagar por elas.
static func _slots(board: Object, phase: int) -> Dictionary:
	var reels: Array = board._phase
	var count: int = board._symbols.size()
	if reels.size() != REELS or count == 0:
		return {}
	var single: bool = board._config.get("lines", []).size() < 2
	var cells: Array = []
	for offset: int in [-1, 0, 1]:
		for at: float in reels:
			cells.append(ABSENT if single and offset != 0 else posmod(roundi(at) + offset, count))
	return _seal("grid", REELS, REELS, cells, 63, phase)


## O setor só sai com a roda parada, lido do ângulo desenhado.
static func _fortune(board: Object, phase: int) -> Dictionary:
	var count: int = board._segments.size()
	if count < 1 or count > 32 or not is_instance_valid(board._rotor):
		return {}
	var angle: float = board._rotor.rotation
	return _seal("track", 1, 2, [_steps(angle),
		posmod(roundi(-angle * count / TAU), count) if board._landed else ABSENT], TURN_STEPS - 1, phase)


## `is_face_up` muda quando a carta começa a virar. A face só aparece quando ela
## passa da metade, e a altura do eixo diz isso. Cartas retidas não são marcadas.
static func _video_poker(cards: Array, phase: int) -> Dictionary:
	if cards.size() != 5:
		return {}
	var cells: Array = []
	for card: Variant in cards:
		if not is_instance_valid(card):
			return {}
		if not card.visible:
			cells.append(ABSENT)
		elif not card.is_face_up or card.basis.y.y <= 0.0:
			cells.append(0)
		else:
			cells.append(_code(RANKS.find(card.rank) + 1, card.suit))
	return _seal("cards", 1, 5, cells, 52, phase)


# ---------------------------------------------------------------------- comum

static func _has(object: Variant, fields: Array) -> bool:
	if not is_instance_valid(object):
		return false
	for field: String in fields:
		if object.get(field) == null:
			return false
	return true


static func _code(rank: int, suit: String) -> int:
	return (SUITS[suit] - 1) * 13 + rank if SUITS.has(suit) and rank in range(1, 14) else INVALID


## Radianos em 120 passos por volta, de 0 a 119.
static func _steps(angle: float) -> int:
	return posmod(roundi(fposmod(angle, TAU) * TURN_STEPS / TAU), TURN_STEPS) if is_finite(angle) else INVALID


static func _seal(family: String, rows: int, cols: int, cells: Array, high: int, phase: int) -> Dictionary:
	var clean := View.ints(cells, rows * cols, ABSENT, high)
	if clean.is_empty():
		return {}
	var view := View.make(family, rows, cols, clean, 0, [phase], false)
	return view if View.is_valid(view) else {}
