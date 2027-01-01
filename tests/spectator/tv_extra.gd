extends "res://tests/spectator/solo_tv_base.gd"

## Projeções de `TVExtra`: as oito cenas reais, a mesma mesa lida de cada cadeira
## e a prova de que o segredo não muda a vista.
##
## Godot --headless --path . --script tests/spectator/tv_extra.gd
##
## Com TV_FIXTURES=<caminho do arquivo>, grava ali uma linha JSON por vista, no
## formato {"game":"playtable/<id>","view":{...}}, para conferir em Rust e JS.

const PEOPLE := ["Ana", "Bia", "Caio", "Duda"]
## Nomes que imitam as frases de onde saem os números.
const TRICKY := ["7♥", "Ana 9 · Bia 2", "Vira A♠ • 3", "Zé bateu com 9"]

var fixtures: FileAccess


## Uma cena de motor vista por uma cadeira qualquer, sem abrir sala.
class Reader extends Node:
	var game_id := ""
	var game_over := false
	var state := {}
	var seat := 0

	func net_seat() -> int:
		return seat


func cases() -> Array[Callable]:
	solo = load("res://core/spectator/TVExtra.gd")
	# O 21 confere a carta em voo, que não existe com o movimento reduzido.
	load("res://shared/3d/Quality3D.gd")._reduced_motion = 0
	var path := OS.get_environment("TV_FIXTURES")
	if not path.is_empty():
		fixtures = FileAccess.open(path, FileAccess.WRITE)
		check(fixtures != null, "TV_FIXTURES abre para escrita")
	return [_refusals, _pool, _blackjack, _blackjack_net, _seven, _forecast, _rummy_turns,
		_buraco_melds, _closed_melds, _sticks, _scenes]


func see(table: Node) -> Dictionary:
	var view: Dictionary = super(table)
	if fixtures != null and not solo.project(table.game_id, table).is_empty():
		fixtures.store_line(JSON.stringify({"game": "playtable/" + str(table.game_id), "view": view}))
		fixtures.flush()
	return view


func engine(id: String, seed_value: int, people: Array = PEOPLE) -> RefCounted:
	var native: RefCounted = ClassDB.instantiate("SocialMatch")
	native.start_table(id, seed_value, 1, PackedStringArray(people))
	return native


func read(id: String, native: RefCounted, seat: int) -> Node:
	var table := Reader.new()
	table.game_id = id
	table.seat = seat
	table.state = JSON.parse_string(native.view_from(seat))
	return table


## A vista a partir de cada cadeira. Cada uma conhece outra mão, então todas
## iguais é a prova de que nenhuma mão entrou e de que a mesa não gira.
func from_all(id: String, native: RefCounted, seats: int) -> Dictionary:
	var first := {}
	for seat in range(1, seats + 1):
		var table := read(id, native, seat)
		var view := see(table)
		if seat == 1:
			first = view
		same(view, first, "%s pela cadeira %d" % [id, seat])
		table.free()
	return first


## Espera com prazo, pelo relógio, e não por quantidade de quadros.
func until(ready: Callable, what: String) -> void:
	var limit := Time.get_ticks_msec() + 10_000
	while not ready.call() and Time.get_ticks_msec() < limit:
		await process_frame
	check(ready.call(), what)


func cards(faces: Array) -> Array:
	return faces.map(func(face: String) -> Dictionary: return {"face": face})


func _refusals() -> bool:
	var table := Bare.new()
	same(solo.project("domino", table), {}, "jogo fora da lista")
	same(solo.NEEDS.size(), 8, "oito jogos")
	for id: String in solo.NEEDS:
		table.game_id = id
		same(solo.project(id, table), {}, "%s sem os campos" % id)
		same(solo.project(id, null), {}, "%s sem cena" % id)
	table.free()
	for id: String in ["sete_e_meio", "fodinha", "buraco", "cacheta", "pife", "purrinha"]:
		var people := PEOPLE.slice(0, 3) if id == "purrinha" else PEOPLE
		var reader := read(id, engine(id, 4, people), 1)
		same(solo.project("sinuca", reader), {}, "%s: cena de outro jogo" % id)
		reader.game_over = true
		same(solo.project(id, reader), {}, "%s: sala que caiu" % id)
		reader.game_over = false
		reader.state = {}
		same(solo.project(id, reader), {}, "%s: sem motor" % id)
		reader.free()
	return true


