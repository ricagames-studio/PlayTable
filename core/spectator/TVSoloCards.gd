extends RefCounted

## Projeções das três mesas solo de cartas. Quem chama é `TVSolo.project()`, que
## confere a cena antes e a vista depois.
##
## Carta aberta: (naipe - 1) * 13 + valor, de 1 a 52, com os naipes de
## `Card.Suit` e ás = 1, igual às outras mesas da TV. Carta fechada entra só na
## contagem, sempre negativa. Naipe, valor e `id` dela não são lidos.

const View := preload("res://core/spectator/TVBoardView.gd")

const KLONDIKE_COLUMNS := 7
const KLONDIKE_ROW := 14
const SPIDER_COLUMNS := 10
const SPIDER_ROW := 16
const SPIDER_DEAL := 10

## A♠, 7♥ e K♦: as três cartas da crupiê, pelo número da face.
const ACE_FACES := [40, 7, 26]


## 8 × 14. Primeira linha: cartas no monte (negativo), a de cima do descarte e a
## de cima das fundações ♠ ♥ ♦ ♣. Depois uma linha por coluna da mesa: quantas
## estão fechadas (negativo) e as abertas, da mais funda à ponta. Contadores:
## cartas nas fundações e jogadas.
static func paciencia(table: Node) -> Dictionary:
	if table.tableau.size() != KLONDIKE_COLUMNS or table.foundations.size() != 4:
		return {}
	var cells: Array = [-table.stock.size(), _top(table.waste)]
	var home := 0
	for pile: CardPile in table.foundations:
		cells.append(_top(pile))
		home += pile.size()
	_pad(cells, KLONDIKE_ROW)
	for pile: CardPile in table.tableau:
		var line := _column(pile)
		if line.is_empty() or line.size() > KLONDIKE_ROW:
			return {}
		_pad(line, KLONDIKE_ROW)
		cells.append_array(line)
	return View.make("cards", KLONDIKE_COLUMNS + 1, KLONDIKE_ROW, cells, 1,
		[home, table.moves_count], table.game_over)


## 16 casas por linha. Cada coluna da mesa abre uma linha com quantas cartas
## estão fechadas (0 ou negativo) e segue com as abertas, da mais funda à ponta.
## Coluna comprida continua na linha de baixo, que então começa com carta. São
## dez linhas quase sempre, e nunca mais de 16: cada linha extra gasta 16 das
## 104 cartas. Contadores: sequências recolhidas, jogadas, relógio e
## distribuições que restam no monte.
static func paciencia_spider(table: Node) -> Dictionary:
	if table.tableau.size() != SPIDER_COLUMNS:
		return {}
	var cells: Array = []
	for pile: CardPile in table.tableau:
		var line := _column(pile)
		if line.is_empty():
			return {}
		_pad(line, ceili(float(line.size()) / SPIDER_ROW) * SPIDER_ROW)
		cells.append_array(line)
	@warning_ignore("integer_division")
	var rows := cells.size() / SPIDER_ROW
	@warning_ignore("integer_division")
	var deals: int = table.stock.size() / SPIDER_DEAL
	return View.make("cards", rows, SPIDER_ROW, cells, 1,
		[table.completed_runs, table.moves_count, table.shell.timer.get_time(), deals], table.game_over)


## 3 × 3, uma coluna por lugar da mesa. Em cima a carta, só enquanto está virada
## para cima, e -1 fechada. No meio o número da última troca feita, nos dois
## lugares que trocaram. Embaixo 1 no lugar escolhido, depois de revelado.
## Contadores: acertos, série e rodada.
##
## `state` traz a posição inicial e todas as trocas da rodada, inclusive as que
## ainda não aconteceram: dele só saem a rodada, o fim e a troca já feita. O
## acerto também é somado antes de a carta virar, então os contadores vêm do
## histórico da tela.
static func onde_esta_as(table: Node) -> Dictionary:
	var state: Dictionary = table.state
	var done: int = table._swap_step
	if table._cards.size() != 3 or not state.has_all(["round", "swaps", "finished"]) \
			or done > state.swaps.size():
		return {}
	var faces: Array = []
	var chosen: Array = []
	for card: Variant in table._cards:
		if not is_instance_valid(card) or card.face not in [0, 1, 2]:
			return {}
		faces.append(ACE_FACES[card.face] if card.up else -1)
		chosen.append(1 if card.marked else 0)
	var moved: Array = [0, 0, 0]
	if done > 0:
		for slot: int in state.swaps[done - 1]:
			moved[slot] = done
	var history: Array = table._history
	var streak := 0
	while streak < history.size() and history[-1 - streak]:
		streak += 1
	var shown: bool = history.size() >= state.round
	return View.make("cards", 3, 3, faces + moved + chosen, 1 if table._choosing else 0,
		[history.count(true), streak, state.round], state.finished and shown)


## `[-fechadas, aberta, aberta, ...]`, ou vazia se houver carta fechada por cima
## de uma aberta ou carta fora do baralho.
static func _column(pile: CardPile) -> Array:
	var line: Array = [0]
	for card: Card in pile.get_all():
		if card.is_face_up:
			var code := _code(card)
			if code == 0:
				return []
			line.append(code)
		elif line.size() > 1:
			return []
		else:
			line[0] -= 1
	return line


## A carta de cima, ou 0 sem carta aberta.
static func _top(pile: CardPile) -> int:
	var card := pile.peek()
	return _code(card) if card != null and card.is_face_up else 0


static func _code(card: Card) -> int:
	if card.suit == Card.Suit.NONE or card.value < 1 or card.value > 13:
		return 0
	return (card.suit - 1) * 13 + card.value


static func _pad(line: Array, width: int) -> void:
	while line.size() < width:
		line.append(0)
