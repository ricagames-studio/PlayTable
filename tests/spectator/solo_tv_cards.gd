extends "res://tests/spectator/solo_tv_base.gd"

## Paciências e Onde Está o Ás? na TV, lidos das cenas de verdade.
##
##   godot --headless --path . -s tests/spectator/solo_tv_cards.gd


func cases() -> Array[Callable]:
	return [_klondike, _klondike_columns, _spider, _spider_long, _ace_secret, _ace_reveal]


func _card(value: int, suit: int, up := true) -> Card:
	var card := Card.new(value, suit as Card.Suit)
	card.is_face_up = up
	return card


func _code(card: Card) -> int:
	return (card.suit - 1) * 13 + card.value


## Troca duas cartas fechadas de lugar.
func _swap_hidden(a: CardPile, b: CardPile) -> void:
	check(not a.cards[0].is_face_up and not b.cards[0].is_face_up, "as duas fechadas")
	var card := a.cards[0]
	a.cards[0] = b.cards[0]
	b.cards[0] = card


func _klondike() -> bool:
	var scene: Node = await open("res://games/paciencia/KlondikeGame.tscn")
	var before := see(scene)
	same([before.family, before.rows, before.cols, before.scores], ["cards", 8, 14, [0, 0]], "abertura")
	same(before.cells.slice(0, 14), [-24] + zeros(13), "monte fechado e fundações vazias")
	for i in 7:
		same(before.cells.slice(14 * (i + 1), 14 * (i + 2)),
			[-i, _code(scene.tableau[i].peek())] + zeros(12), "coluna %d" % (i + 1))
	_swap_hidden(scene.tableau[6], scene.stock)
	scene.stock.cards.reverse()
	same(see(scene), before, "outras cartas fechadas e outro monte")

	scene._on_stock_pressed()
	var turned := see(scene)
	same(turned.cells.slice(0, 2), [-23, _code(scene.waste.peek())], "carta virada")
	same(turned.scores, [0, 1], "uma jogada")
	scene._on_undo_pressed()
	same(see(scene), before, "desfazer fecha a carta")

	scene.foundations[0].push(_card(1, Card.Suit.SPADES))
	scene.foundations[0].push(_card(2, Card.Suit.SPADES))
	var home := see(scene)
	same([home.cells[2], home.scores[0]], [41, 2], "dois de espadas na fundação")
	ended(scene)
	scene.free()
	return true


func _klondike_columns() -> bool:
	var scene: Node = await open("res://games/paciencia/KlondikeGame.tscn")
	# A maior coluna possível: seis fechadas e do rei ao ás.
	var pile: CardPile = scene.tableau[6]
	pile.clear()
	for i in 6:
		pile.push(_card(9, Card.Suit.CLUBS, false))
	for value in range(13, 0, -1):
		pile.push(_card(value, Card.Suit.HEARTS))
	same(see(scene).cells.slice(98), [-6, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1], "coluna cheia")
	pile.push(_card(5, Card.Suit.CLUBS, false))
	same(solo.project("paciencia", scene), {}, "fechada sobre aberta")
	scene.free()
	return true


func _spider() -> bool:
	var scene: Node = await open("res://games/paciencia_spider/SpiderGame.tscn")
	var before := see(scene)
	same([before.rows, before.cols, before.scores], [10, 16, [0, 0, 0, 5]], "abertura")
	for i in 10:
		same(before.cells.slice(16 * i, 16 * (i + 1)),
			[-5 if i < 4 else -4, _code(scene.tableau[i].peek())] + zeros(14), "coluna %d" % (i + 1))
	_swap_hidden(scene.tableau[0], scene.stock)
	scene.stock.cards.reverse()
	same(see(scene), before, "outras cartas fechadas e outro monte")

	scene._on_stock_pressed()
	scene.shell.timer.elapsed_time = 0.0
	var dealt := see(scene)
	same(dealt.scores, [0, 1, 0, 4], "uma distribuição a menos")
	same(dealt.cells.slice(0, 3), [-5, before.cells[1], _code(scene.tableau[0].peek())], "carta sobre a coluna")
	scene._on_undo_pressed()
	same(see(scene), before, "desfazer devolve ao monte")
	scene.completed_runs = 8
	same(see(scene).scores[0], 8, "sequências recolhidas")
	ended(scene)
	scene.free()
	return true