# --------------------------------------------------------------- cenas do Godot

func _pool() -> bool:
	var scene: Node = await open("res://games/sinuca/PoolGame.tscn")
	var start := see(scene)
	same([start.family, start.rows, start.cols], ["track", 16, 3], "formato")
	same(start.cells.slice(0, 3), [30, 60, 1], "branca na marca")
	same(range(16).filter(func(i: int) -> bool: return start.cells[i * 3 + 2] != 1), [], "todas na mesa")
	same([start.turn, start.scores], [1, [0, 0]], "saída")

	var shot: PackedFloat64Array = scene.shot_command()
	scene.points[0] = Vector2(0.3, 0.2)
	scene.aim = Vector2.UP
	same(see(scene), start, "branca arrastada e mira não saem")

	check(scene.engine.strike(shot), "tacada")
	for i in 3:
		scene.engine.advance(90)
	check(see(scene).cells != start.cells, "bolas em movimento")
	while scene.engine.advance(90):
		pass
	scene.state.groups = [1, 2]
	var rest := see(scene)
	var balls: PackedVector2Array = scene.engine.positions()
	var down := [0, 0]
	for i in 16:
		var gone := balls[i].x > 2.0
		same(rest.cells[i * 3 + 2], 0 if gone else 1, "bola %d" % i)
		if gone and i not in [0, 8]:
			down[int(i > 8)] += 1
	same(rest.scores, down, "bolas de cada grupo")
	ended(scene)
	scene.free()
	return true


## Tira a mesa do sorteio da cena: a distribuição em curso perde a rodada.
func _clean_table() -> Node:
	var scene: Node = await open("res://games/blackjack/BlackjackGame.tscn")
	scene._round_serial += 1
	scene.stage.clear()
	scene.player_hand.clear()
	scene.dealer_hand.clear()
	return scene


func _deal(scene: Node) -> void:
	for i in 2:
		scene.stage.deal(1, scene.player_hand.get_card(i))
		scene.stage.deal(0, scene.dealer_hand.get_card(i), i == 1)


func _landed(scene: Node) -> void:
	await until(func() -> bool: return not scene.stage.is_processing(), "cartas na mesa")


func _blackjack() -> bool:
	var scene: Node = await _clean_table()
	scene.player_hand.add(Card.new(10, Card.Suit.CLUBS))
	scene.player_hand.add(Card.new(7, Card.Suit.DIAMONDS))
	scene.dealer_hand.add(Card.new(1, Card.Suit.HEARTS))
	scene.dealer_hand.add(Card.new(13, Card.Suit.SPADES))
	_deal(scene)
	same(see(scene).cells.count(0), 24, "carta que ainda não saiu da crupiê")
	await _landed(scene)
	var before := see(scene)
	same(before.cells.slice(0, 3), [-1, 52, 0], "banca com a primeira fechada")
	same(before.cells.slice(12, 15), [36, 20, 0], "mão aberta")
	same([before.scores, before.turn], [[17], 0], "soma da mão, com os botões parados")
	scene._set_actions_disabled(false)
	same(see(scene).turn, 1, "a pessoa decide")
	scene._set_actions_disabled(true)

	scene.dealer_hand.cards[0] = Card.new(9, Card.Suit.CLUBS)
	scene.deck.cards.reverse()
	same(see(scene), before, "outra carta fechada e outro monte")
	scene.stage.reveal()
	await _landed(scene)
	same(see(scene).cells.slice(0, 3), [35, 52, 0], "banca aberta")
	ended(scene)
	scene.free()
	return true


func _blackjack_net() -> bool:
	var scene: Node = await _clean_table()
	scene.match_table = load("res://games/blackjack/BlackjackTable.gd").new(3,
		load("res://shared/core_engine/cards/Deck.gd").create_standard_52())
	scene.online = true
	scene.dealer_hand = scene.match_table.dealer
	var first := {}
	for seat in range(1, 4):
		scene.table = load("res://shared/net/SeatTable.gd").build(3, true, seat, false, 3)
		scene.player_hand = scene.match_table.hands[seat - 1]
		scene.stage.clear()
		_deal(scene)
		await _landed(scene)
		var view := see(scene)
		if seat == 1:
			first = view
		same(view, first, "a mesma mesa pela cadeira %d" % seat)
	same([first.rows, first.turn, first.scores.size()], [4, 1, 3], "três cadeiras")
	same(first.cells.count(-1), 1, "só a carta da banca está fechada")
	scene._moving = true
	same(see(scene).turn, 0, "sem vez enquanto a carta voa")
	scene.free()
	return true


# --------------------------------------------------------------- cenas do motor

func _seven() -> bool:
	var people := PEOPLE.slice(0, 3)
	var native := engine("sete_e_meio", 5, people)
	var start := from_all("sete_e_meio", native, 3)
	same([start.rows, start.cols, start.turn, start.scores], [4, 14, 1, [0, 0, 0]], "três cadeiras")
	same(start.cells.slice(0, 2), [-1, 0], "banca fechada")
	for seat in 3:
		check(start.cells[14 * (seat + 1)] > 0, "carta aberta da cadeira %d" % (seat + 1))
	same(from_all("sete_e_meio", engine("sete_e_meio", 5, TRICKY.slice(0, 3)), 3), start, "nomes não mudam nada")
	check(native.act(1, "draw"), "compra")
	check(from_all("sete_e_meio", native, 3).cells[15] > 0, "segunda carta")
	# Quem chegou a 7,5 ou passou já parou, e a ação é recusada.
	for seat in [1, 2, 3]:
		native.act(seat, "stand")
	var shown := from_all("sete_e_meio", native, 3)
	same([shown.cells.count(-1), shown.turn],[0, 0], "banca aberta no fim da mão")
	return true


func _forecast() -> bool:
	var native := engine("fodinha", 8)
	var start := from_all("fodinha", native, 4)
	same([start.rows, start.cols, start.turn], [1, 5, 1], "formato")
	check(start.cells[0] > 0 and start.cells.slice(1) == [0, 0, 0, 0], "só a vira")
	same(from_all("fodinha", engine("fodinha", 8, TRICKY), 4), start, "nomes não mudam nada")

	var table := read("fodinha", native, 2)
	table.state.hand = cards(["4♣", "A♠"])
	table.state.message = "Confira a mão de Caio: 3♠."
	same(see(table), start, "a mão e a frase não saem")
	table.free()

	for seat in range(1, 5):
		check(native.act(seat, "guess/1"), "palpite da cadeira %d" % seat)
	check(native.act(1, "play/0"), "carta da cadeira 1")
	var view := from_all("fodinha", native, 4)
	check(view.cells[1] > 0 and view.cells.slice(2) == [0, 0, 0], "carta no lugar da cadeira 1")
	same(view.turn, 2, "vez da cadeira 2")
	for seat in [2, 3, 4]:
		check(native.act(seat, "play/0"), "carta da cadeira %d" % seat)
	view = from_all("fodinha", native, 4)
	same([view.cells.count(0), view.turn], [0, 0], "vaza completa")
	check(view.scores.max() == 1 and view.scores.count(1) >= 3, "erros da primeira mão")
	return true