func _spider_long() -> bool:
	var scene: Node = await open("res://games/paciencia_spider/SpiderGame.tscn")
	for pile: CardPile in scene.tableau:
		pile.clear()
	var column: CardPile = scene.tableau[1]
	for i in 16:
		column.push(_card(1 + i % 13, Card.Suit.SPADES))
	var view := see(scene)
	same(view.rows, 11, "a coluna comprida ganha uma linha")
	same(view.cells.slice(0, 18), zeros(17) + [40], "primeira vazia, segunda sem fechadas")
	same(view.cells.slice(32, 34), [_code(column.cards[15]), 0], "a continuação começa com carta")
	same(view.cells.slice(48, 176), zeros(128), "as outras vazias")
	# Os dois baralhos inteiros abertos numa coluna só ainda cabem.
	while column.size() < 104:
		column.push(_card(1 + column.size() % 13, Card.Suit.SPADES))
	same(see(scene).rows, 16, "o pior caso")
	scene.free()
	return true


## Sem movimento contínuo as trocas saem uma por toque, e nada fica à espera.
func _open_ace() -> Node:
	load("res://shared/3d/Quality3D.gd").set_reduced_motion(true)
	var scene: Node = await open("res://games/onde_esta_as/Game.tscn")
	check(not scene.state.is_empty(), "biblioteca nativa do Onde Está o Ás?")
	return scene


func _ace_secret() -> bool:
	var scene: Node = await _open_ace()
	if scene.state.is_empty():
		scene.free()
		return true
	var opening := see(scene)
	var faces: Array = opening.cells.slice(0, 3)
	same(opening.cells.find(40), scene.state.start.find(0), "o ás à mostra antes de embaralhar")
	faces.sort()
	same(faces, [7, 26, 40], "as três cartas abertas")
	same([opening.cells.slice(3), opening.turn, opening.scores], [zeros(6), 0, [0, 0, 1]], "nenhuma troca")
	var swaps: Array = scene.state.swaps
	scene.state.swaps = swaps.map(func(_pair: Array) -> Array: return [0, 1])
	same(see(scene), opening, "as trocas que vêm não saem")
	scene.state.swaps = swaps

	for step in swaps.size():
		scene._proceed()
		var view := see(scene)
		var moved := zeros(3)
		for slot: int in swaps[step]:
			moved[slot] = step + 1
		same(view.cells, [-1, -1, -1] + moved + [0, 0, 0], "troca %d" % (step + 1))
		same(view.turn, 1 if step == swaps.size() - 1 else 0, "só escolhe no fim")

	# Com as cartas fechadas, onde está o ás não muda nada.
	var closed := see(scene)
	for card: Variant in scene._cards:
		card.face = (card.face + 1) % 3
	scene.state.start = [2, 2, 2]
	same(see(scene), closed, "outro lugar para o ás")
	scene.free()
	return true


func _ace_reveal() -> bool:
	var scene: Node = await _open_ace()
	if scene.state.is_empty():
		scene.free()
		return true
	for step in scene.state.swaps.size():
		scene._proceed()
	var closed := see(scene)
	# O motor já somou o acerto e contou a ordem, e as cartas seguem fechadas.
	var waiting: Dictionary = scene.state.duplicate(true)
	scene.state.merge({"pick": 0, "hits": 1, "streak": 1, "order": [0, 1, 2], "finished": true}, true)
	scene.game_over = true
	same(see(scene), closed, "o resultado espera a carta virar")
	scene.state = waiting
	scene.game_over = false

	var ace: int = scene._cards.find_custom(func(card: Variant) -> bool: return card.face == 0)
	scene._choose(scene._cards[ace])
	var shown := see(scene)
	same(shown.cells[ace], 40, "ás aberto")
	same(shown.cells.slice(0, 3).count(-1), 0, "as três abertas")
	same([shown.cells[6 + ace], shown.cells.slice(6).count(1)], [1, 1], "lugar escolhido")
	same([shown.scores, shown.turn, shown.finished], [[1, 1, 1], 0, false], "acerto na rodada 1")

	scene._proceed()
	var next := see(scene)
	same([next.scores, next.cells.slice(3)], [[1, 1, 2], zeros(6)], "rodada 2 limpa a mesa")
	scene._history.assign([true, false, true, true, true])
	scene.state.round = 5
	scene.state.finished = true
	var last := see(scene)
	same([last.finished, last.scores], [true, [4, 3, 5]], "fim das cinco rodadas")
	scene.free()
	return true