## Compra do monte e descarta a primeira carta, com as quatro pessoas.
func _rummy_turns() -> bool:
	for id: String in ["buraco", "cacheta", "pife"]:
		var native := engine(id, 6)
		var start := from_all(id, native, 4)
		check(start.cells[0] > 0, "%s: descarte aberto" % id)
		same([start.turn, start.finished], [1, false], "%s: abertura" % id)
		same(start.cells.count(-1), 0, "%s: mão dos outros nem como fechada" % id)
		same(from_all(id, engine(id, 6, TRICKY), 4), start, "%s: nomes não mudam nada" % id)
		if id == "cacheta":
			check(start.cells[3] > 0, "vira no canto")
		for turn in 20 if id == "buraco" else 4:
			var seat := turn % 4 + 1
			var before := from_all(id, native, 4)
			check(native.act(seat, "draw"), "%s: compra" % id)
			same(from_all(id, native, 4), before, "%s: a carta comprada não aparece" % id)
			var hand: Array = JSON.parse_string(native.view_from(seat)).hand
			check(native.act(seat, "discard:" + str(hand[0].action).trim_prefix("card:")), "%s: descarte" % id)
			same(from_all(id, native, 4).turn, seat % 4 + 1, "%s: passa a vez" % id)
		if id == "buraco":
			same(from_all(id, native, 4).cells.slice(0, 16).count(0), 0, "lixo comprido mostra as 16 de cima")
	return true


func _buraco_melds() -> bool:
	var native := engine("buraco", 6)
	var ours := {"title": "Nós 1 • natural", "cards": cards(["3♥", "4♥", "5♥"])}
	var theirs := {"title": "Rivais 1 • com curinga", "cards": cards(["10♠", "2♦", "Q♠"])}
	var one := read("buraco", native, 1)
	one.state.rows.append_array([ours, theirs])
	var view := see(one)
	same(view.rows, 4, "lixo, um jogo, separador e outro jogo")
	same(view.cells.slice(16, 20), [3, 4, 5, 0], "dupla das cadeiras 1 e 3")
	same(view.cells.slice(32, 48).count(0), 16, "linha vazia separa as duplas")
	same(view.cells.slice(48, 52), [49, 15, 51, 0], "o 2 sai com a própria face")
	var two := read("buraco", native, 2)
	two.state.rows.append_array([
		{"title": "Nós 1 • com curinga", "cards": theirs.cards}, {"title": "Rivais 1 • natural", "cards": ours.cards}])
	same(see(two), view, "a mesma mesa pela outra dupla")

	for i in 9:
		one.state.rows.append_array([ours, theirs])
	view = see(one)
	same(view.rows, 8, "jogos demais dividem a linha")
	same(view.cells.slice(16, 24), [3, 4, 5, 0, 3, 4, 5, 0], "com um 0 entre eles")

	for table: Node in [one, two]:
		table.state.over = true
		table.state.turn = null
		table.game_over = true
	one.state.status = "Sua dupla venceu!  335 × -115"
	two.state.status = "Ana e Caio venceram.  -115 × 335"
	for table: Node in [one, two]:
		view = see(table)
		same([view.scores, view.finished, view.turn], [[335, -115], true, 0], "total das duplas")
		table.free()
	return true


func _closed_melds() -> bool:
	for id: String in ["cacheta", "pife"]:
		var native := engine(id, 6)
		var first := {}
		for seat in [1, 2]:
			var table := read(id, native, seat)
			for group: Array in [["3♥", "4♥", "5♥"], ["7♣", "7♦", "7♠"], ["A♠", "Q♠", "K♠"]]:
				table.state.rows.append({"title": "Batida", "cards": cards(group)})
			table.state.turn = null
			table.state.status = "%s bateu com 9 cartas!" % ("Ana" if seat == 2 else "Você")
			if id == "pife":
				table.state.over = true
				table.game_over = true
			var view := see(table)
			if seat == 1:
				first = view
			same(view, first, "%s: batida pela cadeira %d" % [id, seat])
			table.free()
		var cols: int = first.cols
		same(first.turn, 0, "%s: ninguém joga durante a batida" % id)
		same(first.cells.slice(cols, cols + 3), [3, 4, 5], "%s: primeiro jogo" % id)
		same(first.cells.slice(cols * 3, cols * 3 + 3), [40, 51, 52], "%s: último jogo" % id)
		if id == "pife":
			same([first.scores, first.finished], [[1, 0, 0, 0], true], "quem bateu")
	return true


func _sticks() -> bool:
	var people := PEOPLE.slice(0, 3)
	var games := [engine("purrinha", 1, people), engine("purrinha", 2, people)]
	var start := from_all("purrinha", games[0], 3)
	same([start.family, start.rows, start.cols], ["score", 3, 2], "formato")
	same([start.cells.count(-1), start.scores, start.turn], [6, [3, 3, 3], 0], "antes de esconder")
	check(games[0].act(1, "hide/0") and games[1].act(1, "hide/3"), "mãos diferentes")
	for native: RefCounted in games:
		same(from_all("purrinha", native, 3), start, "quem já escondeu não aparece")
		check(native.act(2, "hide/1") and native.act(3, "hide/2"), "todos esconderam")
		check(native.act(1, "guess/9") and native.act(2, "guess/8"), "dois palpites")
	var closed := from_all("purrinha", games[0], 3)
	same(from_all("purrinha", games[1], 3), closed, "mãos diferentes, mesma vista")
	same([closed.cells, closed.turn], [[9, -1, 8, -1, -1, -1], 3], "só os palpites falados")
	check(games[0].act(3, "guess/7"), "último palpite")
	var shown := from_all("purrinha", games[0], 3)
	same([shown.cells, shown.turn],[[9, 0, 8, 1, 7, 2], 0], "mãos abertas")
	return true


## As cenas de verdade, no começo e depois de algumas jogadas da pessoa.
func _scenes() -> bool:
	for id: String in ["sete_e_meio", "fodinha", "buraco", "cacheta", "pife", "purrinha"]:
		var scene: Node = await open("res://games/%s/Game.tscn" % id)
		var felt: Variant = scene.get("_table_view")
		if felt != null:
			# A jogada ainda sendo contada na tela não sai para o público.
			felt.settle()
			felt._tween = scene.create_tween()
			felt._tween.tween_interval(60.0)
			same(solo.project(id, scene), {}, "%s: mesa em animação" % id)
			felt.settle()
		var start := see(scene)
		same(start.finished, false, "%s: começo" % id)
		match id:
			"sete_e_meio":
				check(scene.play("stand"), "parar")
				same(see(scene).cells.count(-1), 0, "banca aberta")
			"fodinha":
				check(scene.play(scene.state.buttons[0].action), "palpite")
				check(scene.play("play/0"), "carta")
				same(see(scene).cells.count(0), 0, "vaza completa")
			"purrinha":
				check(scene.play("hide/2"), "esconder")
				var hiding := see(scene)
				same([hiding.cells, hiding.turn], [start.cells, 1], "a própria mão não sai")
				check(scene.play("guess/4"), "palpite")
				same(see(scene).cells.count(-1), 0, "mãos abertas")
			_:
				check(scene.play("draw"), "%s: compra" % id)
				same(see(scene), start, "%s: a carta comprada não sai" % id)
				check(scene.play(scene.state.hand[0].action) and scene.play("discard"), "%s: descarte" % id)
				# Dois baralhos: o topo novo pode ter a mesma face do antigo.
				var later := see(scene)
				if id in ["cacheta", "pife"] and scene.state.rows.size() == 4:
					# A IA pode bater antes de devolver a vez, até sem descartar.
					same(scene.state.turn, null, "%s: mão encerrada" % id)
					same(later.turn, 0, "%s: sem vez depois da batida" % id)
					for row in range(1, 4):
						check(later.cells[row * later.cols] > 0, "%s: jogo %d da batida" % [id, row])
				else:
					check(later.cells[0] > 0 and later.turn == 1, "%s: mesa depois da volta" % id)
		scene.free()
	return true
